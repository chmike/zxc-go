package zxc

import "math/bits"

// Parses of the SPL blocks under the distance floor, levels 3 to 5, which
// the reference library gives up the hash chain for (PR #688, v1.1.0): the
// dual-hash parse of level 3 and the row parse of levels 4 and 5
// (zxc_lz77_dual_parse_spl and zxc_lz77_row_parse_spl_impl). A block keeps
// the chain parse when its matches are short-distance (shortDistBound) or
// when a dictionary seeds it, and at levels 4 and 5 when it is short.

const (
	dualLongHashBits = 14 // address bits of the 8-byte hash table
	dualLazyLen      = 16 // a shorter match is challenged at ip + 1
	dualEndProbeLen  = 64 // a shorter match is challenged from its end
	dualStepShift    = 4
	dualSplitMax     = 40       // splitMax of the dual-hash parse
	rowMinBlock      = 16 << 10 // a shorter block keeps the chain
)

// rowParams is the shape of the row parse at one level (zxc_row_params_t).
type rowParams struct {
	rowLog      uint // log2 of the slots of a row
	rowBits     uint // address bits of the rows
	stepShift   uint
	splitMax    int
	lazyNextLen int // a shorter match is challenged at ip + 1; 0: none
	lazyEndLen  int // a shorter match is challenged from its end; 0: none
	sufficient  int
}

// rowParamTable gives the row parse of levels 4 and 5, indexed by level.
var rowParamTable = [6]rowParams{
	4: {rowLog: 3, rowBits: 13, stepShift: 6, splitMax: 28, lazyNextLen: 7, sufficient: 32},
	5: {rowLog: 5, rowBits: 11, stepShift: 8, splitMax: 23, lazyEndLen: 128, sufficient: 256},
}

// hashLong hashes the 8 bytes v for the long table of the dual-hash parse.
func hashLong(v uint64) uint32 {
	return uint32(v * hashGolden64 >> (64 - dualLongHashBits))
}

// distOK is zxc_dist_ok: whether table entry idx is a legal match source
// for position cur, behind it by minOff to lzMaxDist bytes.
func distOK(cur, idx, minOff uint32) bool {
	return idx != 0 && cur-idx-minOff <= lzMaxDist-minOff
}

// splSeq appends a sequence to the SPL streams, as zxc_spl_put_seq does,
// and reports false when a length cannot be coded.
func splSeq(toks []byte, offs []uint16, extras []byte, maxOff *uint16, ll, ml int, off uint16) ([]byte, []uint16, []byte, bool) {
	toks = append(toks, byte(min(ll, splTokenMask)<<4|min(ml, splTokenMask)))
	offs = append(offs, off)
	*maxOff = max(*maxOff, off)
	ok := true
	if ll >= splTokenMask {
		extras, ok = appendVarint(extras, uint32(ll-splTokenMask))
	}
	if ok && ml >= splTokenMask {
		extras, ok = appendVarint(extras, uint32(ml-splTokenMask))
	}
	return toks, offs, extras, ok
}

