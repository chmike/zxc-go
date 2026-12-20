//go:build !purego

#include "textflag.h"

// PAK parser of the encoder, levels 1 and 2: the loop of appendPAK with
// findBestMatch inline (compress_pak.go, compress_match.go), called through
// pakParseFast (compress_asm.go), whose comment gives the proof of the
// accesses. At these levels the hash covers 4 bytes, a head with another
// tag counts as no candidate, and there is neither lazy probe nor previous
// offset; the walk sees 4 candidates at most (searchDepth 3, tested before
// its decrement as in the C code). As the C code, it prefetches the table
// entries of the next position, the source ahead, and the gate of the next
// candidate of a chain; the next position's hash serves again after a miss.
//
// Registers:
//   R0 st   R1 src   R2 ip   R3 anchor   R4 iend   R5 limit
//   R6 head   R7 tags   R8 chain   R9 epochMark   R10 offsetMask
//   R11 next position after a miss   R12 its hash   R15 lits out
//   R16 seqs out
//   per position: R20 v (first 4 bytes at ip), R21 idx, R22 chain link,
//   R23 best length, R24 best ref (-1 none), R25 attempts left
//   scratch: R13 R14 R17 R19 R26

// func pakEncAsm(st *pakEncState)
TEXT ·pakEncAsm(SB), NOSPLIT, $0-8
	MOVD	st+0(FP), R0
	MOVD	0(R0), R1
	MOVD	8(R0), R2
	MOVD	R2, R3
	MOVD	16(R0), R4
	MOVD	24(R0), R5
	MOVD	32(R0), R6
	MOVD	40(R0), R7
	MOVD	48(R0), R8
	MOVD	56(R0), R9
	MOVD	64(R0), R10
	MOVD	104(R0), R15
	MOVD	112(R0), R16

loop:
	CMP	R5, R2
	BGE	done

	// Hash, tag, and the head of the bucket, replaced by ip.
	MOVD	(R1)(R2), R19
	MOVWU	R19, R20
	EOR	R19>>15, R19, R21
	MOVW	$0x2D35182D, R22
	MULW	R22, R21, R21
	LSRW	$17, R21, R21
hashed:
	// The step after a miss, 1 when ip + step reaches the limit: the next
	// position R11 (ip + 1 <= limit = iend - 8 keeps its 8-byte load in
	// src), its hash R12, and the prefetches.
	MOVD	88(R0), R19
	MOVD	96(R0), R26
	SUB	R3, R2, R13
	LSR	R26, R13, R13
	ADD	R13, R19, R19
	ADD	R2, R19, R11
	CMP	R5, R11
	BLT	stepped
	MOVD	$1, R19
	ADD	$1, R2, R11
stepped:
	ADD	R19<<2, R2, R13
	ADD	R1, R13
	PRFM	64(R13), PLDL1KEEP
	MOVD	(R1)(R11), R19
	EOR	R19>>15, R19, R12
	MOVW	$0x2D35182D, R22
	MULW	R22, R12, R12
	LSRW	$17, R12, R12
	ADD	R7, R12, R13
	PRFM	(R13), PLDL1KEEP
	ADD	R12<<2, R6, R13
	PRFM	(R13), PLDL1KEEP
	EORW	R20>>16, R20, R22
	ANDW	$0xFF, R22, R22
	MOVBU	(R7)(R21), R23
	MOVWU	(R6)(R21<<2), R24
	ORR	R9, R2, R25
	MOVW	R25, (R6)(R21<<2)
	MOVB	R22, (R7)(R21)
	ANDW	$0xFFFF, R2, R13
	CMPW	R22, R23
	BNE	nocand
	EORW	R9, R24, R21 // the position, if of this epoch
	CMPW	R10, R21
	BHI	nocand
	CBZW	R21, nocand
	SUBW	R21, R2, R26
	CMPW	$65536, R26
	CSELW	LO, R26, ZR, R26
	MOVH	R26, (R8)(R13<<1)

	// The chain walk.
	MOVD	$4, R23
	MOVD	$-1, R24
	MOVD	$3, R25
	ADD	R1, R2, R14 // &src[ip]

cand:
	SUBW	R21, R2, R26 // ip - idx, 32 bits
	CMPW	$65535, R26
	BHI	walked
	TBNZ	$63, R25, walked
	SUB	$1, R25
	ANDW	$0xFFFF, R21, R13
	MOVHU	(R8)(R13<<1), R22
	SUBW	R22, R21, R13
	ADD	R1, R13
	ADD	R23, R13
	SUB	$3, R13
	PRFM	(R13), PLDL1KEEP // the next candidate's gate
	MOVD	72(R0), R17 // minOffset
	CMP	R17, R26
	BLT	next
	ADD	R1, R21, R13 // &src[ref]
	SUB	$3, R23, R17
	MOVWU	(R13)(R17), R19
	MOVWU	(R14)(R17), R26
	CMPW	R19, R26
	BNE	next
	MOVWU	(R13), R19
	CMPW	R19, R20
	BNE	next

	// Match length from 4: 8 bytes a step while ip+n+8 <= iend, then
	// bytes.
	MOVD	$4, R17
