//go:build !purego

package zxc

import "unsafe"

// rowEncAsm parses the block of st as rowParse does, levels 4 and 5.
//
//go:noescape
func rowEncAsm(st *rowState)

// rowEnc runs the row parse assembly on st.
func rowEnc(st *rowState, rp *rowParams) { rowEncAsm(st) }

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
