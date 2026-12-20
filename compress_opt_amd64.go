//go:build !purego

package zxc

// optFindAsm is optFindMatch for the position st.ip.
//
//go:noescape
func optFindAsm(st *optFindState)

// No whole-program assembly yet on amd64: the Go loop calls optFindAsm.
const haveOptDPAsm = false

func optDPAsm(st *optFindState) {}
