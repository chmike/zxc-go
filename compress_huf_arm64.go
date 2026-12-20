//go:build !purego

package zxc

import (
	"slices"
	"unsafe"
)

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
// (compress_huf_arm64.s): zxc_huf_build_code_lengths,
// zxc_huf_nudge_code_lengths and the PivCo writer. Each needs a few KB of
// stack and runs in a frame of its own.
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
