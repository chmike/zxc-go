//go:build !purego

package zxc

import "unsafe"

// The hand-written assembly parsers of levels 3 to 7 on amd64
// (compress_amd64.s, compress_row_amd64.s, compress_opt_amd64.s), which run
// on CPUs without the AVX2 that the code of the C reference needs (haveC).
// On arm64 that code runs on every CPU, and these have no counterpart.

// splEncAsm parses the block of st as lazyParse does, for levels 3 to 5.
//
//go:noescape
func splEncAsm(st *encState)

// splParseHand parses the block src[start:] for lazyParse with splEncAsm,
// into e.lits, e.toks, e.offs and e.extras, the trailing literals included,
// and returns the largest offset minus 1 and true; false when it did not
// run, the Go loop then running.
//
// Proof of the accesses of splEncAsm: those of pakParseFast, the hash
// covering 5 bytes of the 8 loaded, plus:
//   - a lazy probe at lp = ip+1 or ip+2 < limit, for need = len+2 or +3
//     bytes, runs only when need <= iend - lp; it loads 8 bytes at lp < limit
//     and 4 at lp + need - 4, and for a candidate ref < lp, 4 bytes at ref
//     and at ref + need - 4, and 8-byte words within [ref, ref+need) and
//     [lp, lp+need), so up to lp + need <= iend;
//   - the level-5 insertion of position pos = end - 2, end = ip + len, runs
//     when end < iend - 7, so its 8-byte load ends at end + 6 < iend.
//
// Outputs: a token and an offset per sequence, at most n / 5 + 1 of each;
// an extras varint, 3 bytes at most, follows 15 literals or 20 match bytes
// at least.
func (e *encoder) splParseHand(src []byte, start int, p *lzParams) (uint16, bool) {
	n := len(src) - start
	limit := len(src) - lzSearchMargin
	if limit <= start {
		return 0, false
	}
	e.lits = grow(e.lits, n)
	e.toks = grow(e.toks, n/lzMinMatch+1)
	if cap(e.offs) < n/lzMinMatch+1 {
		e.offs = make([]uint16, n/lzMinMatch+1)
	}
	e.offs = e.offs[:n/lzMinMatch+1]
	e.extras = grow(e.extras, 3*2*(n/splTokenMask+1))
	m := &e.m
	st := encState{
		src:        unsafe.Pointer(unsafe.SliceData(src)),
		ip:         start,
		iend:       len(src),
		limit:      limit,
		head:       unsafe.Pointer(&m.head[0]),
		tags:       unsafe.Pointer(&m.tags[0]),
		chain:      unsafe.Pointer(&m.chain[0]),
		epochMark:  uint64(m.epochMark),
		offsetMask: uint64(m.offsetMask),
		minOffset:  p.minOffset,
		sufficient: p.sufficientLen,
		stepBase:   p.stepBase,
		stepShift:  p.stepShift,
		lits:       unsafe.Pointer(unsafe.SliceData(e.lits)),
		seqs:       unsafe.Pointer(unsafe.SliceData(e.toks)),
		extras:     unsafe.Pointer(unsafe.SliceData(e.extras)),
		offs:       unsafe.Pointer(unsafe.SliceData(e.offs)),
		depth:      p.searchDepth,
		lazyAtt:    p.lazyAttempts,
		lazyLen:    p.lazyLenThreshold,
		level:      e.level,
	}
	splEncAsm(&st)
	nl := int(uintptr(st.lits) - uintptr(unsafe.Pointer(unsafe.SliceData(e.lits))))
	ns := int(uintptr(st.seqs) - uintptr(unsafe.Pointer(unsafe.SliceData(e.toks))))
	nx := int(uintptr(st.extras) - uintptr(unsafe.Pointer(unsafe.SliceData(e.extras))))
	e.lits = append(e.lits[:nl], src[st.anchor:]...)
	e.toks = e.toks[:ns]
	e.offs = e.offs[:ns]
	e.extras = e.extras[:nx]
	return uint16(st.maxOff), true
}

