//go:build !purego && (amd64 || arm64)

package zxc

import "unsafe"

// optFindState is what optFindAsm reads and writes: the tables of the
// block, set once, then ip and lastOff in and ref and len out at each call.
// TestRowStateLayout checks the offsets the assembly uses.
type optFindState struct {
	src        unsafe.Pointer // 0: the window, dictionary content then block
	iend       int            // 8: len(window)
	head       unsafe.Pointer // 16: matcher.head
	tags       unsafe.Pointer // 24: matcher.tags
	chain      unsafe.Pointer // 32: matcher.chain
	epochMark  uint64         // 40: matcher.epochMark
	offsetMask uint64         // 48: matcher.offsetMask
	lhead0     unsafe.Pointer // 56: optLong.head[0]
	lhead1     unsafe.Pointer // 64: optLong.head[1]
	lchain0    unsafe.Pointer // 72: optLong.chain[0]
	lchain1    unsafe.Pointer // 80: optLong.chain[1]
	lmark      uint64         // 88: optLong.epochMark
	lshift     uint64         // 96: optLong.shift
	next1      unsafe.Pointer // 104: &optLong.next[1]
	depth      int            // 112
	sufficient int            // 120
	ip         int            // 128: in, the position searched
	lastOff    int            // 136: in, the offset tried first, 0 for none
	ref        int            // 144: out, the match source, -1 for none
	len        int            // 152: out, its length

	// The dynamic program, when the assembly runs it whole (optDPAsm).
	dp        uintptr // 160: &dp[0] - 4*start, entry ip at ip
	parentLen uintptr // 168: &parentLen[0] - 2*start
	parentOff uintptr // 176: &parentOff[0] - 2*start
	litCost   uint64  // 184
	limit     int     // 192: start + searchLimit
	skipUntil int     // 200: positions, as ip
	prevP     int     // 208
	prevLen   int     // 216
}

// optDPFast runs the dynamic program of optimalDP over the block src[start:]
// with optDPAsm, where the assembly has it, and reports whether it did. The
// arrays are biased by -start through uintptr values: e.dp, e.parentLen and
// e.parentOff keep them alive, and the assembly indexes them by ip >= start.
//
// Proof of the accesses of the dynamic program: dp has n+1 entries, n =
// len(src) - start; position ip in [start, iend) reads dp[ip-start] and
// writes dp[ip-start+1]; a match at ip relaxes lengths L <= lMax <= iend -
// ip, so entries ip - start + L <= n; dp[ip-start-1] is read for ip > start
// only, when prevP + 1 == ip with prevP >= start.
func (e *encoder) optDPFast(fs *optFindState, start int, litCost uint32) bool {
	if !haveOptDPAsm {
		return false
	}
	n := len(e.dp) - 1
	fs.ip = start
	fs.lastOff = 0
	fs.dp = uintptr(unsafe.Pointer(&e.dp[0])) - uintptr(start)*4
	fs.parentLen = uintptr(unsafe.Pointer(&e.parentLen[0])) - uintptr(start)*2
	fs.parentOff = uintptr(unsafe.Pointer(&e.parentOff[0])) - uintptr(start)*2
	fs.litCost = uint64(litCost)
	fs.limit = start + n - lzSearchMargin
	fs.skipUntil, fs.prevP, fs.prevLen = 0, 0, 0
	optDPAsm(fs)
	return true
}

// newOptFind returns the state of optFindAsm for the window src, the
// encoder's tables and the parameters p.
//
// Proof of the accesses of optFindAsm, called by optimalDP for positions
// ip < iend - lzSearchMargin, so that the 8 bytes at ip end at iend:
//   - the hashes index the 2^15 entries of matcher.head and tags and the
//     2^(64-lshift) of the long heads; chain links are masked to 2^16;
//   - a candidate of a walk lies 1 to 65535 bytes behind ip (the distance
//     test comes first), and the last offset lastOff <= ip; their gates load
//     4 bytes at ref and ref + len - 3, ip and ip + len - 3, with ip + len <
//     iend; a match length runs while ip + len < iend, 8 bytes at a time
//     while ip + len + 8 <= iend;
//   - the 32-byte chain, used when ip + 32 <= iend, hashes 32 bytes at
//     positions q <= ip.
func (e *encoder) newOptFind(src []byte, p *lzParams) *optFindState {
	m, lg := &e.m, &e.lg
	return &optFindState{
		src:        unsafe.Pointer(unsafe.SliceData(src)),
		iend:       len(src),
		head:       unsafe.Pointer(&m.head[0]),
		tags:       unsafe.Pointer(&m.tags[0]),
		chain:      unsafe.Pointer(&m.chain[0]),
		epochMark:  uint64(m.epochMark),
		offsetMask: uint64(m.offsetMask),
		lhead0:     unsafe.Pointer(&lg.head[0][0]),
		lhead1:     unsafe.Pointer(&lg.head[1][0]),
		lchain0:    unsafe.Pointer(&lg.chain[0][0]),
		lchain1:    unsafe.Pointer(&lg.chain[1][0]),
		lmark:      uint64(lg.epochMark),
		lshift:     uint64(lg.shift),
		next1:      unsafe.Pointer(&lg.next[1]),
		depth:      p.searchDepth,
		sufficient: p.sufficientLen,
	}
}
