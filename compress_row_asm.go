//go:build !purego && (amd64 || arm64)

package zxc

import "unsafe"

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

// rowParseFast parses the block src for rowParse with the assembly, its tags
// cleared, into e.lits, e.toks, e.offs and e.extras, the trailing literals
// included, and returns the largest offset minus 1 and true; false when it
// did not run, the Go loop then running.
//
// Proof of the accesses of the assembly (rowEncAsm, rowEnc4Asm, rowEnc5Asm), n = len(src) and limit = n - 8:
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
func (e *encoder) rowParseFast(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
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

// alignRowTables moves the tables of the row parse to 64-byte boundaries,
// once, so that a row's 32 tags and 32 positions take one cache line each.
func (m *matcher) alignRowTables() {
	if uintptr(unsafe.Pointer(&m.rowTags[0]))&63 != 0 {
		t := make([]uint8, lzWindowSize+64)
		a := int(-uintptr(unsafe.Pointer(&t[0])) & 63)
		m.rowTags = t[a : a+lzWindowSize : a+lzWindowSize]
	}
	if uintptr(unsafe.Pointer(&m.rows[0]))&63 != 0 {
		r := make([]uint16, lzWindowSize+32)
		a := int(-uintptr(unsafe.Pointer(&r[0])) & 63 / 2)
		m.rows = r[a : a+lzWindowSize : a+lzWindowSize]
	}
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

// dualParseFast parses the block src for dualParse with dualEncAsm, into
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
// Outputs: those of rowParseFast.
func (e *encoder) dualParseFast(src []byte, minOffset int) (uint16, bool) {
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