// splitState is what splitAsm reads and writes. TestEncStateLayout checks
// the offsets the assembly uses.
type splitState struct {
	toks   unsafe.Pointer // 0: n tokens, room for 2n
	offs   unsafe.Pointer // 8: n offsets, room for 2n
	extras unsafe.Pointer // 16
	side   unsafe.Pointer // 24: n bytes
	hist   unsafe.Pointer // 32: [2][256]uint32 scratch
	bad    unsafe.Pointer // 40: [256]byte scratch
	n      int            // 48: tokens; on return, after the split
	limit  int            // 56: longest length code split
	nx     int            // 64: on return, the extras' length
	split  int            // 72: on return, 1 when the block was split
}

// splitAsm runs splitAnalyze and, when it says so, the two passes of
// splitMatches.
//
//go:noescape
func splitAsm(st *splitState)

// splitHand runs splitMatches with splitAsm, for limits up to 33, where a
// split match has 2 pieces at most, and reports whether it did.
//
// Proof of the accesses of splitAsm: it reads the n tokens and writes the
// n side bytes; hist and bad index by contexts below 2^8; the extras are
// read through the varints the tokens' escapes announce, which the encoder
// wrote, each found where the previous one ends, so within extras, and
// written back at or below where they were read; the expansion writes
// toks[k] and offs[k] for k < n + extra, extra being at most the number of
// split sequences, so at most n: below the 2n of room made here.
func (e *encoder) splitHand(toks []byte, offs []uint16, extras []byte, limit int) ([]byte, []uint16, []byte, bool) {
	n := len(toks)
	if limit > 33 || n == 0 || len(offs) != n {
		return toks, offs, extras, false
	}
	if cap(toks) < 2*n {
		t := make([]byte, n, 2*n)
		copy(t, toks)
		toks = t
	}
	if cap(offs) < 2*n {
		o := make([]uint16, n, 2*n)
		copy(o, offs)
		offs = o
	}
	var hist [2][256]uint32
	var bad [256]byte
	st := splitState{
		toks:   unsafe.Pointer(unsafe.SliceData(toks)),
		offs:   unsafe.Pointer(unsafe.SliceData(offs)),
		extras: unsafe.Pointer(unsafe.SliceData(extras)),
		side:   unsafe.Pointer(unsafe.SliceData(e.side)),
		hist:   unsafe.Pointer(&hist),
		bad:    unsafe.Pointer(&bad),
		n:      n,
		limit:  limit,
		nx:     len(extras),
	}
	splitAsm(&st)
	return toks[:st.n], offs[:st.n], extras[:st.nx], true
}

// rowState is what the row parse assembly reads and writes.
// TestRowStateLayout checks the offsets the assembly uses.
type rowState struct {
	src        unsafe.Pointer // 0: the block
	iend       int            // 8: len(block)
	limit      int            // 16: no match starts at or after it, iend - 8
	tags       unsafe.Pointer // 24: matcher.rowTags, cleared
	rows       unsafe.Pointer // 32: matcher.rows
	rowLog     int            // 40
	mask       int            // 48: 1<<rowLog - 1
	shift      int            // 56: 56 - rowBits, of rowHash
	stepShift  int            // 64
	minOffset  int            // 72
	sufficient int            // 80
	lazyNext   int            // 88: rowParams.lazyNextLen
	lazyEnd    int            // 96: rowParams.lazyEndLen
	lits       unsafe.Pointer // 104: next literal byte; on return, the end
	toks       unsafe.Pointer // 112: next token; on return, the end
	offs       unsafe.Pointer // 120: next offset; on return, the end
	extras     unsafe.Pointer // 128: next extras byte; on return, the end
	maxOff     uint64         // 136: on return, the largest offset minus 1
	anchor     int            // 144: on return, the first unparsed literal
	scratch    [6]int         // 152: the arm64 assembly's spill
}

