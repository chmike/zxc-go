//go:build !purego

package zxc

import (
	"testing"
	"unsafe"
)

// TestOptStateLayout checks the field offsets optFindAsm uses.
func TestOptStateLayout(t *testing.T) {
	for _, f := range []struct {
		name      string
		got, want uintptr
	}{
		{"optFindState.epochMark", unsafe.Offsetof(optFindState{}.epochMark), 40},
		{"optFindState.lhead0", unsafe.Offsetof(optFindState{}.lhead0), 56},
		{"optFindState.lmark", unsafe.Offsetof(optFindState{}.lmark), 88},
		{"optFindState.next1", unsafe.Offsetof(optFindState{}.next1), 104},
		{"optFindState.ip", unsafe.Offsetof(optFindState{}.ip), 128},
		{"optFindState.len", unsafe.Offsetof(optFindState{}.len), 152},
	} {
		if f.got != f.want {
			t.Errorf("%s at %d, the assembly expects %d", f.name, f.got, f.want)
		}
	}
}
