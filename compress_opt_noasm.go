//go:build purego || !(amd64 || arm64)

package zxc

// No assembly search for the optimal parser here: optFindMatch runs.
type optFindState struct{ ip, lastOff, ref, len int }

func (e *encoder) newOptFind(src []byte, p *lzParams) *optFindState { return nil }

func optFindAsm(st *optFindState) { panic("zxc: no optFindAsm") }

func (e *encoder) optDPFast(fs *optFindState, start int, litCost uint32) bool { return false }

func (e *encoder) optimalParseFast(src []byte, start int, p *lzParams) (uint16, bool, bool) {
	return 0, false, false
}
