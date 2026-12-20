//go:build purego || !amd64

package zxc

// No assembly row parse here: rowParse runs in Go.
func (e *encoder) rowParseFast(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
	return 0, false
}
