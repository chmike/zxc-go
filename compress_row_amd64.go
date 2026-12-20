//go:build !purego

package zxc

// rowEncAsm parses the block of st as rowParse does, levels 4 and 5.
//
//go:noescape
func rowEncAsm(st *rowState)

// rowEnc runs the row parse assembly on st.
func rowEnc(st *rowState, rp *rowParams) { rowEncAsm(st) }

// dualParseFast runs the level 3 parse in the hand-written assembly.
func (e *encoder) dualParseFast(src []byte, minOffset int) (uint16, bool) {
	return e.dualParseHand(src, minOffset)
}

// splParseFast runs the lazy parse in the hand-written assembly.
func (e *encoder) splParseFast(src []byte, start int, p *lzParams) (uint16, bool) {
	return e.splParseHand(src, start, p)
}

// splitFast runs the match splitting in the hand-written assembly.
func (e *encoder) splitFast(toks []byte, offs []uint16, extras []byte, limit int) ([]byte, []uint16, []byte, bool) {
	return e.splitHand(toks, offs, extras, limit)
}

// rowParseFast runs the row parse in the hand-written assembly.
func (e *encoder) rowParseFast(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
	return e.rowParseHand(src, minOffset, rp)
}
