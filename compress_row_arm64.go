//go:build !purego

package zxc

import "unsafe"

// rowEnc4Asm and rowEnc5Asm parse the block of st as rowParse does, at
// levels 4 and 5.
//
//go:noescape
func rowEnc4Asm(st *rowState)

//go:noescape
func rowEnc5Asm(st *rowState)

// rowEnc runs the row parse assembly of the level of rp on st.
func rowEnc(st *rowState, rp *rowParams) {
	if rp.rowLog == 3 {
		rowEnc4Asm(st)
	} else {
		rowEnc5Asm(st)
	}
}

// dualC is struct zxcgo_dual, the argument of dualParseC: the C shim that
// runs zxc_lz77_dual_parse_spl_impl of the C reference (zxc v1.1.0).
// TestDualCLayout checks its offsets against those of the shim.
type dualC struct {
	src        unsafe.Pointer // 0: the block
	srcSz      uint64         // 8
	short      unsafe.Pointer // 16: matcher.head, 2^15 entries
	long       unsafe.Pointer // 24: matcher.long, 2^14 entries
	lits       unsafe.Pointer // 32: room for len(src) + 32 bytes
	toks       unsafe.Pointer // 40
	offs       unsafe.Pointer // 48
	extras     unsafe.Pointer // 56
	epochMark  uint32         // 64
	minOffset  uint32         // 68
	offsetMask uint32         // 72
	seqC       uint32         // 76: out, the sequence count
	litC       uint64         // 80: out, the literal count, trailing ones included
	extrasSz   uint64         // 88: out
	maxOff     uint16         // 96: out, the largest offset minus 1
	_          uint16
	ret        int32 // 100: out, 0 or the C overflow error
}

// dualParseC is the machine code of zxcgo_dual_parse, compiled by clang
// from the C reference (compress_dual_arm64.s). It uses 128 bytes of stack
// below its caller's, within the guard of nosplit functions.
//
//go:noescape
func dualParseC(a *dualC)

// dualParseFast parses the block src for dualParse with the code of the C
// reference, into e.lits, e.toks, e.offs and e.extras, the trailing literals
// included, and returns the largest offset minus 1 and true; false when it
// did not run, the Go loop then running.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large: the tables of matcher are those of the C
// context (2^15 and 2^14 entries), the literals have 32 bytes of slack for
// its 32-byte copies, and the token, offset and extras buffers hold the
// worst case, as for dualParseHand. Its lengths stay below the varint
// limit, the block being at most 2 MB, so it cannot fail.
func (e *encoder) dualParseFast(src []byte, minOffset int) (uint16, bool) {
	n := len(src)
	if n <= lzSearchMargin || n > 1<<21 {
		return 0, false
	}
	e.lits = grow(e.lits, n+32)
	e.toks = grow(e.toks, n/lzMinMatch+1)
	if cap(e.offs) < n/lzMinMatch+1 {
		e.offs = make([]uint16, n/lzMinMatch+1)
	}
	e.offs = e.offs[:n/lzMinMatch+1]
	e.extras = grow(e.extras, 3*2*(n/splTokenMask+1))
	m := &e.m
	a := dualC{
		src:        unsafe.Pointer(unsafe.SliceData(src)),
		srcSz:      uint64(n),
		short:      unsafe.Pointer(&m.head[0]),
		long:       unsafe.Pointer(&m.long[0]),
		lits:       unsafe.Pointer(unsafe.SliceData(e.lits)),
		toks:       unsafe.Pointer(unsafe.SliceData(e.toks)),
		offs:       unsafe.Pointer(unsafe.SliceData(e.offs)),
		extras:     unsafe.Pointer(unsafe.SliceData(e.extras)),
		epochMark:  m.epochMark,
		minOffset:  uint32(minOffset),
		offsetMask: m.offsetMask,
	}
	dualParseC(&a)
	if a.ret != 0 {
		panic("zxc: level 3 parse overflow")
	}
	e.lits = e.lits[:a.litC]
	e.toks = e.toks[:a.seqC]
	e.offs = e.offs[:a.seqC]
	e.extras = e.extras[:a.extrasSz]
	return a.maxOff, true
}

