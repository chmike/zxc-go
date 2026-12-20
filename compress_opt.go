package zxc

import "math/bits"

// Optimal parser of levels 6 and 7: zxc_lz77_optimal_parse_glo of the
// reference library. A forward dynamic program over the positions of the
// block: dp[p] is the least cost in bits of coding the first p bytes, a
// literal costing the estimate of estimateLitBits and a match of length L
// optMatchCostBase plus 8 bits per varint byte of its length escape. Ties
// keep the earlier transition.

const (
	optMatchCostBase = 3 * 8 // token and offset bytes of a match
	optLongMatchSkip = 256   // no search inside a match this long
	optInf           = 1<<32 - 1

	optLong1Len     = 8  // a match this long is on the 8-byte chain
	optLong2Len     = 32 // and this long on the 32-byte chain
	optLongHashBits = 16 // most head bits of the long chains
	optShortBudget  = 8  // 5-byte candidates before the 8-byte chain takes over
)

// optLong holds the long-match chains of the optimal parser (zxc_opt_long_t,
// reference PR #687): an 8-byte chain fed at every search, and a 32-byte
// one fed lazily, up to the position that needs it. Heads hold positions
// tagged with an epoch of their own, one per block, as the matcher's do.
type optLong struct {
	head      [2][]uint32
	chain     [2][]uint16
	next      [2]uint32 // first position not yet in each chain
	epoch     uint32
	epochMark uint32
	shift     uint // 64 - head bits
}

// init sizes the heads for windows of 2^ob bytes: ob+1 bits, 16 at most.
func (lg *optLong) init(ob uint) {
	hb := min(ob+1, optLongHashBits)
	for k := range 2 {
		lg.head[k] = make([]uint32, 1<<hb)
		lg.chain[k] = make([]uint16, lzWindowSize)
	}
	lg.shift = 64 - hb
}

// newBlock starts the epoch of a new block; m gives the epoch bounds.
func (lg *optLong) newBlock(m *matcher) {
	lg.epoch++
	if lg.epoch >= m.maxEpoch {
		clear(lg.head[0])
		clear(lg.head[1])
		lg.epoch = 1
	}
	lg.epochMark = lg.epoch << m.offsetBits
	lg.next = [2]uint32{}
}

// pos decodes a head entry as matcher.pos does.
func (lg *optLong) pos(head, offsetMask uint32) uint32 {
	if p := head ^ lg.epochMark; p <= offsetMask {
		return p
	}
	return 0
}

// hash is zxc_opt_long_hash: of the 8 bytes at q (k = 0) or the 32 (k = 1).
func (lg *optLong) hash(src []byte, q int, k int) uint32 {
	if k == 0 {
		return uint32(load64(src, q) * hashGolden64 >> lg.shift)
	}
	w1 := load64(src, q+8)
	w3 := load64(src, q+24)
	a := (load64(src, q) ^ bits.RotateLeft64(w1, 23)) * hashXorShift64
	b := (load64(src, q+16) ^ bits.RotateLeft64(w3, 23)) * hashGolden64
	return uint32((a ^ b>>32 ^ b<<7) >> lg.shift)
}

// insert is zxc_opt_long_insert: it enters the pending positions of chain k
// up to pos, the window's at most, and returns the predecessor of pos.
func (lg *optLong) insert(k int, src []byte, pos, offsetMask uint32) uint32 {
	head, chain := lg.head[k], lg.chain[k]
	q := lg.next[k]
	if pos-q > lzMaxDist {
		q = pos - lzMaxDist
	}
	prev := uint32(0)
	for ; q <= pos; q++ {
		h := lg.hash(src, int(q), k)
		prev = lg.pos(head[h], offsetMask)
		head[h] = lg.epochMark | q
		chain[q&lzWindowMask] = chainDelta(q, prev)
	}
	lg.next[k] = pos + 1
	return prev
}

// optWalk is zxc_opt_walk: it walks chain from idx into best, stopping at a
// match of stopLen bytes or at the end, and returns where to resume, 0 when
// the chain is spent. attempts is tested before its decrement.
func optWalk(chain []uint16, src []byte, ip, iend int, idx uint32, attempts *int, stopLen int, best *match) uint32 {
	curPos := uint32(ip)
	curVal := load32(src, ip)
	for idx > 0 {
		if curPos-idx > lzMaxDist {
			return 0
		}
		if *attempts <= 0 {
			*attempts--
			return idx
		}
		*attempts--
		ref := int(idx)
		d := uint32(chain[idx&lzWindowMask])
		next := uint32(0)
		if d != 0 && d < idx {
			next = idx - d
		}
		if load32(src, ref+best.len-3) == load32(src, ip+best.len-3) && load32(src, ref) == curVal {
			if n := matchLen(src, ip, ref, 4, iend); n > best.len {
				best.len = n
				best.ref = ref
				if n >= stopLen || ip+n >= iend {
					return next
				}
			}
		}
		idx = next
	}
	return 0
}

