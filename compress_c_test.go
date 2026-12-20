//go:build !purego && (amd64 || arm64)

package zxc

import (
	"testing"
	"unsafe"
)

// TestDualCLayout checks dualC against struct zxcgo_dual of the C shim.
func TestDualCLayout(t *testing.T) {
	var a dualC
	for _, f := range []struct {
		name     string
		got, off uintptr
	}{
		{"src", unsafe.Offsetof(a.src), 0},
		{"srcSz", unsafe.Offsetof(a.srcSz), 8},
		{"short", unsafe.Offsetof(a.short), 16},
		{"long", unsafe.Offsetof(a.long), 24},
		{"lits", unsafe.Offsetof(a.lits), 32},
		{"toks", unsafe.Offsetof(a.toks), 40},
		{"offs", unsafe.Offsetof(a.offs), 48},
		{"extras", unsafe.Offsetof(a.extras), 56},
		{"epochMark", unsafe.Offsetof(a.epochMark), 64},
		{"minOffset", unsafe.Offsetof(a.minOffset), 68},
		{"offsetMask", unsafe.Offsetof(a.offsetMask), 72},
		{"seqC", unsafe.Offsetof(a.seqC), 76},
		{"litC", unsafe.Offsetof(a.litC), 80},
		{"extrasSz", unsafe.Offsetof(a.extrasSz), 88},
		{"maxOff", unsafe.Offsetof(a.maxOff), 96},
		{"ret", unsafe.Offsetof(a.ret), 100},
		{"size", unsafe.Sizeof(a), 104},
	} {
		if f.got != f.off {
			t.Errorf("dualC.%s at %d, want %d", f.name, f.got, f.off)
		}
	}
}

// TestLazyCLayout checks lazyC against struct zxcgo_lazy of the C shim.
func TestLazyCLayout(t *testing.T) {
	var a lazyC
	for _, f := range []struct {
		name     string
		got, off uintptr
	}{
		{"src", unsafe.Offsetof(a.src), 0},
		{"srcSz", unsafe.Offsetof(a.srcSz), 8},
		{"dictSz", unsafe.Offsetof(a.dictSz), 16},
		{"head", unsafe.Offsetof(a.head), 24},
		{"tags", unsafe.Offsetof(a.tags), 32},
		{"chain", unsafe.Offsetof(a.chain), 40},
		{"lits", unsafe.Offsetof(a.lits), 48},
		{"toks", unsafe.Offsetof(a.toks), 56},
		{"offs", unsafe.Offsetof(a.offs), 64},
		{"extras", unsafe.Offsetof(a.extras), 72},
		{"epochMark", unsafe.Offsetof(a.epochMark), 80},
		{"minOffset", unsafe.Offsetof(a.minOffset), 84},
		{"offsetMask", unsafe.Offsetof(a.offsetMask), 88},
		{"seqC", unsafe.Offsetof(a.seqC), 92},
		{"litC", unsafe.Offsetof(a.litC), 96},
		{"extrasSz", unsafe.Offsetof(a.extrasSz), 104},
		{"maxOff", unsafe.Offsetof(a.maxOff), 112},
		{"ret", unsafe.Offsetof(a.ret), 116},
		{"size", unsafe.Sizeof(a), 120},
	} {
		if f.got != f.off {
			t.Errorf("lazyC.%s at %d, want %d", f.name, f.got, f.off)
		}
	}
}

// TestSplitCLayout checks splitC against struct zxcgo_split of the C shim.
func TestSplitCLayout(t *testing.T) {
	var a splitC
	for _, f := range []struct {
		name     string
		got, off uintptr
	}{
		{"toks", unsafe.Offsetof(a.toks), 0},
		{"offs", unsafe.Offsetof(a.offs), 8},
		{"extras", unsafe.Offsetof(a.extras), 16},
		{"side", unsafe.Offsetof(a.side), 24},
		{"hist", unsafe.Offsetof(a.hist), 32},
		{"extrasSz", unsafe.Offsetof(a.extrasSz), 40},
		{"n", unsafe.Offsetof(a.n), 48},
		{"limit", unsafe.Offsetof(a.limit), 52},
		{"size", unsafe.Sizeof(a), 56},
	} {
		if f.got != f.off {
			t.Errorf("splitC.%s at %d, want %d", f.name, f.got, f.off)
		}
	}
}

