//go:build !purego && (amd64 || arm64)

package zxc

import (
	"slices"
	"unsafe"
)

// The code of the C reference (zxc v1.1.0) that the encoder runs: the
// parsers of levels 3 to 7, the match splitting and the Huffman coding,
// compiled by clang and copied into compress_dual_GOARCH.s,
// compress_lazy_GOARCH.s, compress_rowc_GOARCH.s, compress_split_GOARCH.s,
// compress_optc_GOARCH.s and compress_huf_GOARCH.s, whose headers say how;
// cgen/gen.sh regenerates them.
// Each C function sits behind a shim taking one struct, whose Go twin is
// here; TestDualCLayout and the tests that follow it check their offsets.
// The functions here run that code when haveC, else the hand-written
// assembly or the Go code.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large; their comments say how.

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
// from the C reference (compress_dual_GOARCH.s).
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
	if !haveC {
		return e.dualParseHand(src, minOffset)
	}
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
// zxcgo_row5, compiled by clang from the C reference (compress_rowc_GOARCH.s):
// the row parses of levels 4 and 5.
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
	if !haveC {
		return e.rowParseHand(src, minOffset, rp)
	}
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

// lazyC is struct zxcgo_lazy, the argument of lazyParse3C, lazyParse4C and
// lazyParse5C: the C shims that run zxc_lz77_lazy_parse_spl_impl of the C
// reference (zxc v1.1.0).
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

// lazyParse3C, lazyParse4C and lazyParse5C are the machine code of
// zxcgo_lazy3, zxcgo_lazy4 and zxcgo_lazy5, compiled by clang from the C
// reference (compress_lazy_GOARCH.s): the lazy parses of levels 3, 4 and 5.
//
//go:noescape
func lazyParse3C(a *lazyC)

//go:noescape
func lazyParse4C(a *lazyC)

//go:noescape
func lazyParse5C(a *lazyC)

