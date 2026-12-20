//go:build purego || !(amd64 || arm64)

package zxc

// No assembly row or dual-hash parse here: rowParse and dualParse run in Go.
func (e *encoder) rowParseFast(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
	return 0, false
}

func (e *encoder) dualParseFast(src []byte, minOffset int) (uint16, bool) { return 0, false }
