//go:build !purego

package zxc

// optDPAsm runs the dynamic program of optimalDP, optFindMatch inline.
//
//go:noescape
func optDPAsm(st *optFindState)

const haveOptDPAsm = true

func optFindAsm(st *optFindState) { panic("zxc: optDPAsm runs the search inline") }