// splParseFast parses the block src[start:] for lazyParse, into e.lits,
// e.toks, e.offs and e.extras, the trailing literals included, and returns
// the largest offset minus 1 and true; false when it did not run, the Go
// loop then running, with the code of the C reference of its level.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large: the tables of matcher are those of the C
// context, the literals have 32 bytes of slack for its 32-byte copies, and
// the token, offset and extras buffers hold the worst case, as for
// splParseHand. Its lengths stay below the varint limit, the block being at
// most 2 MB, so it cannot fail.
func (e *encoder) splParseFast(src []byte, start int, p *lzParams) (uint16, bool) {
	if !haveC {
		return e.splParseHand(src, start, p)
	}
	var parse func(*lazyC)
	switch e.level {
	case 3:
		parse = lazyParse3C
	case 4:
		parse = lazyParse4C
	case 5:
		parse = lazyParse5C
	default:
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
	parse(&a)
	if a.ret != 0 {
		panic("zxc: lazy parse overflow")
	}
	e.lits = e.lits[:a.litC]
	e.toks = e.toks[:a.seqC]
	e.offs = e.offs[:a.seqC]
	e.extras = e.extras[:a.extrasSz]
	return a.maxOff, true
}

// splitC is struct zxcgo_split, the argument of splitC: the C shim that
// runs zxc_spl_match_split_block of the C reference (zxc v1.1.0).
// TestSplitCLayout checks its offsets against those of the shim.
type splitC struct {
	toks     unsafe.Pointer // 0: n tokens, room for 2n
	offs     unsafe.Pointer // 8: n offsets, room for 2n
	extras   unsafe.Pointer // 16
	side     unsafe.Pointer // 24: n bytes of scratch
	hist     unsafe.Pointer // 32: [5][256]uint32 of scratch
	extrasSz uint64         // 40: in and out
	n        uint32         // 48: the sequence count; on return, after the split
	limit    uint32         // 52: the longest length code split
}

// splitCode is the machine code of zxcgo_split, compiled by clang from the
// C reference (compress_split_GOARCH.s).
//
//go:noescape
func splitCode(a *splitC)

// splitFast runs splitMatches with the code of the C reference, for every
// limit, and reports true.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large: the tokens and offsets have the room of the
// worst case, every sequence split in two pieces at most per 19 bytes, so
// at most 2n; side has n bytes and hist the size of the C scratch.
func (e *encoder) splitFast(toks []byte, offs []uint16, extras []byte, limit int) ([]byte, []uint16, []byte, bool) {
	if !haveC {
		return e.splitHand(toks, offs, extras, limit)
	}
	n := len(toks)
	if n == 0 || len(offs) != n || limit > 255 {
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
	var hist [5][256]uint32
	a := splitC{
		toks:     unsafe.Pointer(unsafe.SliceData(toks)),
		offs:     unsafe.Pointer(unsafe.SliceData(offs)),
		extras:   unsafe.Pointer(unsafe.SliceData(extras)),
		side:     unsafe.Pointer(unsafe.SliceData(e.side)),
		hist:     unsafe.Pointer(&hist),
		extrasSz: uint64(len(extras)),
		n:        uint32(n),
		limit:    uint32(limit),
	}
	splitCode(&a)
	return toks[:a.n], offs[:a.n], extras[:a.extrasSz], true
}

// hufC is struct zxcgo_huf, the argument of hufBuildC, hufNudgeC and
// pivcoC: the C shims that run the Huffman coding of the C reference (zxc
// v1.1.0). TestHufCLayout checks its offsets against those of the shim.
type hufC struct {
	freq       unsafe.Pointer // 0: 256 counts
	codeLen    unsafe.Pointer // 8: 256 lengths, in or out
	scratch    unsafe.Pointer // 16: hufCScratch bytes
	scratchCap uint64         // 24
	syms       unsafe.Pointer // 32: the section's symbols (pivcoC)
	nSyms      uint64         // 40
	dst        unsafe.Pointer // 48: where the section goes (pivcoC)
	dstCap     uint64         // 56
	maxLen     int32          // 64: the length cap (hufBuildC, hufNudgeC)
	header     int32          // 68: 1 to write the 128-byte length table (pivcoC)
	ret        int64          // 72: out, the C return value
}

// hufCScratch is ZXC_HUF_NUDGE_SCRATCH_SIZE, the larger of the two
// workspaces of the C code, the code-length builder's taking 17452 bytes.
const hufCScratch = 85736

// hufBuildC, hufNudgeC and pivcoC are the machine code of zxcgo_huf_build,
// zxcgo_huf_nudge and zxcgo_pivco, compiled by clang from the C reference
// (compress_huf_GOARCH.s): zxc_huf_build_code_lengths,
// zxc_huf_nudge_code_lengths and the PivCo writer.
//
//go:noescape
func hufBuildC(a *hufC)

//go:noescape
func hufNudgeC(a *hufC)

//go:noescape
func pivcoC(a *hufC)

// cScratch returns the workspace of the C code.
func (b *hufBuilder) cScratch() unsafe.Pointer {
	if b.cws == nil {
		b.cws = make([]uint64, (hufCScratch+7)/8)
	}
	return unsafe.Pointer(&b.cws[0])
}

// buildFast runs buildCodeLengths with the code of the C reference and
// reports its result and true.
func (b *hufBuilder) buildFast(freq *[hufNumSymbols]uint32, codeLen *[hufNumSymbols]uint8, maxLen int) (bool, bool) {
	if !haveC {
		return false, false
	}
	a := hufC{
		freq:       unsafe.Pointer(freq),
		codeLen:    unsafe.Pointer(codeLen),
		scratch:    b.cScratch(),
		scratchCap: hufCScratch,
		maxLen:     int32(maxLen),
	}
	hufBuildC(&a)
	return a.ret == 0, true
}

// nudgeFast runs nudgeCodeLengths with the code of the C reference and
// reports its result and true.
func (b *hufBuilder) nudgeFast(freq *[hufNumSymbols]uint32, codeLen *[hufNumSymbols]uint8, maxLen int) (bool, bool) {
	if !haveC {
		return false, false
	}
	a := hufC{
		freq:       unsafe.Pointer(freq),
		codeLen:    unsafe.Pointer(codeLen),
		scratch:    b.cScratch(),
		scratchCap: hufCScratch,
		maxLen:     int32(maxLen),
	}
	hufNudgeC(&a)
	return a.ret != 0, true
}

// pivcoFast runs appendPivCo with the code of the C reference, which
// builds its own tree from codeLen, and returns dst with the section and
// true; false when it did not run.
//
// The section takes at most the 128-byte table, a bit per symbol and
// level, so hufMaxCodeLenUltra bits per symbol, a byte of rounding per
// node, and the 2 bytes past it of the 3-byte writes of flat codes; the C
// code checks it against dstCap.
func pivcoFast(dst, syms []byte, freq *[hufNumSymbols]uint32, codeLen *[hufNumSymbols]uint8, header bool) ([]byte, bool) {
	if !haveC {
		return dst, false
	}
	room := hufTableSize + (len(syms)*hufMaxCodeLenUltra+7)/8 + pivcoNodeSlots + 2
	at := len(dst)
	dst = slices.Grow(dst, room)[:at+room]
	a := hufC{
		freq:    unsafe.Pointer(freq),
		codeLen: unsafe.Pointer(codeLen),
		syms:    unsafe.Pointer(unsafe.SliceData(syms)),
		nSyms:   uint64(len(syms)),
		dst:     unsafe.Pointer(&dst[at]),
		dstCap:  uint64(room),
	}
	if header {
		a.header = 1
	}
	pivcoC(&a)
	if a.ret < 0 {
		return dst[:at], false
	}
	return dst[:at+int(a.ret)], true
}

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
// reference (compress_optc_GOARCH.s): the optimal parser of levels 6 and 7,
// its literal cost estimate included.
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
	if !haveC {
		return 0, false, false
	}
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