// dualParse is zxc_lz77_dual_parse_spl: one probe in a table hashed on 8
// bytes and one in the table hashed on 5, no chain walk. Three cheap
// candidates stand in for it: the offset of the last match, the 8 bytes at
// ip + 1, and the 8 bytes that straddle the match end. src is the block,
// without dictionary.
func (e *encoder) dualParse(src []byte, minOffset int) (uint16, bool) {
	if !e.noAsm {
		if maxOff, ok := e.dualParseFast(src, minOffset); ok {
			return maxOff, true
		}
	}
	m := &e.m
	long, short := &m.long, &m.head
	mark := m.epochMark
	minOff := uint32(minOffset)
	iend := len(src)
	searchLimit := iend - lzSearchMargin
	ip, anchor := 0, 0
	lits, toks, offs, extras := e.lits[:0], e.toks[:0], e.offs[:0], e.extras[:0]
	defer func() { e.lits, e.toks, e.offs, e.extras = lits, toks, offs, extras }()
	maxOff := uint16(0)
	lastOff := 0
	for ip < searchLimit {
		v := load64(src, ip)
		pos := uint32(ip)
		hl, hs := hashLong(v), lzHash(v, true)
		il, is := m.pos(long[hl]), m.pos(short[hs])
		long[hl] = mark | pos
		short[hs] = mark | pos

		ref, n := -1, 0
		if distOK(pos, il, minOff) && load64(src, int(il)) == v {
			ref = int(il)
			n = matchLen(src, ip, ref, 8, iend)
		}
		// The last offset: no table can lose it, and on records it runs
		// longest.
		if lastOff != 0 && pos-uint32(lastOff) != il && load64(src, ip-lastOff) == v {
			if r := matchLen(src, ip, ip-lastOff, 8, iend); r > n {
				ref, n = ip-lastOff, r
			}
		}
		if ref < 0 && distOK(pos, is, minOff) && (load64(src, int(is))^v)<<(64-8*lzMinMatch) == 0 {
			ref = int(is)
			n = matchLen(src, ip, ref, lzMinMatch, iend)
		}

		if ref < 0 {
			step := 1 + (ip-anchor)>>dualStepShift
			if step >= searchLimit-ip {
				step = 1
			}
			ip += step
			continue
		}

		// Lazy: 8 equal bytes at ip + 1 that run longer take over.
		if n < dualLazyLen && ip+1 < searchLimit {
			v1 := load64(src, ip+1)
			hl1 := hashLong(v1)
			il1 := m.pos(long[hl1])
			if distOK(pos+1, il1, minOff) && load64(src, int(il1)) == v1 {
				if n1 := matchLen(src, ip+1, int(il1), 8, iend); n1 > n {
					long[hl1] = mark | (pos + 1)
					ip++
					ref, n = int(il1), n1
				}
			}
		}

		// End probe: the 8 bytes that straddle the match end name a
		// candidate that covers this match and runs past it.
		if n < dualEndProbeLen && ip+n-4 <= searchLimit {
			back := uint32(n - 4)
			qpos := uint32(ip) + back
			iq := m.pos(long[hashLong(load64(src, int(qpos)))])
			if iq > back && distOK(qpos, iq, minOff) {
				cand := int(iq - back)
				if cand != ref && load64(src, cand) == load64(src, ip) {
					if en := matchLen(src, ip, cand, 8, iend); en > n {
						ref, n = cand, en
					}
				}
			}
		}

		// Extend backwards over the pending literals.
		for ip > anchor && ref > 0 && src[ip-1] == src[ref-1] {
			ip--
			ref--
			n++
		}

		lastOff = ip - ref
		lits = append(lits, src[anchor:ip]...)
		var ok bool
		if toks, offs, extras, ok = splSeq(toks, offs, extras, &maxOff, ip-anchor, n-lzMinMatch, uint16(lastOff-1)); !ok {
			return 0, false
		}

		// Index the head and the tail of the match: without a chain, these
		// are the positions later matches start from.
		end := ip + n
		if end <= searchLimit {
			p, q := uint32(ip), uint32(end)
			long[hashLong(load64(src, ip+1))] = mark | (p + 1)
			short[lzHash(load64(src, ip+1), true)] = mark | (p + 1)
			long[hashLong(load64(src, ip+2))] = mark | (p + 2)
			long[hashLong(load64(src, end-5))] = mark | (q - 5)
			long[hashLong(load64(src, end-3))] = mark | (q - 3)
			long[hashLong(load64(src, end-2))] = mark | (q - 2)
			short[lzHash(load64(src, end-2), true)] = mark | (q - 2)
			short[lzHash(load64(src, end-1), true)] = mark | (q - 1)
		}
		ip = end
		anchor = ip
	}
	lits = append(lits, src[anchor:]...)
	return maxOff, true
}

// rowHash is zxc_row_hash: the hash of the 5 bytes of v, a row index above
// an 8-bit tag.
func rowHash(v uint64, rowBits uint) uint32 {
	return uint32((v << 24) * hashXorShift64 >> (64 - rowBits - 8))
}

// rowTag is the tag of hash h, never 0, which marks an empty slot.
func rowTag(h uint32) uint8 {
	if t := uint8(h); t != 0 {
		return t
	}
	return 1
}

// rowEq8 is zxc_row_eq8: bit 7 of each byte of w that equals tag, exactly
// (no carry crosses bytes).
func rowEq8(w uint64, tag uint8) uint64 {
	x := w ^ uint64(tag)*0x0101010101010101
	return ^((x&0x7F7F7F7F7F7F7F7F + 0x7F7F7F7F7F7F7F7F) | x) & 0x8080808080808080
}

// rowMatches is zxc_row_matches: the slots of the row at tags whose tag is
// tag, rotated by head so that they come most recent first: bit
// rowSlotBits(rowLog)*i is slot (i + head) mod the row size. Slot 0, the
// head, never matches, nor does an empty slot.
func rowMatches(tags []uint8, tag uint8, head uint32, rowLog uint) uint64 {
	if rowLog == 3 {
		// One word: a bit per byte.
		m := rowEq8(load64(tags, 0), tag) &^ 0xFF
		return bits.RotateLeft64(m, -int(8*head))
	}
	// One bit per slot, the bits of a word gathered by the multiply.
	m := uint32(0)
	for i := 0; i < 32; i += 8 {
		e := rowEq8(load64(tags, i), tag)
		m |= uint32((e>>7)*0x0102040810204080>>56) << i
	}
	m &^= 1
	return uint64(bits.RotateLeft32(m, -int(head)))
}

