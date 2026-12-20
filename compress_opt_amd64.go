//go:build !purego

package zxc

// optFindAsm is optFindMatch for the position st.ip.
//
//go:noescape
func optFindAsm(st *optFindState)
