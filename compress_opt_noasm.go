//go:build purego || !amd64

package zxc

// No hand-written assembly search for the optimal parser here (arm64 runs
// the code of the C reference instead): optFindMatch runs.
type optFindState struct{ ip, lastOff, ref, len int }

func (e *encoder) newOptFind(src []byte, p *lzParams) *optFindState { return nil }

func optFindAsm(st *optFindState) { panic("zxc: no optFindAsm") }
