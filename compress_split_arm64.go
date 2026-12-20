//go:build !purego

package zxc

import "unsafe"

// splitC is struct zxcgo_split, the argument of splitC: the C shim that
// runs zxc_spl_match_split_block of the C reference (zxc v1.1.0).
// TestSplitCLayout checks its offsets against those of the shim.
type splitC struct {
	toks     unsafe.Pointer // 0: n tokens, room for 2n
	offs     unsafe.Pointer // 8: n offsets, room for 2n
	extras   unsafe.Pointer // 16
	side     unsafe.Pointer // 24: n bytes of scratch
	hist     unsafe.Pointer // 32: [5][256]uint32 of scratch
	extrasSz uint64         // 40: in and out
	n        uint32         // 48: the sequence count; on return, after the split
	limit    uint32         // 52: the longest length code split
}

// splitCode is the machine code of zxcgo_split, compiled by clang from the
// C reference (compress_split_arm64.s). It uses 432 bytes of stack below
// its caller's, within the guard of nosplit functions.
//
//go:noescape
func splitCode(a *splitC)

// splitFast runs splitMatches with the code of the C reference, for every
// limit, and reports true.
//
// The C code reads and writes what its own encoder gives it, and the
// buffers here are as large: the tokens and offsets have the room of the
// worst case, every sequence split in two pieces at most per 19 bytes, so
// at most 2n; side has n bytes and hist the size of the C scratch.
func (e *encoder) splitFast(toks []byte, offs []uint16, extras []byte, limit int) ([]byte, []uint16, []byte, bool) {
	n := len(toks)
	if n == 0 || len(offs) != n || limit > 255 {
		return toks, offs, extras, false
	}
	if cap(toks) < 2*n {
		t := make([]byte, n, 2*n)
		copy(t, toks)
		toks = t
	}
	if cap(offs) < 2*n {
		o := make([]uint16, n, 2*n)
		copy(o, offs)
		offs = o
	}
	var hist [5][256]uint32
	a := splitC{
		toks:     unsafe.Pointer(unsafe.SliceData(toks)),
		offs:     unsafe.Pointer(unsafe.SliceData(offs)),
		extras:   unsafe.Pointer(unsafe.SliceData(extras)),
		side:     unsafe.Pointer(unsafe.SliceData(e.side)),
		hist:     unsafe.Pointer(&hist),
		extrasSz: uint64(len(extras)),
		n:        uint32(n),
		limit:    uint32(limit),
	}
	splitCode(&a)
	return toks[:a.n], offs[:a.n], extras[:a.extrasSz], true
}
