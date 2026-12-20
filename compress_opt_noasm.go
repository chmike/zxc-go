//go:build purego || !amd64

package zxc

// No assembly search for the optimal parser here: optFindMatch runs.
type optFindState struct{ ip, lastOff, ref, len int }

func (e *encoder) newOptFind(src []byte, p *lzParams) *optFindState { return nil }

func optFindAsm(st *optFindState) { panic("zxc: no optFindAsm") }