// TestRowCLayout checks rowC against struct zxcgo_row of the C shim.
func TestRowCLayout(t *testing.T) {
	var a rowC
	for _, f := range []struct {
		name     string
		got, off uintptr
	}{
		{"src", unsafe.Offsetof(a.src), 0},
		{"srcSz", unsafe.Offsetof(a.srcSz), 8},
		{"tags", unsafe.Offsetof(a.tags), 16},
		{"rows", unsafe.Offsetof(a.rows), 24},
		{"lits", unsafe.Offsetof(a.lits), 32},
		{"toks", unsafe.Offsetof(a.toks), 40},
		{"offs", unsafe.Offsetof(a.offs), 48},
		{"extras", unsafe.Offsetof(a.extras), 56},
		{"minOffset", unsafe.Offsetof(a.minOffset), 64},
		{"seqC", unsafe.Offsetof(a.seqC), 68},
		{"litC", unsafe.Offsetof(a.litC), 72},
		{"extrasSz", unsafe.Offsetof(a.extrasSz), 80},
		{"maxOff", unsafe.Offsetof(a.maxOff), 88},
		{"ret", unsafe.Offsetof(a.ret), 92},
		{"size", unsafe.Sizeof(a), 96},
	} {
		if f.got != f.off {
			t.Errorf("rowC.%s at %d, want %d", f.name, f.got, f.off)
		}
	}
}

// TestOptCLayout checks optC against struct zxcgo_opt of the C shim.
func TestOptCLayout(t *testing.T) {
	var a optC
	for _, f := range []struct {
		name     string
		got, off uintptr
	}{
		{"src", unsafe.Offsetof(a.src), 0},
		{"srcSz", unsafe.Offsetof(a.srcSz), 8},
		{"dictSz", unsafe.Offsetof(a.dictSz), 16},
		{"head", unsafe.Offsetof(a.head), 24},
		{"tags", unsafe.Offsetof(a.tags), 32},
		{"chain", unsafe.Offsetof(a.chain), 40},
		{"lits", unsafe.Offsetof(a.lits), 48},
		{"toks", unsafe.Offsetof(a.toks), 56},
		{"offs", unsafe.Offsetof(a.offs), 64},
		{"extras", unsafe.Offsetof(a.extras), 72},
		{"optLong", unsafe.Offsetof(a.optLong), 80},
		{"scratch", unsafe.Offsetof(a.scratch), 88},
		{"chunk", unsafe.Offsetof(a.chunk), 96},
		{"level", unsafe.Offsetof(a.level), 104},
		{"epochMark", unsafe.Offsetof(a.epochMark), 108},
		{"offsetMask", unsafe.Offsetof(a.offsetMask), 112},
		{"offsetBits", unsafe.Offsetof(a.offsetBits), 116},
		{"optLongEpoch", unsafe.Offsetof(a.optLongEpoch), 120},
		{"maxEpoch", unsafe.Offsetof(a.maxEpoch), 124},
		{"seqC", unsafe.Offsetof(a.seqC), 128},
		{"litC", unsafe.Offsetof(a.litC), 136},
		{"extrasSz", unsafe.Offsetof(a.extrasSz), 144},
		{"maxOff", unsafe.Offsetof(a.maxOff), 152},
		{"ret", unsafe.Offsetof(a.ret), 156},
		{"size", unsafe.Sizeof(a), 160},
	} {
		if f.got != f.off {
			t.Errorf("optC.%s at %d, want %d", f.name, f.got, f.off)
		}
	}
}

// TestHufCLayout checks hufC against struct zxcgo_huf of the C shim.
func TestHufCLayout(t *testing.T) {
	var a hufC
	for _, f := range []struct {
		name     string
		got, off uintptr
	}{
		{"freq", unsafe.Offsetof(a.freq), 0},
		{"codeLen", unsafe.Offsetof(a.codeLen), 8},
		{"scratch", unsafe.Offsetof(a.scratch), 16},
		{"scratchCap", unsafe.Offsetof(a.scratchCap), 24},
		{"syms", unsafe.Offsetof(a.syms), 32},
		{"nSyms", unsafe.Offsetof(a.nSyms), 40},
		{"dst", unsafe.Offsetof(a.dst), 48},
		{"dstCap", unsafe.Offsetof(a.dstCap), 56},
		{"maxLen", unsafe.Offsetof(a.maxLen), 64},
		{"header", unsafe.Offsetof(a.header), 68},
		{"ret", unsafe.Offsetof(a.ret), 72},
		{"size", unsafe.Sizeof(a), 80},
	} {
		if f.got != f.off {
			t.Errorf("hufC.%s at %d, want %d", f.name, f.got, f.off)
		}
	}
}