mloop:
	ADD	R2, R17, R19
	ADD	$8, R19
	CMP	R4, R19
	BHI	mtail
	MOVD	(R14)(R17), R19
	MOVD	(R13)(R17), R26
	EOR	R19, R26, R19
	CBNZ	R19, mdiff
	ADD	$8, R17
	B	mloop
mdiff:
	RBIT	R19, R19
	CLZ	R19, R19
	ADD	R19>>3, R17, R17
	B	mdone
mtail:
	ADD	R2, R17, R19
	CMP	R4, R19
	BHS	mdone
	MOVBU	(R14)(R17), R19
	MOVBU	(R13)(R17), R26
	CMPW	R19, R26
	BNE	mdone
	ADD	$1, R17
	B	mtail
mdone:
	CMP	R23, R17
	BLE	nobetter
	MOVD	R17, R23
	MOVD	R21, R24
nobetter:
	MOVD	80(R0), R19 // sufficient
	CMP	R19, R23
	BGE	walked
	ADD	R2, R23, R19
	CMP	R4, R19
	BGE	walked

next:
	CBZW	R22, walked
	SUBW	R22, R21, R21
	CBNZW	R21, cand

walked:
	TBZ	$63, R24, hit

miss:
	// No match: the next position, its hash already computed.
	MOVD	R11, R2
	CMP	R5, R2
	BGE	done
	MOVWU	(R1)(R2), R20
	MOVW	R12, R21
	B	hashed

nocand:
	MOVH	ZR, (R8)(R13<<1)
	B	miss

hit:
	// Backtrack while ip > anchor, ref > 0 and the bytes before agree.
	CMP	R3, R2
	BLE	emit
	CBZ	R24, emit
	ADD	R1, R2, R13
	MOVBU	-1(R13), R19
	ADD	R1, R24, R14
	MOVBU	-1(R14), R26
	CMPW	R19, R26
	BNE	emit
	SUB	$1, R2
	SUB	$1, R24
	ADD	$1, R23
	B	hit

emit:
	// Literals src[anchor:ip] to the literal buffer, exactly: 16 bytes a
	// step, then the last 16, overlapping; below 16, two overlapping
	// halves, or for 1 to 3 bytes the first, middle and last.
	SUB	R3, R2, R13 // ll
	ADD	R1, R3, R17 // &src[anchor]
	ADD	R17, R13, R20 // &src[ip]
	ADD	R15, R13, R21 // literal buffer end
	CBZ	R13, copied
	CMP	$16, R13
	BLO	small
	SUB	$16, R20, R22
	MOVD	R15, R14
c16:
	CMP	R22, R17
	BHS	c16last
	LDP.P	16(R17), (R19, R26)
	STP.P	(R19, R26), 16(R14)
	B	c16
c16last:
	LDP	(R22), (R19, R26)
	STP	(R19, R26), -16(R21)
	B	copied
small:
	CMP	$8, R13
	BLO	small4
	MOVD	(R17), R19
	MOVD	-8(R20), R26
	MOVD	R19, (R15)
	MOVD	R26, -8(R21)
	B	copied
small4:
	CMP	$4, R13
	BLO	small1
	MOVWU	(R17), R19
	MOVWU	-4(R20), R26
	MOVW	R19, (R15)
	MOVW	R26, -4(R21)
	B	copied
small1:
	MOVBU	(R17), R19
	MOVB	R19, (R15)
	LSR	$1, R13, R22
	MOVBU	(R17)(R22), R19
	MOVB	R19, (R15)(R22)
	MOVBU	-1(R20), R19
	MOVB	R19, -1(R21)
copied:
	MOVD	R21, R15

	// The sequence word, and the extras of lengths of 255 or more.
	SUB	$5, R23, R14 // ml
	SUB	R24, R2, R17 // off
	SUB	$1, R17
	ANDW	$0xFFFF, R17, R17
	MOVD	$255, R19
	CMP	R19, R13
	CSEL	LO, R13, R19, R26
	ORRW	R26<<24, R17, R17
	CMP	R19, R14
	CSEL	LO, R14, R19, R26
	ORRW	R26<<16, R17, R17
	MOVW	R17, (R16)
	ADD	$4, R16
	CMP	R19, R13
	BHS	extras
	CMP	R19, R14
	BHS	extras
advance:
	ADD	R23, R2
	MOVD	R2, R3
	B	loop