// rowC is struct zxcgo_row, the argument of rowParse4C and rowParse5C: the
// C shims that run zxc_lz77_row_parse_spl_impl of the C reference (zxc
// v1.1.0). TestRowCLayout checks its offsets against those of the shim.
type rowC struct {
	src       unsafe.Pointer // 0: the block
	srcSz     uint64         // 8
	tags      unsafe.Pointer // 16: matcher.rowTags, 2^16 bytes, cleared by the C code
	rows      unsafe.Pointer // 24: matcher.rows, 2^16 entries
	lits      unsafe.Pointer // 32: room for len(src) + 32 bytes
	toks      unsafe.Pointer // 40
	offs      unsafe.Pointer // 48
	extras    unsafe.Pointer // 56
	minOffset uint32         // 64
	seqC      uint32         // 68: out, the sequence count
	litC      uint64         // 72: out, the literal count, trailing ones included
	extrasSz  uint64         // 80: out
	maxOff    uint16         // 88: out, the largest offset minus 1
	_         uint16
	ret       int32 // 92: out, 0 or the C overflow error
}

// rowParse4C and rowParse5C are the machine code of zxcgo_row4 and
// zxcgo_row5, compiled by clang from the C reference (compress_rowc_arm64.s):
// the row parses of levels 4 and 5. They use 208 bytes of stack at most
// below their caller's, within the guard of nosplit functions.
//
//go:noescape
func rowParse4C(a *rowC)

//go:noescape
func rowParse5C(a *rowC)

// rowParseFast parses the block src for rowParse with the code of the C
// reference of its level, into e.lits, e.toks, e.offs and e.extras, the
// trailing literals included, and returns the largest offset minus 1 and
// true; false when it did not run, the Go loop then running.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large: the row tables of matcher have the 2^16
// entries of the C tables, the literals 32 bytes of slack for its 32-byte
// copies, and the token, offset and extras buffers hold the worst case, as
// for rowParseHand. Its lengths stay below the varint limit, the block
// being at most 2 MB, so it cannot fail.
func (e *encoder) rowParseFast(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
	n := len(src)
	if n <= lzSearchMargin || n > 1<<21 {
		return 0, false
	}
	var parse func(*rowC)
	switch e.level {
	case 4:
		parse = rowParse4C
	case 5:
		parse = rowParse5C
	default:
		return e.rowParseHand(src, minOffset, rp)
	}
	e.lits = grow(e.lits, n+32)
	e.toks = grow(e.toks, n/lzMinMatch+1)
	if cap(e.offs) < n/lzMinMatch+1 {
		e.offs = make([]uint16, n/lzMinMatch+1)
	}
	e.offs = e.offs[:n/lzMinMatch+1]
	e.extras = grow(e.extras, 3*2*(n/splTokenMask+1))
	m := &e.m
	m.alignRowTables()
	a := rowC{
		src:       unsafe.Pointer(unsafe.SliceData(src)),
		srcSz:     uint64(n),
		tags:      unsafe.Pointer(&m.rowTags[0]),
		rows:      unsafe.Pointer(&m.rows[0]),
		lits:      unsafe.Pointer(unsafe.SliceData(e.lits)),
		toks:      unsafe.Pointer(unsafe.SliceData(e.toks)),
		offs:      unsafe.Pointer(unsafe.SliceData(e.offs)),
		extras:    unsafe.Pointer(unsafe.SliceData(e.extras)),
		minOffset: uint32(minOffset),
	}
	parse(&a)
	if a.ret != 0 {
		panic("zxc: row parse overflow")
	}
	e.lits = e.lits[:a.litC]
	e.toks = e.toks[:a.seqC]
	e.offs = e.offs[:a.seqC]
	e.extras = e.extras[:a.extrasSz]
	return a.maxOff, true
}
