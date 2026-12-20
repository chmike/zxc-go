//go:build !purego

package zxc

import "unsafe"

// lazyC is struct zxcgo_lazy, the argument of lazyParse3C: the C shim that
// runs zxc_lz77_lazy_parse_spl_impl of the C reference (zxc v1.1.0).
// TestLazyCLayout checks its offsets against those of the shim.
type lazyC struct {
	src        unsafe.Pointer // 0: the dictionary content, then the block
	srcSz      uint64         // 8
	dictSz     uint64         // 16: the block starts there
	head       unsafe.Pointer // 24: matcher.head, 2^15 entries
	tags       unsafe.Pointer // 32: matcher.tags, 2^15 entries
	chain      unsafe.Pointer // 40: matcher.chain, 2^16 entries
	lits       unsafe.Pointer // 48: room for the block + 32 bytes
	toks       unsafe.Pointer // 56
	offs       unsafe.Pointer // 64
	extras     unsafe.Pointer // 72
	epochMark  uint32         // 80
	minOffset  uint32         // 84
	offsetMask uint32         // 88
	seqC       uint32         // 92: out, the sequence count
	litC       uint64         // 96: out, the literal count, trailing ones included
	extrasSz   uint64         // 104: out
	maxOff     uint16         // 112: out, the largest offset minus 1
	_          uint16
	ret        int32 // 116: out, 0 or the C overflow error
}

// lazyParse3C is the machine code of zxcgo_lazy3, compiled by clang from
// the C reference (compress_lazy_arm64.s): the lazy parse of level 3. It
// uses 160 bytes of stack below its caller's, within the guard of nosplit
// functions.
//
//go:noescape
func lazyParse3C(a *lazyC)

// splParseFast parses the block src[start:] for lazyParse, into e.lits,
// e.toks, e.offs and e.extras, the trailing literals included, and returns
// the largest offset minus 1 and true; false when it did not run, the Go
// loop then running. Level 3 runs the code of the C reference, levels 4
// and 5 the hand-written assembly.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large: the tables of matcher are those of the C
// context, the literals have 32 bytes of slack for its 32-byte copies, and
// the token, offset and extras buffers hold the worst case, as for
// splParseHand. Its lengths stay below the varint limit, the block being at
// most 2 MB, so it cannot fail.
func (e *encoder) splParseFast(src []byte, start int, p *lzParams) (uint16, bool) {
	if e.level != 3 {
		return e.splParseHand(src, start, p)
	}
	n := len(src) - start
	if len(src)-lzSearchMargin <= start || n > 1<<21 {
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
	a := lazyC{
		src:        unsafe.Pointer(unsafe.SliceData(src)),
		srcSz:      uint64(len(src)),
		dictSz:     uint64(start),
		head:       unsafe.Pointer(&m.head[0]),
		tags:       unsafe.Pointer(&m.tags[0]),
		chain:      unsafe.Pointer(&m.chain[0]),
		lits:       unsafe.Pointer(unsafe.SliceData(e.lits)),
		toks:       unsafe.Pointer(unsafe.SliceData(e.toks)),
		offs:       unsafe.Pointer(unsafe.SliceData(e.offs)),
		extras:     unsafe.Pointer(unsafe.SliceData(e.extras)),
		epochMark:  m.epochMark,
		minOffset:  uint32(p.minOffset),
		offsetMask: m.offsetMask,
	}
	lazyParse3C(&a)
	if a.ret != 0 {
		panic("zxc: level 3 parse overflow")
	}
	e.lits = e.lits[:a.litC]
	e.toks = e.toks[:a.seqC]
	e.offs = e.offs[:a.seqC]
	e.extras = e.extras[:a.extrasSz]
	return a.maxOff, true
}
