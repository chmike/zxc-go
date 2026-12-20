//go:build !purego

package zxc

import (
	"testing"
	"unsafe"
)

// TestRowStateLayout checks the field offsets the hand-written assembly of
// the row, dual-hash and optimal parses and of the match splitting uses.
func TestRowStateLayout(t *testing.T) {
	var st rowState
	for _, f := range []struct {
		name      string
		got, want uintptr
	}{
		{"iend", unsafe.Offsetof(st.iend), 8},
		{"tags", unsafe.Offsetof(st.tags), 24},
		{"rowLog", unsafe.Offsetof(st.rowLog), 40},
		{"shift", unsafe.Offsetof(st.shift), 56},
		{"minOffset", unsafe.Offsetof(st.minOffset), 72},
		{"lazyEnd", unsafe.Offsetof(st.lazyEnd), 96},
		{"lits", unsafe.Offsetof(st.lits), 104},
		{"extras", unsafe.Offsetof(st.extras), 128},
		{"maxOff", unsafe.Offsetof(st.maxOff), 136},
		{"anchor", unsafe.Offsetof(st.anchor), 144},
		{"scratch", unsafe.Offsetof(st.scratch), 152},
		{"optFindState.epochMark", unsafe.Offsetof(optFindState{}.epochMark), 40},
		{"optFindState.lhead0", unsafe.Offsetof(optFindState{}.lhead0), 56},
		{"optFindState.lmark", unsafe.Offsetof(optFindState{}.lmark), 88},
		{"optFindState.next1", unsafe.Offsetof(optFindState{}.next1), 104},
		{"optFindState.ip", unsafe.Offsetof(optFindState{}.ip), 128},
		{"optFindState.len", unsafe.Offsetof(optFindState{}.len), 152},
		{"dualState.iend", unsafe.Offsetof(dualState{}.iend), 8},
		{"dualState.long", unsafe.Offsetof(dualState{}.long), 24},
		{"dualState.epochMark", unsafe.Offsetof(dualState{}.epochMark), 40},
		{"dualState.minOffset", unsafe.Offsetof(dualState{}.minOffset), 56},
		{"dualState.lits", unsafe.Offsetof(dualState{}.lits), 64},
		{"dualState.extras", unsafe.Offsetof(dualState{}.extras), 88},
		{"dualState.anchor", unsafe.Offsetof(dualState{}.anchor), 104},
		{"splitState.side", unsafe.Offsetof(splitState{}.side), 24},
		{"splitState.n", unsafe.Offsetof(splitState{}.n), 48},
		{"splitState.split", unsafe.Offsetof(splitState{}.split), 72},
	} {
		if f.got != f.want {
			t.Errorf("%s at %d, the assembly expects %d", f.name, f.got, f.want)
		}
	}
}
