//go:build !purego

package zxc

// rowEnc4Asm and rowEnc5Asm parse the block of st as rowParse does, at
// levels 4 and 5.
//
//go:noescape
func rowEnc4Asm(st *rowState)

//go:noescape
func rowEnc5Asm(st *rowState)

// rowEnc runs the row parse assembly of the level of rp on st.
func rowEnc(st *rowState, rp *rowParams) {
	if rp.rowLog == 3 {
		rowEnc4Asm(st)
	} else {
		rowEnc5Asm(st)
	}
}
