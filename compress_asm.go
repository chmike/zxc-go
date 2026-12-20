//go:build !purego && (arm64 || amd64)

package zxc

import (
	"slices"
	"unsafe"
)

// Assembly parsers of the encoder (compress_arm64.s, compress_amd64.s).
// Each runs the whole parse of a block in one call, the match finder
// inline, and leaves the block's streams in the encoder's buffers; the Go
// code keeps the frame, the headers and the choices made once per block.

const havePakEncAsm = true

// encState is what pakEncAsm and splEncAsm read and write.
// TestEncStateLayout checks the offsets the assembly uses.
type encState struct {
	src        unsafe.Pointer // 0: the window, dictionary content then block
	ip         int            // 8: first position of the block
	iend       int            // 16: len(window)
	limit      int            // 24: no match starts at or after it, iend - 8
	head       unsafe.Pointer // 32: matcher.head
	tags       unsafe.Pointer // 40: matcher.tags
	chain      unsafe.Pointer // 48: matcher.chain
	epochMark  uint64         // 56
	offsetMask uint64         // 64
	minOffset  int            // 72
	sufficient int            // 80: lzParams.sufficientLen
	stepBase   int            // 88
	stepShift  int            // 96
	lits       unsafe.Pointer // 104: next literal byte; on return, the end
	seqs       unsafe.Pointer // 112: next sequence word; on return, the end
	extras     unsafe.Pointer // 120: next extras byte; on return, the end
	anchor     int            // 128: on return, the first unparsed literal

	// SPL only (PAK writes words to seqs; SPL writes tokens there).
	offs    unsafe.Pointer // 136: next offset; on return, the end
	maxOff  uint64         // 144: on return, the largest offset minus 1
	depth   int            // 152: lzParams.searchDepth
	lazyAtt int            // 160: lzParams.lazyAttempts
	lazyLen int            // 168: lzParams.lazyLenThreshold
	level   int            // 176
	scratch int            // 184: the assembly's spill
}

// pakEncAsm parses the block of st as the loop of appendPAK does, for
// levels 1 and 2.
//
//go:noescape
func pakEncAsm(st *encState)

// pakParseFast parses the block src[start:] for appendPAK with pakEncAsm,
// into e.lits, e.seqs and e.extras, the trailing literals included, and
// reports whether it did; when not, the Go loop runs.
//
// Proof of the accesses of pakEncAsm. Positions ip run from start while ip
// < limit = len(src) - 8, so the 8-byte load at ip stays in src. A head
// entry of the current epoch holds a position already inserted, below ip;
// a chain link d of position q was q - p for an earlier position p, so an
// entry reached from a candidate below ip is below ip too, or, when the
// link was overwritten by a position 65536 further, wraps below 0 as a
// 32-bit value, which the distance test ip - idx <= 65535 rejects since ip
// is then above 65535 (a link is only overwritten past position 65536).
// A candidate ref < ip reads 4 bytes at ref and at ref + len - 3, and the
// match length compares src[ip+k] and src[ref+k] for ip + k < iend only;
// len < iend - ip holds at the gate (a longer match stops the walk), so
// ip + len + 1 <= iend. Backtracking reads src[ip-1] and src[ref-1] only
// with ip > anchor >= 0 and ref > 0. Tables: h < 2^15, ip & 0xFFFF and
// idx & 0xFFFF index head, tags and chain. Outputs: the literals copied
// are those of the block, at most len(src) - start bytes; each sequence
// covers 5 bytes at least, so at most (len(src) - start) / 5 words; each
// varint of 1 to 3 bytes follows 255 literals or match bytes at least.
// The buffers are grown to those bounds below.
func (e *encoder) pakParseFast(src []byte, start int, p *lzParams) bool {
	n := len(src) - start
	limit := len(src) - lzSearchMargin
	if limit <= start {
		return false
	}
	e.lits = grow(e.lits, n)
	e.seqs = growU32(e.seqs, n/lzMinMatch+1)
	e.extras = grow(e.extras, 3*(n/pakLenMask+1)*2)
	m := &e.m
	st := encState{
		src:        unsafe.Pointer(unsafe.SliceData(src)),
		ip:         start,
		iend:       len(src),
		limit:      limit,
		head:       unsafe.Pointer(&m.head[0]),
		tags:       unsafe.Pointer(&m.tags[0]),
		chain:      unsafe.Pointer(&m.chain[0]),
		epochMark:  uint64(m.epochMark),
		offsetMask: uint64(m.offsetMask),
		minOffset:  p.minOffset,
		sufficient: p.sufficientLen,
		stepBase:   p.stepBase,
		stepShift:  p.stepShift,
		lits:       unsafe.Pointer(unsafe.SliceData(e.lits)),
		seqs:       unsafe.Pointer(unsafe.SliceData(e.seqs)),
		extras:     unsafe.Pointer(unsafe.SliceData(e.extras)),
	}
	pakEncAsm(&st)
	nl := int(uintptr(st.lits) - uintptr(unsafe.Pointer(unsafe.SliceData(e.lits))))
	ns := int(uintptr(st.seqs)-uintptr(unsafe.Pointer(unsafe.SliceData(e.seqs)))) / 4
	nx := int(uintptr(st.extras) - uintptr(unsafe.Pointer(unsafe.SliceData(e.extras))))
	e.lits = append(e.lits[:nl], src[st.anchor:]...)
	e.seqs = e.seqs[:ns]
	e.extras = e.extras[:nx]
	return true
}

// growU32 returns s with room for n elements.
func growU32(s []uint32, n int) []uint32 {
	if cap(s) < n {
		return make([]uint32, n)
	}
	return s[:n]
}

// rleState is what rleAsm reads and writes.
type rleState struct {
	lits unsafe.Pointer // 0
	n    int            // 8
	out  unsafe.Pointer // 16: where to write the section, nil for its size only; on return, its end
	size int            // 24: on return, the section's size
}

// rleAsm computes the size of the RLE section of n literals, and writes it
// when out is not nil.
//
//go:noescape
func rleAsm(st *rleState)

// rleFast is rleSize, and appendRLE when dst is not nil, with rleAsm. It
// returns the size, and dst with the section appended.
//
// Proof of the accesses of rleAsm. It reads lits[i] for i < n; the 8-byte
// run steps load lits[i:i+8] with i + 8 <= n; the 16-position steps of the
// copy search load 16 bytes at i, i+1, i+2 and i+3 with i + 19 <= n; a
// copy piece reads its c bytes, within the copy, exactly (16-byte steps,
// the last one ending at the piece's end, or two overlapping halves). It
// writes the section, at most n + n/128 + 1 bytes: a run of r >= 4 bytes
// takes at most r bytes, a copy of c bytes c + ceil(c/128); dst is grown
// to that bound below.
func rleFast(dst, lits []byte, write bool) (int, []byte) {
	st := rleState{n: len(lits)}
	if len(lits) == 0 {
		return 0, dst
	}
	st.lits = unsafe.Pointer(unsafe.SliceData(lits))
	at := len(dst)
	if write {
		dst = slices.Grow(dst, len(lits)+len(lits)/128+1)
		st.out = unsafe.Pointer(unsafe.SliceData(dst[at:cap(dst)]))
	}
	rleAsm(&st)
	if write {
		dst = dst[:at+st.size]
	}
	return st.size, dst
}