extras:
	// Varints of ll-255 and ml-255 when not negative: 1 byte below 2^7, 2
	// below 2^14, else 3; the values stay below 2^21, the block size
	// limit.
	MOVD	120(R0), R17
	SUBS	$255, R13, R13
	BLT	extraML
	CMP	$128, R13
	BHS	ll2
	MOVB	R13, (R17)
	ADD	$1, R17
	B	extraML
ll2:
	CMP	$16384, R13
	BHS	ll3
	AND	$0x3F, R13, R19
	ORR	$0x80, R19
	MOVB	R19, (R17)
	LSR	$6, R13, R19
	MOVB	R19, 1(R17)
	ADD	$2, R17
	B	extraML
ll3:
	AND	$0x1F, R13, R19
	ORR	$0xC0, R19
	MOVB	R19, (R17)
	LSR	$5, R13, R19
	MOVB	R19, 1(R17)
	LSR	$13, R13, R19
	MOVB	R19, 2(R17)
	ADD	$3, R17
extraML:
	SUBS	$255, R14, R13
	BLT	extrasDone
	CMP	$128, R13
	BHS	ml2
	MOVB	R13, (R17)
	ADD	$1, R17
	B	extrasDone
ml2:
	CMP	$16384, R13
	BHS	ml3
	AND	$0x3F, R13, R19
	ORR	$0x80, R19
	MOVB	R19, (R17)
	LSR	$6, R13, R19
	MOVB	R19, 1(R17)
	ADD	$2, R17
	B	extrasDone
ml3:
	AND	$0x1F, R13, R19
	ORR	$0xC0, R19
	MOVB	R19, (R17)
	LSR	$5, R13, R19
	MOVB	R19, 1(R17)
	LSR	$13, R13, R19
	MOVB	R19, 2(R17)
	ADD	$3, R17
extrasDone:
	MOVD	R17, 120(R0)
	B	advance

done:
	MOVD	R15, 104(R0)
	MOVD	R16, 112(R0)
	MOVD	R3, 128(R0)
	RET

// RLE literal section: rleSize, and appendRLE when out is not nil
// (compress_spl.go), called through rleFast (compress_asm.go), whose
// comment gives the proof of the accesses. A run of rleMinRun equal bytes
// or more becomes (0x80 | c-4, b) pairs of c <= 131 bytes, its last 1 to 3
// bytes a copy; other bytes are copies of up to 128 bytes behind a c-1
// header. The search for the end of a copy tests 16 positions a step with
// NEON: lanes j where bytes j, j+1, j+2 and j+3 agree.
//
// Registers: R0 st   R1 lits   R2 n   R3 i   R4 out (0: size only)
//   R6 size   R7 start   R8 b   R9-R17 R19-R26 scratch   V0-V5

// func rleAsm(st *rleState)
TEXT ·rleAsm(SB), NOSPLIT, $0-8
	MOVD	st+0(FP), R0
	MOVD	0(R0), R1
	MOVD	8(R0), R2
	MOVD	16(R0), R4
	MOVD	$0, R3
	MOVD	$0, R6
	MOVD	$0x0101010101010101, R22
	MOVD	$131, R23

rtop:
	CMP	R2, R3
	BHS	rdone
	MOVD	R3, R7
	MOVBU	(R1)(R3), R8
	ADD	$1, R3

	// The run of b: 8 bytes a step, then bytes.
	MUL	R22, R8, R9
rrun8:
	ADD	$8, R3, R10
	CMP	R2, R10
	BHI	rrun1
	MOVD	(R1)(R3), R11
	EOR	R9, R11, R11
	CBNZ	R11, rrunx
	MOVD	R10, R3
	B	rrun8
rrunx:
	RBIT	R11, R11
	CLZ	R11, R11
	ADD	R11>>3, R3, R3
	B	rrunend
rrun1:
	CMP	R2, R3
	BHS	rrunend
	MOVBU	(R1)(R3), R11
	CMP	R8, R11
	BNE	rrunend
	ADD	$1, R3
	B	rrun1
rrunend:
	SUB	R7, R3, R10 // run
	CMP	$4, R10
	BLO	rcopy

	// A run: q full pairs, then the rest.
	UDIV	R23, R10, R11 // q
	MSUB	R23, R10, R11, R12 // rem = run - 131 q
	ADD	R11<<1, R6, R6
	CMP	$4, R12
	BLO	rrem
	ADD	$2, R6
	B	rrunw
rrem:
	ADD	R12, R6
	CBZ	R12, rrunw
	ADD	$1, R6
rrunw:
	CBZ	R4, rtop
	MOVD	$0xFF, R13 // 0x80 | (131 - 4)
rfull:
	CBZ	R11, rlast
	MOVB	R13, (R4)
	MOVB	R8, 1(R4)
	ADD	$2, R4
	SUB	$1, R11
	B	rfull
