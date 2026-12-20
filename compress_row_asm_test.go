//go:build !purego && (amd64 || arm64)

package zxc

import (
	"testing"
	"unsafe"
)

// TestRowStateLayout checks the field offsets the row parse assembly uses.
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
	} {
		if f.got != f.want {
			t.Errorf("rowState.%s at %d, the assembly expects %d", f.name, f.got, f.want)
		}
	}
}
