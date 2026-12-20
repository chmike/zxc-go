//go:build !purego

package zxc

// rowEncAsm parses the block of st as rowParse does, levels 4 and 5.
//
//go:noescape
func rowEncAsm(st *rowState)

// rowEnc runs the row parse assembly on st.
func rowEnc(st *rowState, rp *rowParams) { rowEncAsm(st) }