// rowSlotBits is the number of mask bits per slot of rowMatches.
func rowSlotBits(rowLog uint) uint32 {
	if rowLog == 3 {
		return 8
	}
	return 1
}

// rowPut is zxc_row_put: it adds position pos, of hash h, to its row, over
// the oldest slot.
func (m *matcher) rowPut(h, pos uint32, rowLog uint) {
	last := uint32(1)<<rowLog - 1
	off := (h >> 8) << rowLog
	tr := m.rowTags[off:]
	slot := (uint32(tr[0]) - 1) & last
	if slot == 0 {
		slot = last
	}
	tr[0] = uint8(slot)
	tr[slot] = rowTag(h)
	m.rows[off+slot] = uint16(pos)
}

// rowSearch is zxc_row_search: it searches the row of hash h for a match
// of ip longer than *n; the longest replaces *ref and *n, and enough bytes
// end the search. ip + *n lies inside the block.
func (m *matcher) rowSearch(src []byte, h uint32, ip int, pos, minOff uint32, iend int, rowLog uint, enough int, ref, n *int) {
	off := (h >> 8) << rowLog
	tr := m.rowTags[off : off+1<<rowLog]
	er := m.rows[off : off+1<<rowLog]
	mask := uint32(1)<<rowLog - 1
	head := uint32(tr[0]) & mask
	bps := rowSlotBits(rowLog)
	for mm := rowMatches(tr, rowTag(h), head, rowLog); mm != 0; mm &= mm - 1 {
		// A slot holds the low 16 bits of a position of this block: its
		// distance, or less by 64 KB steps for one that left the window.
		slot := (uint32(bits.TrailingZeros64(mm))/bps + head) & mask
		dist := uint32(uint16(pos - uint32(er[slot])))
		cand := ip - int(dist)
		// Bytes [n-3, n] first, which a longer match must also cover.
		if dist < minOff || load32(src, cand+*n-3) != load32(src, ip+*n-3) || load32(src, cand) != load32(src, ip) {
			continue
		}
		if ml := matchLen(src, ip, cand, 4, iend); ml > *n {
			*n = ml
			*ref = cand
			if ml >= enough || ip+ml >= iend {
				break
			}
		}
	}
}

// matchReaches is zxc_match_reaches: whether src[cur:] and src[ref:] agree
// on bytes [from, need), those below from being known equal.
func matchReaches(src []byte, cur, ref, from, need, iend int) bool {
	for from < need {
		if iend-cur-from < 8 {
			for from < need && src[cur+from] == src[ref+from] {
				from++
			}
			return from >= need
		}
		if d := load64(src, cur+from) ^ load64(src, ref+from); d != 0 {
			return from+bits.TrailingZeros64(d)>>3 >= need
		}
		from += 8
	}
	return true
}