// rowParseHand parses the block src for rowParse with the assembly, its tags
// cleared, into e.lits, e.toks, e.offs and e.extras, the trailing literals
// included, and returns the largest offset minus 1 and true; false when it
// did not run, the Go loop then running.
//
// Proof of the accesses of the assembly (rowEncAsm), n = len(src) and
// limit = n - 8:
//   - a search position ip < limit, its prefetched successor at most limit,
//     a probe at ip + 1 < limit, the head ip + 1 and the tail end - 2 and
//     end - 1 of a match with end <= limit, and the end probe at q <= limit
//     load 8 bytes at most limit, ending at n;
//   - a row starts at (h>>8)<<rowLog with h < 2^(rowBits+8), so its 2^rowLog
//     tags and rows lie in the 2^(rowLog+rowBits) = 2^16 of matcher.rowTags
//     and matcher.rows; a slot is masked to the row;
//   - a candidate is cand = ip - dist with dist the low 16 bits of ip less a
//     position stored earlier, so 0 <= cand < ip; its gate loads 4 bytes at
//     cand and cand + len - 3, and at ip and ip + len - 3, where ip + len < n
//     for a search from ip, and ip + len <= n - 1 for the probe at ip + 1,
//     whose len < 7 came from ip < n - 8; a match length runs while ip + len
//     < n, 8 bytes at a time while ip + len + 8 <= n, cand < ip following;
//   - the last offset ip - lastOff >= 0 is that of the previous match, which
//     ends at most at ip;
//   - from the end probe at q = ip + len - 2: a candidate c = q - dist, with
//     dist + span < q, span = len - 4, so s2 = c - span >= 1 and s2 - 1 is
//     read; [ip+2, q) is compared with [s2, c), 8 bytes at a time while 8
//     remain before n, and c, q with 4 bytes and a match length;
//   - the backtrack reads ip - 1 > anchor and ref - 1 >= 0.
//
// Outputs: literals, n at most, copied exactly; a token and an offset per
// sequence, at most n / 5 + 1 of each; an extras varint, 3 bytes at most
// (n <= 2^21), follows 15 literals or 20 match bytes at least.
func (e *encoder) rowParseHand(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
	n := len(src)
	limit := n - lzSearchMargin
	if limit <= 0 || n > 1<<21 {
		return 0, false
	}
	e.lits = grow(e.lits, n)
	e.toks = grow(e.toks, n/lzMinMatch+1)
	if cap(e.offs) < n/lzMinMatch+1 {
		e.offs = make([]uint16, n/lzMinMatch+1)
	}
	e.offs = e.offs[:n/lzMinMatch+1]
	e.extras = grow(e.extras, 3*2*(n/splTokenMask+1))
	m := &e.m
	m.alignRowTables()
	st := rowState{
		src:        unsafe.Pointer(unsafe.SliceData(src)),
		iend:       n,
		limit:      limit,
		tags:       unsafe.Pointer(&m.rowTags[0]),
		rows:       unsafe.Pointer(&m.rows[0]),
		rowLog:     int(rp.rowLog),
		mask:       1<<rp.rowLog - 1,
		shift:      56 - int(rp.rowBits),
		stepShift:  int(rp.stepShift),
		minOffset:  minOffset,
		sufficient: rp.sufficient,
		lazyNext:   rp.lazyNextLen,
		lazyEnd:    rp.lazyEndLen,
		lits:       unsafe.Pointer(unsafe.SliceData(e.lits)),
		toks:       unsafe.Pointer(unsafe.SliceData(e.toks)),
		offs:       unsafe.Pointer(unsafe.SliceData(e.offs)),
		extras:     unsafe.Pointer(unsafe.SliceData(e.extras)),
	}
	rowEnc(&st, rp)
	nl := int(uintptr(st.lits) - uintptr(unsafe.Pointer(unsafe.SliceData(e.lits))))
	ns := int(uintptr(st.toks) - uintptr(unsafe.Pointer(unsafe.SliceData(e.toks))))
	nx := int(uintptr(st.extras) - uintptr(unsafe.Pointer(unsafe.SliceData(e.extras))))
	e.lits = append(e.lits[:nl], src[st.anchor:]...)
	e.toks = e.toks[:ns]
	e.offs = e.offs[:ns]
	e.extras = e.extras[:nx]
	return uint16(st.maxOff), true
}

