//go:build !purego

package zxc

// haveC: the C code runs on every arm64 CPU, its instructions being those
// of ARMv8.0 with NEON, as Go itself requires.
const haveC = true

// No hand-written assembly parser on arm64: haveC is always true, and these
// only complete the fallbacks of compress_c.go, reporting that they did not
// run.
func (e *encoder) dualParseHand(src []byte, minOffset int) (uint16, bool) { return 0, false }

func (e *encoder) splParseHand(src []byte, start int, p *lzParams) (uint16, bool) {
	return 0, false
}

func (e *encoder) rowParseHand(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
	return 0, false
}

func (e *encoder) splitHand(toks []byte, offs []uint16, extras []byte, limit int) ([]byte, []uint16, []byte, bool) {
	return toks, offs, extras, false
}