// optFindMatch is zxc_opt_find_match: it inserts position ip in the 5-byte
// and 8-byte chains and returns its longest match. The previous offset
// comes first; a match of 32 bytes or more goes on with the 32-byte chain
// alone; otherwise a short walk of the 5-byte chain, then the 8-byte chain,
// which, walked to its end without a hit, proves no 8-byte match, so that
// the 5-byte walk resumes only up to 7 bytes.
func (e *encoder) optFindMatch(src []byte, ip, iend, depth, sufficient, lastOff int) match {
	m, lg := &e.m, &e.lg
	best := match{ref: -1, len: lzMinMatch - 1}
	cur8 := load64(src, ip)
	curVal := uint32(cur8)
	curTag := lzTag(curVal)
	curPos := uint32(ip)
	h := lzHash(cur8, true)
	storedTag := m.tags[h]
	idx5 := m.pos(m.head[h])
	m.head[h] = m.epochMark | curPos
	m.tags[h] = curTag
	m.chain[curPos&lzWindowMask] = chainDelta(curPos, idx5)
	// The 8-byte chain is fed here: nearly every search needs its head.
	h8 := lg.hash(src, ip, 0)
	idx8 := lg.pos(lg.head[0][h8], m.offsetMask)
	lg.head[0][h8] = lg.epochMark | curPos
	lg.chain[0][curPos&lzWindowMask] = chainDelta(curPos, idx8)

	if lastOff != 0 && lastOff <= ip {
		ref := ip - lastOff
		if load32(src, ref) == curVal {
			best.len = matchLen(src, ip, ref, 4, iend)
			best.ref = ref
			if best.len >= sufficient || ip+best.len >= iend {
				return best
			}
		}
	}

	if best.len >= optLong2Len && ip+optLong2Len <= iend {
		attempts := depth >> 1
		optWalk(lg.chain[1], src, ip, iend, lg.insert(1, src, curPos, m.offsetMask), &attempts, sufficient, &best)
		return best
	}

	attempts5, attempts8 := depth, depth
	if best.len < optLong1Len {
		if idx5 == 0 {
			return best
		}
		if storedTag != curTag {
			if d := uint32(m.chain[idx5&lzWindowMask]); d != 0 {
				idx5 -= d
			} else {
				idx5 = 0
			}
			attempts5--
		}
		budget := optShortBudget
		idx5 = optWalk(m.chain[:], src, ip, iend, idx5, &budget, optLong1Len, &best)
		attempts5 -= optShortBudget - max(budget, 0)
		if ip+best.len >= iend {
			return best
		}
		if best.len < optLong1Len && idx5 == 0 {
			return best
		}
	} else {
		attempts8 = depth >> 1
	}

	cut := optWalk(lg.chain[0], src, ip, iend, idx8, &attempts8, sufficient, &best)
	if best.len >= optLong1Len {
		return best
	}
	stop := optLong1Len - 1
	if cut != 0 {
		stop = sufficient
	}
	if best.len >= stop || idx5 == 0 {
		return best
	}
	optWalk(m.chain[:], src, ip, iend, idx5, &attempts5, stop, &best)
	return best
}

// optimalParse parses the block src[start:] into the encoder's streams,
// src[:start] being the dictionary content, and returns the largest offset
// minus 1, or false when a length cannot be coded. The dynamic program runs
// over the block's positions; matches may reach into the dictionary.
func (e *encoder) optimalParse(src []byte, start int, p *lzParams) (uint16, bool) {
	if !e.noAsm {
		if maxOff, ok, ran := e.optimalParseFast(src, start, p); ran {
			return maxOff, ok
		}
	}
	blk := src[start:]
	lits, toks, offs, extras := e.lits[:0], e.toks[:0], e.offs[:0], e.extras[:0]
	defer func() { e.lits, e.toks, e.offs, e.extras = lits, toks, offs, extras }()
	n := len(blk)
	if n < lzSearchMargin+1 {
		lits = append(lits, blk...)
		return 0, true
	}
	pp := *p
	pp.useLazy = false
	litCost := e.huf.estimateLitBits(blk)

	// The long chains start empty, but for the dictionary's positions in the
	// 8-byte one; the 32-byte one takes them lazily.
	e.lg.newBlock(&e.m)
	if start > 0 {
		e.lg.insert(0, src, uint32(start-1), e.m.offsetMask)
	}

	if cap(e.dp) < n+1 {
		e.dp = make([]uint32, n+1)
		e.parentLen = make([]uint16, n+1)
		e.parentOff = make([]uint16, n+1)
	}
	e.dp, e.parentLen, e.parentOff = e.dp[:n+1], e.parentLen[:n+1], e.parentOff[:n+1]
	dp, parentLen, parentOff := e.dp, e.parentLen, e.parentOff
	dp[0] = 0
	fillU32(dp[1:], optInf)
	e.optimalDP(src, start, &pp, litCost)

	// Walk back from the end, recording the match ends, then emit forward.
	ends := e.ends[:0]
	for pos := n; pos > 0; {
		if L := int(parentLen[pos]); L == 0 {
			pos--
		} else {
			ends = append(ends, pos)
			pos -= L
		}
	}
	e.ends = ends
	maxOff := uint16(0)
	litStart := 0
	ok := true
	for i := len(ends) - 1; i >= 0; i-- {
		pos := ends[i]
		L := int(parentLen[pos])
		o := parentOff[pos]
		mStart := pos - L
		ll, ml := mStart-litStart, L-lzMinMatch
		lits = append(lits, blk[litStart:mStart]...)
		toks = append(toks, byte(min(ll, splTokenMask)<<4|min(ml, splTokenMask)))
		offs = append(offs, o)
		maxOff = max(maxOff, o)
		if ll >= splTokenMask {
			extras, ok = appendVarint(extras, uint32(ll-splTokenMask))
		}
		if ok && ml >= splTokenMask {
			extras, ok = appendVarint(extras, uint32(ml-splTokenMask))
		}
		if !ok {
			return 0, false
		}
		litStart = pos
	}
	lits = append(lits, blk[litStart:]...)
	return maxOff, true
}