// dualState is what dualEncAsm reads and writes. TestRowStateLayout checks
// the offsets the assembly uses.
type dualState struct {
	src        unsafe.Pointer // 0: the block
	iend       int            // 8: len(block)
	limit      int            // 16: no match starts at or after it, iend - 8
	long       unsafe.Pointer // 24: matcher.long
	short      unsafe.Pointer // 32: matcher.head
	epochMark  uint64         // 40
	offsetMask uint64         // 48
	minOffset  int            // 56
	lits       unsafe.Pointer // 64: next literal byte; on return, the end
	toks       unsafe.Pointer // 72: next token; on return, the end
	offs       unsafe.Pointer // 80: next offset; on return, the end
	extras     unsafe.Pointer // 88: next extras byte; on return, the end
	maxOff     uint64         // 96: on return, the largest offset minus 1
	anchor     int            // 104: on return, the first unparsed literal
}

// dualEncAsm parses the block of st as dualParse does.
//
//go:noescape
func dualEncAsm(st *dualState)

// dualParseHand parses the block src for dualParse with dualEncAsm, into
// e.lits, e.toks, e.offs and e.extras, the trailing literals included, and
// returns the largest offset minus 1 and true; false when it did not run,
// the Go loop then running.
//
// Proof of the accesses of dualEncAsm, n = len(src) and limit = n - 8:
//   - the 8 bytes loaded at a search position ip < limit, at ip + 1 < limit
//     for the lazy step, at qpos = ip + len - 4 <= limit for the end probe,
//     and at the indexed positions ip + 1, ip + 2, end - 5, end - 3, end - 2
//     and end - 1 of a match with ip + 5 <= end <= limit, all end at n;
//   - a table entry decodes to a position of this block, ahead of the
//     current one by minOffset to 65535 bytes when distOK passes, so that a
//     candidate lies in [0, ip); 8 bytes are loaded at it, and the last
//     offset ip - lastOff >= 0 is that of the previous match; the end probe
//     candidate iq - back, iq > back, lies in [0, ip);
//   - the hashes index the 2^14 entries of matcher.long and the 2^15 of
//     matcher.head;
//   - a match length runs while ip + len < n, 8 bytes at a time while
//     ip + len + 8 <= n, the candidate behind ip following;
//   - the backtrack reads ip - 1 > anchor and ref - 1 >= 0.
//
// Outputs: those of rowParseHand.
func (e *encoder) dualParseHand(src []byte, minOffset int) (uint16, bool) {
	n := len(src)
	limit := n - lzSearchMargin
	if limit <= 0 || n > 1<<21 {
		return 0, false
	}
	e.lits = grow(e.lits, n)
	e.toks = grow(e.toks, n/lzMinMatch+1)
	if cap(e.offs) < n/lzMinMatch+1 {
		e.offs = make([]uint16, n/lzMinMatch+1)
	}
	e.offs = e.offs[:n/lzMinMatch+1]
	e.extras = grow(e.extras, 3*2*(n/splTokenMask+1))
	m := &e.m
	st := dualState{
		src:        unsafe.Pointer(unsafe.SliceData(src)),
		iend:       n,
		limit:      limit,
		long:       unsafe.Pointer(&m.long[0]),
		short:      unsafe.Pointer(&m.head[0]),
		epochMark:  uint64(m.epochMark),
		offsetMask: uint64(m.offsetMask),
		minOffset:  minOffset,
		lits:       unsafe.Pointer(unsafe.SliceData(e.lits)),
		toks:       unsafe.Pointer(unsafe.SliceData(e.toks)),
		offs:       unsafe.Pointer(unsafe.SliceData(e.offs)),
		extras:     unsafe.Pointer(unsafe.SliceData(e.extras)),
	}
	dualEncAsm(&st)
	nl := int(uintptr(st.lits) - uintptr(unsafe.Pointer(unsafe.SliceData(e.lits))))
	ns := int(uintptr(st.toks) - uintptr(unsafe.Pointer(unsafe.SliceData(e.toks))))
	nx := int(uintptr(st.extras) - uintptr(unsafe.Pointer(unsafe.SliceData(e.extras))))
	e.lits = append(e.lits[:nl], src[st.anchor:]...)
	e.toks = e.toks[:ns]
	e.offs = e.offs[:ns]
	e.extras = e.extras[:nx]
	return uint16(st.maxOff), true
}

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
