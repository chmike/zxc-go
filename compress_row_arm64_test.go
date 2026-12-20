//go:build !purego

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
