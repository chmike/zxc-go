//go:build !purego

package zxc

import (
	"testing"
	"unsafe"
)

// TestDualStateLayout checks the field offsets dualEncAsm and optFindAsm
// use.
func TestDualStateLayout(t *testing.T) {
	for _, f := range []struct {
		name      string
		got, want uintptr
	}{
		{"dualState.iend", unsafe.Offsetof(dualState{}.iend), 8},
		{"dualState.long", unsafe.Offsetof(dualState{}.long), 24},
		{"dualState.epochMark", unsafe.Offsetof(dualState{}.epochMark), 40},
		{"dualState.minOffset", unsafe.Offsetof(dualState{}.minOffset), 56},
		{"dualState.lits", unsafe.Offsetof(dualState{}.lits), 64},
		{"dualState.extras", unsafe.Offsetof(dualState{}.extras), 88},
		{"dualState.anchor", unsafe.Offsetof(dualState{}.anchor), 104},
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
