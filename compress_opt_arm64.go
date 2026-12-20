//go:build !purego

package zxc

import "unsafe"

// optDPAsm runs the dynamic program of optimalDP, optFindMatch inline.
//
//go:noescape
func optDPAsm(st *optFindState)

const haveOptDPAsm = true

func optFindAsm(st *optFindState) { panic("zxc: optDPAsm runs the search inline") }

// optC is struct zxcgo_opt, the argument of optParseC: the C shim that runs
// zxc_lz77_optimal_parse_spl of the C reference (zxc v1.1.0). TestOptCLayout
// checks its offsets against those of the shim.
type optC struct {
	src          unsafe.Pointer // 0: the dictionary content, then the block
	srcSz        uint64         // 8
	dictSz       uint64         // 16: the block starts there
	head         unsafe.Pointer // 24: matcher.head, 2^15 entries
	tags         unsafe.Pointer // 32: matcher.tags, 2^15 entries
	chain        unsafe.Pointer // 40: matcher.chain, 2^16 entries
	lits         unsafe.Pointer // 48: room for the block + 32 bytes
	toks         unsafe.Pointer // 56
	offs         unsafe.Pointer // 64
	extras       unsafe.Pointer // 72
	optLong      unsafe.Pointer // 80: the long chains, in the C layout (cLayout)
	scratch      unsafe.Pointer // 88: optScratchSize(chunk) bytes
	chunk        uint64         // 96: the block size the scratch is for
	level        uint32         // 104: 6 or 7
	epochMark    uint32         // 108: the matcher's
	offsetMask   uint32         // 112
	offsetBits   uint32         // 116
	optLongEpoch uint32         // 120: in and out, optLong.epoch
	maxEpoch     uint32         // 124
	seqC         uint32         // 128: out, the sequence count
	_            uint32
	litC         uint64 // 136: out, the literal count, trailing ones included
	extrasSz     uint64 // 144: out
	maxOff       uint16 // 152: out, the largest offset minus 1
	_            uint16
	ret          int32 // 156: out, 0 or the C overflow error
}

// optParseC is the machine code of zxcgo_opt, compiled by clang from the C
// reference (compress_optc_arm64.s): the optimal parser of levels 6 and 7,
// its literal cost estimate included. It needs about 10 KB of stack and
// runs in a frame of its own.
//
//go:noescape
func optParseC(a *optC)

// optScratchSize is the size of the C context's opt_scratch for blocks of
// chunk bytes: its DP arrays, each rounded up to 64 bytes, or the 85736
// bytes of the Huffman code-length nudge's workspace when larger.
func optScratchSize(chunk int) int {
	cl := func(n int) int { return (n + 63) &^ 63 }
	n := cl((chunk+1)*4) + 2*cl((chunk+1)*2) + cl((chunk+1+63)/64*8)
	return max(n, 85736)
}

// cLayout puts the long chains in one buffer laid out as the C context's
// opt_long, two heads then two chains, moving them there once with their
// content, and returns it; false for windows below 2^16 bytes, where the C
// chains are shorter than these.
func (lg *optLong) cLayout(ob uint) (unsafe.Pointer, bool) {
	if ob < 16 || len(lg.head[0]) != 1<<optLongHashBits {
		return nil, false
	}
	const headB, chainB = 4 << optLongHashBits, 2 * lzWindowSize
	base := unsafe.Pointer(&lg.head[0][0])
	if unsafe.Pointer(&lg.head[1][0]) == unsafe.Add(base, headB) &&
		unsafe.Pointer(&lg.chain[0][0]) == unsafe.Add(base, 2*headB) &&
		unsafe.Pointer(&lg.chain[1][0]) == unsafe.Add(base, 2*headB+chainB) {
		return base, true
	}
	buf := make([]uint64, (2*headB+2*chainB)/8)
	p := unsafe.Pointer(&buf[0])
	for k := range 2 {
		h := unsafe.Slice((*uint32)(unsafe.Add(p, k*headB)), 1<<optLongHashBits)
		c := unsafe.Slice((*uint16)(unsafe.Add(p, 2*headB+k*chainB)), lzWindowSize)
		copy(h, lg.head[k])
		copy(c, lg.chain[k])
		lg.head[k], lg.chain[k] = h, c
	}
	return p, true
}

// optimalParseFast runs optimalParse with the code of the C reference, into
// e.lits, e.toks, e.offs and e.extras, the trailing literals included, and
// returns its results and true; false when it did not run, the Go code
// then running.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large: the matcher tables and the long chains are
// those of the C context, in its layout; the scratch holds its DP arrays
// and Huffman workspaces; the literals have 32 bytes of slack for its
// 32-byte copies, and the token, offset and extras buffers hold the worst
// case, as for the other parses. It starts the long chains' epoch of the
// block itself, as optLong.newBlock does, and seeds them with the
// dictionary's positions.
func (e *encoder) optimalParseFast(src []byte, start int, p *lzParams) (uint16, bool, bool) {
	n := len(src) - start
	m := &e.m
	if n < lzSearchMargin+1 || n > 1<<21 || (e.level != 6 && e.level != 7) {
		return 0, false, false
	}
	long, ok := e.lg.cLayout(m.offsetBits)
	if !ok {
		return 0, false, false
	}
	e.lits = grow(e.lits, n+32)
	e.toks = grow(e.toks, n/lzMinMatch+1)
	if cap(e.offs) < n/lzMinMatch+1 {
		e.offs = make([]uint16, n/lzMinMatch+1)
	}
	e.offs = e.offs[:n/lzMinMatch+1]
	e.extras = grow(e.extras, 3*2*(n/splTokenMask+1))
	e.dp = growU32(e.dp, (optScratchSize(n)+3)/4)
	a := optC{
		src:          unsafe.Pointer(unsafe.SliceData(src)),
		srcSz:        uint64(len(src)),
		dictSz:       uint64(start),
		head:         unsafe.Pointer(&m.head[0]),
		tags:         unsafe.Pointer(&m.tags[0]),
		chain:        unsafe.Pointer(&m.chain[0]),
		lits:         unsafe.Pointer(unsafe.SliceData(e.lits)),
		toks:         unsafe.Pointer(unsafe.SliceData(e.toks)),
		offs:         unsafe.Pointer(unsafe.SliceData(e.offs)),
		extras:       unsafe.Pointer(unsafe.SliceData(e.extras)),
		optLong:      long,
		scratch:      unsafe.Pointer(unsafe.SliceData(e.dp)),
		chunk:        uint64(n),
		level:        uint32(e.level),
		epochMark:    m.epochMark,
		offsetMask:   m.offsetMask,
		offsetBits:   uint32(m.offsetBits),
		optLongEpoch: e.lg.epoch,
		maxEpoch:     m.maxEpoch,
	}
	optParseC(&a)
	e.lg.epoch = a.optLongEpoch
	e.lg.epochMark = e.lg.epoch << m.offsetBits
	e.lg.next = [2]uint32{}
	if a.ret != 0 {
		return 0, false, true
	}
	e.lits = e.lits[:a.litC]
	e.toks = e.toks[:a.seqC]
	e.offs = e.offs[:a.seqC]
	e.extras = e.extras[:a.extrasSz]
	return a.maxOff, true, true
}