// rowParse is zxc_lz77_row_parse_spl_impl: the positions that share the high
// bits of a 5-byte hash sit in one row, each with a tag from the low bits;
// one compare of the tags of a row gives the candidates, most recent first.
// Level 5 has rows of 31 slots and a lazy step from the match end; level 4
// rows of 7 and a lazy step at the next byte, for its shortest matches
// only. src is the block, without dictionary.
func (e *encoder) rowParse(src []byte, minOffset int, rp *rowParams) (uint16, bool) {
	m := &e.m
	rowLog, rowBits := rp.rowLog, rp.rowBits
	minOff := uint32(minOffset)
	iend := len(src)
	searchLimit := iend - lzSearchMargin
	ip, anchor := 0, 0
	m.rowTables()
	clear(m.rowTags[:1<<(rowLog+rowBits)])
	// The tags and rows stand for head and chain in the reference library:
	// the next block of another parse clears them, as on an epoch overflow.
	m.epoch = m.maxEpoch - 1
	if !e.noAsm {
		if maxOff, ok := e.rowParseFast(src, minOffset, rp); ok {
			return maxOff, true
		}
	}

	lits, toks, offs, extras := e.lits[:0], e.toks[:0], e.offs[:0], e.extras[:0]
	defer func() { e.lits, e.toks, e.offs, e.extras = lits, toks, offs, extras }()
	maxOff := uint16(0)
	lastOff := 0

	for ip < searchLimit {
		step := 1 + (ip-anchor)>>rp.stepShift
		if step >= searchLimit-ip {
			step = 1
		}
		searched := ip
		v := load64(src, ip)
		h := rowHash(v, rowBits)
		pos := uint32(ip)

		ref, n := -1, lzMinMatch-1 // any match beats it
		// The last offset first: no row can lose it.
		if lastOff != 0 && load32(src, ip-lastOff) == uint32(v) {
			if r := matchLen(src, ip, ip-lastOff, 4, iend); r >= lzMinMatch {
				ref, n = ip-lastOff, r
			}
		}
		// Nothing beats a match that reaches the end of the block.
		if n < rp.sufficient && ip+n < iend {
			m.rowSearch(src, h, ip, pos, minOff, iend, rowLog, rp.sufficient, &ref, &n)
		}
		m.rowPut(h, pos, rowLog)

		if ref < 0 {
			ip += step
			continue
		}

		// Lazy at ip + 1, shortest matches only: a longer match there takes
		// over.
		probed := -1
		if n < rp.lazyNextLen && ip+1 < searchLimit {
			probed = ip + 1
			h1 := rowHash(load64(src, probed), rowBits)
			nextRef, nextN := -1, n
			m.rowSearch(src, h1, probed, pos+1, minOff, iend, rowLog, int(^uint(0)>>1), &nextRef, &nextN)
			m.rowPut(h1, pos+1, rowLog)
			if nextRef >= 0 {
				ip, ref, n = probed, nextRef, nextN
			}
		}

		// Extend backwards over the pending literals.
		for ip > anchor && ref > 0 && src[ip-1] == src[ref-1] {
			ip--
			ref--
			n++
		}

		// Lazy from the end: a candidate at the 5 bytes that end 3 past the
		// match, aligned with ip + 1 or ip + 2, takes over when it runs
		// longer.
		if q := ip + n - 2; n < rp.lazyEndLen && q <= searchLimit {
			hq := rowHash(load64(src, q), rowBits)
			off := (hq >> 8) << rowLog
			tr := m.rowTags[off : off+1<<rowLog]
			er := m.rows[off : off+1<<rowLog]
			mask := uint32(1)<<rowLog - 1
			head := uint32(tr[0]) & mask
			qpos := uint32(q)
			span := uint32(n - 4) // bytes of [ip + 2, q)
			bestRef := -1
			// Bytes matched from q, plus 2 for a start at ip + 1: 6 is the
			// current match.
			best, bestOne := 6, 0
			bps := rowSlotBits(rowLog)
			for mm := rowMatches(tr, rowTag(hq), head, rowLog); mm != 0; mm &= mm - 1 {
				slot := (uint32(bits.TrailingZeros64(mm))/bps + head) & mask
				dist := uint32(uint16(qpos - uint32(er[slot])))
				// One byte must exist before the aligned candidate.
				if dist < minOff || dist+span >= qpos {
					continue
				}
				c := q - int(dist)
				s2 := c - int(span) // aligned with ip + 2
				if load32(src, c) != load32(src, q) || !matchReaches(src, ip+2, s2, 0, int(span), iend) {
					continue
				}
				one := 0
				if src[s2-1] == src[ip+1] {
					one = 1
				}
				if score := matchLen(src, q, c, 4, iend) + 2*one; score > best {
					best, bestOne, bestRef = score, one, s2-one
				}
			}
			if bestRef >= 0 {
				ip += 2 - bestOne
				ref = bestRef
				n = int(span) + best - bestOne
				// It may cover the skipped bytes too: its start need not be
				// indexed.
				for ip > anchor && ref > 0 && src[ip-1] == src[ref-1] {
					ip--
					ref--
					n++
				}
			}
		}

		lastOff = ip - ref
		lits = append(lits, src[anchor:ip]...)
		var ok bool
		if toks, offs, extras, ok = splSeq(toks, offs, extras, &maxOff, ip-anchor, n-lzMinMatch, uint16(lastOff-1)); !ok {
			return 0, false
		}

		// Index the head and the tail of the match: later matches start
		// there.
		end := ip + n
		if end <= searchLimit {
			if ip+1 != searched && ip+1 != probed {
				m.rowPut(rowHash(load64(src, ip+1), rowBits), uint32(ip+1), rowLog)
			}
			m.rowPut(rowHash(load64(src, end-2), rowBits), uint32(end-2), rowLog)
			m.rowPut(rowHash(load64(src, end-1), rowBits), uint32(end-1), rowLog)
		}
		ip = end
		anchor = ip
	}
	lits = append(lits, src[anchor:]...)
	return maxOff, true
}
