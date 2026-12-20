//go:build purego || !(arm64 || amd64)

package zxc

// No assembly parser here: the encoder runs in Go.
const havePakEncAsm = false

func (e *encoder) pakParseFast(src []byte, start int, p *lzParams) bool { return false }

func (e *encoder) splParseFast(src []byte, start int, p *lzParams) (uint16, bool) { return 0, false }

func (e *encoder) splitFast(toks []byte, offs []uint16, extras []byte, limit int) ([]byte, []uint16, []byte, bool) {
	return toks, offs, extras, false
}

func rleFast(dst, lits []byte, write bool) (int, []byte) {
	if write {
		at := len(dst)
		dst = appendRLE(dst, lits)
		return len(dst) - at, dst
	}
	return rleSize(lits), dst
}

func (e *encoder) optimalParseFast(src []byte, start int, p *lzParams) (uint16, bool, bool) {
	return 0, false, false
}

// buildFast, nudgeFast and pivcoFast: no C code here; the Go code runs.
func (b *hufBuilder) buildFast(freq *[hufNumSymbols]uint32, codeLen *[hufNumSymbols]uint8, maxLen int) (bool, bool) {
	return false, false
}

func (b *hufBuilder) nudgeFast(freq *[hufNumSymbols]uint32, codeLen *[hufNumSymbols]uint8, maxLen int) (bool, bool) {
	return false, false
}

func pivcoFast(dst, syms []byte, freq *[hufNumSymbols]uint32, codeLen *[hufNumSymbols]uint8, header bool) ([]byte, bool) {
	return dst, false
}