rlast:
	CBZ	R12, rtop
	CMP	$4, R12
	BLO	rlastcopy
	SUB	$4, R12, R13
	ORR	$0x80, R13
	MOVB	R13, (R4)
	MOVB	R8, 1(R4)
	ADD	$2, R4
	B	rtop
rlastcopy:
	// 1 to 3 bytes, all equal to b.
	SUB	$1, R12, R13
	MOVB	R13, (R4)
	ADD	$1, R4
rlastb:
	MOVB	R8, (R4)
	ADD	$1, R4
	SUB	$1, R12
	CBNZ	R12, rlastb
	B	rtop

rcopy:
	// The copy reaching i ends at the next 4 equal bytes, or at n.
rce16:
	ADD	$19, R3, R10
	CMP	R2, R10
	BHI	rce1
	ADD	R1, R3, R10
	VLD1	(R10), [V0.B16]
	ADD	$1, R10, R11
	VLD1	(R11), [V1.B16]
	ADD	$1, R11
	VLD1	(R11), [V2.B16]
	ADD	$1, R11
	VLD1	(R11), [V3.B16]
	VCMEQ	V0.B16, V1.B16, V4.B16
	VCMEQ	V1.B16, V2.B16, V5.B16
	VAND	V5.B16, V4.B16, V4.B16
	VCMEQ	V2.B16, V3.B16, V5.B16
	VAND	V5.B16, V4.B16, V4.B16
	VMOV	V4.D[0], R11
	VMOV	V4.D[1], R12
	CBNZ	R11, rcelo
	CBNZ	R12, rcehi
	ADD	$16, R3
	B	rce16
rcelo:
	RBIT	R11, R11
	CLZ	R11, R11
	ADD	R11>>3, R3, R3
	B	rcend
rcehi:
	RBIT	R12, R12
	CLZ	R12, R12
	ADD	R12>>3, R3, R3
	ADD	$8, R3
	B	rcend
rce1:
	CMP	R2, R3
	BHS	rcend
	ADD	$3, R3, R10
	CMP	R2, R10
	BHS	rce1next
	ADD	R1, R3, R10
	MOVBU	(R10), R11
	MOVBU	1(R10), R12
	CMP	R11, R12
	BNE	rce1next
	MOVBU	2(R10), R12
	CMP	R11, R12
	BNE	rce1next
	MOVBU	3(R10), R12
	CMP	R11, R12
	BEQ	rcend
rce1next:
	ADD	$1, R3
	B	rce1
rcend:
	SUB	R7, R3, R10 // run
	ADD	R10, R6
	ADD	$127, R10, R11
	ADD	R11>>7, R6, R6
	CBZ	R4, rtop

	// Write: pieces of up to 128 bytes, each behind its c-1 header.
	ADD	R1, R7, R14 // source
rpiece:
	ADD	R1, R3, R15
	SUB	R14, R15, R10 // left
	CBZ	R10, rtop
	MOVD	$128, R11
	CMP	R11, R10
	CSEL	LO, R10, R11, R10 // c
	SUB	$1, R10, R11
	MOVB	R11, (R4)
	ADD	$1, R4
	ADD	R14, R10, R16 // source end of the piece
	ADD	R4, R10, R17 // destination end
	CMP	$16, R10
	BLO	rpsmall
	SUB	$16, R16, R19
	MOVD	R4, R20
	MOVD	R14, R21
rp16:
	CMP	R19, R21
	BHS	rp16last
	LDP.P	16(R21), (R24, R25)
	STP.P	(R24, R25), 16(R20)
	B	rp16
rp16last:
	LDP	(R19), (R24, R25)
	STP	(R24, R25), -16(R17)
	B	rpdone
rpsmall:
	CMP	$8, R10
	BLO	rpsmall4
	MOVD	(R14), R24
	MOVD	-8(R16), R25
	MOVD	R24, (R4)
	MOVD	R25, -8(R17)
	B	rpdone
rpsmall4:
	CMP	$4, R10
	BLO	rpsmall1
	MOVWU	(R14), R24
	MOVWU	-4(R16), R25
	MOVW	R24, (R4)
	MOVW	R25, -4(R17)
	B	rpdone
rpsmall1:
	MOVBU	(R14), R24
	MOVB	R24, (R4)
	LSR	$1, R10, R25
	MOVBU	(R14)(R25), R24
	MOVB	R24, (R4)(R25)
	MOVBU	-1(R16), R24
	MOVB	R24, -1(R17)
rpdone:
	MOVD	R16, R14
	MOVD	R17, R4
	B	rpiece

rdone:
	MOVD	R6, 24(R0)
	MOVD	R4, 16(R0)
	RET