// optimalDP runs the dynamic program of optimalParse over the block
// src[start:], filling e.dp, e.parentLen and e.parentOff.
func (e *encoder) optimalDP(src []byte, start int, pp *lzParams, litCost uint32) {
	m := &e.m
	n := len(src) - start
	searchLimit := n - lzSearchMargin
	dp, parentLen, parentOff := e.dp[:n+1], e.parentLen[:n+1], e.parentOff[:n+1]
	relax := func(q, L int, nxt uint32, off uint16) {
		if nxt < dp[q+L] {
			dp[q+L] = nxt
			parentLen[q+L] = uint16(L)
			parentOff[q+L] = off
		}
	}

	var fs *optFindState // the assembly search, when there is one
	if !e.noAsm {
		if fs = e.newOptFind(src, pp); fs != nil && e.optDPFast(fs, start, litCost) {
			return
		}
	}
	skipUntil := 0
	lastOff := 0
	prevP, prevLen := 0, 0
	for q := 0; q < searchLimit; q++ {
		if dp[q] == optInf {
			continue
		}
		if nxt := dp[q] + litCost; nxt < dp[q+1] {
			dp[q+1] = nxt
			parentLen[q+1] = 0
		}
		if q < skipUntil {
			continue
		}
		ip := start + q
		var mt match
		if fs != nil {
			fs.ip, fs.lastOff = ip, lastOff
			optFindAsm(fs)
			mt = match{ref: fs.ref, len: fs.len}
		} else {
			mt = e.optFindMatch(src, ip, len(src), pp.searchDepth, pp.sufficientLen, lastOff)
		}
		if mt.ref < 0 {
			continue
		}
		off := ip - mt.ref
		if off <= 0 || off > lzWindowSize {
			continue
		}
		lastOff = off
		lMax := min(mt.len, n-q, 1<<16-1)
		offB := uint16(off - 1)
		lMaxPlus := lMax + 1
		const cheapEnd = lzMinMatch + splTokenMask // lengths with no escape
		const v1End = cheapEnd + 128               // lengths with a 1-byte escape
		nxtCheap := dp[q] + optMatchCostBase
		nxtV1 := nxtCheap + 8

		// Covered: when the previous position relaxed longer lengths and
		// dp[q] >= dp[q-1], only the last length of each of the first two
		// cost classes can still win.
		covered := prevLen > lMax && prevP+1 == q && dp[q] >= dp[q-1]
		prevP, prevLen = q, lMax
		if covered {
			if lMaxPlus >= cheapEnd {
				relax(q, cheapEnd-1, nxtCheap, offB)
			}
			if lMaxPlus >= v1End {
				relax(q, v1End-1, nxtV1, offB)
			}
		} else {
			L := lzMinMatch
			for end := min(lMaxPlus, cheapEnd); L < end; L++ {
				relax(q, L, nxtCheap, offB)
			}
			for end := min(lMaxPlus, v1End); L < end; L++ {
				relax(q, L, nxtV1, offB)
			}
			for ; L < lMaxPlus; L++ {
				cost := uint32(optMatchCostBase + 8)
				for v := L - lzMinMatch - splTokenMask; v >= 128; v >>= 7 {
					cost += 8
				}
				relax(q, L, dp[q]+cost, offB)
			}
		}
		if lMax >= optLongMatchSkip {
			skipUntil = q + lMax - 1
			// The skipped positions enter no chain.
			if pos := uint32(ip); e.lg.next[1] <= pos && ip+optLong2Len <= len(src) {
				e.lg.insert(1, src, pos, m.offsetMask)
			}
			e.lg.next[1] = uint32(start + skipUntil)
		}
	}
	// The last lzSearchMargin bytes are literals.
	for q := searchLimit; q < n; q++ {
		if dp[q] == optInf {
			continue
		}
		if nxt := dp[q] + litCost; nxt < dp[q+1] {
			dp[q+1] = nxt
			parentLen[q+1] = 0
		}
	}

}

// fillU32 sets every element of d to v, by doubling copies (memmove).
func fillU32(d []uint32, v uint32) {
	if len(d) == 0 {
		return
	}
	d[0] = v
	for j := 1; j < len(d); j *= 2 {
		copy(d[j:], d[:j])
	}
}
