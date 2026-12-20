//go:build !purego

#include "textflag.h"

// Row parse of the SPL encoder, levels 4 and 5: rowParse (compress_row.go),
// called through rowParseFast (compress_row_arm64.go), whose comment gives
// the proof of the accesses. One function per level, its row shape and
// lazy steps as constants, as the reference library builds them. The tags
// of a row are compared 8 at a time in a register (level 4) or 32 with NEON
// (level 5); a rejected candidate takes one branch, back to the loop head.
//
// Registers: R0 st   R1 src   R2 ip   R3 anchor   R4 tags   R5 rows
//   R6 limit   R7 iend   R11 minOffset   R25 the hash multiplier
//   R16 ref (-1 none)   R17 match length   R19 last offset
//   R20 position searched   R21 position probed (-1 none)
//   R22 next position after a miss   R23 its hash   R24 hash of ip
//   R8-R10 R12-R15 R26 scratch   V30 the weights of a NEON mask

// func rowEnc4Asm(st *rowState)
TEXT ·rowEnc4Asm(SB), NOSPLIT, $0-8
	MOVD	st+0(FP), R0
	MOVD	0(R0), R1
	MOVD	8(R0), R7
	MOVD	16(R0), R6
	MOVD	24(R0), R4
	MOVD	32(R0), R5
	MOVD	72(R0), R11
	MOVD	$0x2545F4914F6CDD1D, R25
	MOVD	$0x8040201008040201, R12
	VMOV	R12, V30.D[0]
	VMOV	R12, V30.D[1]
	MOVD	ZR, R2
	MOVD	ZR, R3
	MOVD	ZR, R19
	MOVD	ZR, 136(R0)

r4loop:
	CMP	R6, R2
	BGE	r4done
	MOVD	(R1)(R2), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$43, R24, R24
r4hashed:
	// The step after a miss, 1 when it reaches the limit, and the prefetch
	// of the next position's row (ip + step <= limit: its load stays in src).
	SUB	R3, R2, R12
	LSR	$6, R12, R12
	ADD	$1, R12, R12
	SUB	R2, R6, R13
	CMP	R13, R12
	BLO	r4stepped
	MOVD	$1, R12
r4stepped:
	ADD	R2, R12, R22
	MOVD	(R1)(R22), R23
	LSL	$24, R23, R23
	MUL	R25, R23, R23
	LSR	$43, R23, R23
	LSRW	$8, R23, R12
	LSLW	$3, R12, R12
	ADD	R4, R12, R13
	PRFM	(R13), PLDL1KEEP
	ADD	R12<<1, R5, R13
	PRFM	(R13), PLDL1KEEP

	MOVD	R2, R20
	MOVD	$-1, R16
	MOVD	$4, R17 // any match beats it
	MOVD	$-1, R21
	// The last offset first: no row can lose it.
	CBZ	R19, r4nolast
	SUB	R19, R2, R12
	MOVWU	(R1)(R12), R13
	MOVWU	(R1)(R2), R14
	CMPW	R13, R14
	BNE	r4nolast
	MOVD	$4, R13
r4loml8:
	ADD	R2, R13, R14
	ADD	$8, R14, R15
	CMP	R7, R15
	BHI	r4loml1
	MOVD	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R15, R15
	CBNZ	R15, r4lomlx
	ADD	$8, R13
	B	r4loml8
r4lomlx:
	RBIT	R15, R15
	CLZ	R15, R15
	ADD	R15>>3, R13, R13
	B	r4lodone
r4loml1:
	ADD	R2, R13, R14
	CMP	R7, R14
	BHS	r4lodone
	MOVBU	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R15
	BNE	r4lodone
	ADD	$1, R13
	B	r4loml1
r4lodone:
	CMP	$5, R13
	BLT	r4nolast
	MOVD	R12, R16
	MOVD	R13, R17
r4nolast:
	// Nothing beats a match that reaches the end of the block.
	CMP	$32, R17
	BGE	r4searched
	ADD	R2, R17, R12
	CMP	R7, R12
	BGE	r4searched
	LSRW	$8, R24, R10
	LSLW	$3, R10, R10
	ANDW	$0xFF, R24, R13
	CMPW	$0, R13
	CSINCW	NE, R13, ZR, R13 // the tag, never 0
	ADD	R4, R10, R14
	MOVBU	(R14), R9
	ANDW	$7, R9, R9
	MOVD	(R14), R8
	MOVD	$0x0101010101010101, R15
	MUL	R13, R15, R15
	EOR	R15, R8, R8
	MOVD	$0x7F7F7F7F7F7F7F7F, R15
	AND	R15, R8, R14
	ADD	R15, R14, R14
	ORR	R8, R14, R14
	MVN	R14, R14
	AND	$0x8080808080808080, R14
	AND	$0xFFFFFFFFFFFFFF00, R14, R8 // slot 0 is the head
	LSL	$3, R9, R15
	ROR	R15, R8, R8
r4sloop:
	CBZ	R8, r4sdone
	RBIT	R8, R13
	CLZ	R13, R13
	LSR	$3, R13, R13
	ADD	R9, R13, R13
	AND	$7, R13, R13
	ADD	R10, R13, R13
	MOVHU	(R5)(R13<<1), R13
	SUB	$1, R8, R15
	AND	R15, R8, R8
	SUBW	R13, R2, R13
	ANDW	$0xFFFF, R13, R13 // the distance
	CMPW	R11, R13
	BLO	r4sloop
	SUB	R13, R2, R12 // the candidate
	ADD	R17, R12, R14
	SUB	$3, R14, R14
	MOVWU	(R1)(R14), R14
	ADD	R17, R2, R15
	SUB	$3, R15, R15
	MOVWU	(R1)(R15), R15
	CMPW	R14, R15
	BNE	r4sloop
	MOVWU	(R1)(R12), R14
	MOVWU	(R1)(R2), R15
	CMPW	R14, R15
	BNE	r4sloop
	MOVD	$4, R13
r4sml8:
	ADD	R2, R13, R14
	ADD	$8, R14, R15
	CMP	R7, R15
	BHI	r4sml1
	MOVD	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R15, R15
	CBNZ	R15, r4smlx
	ADD	$8, R13
	B	r4sml8
r4smlx:
	RBIT	R15, R15
	CLZ	R15, R15
	ADD	R15>>3, R13, R13
	B	r4smld
r4sml1:
	ADD	R2, R13, R14
	CMP	R7, R14
	BHS	r4smld
	MOVBU	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R15
	BNE	r4smld
	ADD	$1, R13
	B	r4sml1
r4smld:
	CMP	R17, R13
	BLE	r4sloop
	MOVD	R13, R17
	MOVD	R12, R16
	CMP	$32, R13
	BGE	r4sdone
	ADD	R2, R13, R14
	CMP	R7, R14
	BLT	r4sloop
r4sdone:
r4searched:
	LSRW	$8, R24, R12
	LSLW	$3, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$7, R14, R14
	CMPW	$0, R14
	MOVW	$7, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R2, (R5)(R14<<1)
	TBZ	$63, R16, r4match
	MOVD	R22, R2
	CMP	R6, R2
	BGE	r4done
	MOVD	R23, R24
	B	r4hashed

r4match:
	// Lazy at ip + 1, shortest matches only: a longer match there takes over.
	CMP	$7, R17
	BGE	r4lazied
	ADD	$1, R2, R26
	CMP	R6, R26
	BGE	r4lazied
	MOVD	R26, R21
	MOVD	(R1)(R26), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$43, R24, R24
	MOVD	R16, 152(R0)
	MOVD	R17, 160(R0)
	MOVD	$-1, R16
	LSRW	$8, R24, R10
	LSLW	$3, R10, R10
	ANDW	$0xFF, R24, R13
	CMPW	$0, R13
	CSINCW	NE, R13, ZR, R13 // the tag, never 0
	ADD	R4, R10, R14
	MOVBU	(R14), R9
	ANDW	$7, R9, R9
	MOVD	(R14), R8
	MOVD	$0x0101010101010101, R15
	MUL	R13, R15, R15
	EOR	R15, R8, R8
	MOVD	$0x7F7F7F7F7F7F7F7F, R15
	AND	R15, R8, R14
	ADD	R15, R14, R14
	ORR	R8, R14, R14
	MVN	R14, R14
	AND	$0x8080808080808080, R14
	AND	$0xFFFFFFFFFFFFFF00, R14, R8 // slot 0 is the head
	LSL	$3, R9, R15
	ROR	R15, R8, R8
r4nloop:
	CBZ	R8, r4ndone
	RBIT	R8, R13
	CLZ	R13, R13
	LSR	$3, R13, R13
	ADD	R9, R13, R13
	AND	$7, R13, R13
	ADD	R10, R13, R13
	MOVHU	(R5)(R13<<1), R13
	SUB	$1, R8, R15
	AND	R15, R8, R8
	SUBW	R13, R26, R13
	ANDW	$0xFFFF, R13, R13 // the distance
	CMPW	R11, R13
	BLO	r4nloop
	SUB	R13, R26, R12 // the candidate
	ADD	R17, R12, R14
	SUB	$3, R14, R14
	MOVWU	(R1)(R14), R14
	ADD	R17, R26, R15
	SUB	$3, R15, R15
	MOVWU	(R1)(R15), R15
	CMPW	R14, R15
	BNE	r4nloop
	MOVWU	(R1)(R12), R14
	MOVWU	(R1)(R26), R15
	CMPW	R14, R15
	BNE	r4nloop
	MOVD	$4, R13
r4nml8:
	ADD	R26, R13, R14
	ADD	$8, R14, R15
	CMP	R7, R15
	BHI	r4nml1
	MOVD	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R15, R15
	CBNZ	R15, r4nmlx
	ADD	$8, R13
	B	r4nml8
r4nmlx:
	RBIT	R15, R15
	CLZ	R15, R15
	ADD	R15>>3, R13, R13
	B	r4nmld
r4nml1:
	ADD	R26, R13, R14
	CMP	R7, R14
	BHS	r4nmld
	MOVBU	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R15
	BNE	r4nmld
	ADD	$1, R13
	B	r4nml1
r4nmld:
	CMP	R17, R13
	BLE	r4nloop
	MOVD	R13, R17
	MOVD	R12, R16
	ADD	R26, R13, R14
	CMP	R7, R14
	BLT	r4nloop
r4ndone:
	LSRW	$8, R24, R12
	LSLW	$3, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$7, R14, R14
	CMPW	$0, R14
	MOVW	$7, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R26, (R5)(R14<<1)
	TBNZ	$63, R16, r4lazyrestore
	ADD	$1, R2, R2
	B	r4lazied
r4lazyrestore:
	MOVD	152(R0), R16
	MOVD	160(R0), R17
r4lazied:
r4back1:
	CMP	R3, R2
	BLE	r4back1done
	CBZ	R16, r4back1done
	SUB	$1, R2, R12
	MOVBU	(R1)(R12), R13
	SUB	$1, R16, R12
	MOVBU	(R1)(R12), R14
	CMPW	R13, R14
	BNE	r4back1done
	SUB	$1, R2, R2
	SUB	$1, R16, R16
	ADD	$1, R17, R17
	B	r4back1
r4back1done:

	// The sequence: literals, token, offset, extras.
	SUB	R16, R2, R19 // the offset, the next last offset
	SUB	R3, R2, R12
	ADD	R1, R3, R26 // source
	MOVD	104(R0), R15 // destination
	CMP	$16, R12
	BLO	r4lclt16
	MOVD	$0, R13
r4lcl16:
	ADD	R13, R26, R14
	LDP	(R14), (R8, R9)
	ADD	R13, R15, R14
	STP	(R8, R9), (R14)
	ADD	$16, R13, R13
	ADD	$16, R13, R14
	CMP	R12, R14
	BLS	r4lcl16
	ADD	R12, R26, R14
	SUB	$16, R14, R14
	LDP	(R14), (R8, R9)
	ADD	R12, R15, R14
	SUB	$16, R14, R14
	STP	(R8, R9), (R14)
	B	r4lcldone
r4lclt16:
	CMP	$8, R12
	BLO	r4lclt8
	MOVD	(R26), R8
	ADD	R12, R26, R14
	MOVD	-8(R14), R9
	MOVD	R8, (R15)
	ADD	R12, R15, R14
	MOVD	R9, -8(R14)
	B	r4lcldone
r4lclt8:
	CMP	$4, R12
	BLO	r4lclt4
	MOVWU	(R26), R8
	ADD	R12, R26, R14
	MOVWU	-4(R14), R9
	MOVW	R8, (R15)
	ADD	R12, R15, R14
	MOVW	R9, -4(R14)
	B	r4lcldone
r4lclt4:
	CBZ	R12, r4lcldone
	MOVBU	(R26), R8
	MOVB	R8, (R15)
	ADD	R12, R26, R14
	MOVBU	-1(R14), R8
	ADD	R12, R15, R14
	MOVB	R8, -1(R14)
	CMP	$3, R12
	BLO	r4lcldone
	MOVBU	1(R26), R8
	MOVB	R8, 1(R15)
r4lcldone:
	ADD	R12, R15, R15
	MOVD	R15, 104(R0)
	SUB	$5, R17, R13 // ml
	MOVD	$15, R14
	CMP	R14, R12
	CSEL	LO, R12, R14, R8
	CMP	R14, R13
	CSEL	LO, R13, R14, R9
	ORR	R8<<4, R9, R8
	MOVD	112(R0), R14
	MOVB	R8, (R14)
	ADD	$1, R14, R14
	MOVD	R14, 112(R0)
	SUB	$1, R19, R8
	MOVD	120(R0), R14
	MOVH	R8, (R14)
	ADD	$2, R14, R14
	MOVD	R14, 120(R0)
	MOVD	136(R0), R14
	CMP	R14, R8
	BLS	r4maxed
	MOVD	R8, 136(R0)
r4maxed:
	MOVD	128(R0), R14
	SUBS	$15, R12, R12
	BLO	r4exml
	CMP	$0x80, R12
	BHS	r4xlv2
	MOVB	R12, (R14)
	ADD	$1, R14
	B	r4xlvdone
r4xlv2:
	CMP	$0x4000, R12
	BHS	r4xlv3
	ANDW	$0x3F, R12, R15
	ORRW	$0x80, R15, R15
	MOVB	R15, (R14)
	LSRW	$6, R12, R15
	MOVB	R15, 1(R14)
	ADD	$2, R14
	B	r4xlvdone
r4xlv3:
	ANDW	$0x1F, R12, R15
	ORRW	$0xC0, R15, R15
	MOVB	R15, (R14)
	LSRW	$5, R12, R15
	MOVB	R15, 1(R14)
	LSRW	$13, R12, R15
	MOVB	R15, 2(R14)
	ADD	$3, R14
r4xlvdone:
r4exml:
	SUBS	$15, R13, R13
	BLO	r4exdone
	CMP	$0x80, R13
	BHS	r4xmv2
	MOVB	R13, (R14)
	ADD	$1, R14
	B	r4xmvdone
r4xmv2:
	CMP	$0x4000, R13
	BHS	r4xmv3
	ANDW	$0x3F, R13, R15
	ORRW	$0x80, R15, R15
	MOVB	R15, (R14)
	LSRW	$6, R13, R15
	MOVB	R15, 1(R14)
	ADD	$2, R14
	B	r4xmvdone
r4xmv3:
	ANDW	$0x1F, R13, R15
	ORRW	$0xC0, R15, R15
	MOVB	R15, (R14)
	LSRW	$5, R13, R15
	MOVB	R15, 1(R14)
	LSRW	$13, R13, R15
	MOVB	R15, 2(R14)
	ADD	$3, R14
r4xmvdone:
r4exdone:
	MOVD	R14, 128(R0)

	// Index the head and the tail of the match: later matches start there.
	ADD	R2, R17, R26 // end
	CMP	R6, R26
	BGT	r4advance
	ADD	$1, R2, R8
	CMP	R20, R8
	BEQ	r4tail
	CMP	R21, R8
	BEQ	r4tail
	MOVD	(R1)(R8), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$43, R24, R24
	LSRW	$8, R24, R12
	LSLW	$3, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$7, R14, R14
	CMPW	$0, R14
	MOVW	$7, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R8, (R5)(R14<<1)
r4tail:
	SUB	$2, R26, R8
	MOVD	(R1)(R8), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$43, R24, R24
	LSRW	$8, R24, R12
	LSLW	$3, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$7, R14, R14
	CMPW	$0, R14
	MOVW	$7, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R8, (R5)(R14<<1)
	SUB	$1, R26, R8
	MOVD	(R1)(R8), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$43, R24, R24
	LSRW	$8, R24, R12
	LSLW	$3, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$7, R14, R14
	CMPW	$0, R14
	MOVW	$7, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R8, (R5)(R14<<1)
r4advance:
	ADD	R17, R2, R2
	MOVD	R2, R3
	B	r4loop

r4done:
	MOVD	R3, 144(R0)
	RET

// func rowEnc5Asm(st *rowState)
TEXT ·rowEnc5Asm(SB), NOSPLIT, $0-8
	MOVD	st+0(FP), R0
	MOVD	0(R0), R1
	MOVD	8(R0), R7
	MOVD	16(R0), R6
	MOVD	24(R0), R4
	MOVD	32(R0), R5
	MOVD	72(R0), R11
	MOVD	$0x2545F4914F6CDD1D, R25
	MOVD	$0x8040201008040201, R12
	VMOV	R12, V30.D[0]
	VMOV	R12, V30.D[1]
	MOVD	ZR, R2
	MOVD	ZR, R3
	MOVD	ZR, R19
	MOVD	ZR, 136(R0)

r5loop:
	CMP	R6, R2
	BGE	r5done
	MOVD	(R1)(R2), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$45, R24, R24
r5hashed:
	// The step after a miss, 1 when it reaches the limit, and the prefetch
	// of the next position's row (ip + step <= limit: its load stays in src).
	SUB	R3, R2, R12
	LSR	$8, R12, R12
	ADD	$1, R12, R12
	SUB	R2, R6, R13
	CMP	R13, R12
	BLO	r5stepped
	MOVD	$1, R12
r5stepped:
	ADD	R2, R12, R22
	MOVD	(R1)(R22), R23
	LSL	$24, R23, R23
	MUL	R25, R23, R23
	LSR	$45, R23, R23
	LSRW	$8, R23, R12
	LSLW	$5, R12, R12
	ADD	R4, R12, R13
	PRFM	(R13), PLDL1KEEP
	ADD	R12<<1, R5, R13
	PRFM	(R13), PLDL1KEEP

	MOVD	R2, R20
	MOVD	$-1, R16
	MOVD	$4, R17 // any match beats it
	MOVD	$-1, R21
	// The last offset first: no row can lose it.
	CBZ	R19, r5nolast
	SUB	R19, R2, R12
	MOVWU	(R1)(R12), R13
	MOVWU	(R1)(R2), R14
	CMPW	R13, R14
	BNE	r5nolast
	MOVD	$4, R13
r5loml8:
	ADD	R2, R13, R14
	ADD	$8, R14, R15
	CMP	R7, R15
	BHI	r5loml1
	MOVD	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R15, R15
	CBNZ	R15, r5lomlx
	ADD	$8, R13
	B	r5loml8
r5lomlx:
	RBIT	R15, R15
	CLZ	R15, R15
	ADD	R15>>3, R13, R13
	B	r5lodone
r5loml1:
	ADD	R2, R13, R14
	CMP	R7, R14
	BHS	r5lodone
	MOVBU	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R15
	BNE	r5lodone
	ADD	$1, R13
	B	r5loml1
r5lodone:
	CMP	$5, R13
	BLT	r5nolast
	MOVD	R12, R16
	MOVD	R13, R17
r5nolast:
	// Nothing beats a match that reaches the end of the block.
	CMP	$256, R17
	BGE	r5searched
	ADD	R2, R17, R12
	CMP	R7, R12
	BGE	r5searched
	LSRW	$8, R24, R10
	LSLW	$5, R10, R10
	ANDW	$0xFF, R24, R13
	CMPW	$0, R13
	CSINCW	NE, R13, ZR, R13 // the tag, never 0
	ADD	R4, R10, R14
	MOVBU	(R14), R9
	ANDW	$31, R9, R9
	VLD1	(R14), [V0.B16, V1.B16]
	VDUP	R13, V2.B16
	VCMEQ	V2.B16, V0.B16, V0.B16
	VCMEQ	V2.B16, V1.B16, V1.B16
	VAND	V30.B16, V0.B16, V0.B16
	VAND	V30.B16, V1.B16, V1.B16
	VADDP	V1.B16, V0.B16, V0.B16
	VADDP	V0.B16, V0.B16, V0.B16
	VADDP	V0.B16, V0.B16, V0.B16
	VMOV	V0.S[0], R8
	ANDW	$0xFFFFFFFE, R8, R8 // slot 0 is the head
	RORW	R9, R8, R8
r5sloop:
	CBZW	R8, r5sdone
	RBIT	R8, R13
	CLZ	R13, R13
	ADD	R9, R13, R13
	AND	$31, R13, R13
	ADD	R10, R13, R13
	MOVHU	(R5)(R13<<1), R13
	SUB	$1, R8, R15
	AND	R15, R8, R8
	SUBW	R13, R2, R13
	ANDW	$0xFFFF, R13, R13 // the distance
	CMPW	R11, R13
	BLO	r5sloop
	SUB	R13, R2, R12 // the candidate
	ADD	R17, R12, R14
	SUB	$3, R14, R14
	MOVWU	(R1)(R14), R14
	ADD	R17, R2, R15
	SUB	$3, R15, R15
	MOVWU	(R1)(R15), R15
	CMPW	R14, R15
	BNE	r5sloop
	MOVWU	(R1)(R12), R14
	MOVWU	(R1)(R2), R15
	CMPW	R14, R15
	BNE	r5sloop
	MOVD	$4, R13
r5sml8:
	ADD	R2, R13, R14
	ADD	$8, R14, R15
	CMP	R7, R15
	BHI	r5sml1
	MOVD	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R15, R15
	CBNZ	R15, r5smlx
	ADD	$8, R13
	B	r5sml8
r5smlx:
	RBIT	R15, R15
	CLZ	R15, R15
	ADD	R15>>3, R13, R13
	B	r5smld
r5sml1:
	ADD	R2, R13, R14
	CMP	R7, R14
	BHS	r5smld
	MOVBU	(R1)(R14), R15
	ADD	R12, R13, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R15
	BNE	r5smld
	ADD	$1, R13
	B	r5sml1
r5smld:
	CMP	R17, R13
	BLE	r5sloop
	MOVD	R13, R17
	MOVD	R12, R16
	CMP	$256, R13
	BGE	r5sdone
	ADD	R2, R13, R14
	CMP	R7, R14
	BLT	r5sloop
r5sdone:
r5searched:
	LSRW	$8, R24, R12
	LSLW	$5, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$31, R14, R14
	CMPW	$0, R14
	MOVW	$31, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R2, (R5)(R14<<1)
	TBZ	$63, R16, r5match
	MOVD	R22, R2
	CMP	R6, R2
	BGE	r5done
	MOVD	R23, R24
	B	r5hashed

r5match:
r5back1:
	CMP	R3, R2
	BLE	r5back1done
	CBZ	R16, r5back1done
	SUB	$1, R2, R12
	MOVBU	(R1)(R12), R13
	SUB	$1, R16, R12
	MOVBU	(R1)(R12), R14
	CMPW	R13, R14
	BNE	r5back1done
	SUB	$1, R2, R2
	SUB	$1, R16, R16
	ADD	$1, R17, R17
	B	r5back1
r5back1done:
	// Lazy from the end: a candidate at the 5 bytes that end 3 past the
	// match, aligned with ip + 1 or ip + 2, takes over when it runs longer.
	CMP	$128, R17
	BGE	r5ended
	ADD	R2, R17, R12
	SUB	$2, R12, R12 // q
	CMP	R6, R12
	BGT	r5ended
	MOVD	R12, 168(R0)
	SUB	$4, R17, R13
	MOVD	R13, 176(R0)
	MOVD	$6, R13
	MOVD	R13, 184(R0)
	MOVD	ZR, 192(R0)
	MOVD	$-1, R13
	MOVD	R13, 152(R0)
	MOVD	(R1)(R12), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$45, R24, R24
	LSRW	$8, R24, R10
	LSLW	$5, R10, R10
	ANDW	$0xFF, R24, R13
	CMPW	$0, R13
	CSINCW	NE, R13, ZR, R13 // the tag, never 0
	ADD	R4, R10, R14
	MOVBU	(R14), R9
	ANDW	$31, R9, R9
	VLD1	(R14), [V0.B16, V1.B16]
	VDUP	R13, V2.B16
	VCMEQ	V2.B16, V0.B16, V0.B16
	VCMEQ	V2.B16, V1.B16, V1.B16
	VAND	V30.B16, V0.B16, V0.B16
	VAND	V30.B16, V1.B16, V1.B16
	VADDP	V1.B16, V0.B16, V0.B16
	VADDP	V0.B16, V0.B16, V0.B16
	VADDP	V0.B16, V0.B16, V0.B16
	VMOV	V0.S[0], R8
	ANDW	$0xFFFFFFFE, R8, R8 // slot 0 is the head
	RORW	R9, R8, R8
r5eloop:
	CBZW	R8, r5edone
	RBIT	R8, R13
	CLZ	R13, R13
	ADD	R9, R13, R13
	AND	$31, R13, R13
	ADD	R10, R13, R13
	MOVHU	(R5)(R13<<1), R13
	SUB	$1, R8, R15
	AND	R15, R8, R8
	MOVD	168(R0), R12
	SUBW	R13, R12, R13
	ANDW	$0xFFFF, R13, R13 // the distance
	CMPW	R11, R13
	BLO	r5eloop
	// One byte must exist before the aligned candidate.
	MOVD	176(R0), R14
	ADDW	R13, R14, R15
	CMPW	R12, R15
	BHS	r5eloop
	SUB	R13, R12, R13 // c
	MOVWU	(R1)(R13), R15
	MOVWU	(R1)(R12), R26
	CMPW	R15, R26
	BNE	r5eloop
	SUB	R14, R13, R26 // s2, aligned with ip + 2
	// matchReaches(ip + 2, s2, 0, span)
	MOVD	$0, R15
r5reach:
	CMP	R14, R15
	BHS	r5reached
	SUB	R2, R7, R12
	SUB	$2, R12, R12
	SUB	R15, R12, R12
	CMP	$8, R12
	BLO	r5reach1
	ADD	R2, R15, R12
	ADD	$2, R12, R12
	MOVD	(R1)(R12), R12
	ADD	R26, R15, R9
	MOVD	(R1)(R9), R9
	EOR	R9, R12, R12
	CBNZ	R12, r5reachx
	ADD	$8, R15, R15
	B	r5reach
r5reachx:
	RBIT	R12, R12
	CLZ	R12, R12
	ADD	R12>>3, R15, R15
	CMP	R14, R15
	BHS	r5reached
	B	r5erestore
r5reach1:
	CMP	R14, R15
	BHS	r5reached
	ADD	R2, R15, R12
	ADD	$2, R12, R12
	MOVBU	(R1)(R12), R12
	ADD	R26, R15, R9
	MOVBU	(R1)(R9), R9
	CMPW	R9, R12
	BNE	r5erestore
	ADD	$1, R15, R15
	B	r5reach1
r5reached:
	// one: the byte before s2 equals ip[1]; score = its length from q + 2*one.
	SUB	$1, R26, R12
	MOVBU	(R1)(R12), R12
	ADD	$1, R2, R9
	MOVBU	(R1)(R9), R9
	CMPW	R9, R12
	CSETW	EQ, R15 // one
	MOVD	168(R0), R12
	MOVD	$4, R14
	MOVD	R15, 160(R0)
r5eqml8:
	ADD	R12, R14, R9
	ADD	$8, R9, R15
	CMP	R7, R15
	BHI	r5eqml1
	MOVD	(R1)(R9), R15
	ADD	R13, R14, R9
	MOVD	(R1)(R9), R9
	EOR	R9, R15, R15
	CBNZ	R15, r5eqmlx
	ADD	$8, R14
	B	r5eqml8
r5eqmlx:
	RBIT	R15, R15
	CLZ	R15, R15
	ADD	R15>>3, R14, R14
	B	r5eqdone
r5eqml1:
	ADD	R12, R14, R9
	CMP	R7, R9
	BHS	r5eqdone
	MOVBU	(R1)(R9), R15
	ADD	R13, R14, R9
	MOVBU	(R1)(R9), R9
	CMPW	R9, R15
	BNE	r5eqdone
	ADD	$1, R14
	B	r5eqml1
r5eqdone:
	MOVD	160(R0), R15 // one
	ADD	R15<<1, R14, R14 // score
	MOVD	184(R0), R12
	CMP	R12, R14
	BLE	r5erestore
	MOVD	R14, 184(R0)
	MOVD	R15, 192(R0)
	SUB	R15, R26, R12
	MOVD	R12, 152(R0)
r5erestore:
	MOVD	168(R0), R12
	LSRW	$8, R24, R10
	LSLW	$5, R10, R10
	ADD	R4, R10, R9
	MOVBU	(R9), R9
	ANDW	$31, R9, R9
	B	r5eloop
r5edone:
	MOVD	152(R0), R12
	TBNZ	$63, R12, r5ended
	MOVD	R12, R16
	MOVD	192(R0), R13
	ADD	$2, R2, R2
	SUB	R13, R2, R2
	MOVD	176(R0), R17
	MOVD	184(R0), R14
	ADD	R14, R17, R17
	SUB	R13, R17, R17
r5back2:
	CMP	R3, R2
	BLE	r5back2done
	CBZ	R16, r5back2done
	SUB	$1, R2, R12
	MOVBU	(R1)(R12), R13
	SUB	$1, R16, R12
	MOVBU	(R1)(R12), R14
	CMPW	R13, R14
	BNE	r5back2done
	SUB	$1, R2, R2
	SUB	$1, R16, R16
	ADD	$1, R17, R17
	B	r5back2
r5back2done:
r5ended:

	// The sequence: literals, token, offset, extras.
	SUB	R16, R2, R19 // the offset, the next last offset
	SUB	R3, R2, R12
	ADD	R1, R3, R26 // source
	MOVD	104(R0), R15 // destination
	CMP	$16, R12
	BLO	r5lclt16
	MOVD	$0, R13
r5lcl16:
	ADD	R13, R26, R14
	LDP	(R14), (R8, R9)
	ADD	R13, R15, R14
	STP	(R8, R9), (R14)
	ADD	$16, R13, R13
	ADD	$16, R13, R14
	CMP	R12, R14
	BLS	r5lcl16
	ADD	R12, R26, R14
	SUB	$16, R14, R14
	LDP	(R14), (R8, R9)
	ADD	R12, R15, R14
	SUB	$16, R14, R14
	STP	(R8, R9), (R14)
	B	r5lcldone
r5lclt16:
	CMP	$8, R12
	BLO	r5lclt8
	MOVD	(R26), R8
	ADD	R12, R26, R14
	MOVD	-8(R14), R9
	MOVD	R8, (R15)
	ADD	R12, R15, R14
	MOVD	R9, -8(R14)
	B	r5lcldone
r5lclt8:
	CMP	$4, R12
	BLO	r5lclt4
	MOVWU	(R26), R8
	ADD	R12, R26, R14
	MOVWU	-4(R14), R9
	MOVW	R8, (R15)
	ADD	R12, R15, R14
	MOVW	R9, -4(R14)
	B	r5lcldone
r5lclt4:
	CBZ	R12, r5lcldone
	MOVBU	(R26), R8
	MOVB	R8, (R15)
	ADD	R12, R26, R14
	MOVBU	-1(R14), R8
	ADD	R12, R15, R14
	MOVB	R8, -1(R14)
	CMP	$3, R12
	BLO	r5lcldone
	MOVBU	1(R26), R8
	MOVB	R8, 1(R15)
r5lcldone:
	ADD	R12, R15, R15
	MOVD	R15, 104(R0)
	SUB	$5, R17, R13 // ml
	MOVD	$15, R14
	CMP	R14, R12
	CSEL	LO, R12, R14, R8
	CMP	R14, R13
	CSEL	LO, R13, R14, R9
	ORR	R8<<4, R9, R8
	MOVD	112(R0), R14
	MOVB	R8, (R14)
	ADD	$1, R14, R14
	MOVD	R14, 112(R0)
	SUB	$1, R19, R8
	MOVD	120(R0), R14
	MOVH	R8, (R14)
	ADD	$2, R14, R14
	MOVD	R14, 120(R0)
	MOVD	136(R0), R14
	CMP	R14, R8
	BLS	r5maxed
	MOVD	R8, 136(R0)
r5maxed:
	MOVD	128(R0), R14
	SUBS	$15, R12, R12
	BLO	r5exml
	CMP	$0x80, R12
	BHS	r5xlv2
	MOVB	R12, (R14)
	ADD	$1, R14
	B	r5xlvdone
r5xlv2:
	CMP	$0x4000, R12
	BHS	r5xlv3
	ANDW	$0x3F, R12, R15
	ORRW	$0x80, R15, R15
	MOVB	R15, (R14)
	LSRW	$6, R12, R15
	MOVB	R15, 1(R14)
	ADD	$2, R14
	B	r5xlvdone
r5xlv3:
	ANDW	$0x1F, R12, R15
	ORRW	$0xC0, R15, R15
	MOVB	R15, (R14)
	LSRW	$5, R12, R15
	MOVB	R15, 1(R14)
	LSRW	$13, R12, R15
	MOVB	R15, 2(R14)
	ADD	$3, R14
r5xlvdone:
r5exml:
	SUBS	$15, R13, R13
	BLO	r5exdone
	CMP	$0x80, R13
	BHS	r5xmv2
	MOVB	R13, (R14)
	ADD	$1, R14
	B	r5xmvdone
r5xmv2:
	CMP	$0x4000, R13
	BHS	r5xmv3
	ANDW	$0x3F, R13, R15
	ORRW	$0x80, R15, R15
	MOVB	R15, (R14)
	LSRW	$6, R13, R15
	MOVB	R15, 1(R14)
	ADD	$2, R14
	B	r5xmvdone
r5xmv3:
	ANDW	$0x1F, R13, R15
	ORRW	$0xC0, R15, R15
	MOVB	R15, (R14)
	LSRW	$5, R13, R15
	MOVB	R15, 1(R14)
	LSRW	$13, R13, R15
	MOVB	R15, 2(R14)
	ADD	$3, R14
r5xmvdone:
r5exdone:
	MOVD	R14, 128(R0)

	// Index the head and the tail of the match: later matches start there.
	ADD	R2, R17, R26 // end
	CMP	R6, R26
	BGT	r5advance
	ADD	$1, R2, R8
	CMP	R20, R8
	BEQ	r5tail
	CMP	R21, R8
	BEQ	r5tail
	MOVD	(R1)(R8), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$45, R24, R24
	LSRW	$8, R24, R12
	LSLW	$5, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$31, R14, R14
	CMPW	$0, R14
	MOVW	$31, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R8, (R5)(R14<<1)
r5tail:
	SUB	$2, R26, R8
	MOVD	(R1)(R8), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$45, R24, R24
	LSRW	$8, R24, R12
	LSLW	$5, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$31, R14, R14
	CMPW	$0, R14
	MOVW	$31, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R8, (R5)(R14<<1)
	SUB	$1, R26, R8
	MOVD	(R1)(R8), R24
	LSL	$24, R24, R24
	MUL	R25, R24, R24
	LSR	$45, R24, R24
	LSRW	$8, R24, R12
	LSLW	$5, R12, R12
	ADD	R4, R12, R13
	MOVBU	(R13), R14
	SUBW	$1, R14, R14
	ANDW	$31, R14, R14
	CMPW	$0, R14
	MOVW	$31, R15
	CSELW	EQ, R15, R14, R14
	MOVB	R14, (R13)
	ANDW	$0xFF, R24, R15
	CMPW	$0, R15
	CSINCW	NE, R15, ZR, R15
	MOVB	R15, (R13)(R14)
	ADD	R12, R14, R14
	MOVH	R8, (R5)(R14<<1)
r5advance:
	ADD	R17, R2, R2
	MOVD	R2, R3
	B	r5loop

r5done:
	MOVD	R3, 144(R0)
	RET

// Dual-hash parse of the SPL encoder, level 3: dualParse (compress_row.go),
// called through dualParseFast (compress_row_arm64.go), whose comment gives
// the proof of the accesses: one probe in a table hashed on 8 bytes and one
// in the table hashed on 5, no chain walk; the offset of the last match, the
// 8 bytes at ip + 1 and the 8 bytes that straddle the match end stand in
// for the chain.
//
// Registers: R0 st   R1 src   R2 ip   R3 anchor   R4 long   R5 short
//   R6 limit   R7 iend   R8 epochMark   R9 offsetMask   R10 minOffset
//   R24 R25 the hash multipliers   R16 ref (-1 none)   R17 match length
//   R19 last offset   R20 the 8 bytes at ip   R11 il   R12 is
//   R13-R15 R21-R23 R26 scratch

// func dualEncAsm(st *dualState)
TEXT ·dualEncAsm(SB), NOSPLIT, $0-8
	MOVD	st+0(FP), R0
	MOVD	0(R0), R1
	MOVD	8(R0), R7
	MOVD	16(R0), R6
	MOVD	24(R0), R4
	MOVD	32(R0), R5
	MOVD	40(R0), R8
	MOVD	48(R0), R9
	MOVD	56(R0), R10
	MOVD	$0x9E3779B97F4A7C15, R24
	MOVD	$0x2545F4914F6CDD1D, R25
	MOVD	ZR, R2
	MOVD	ZR, R3
	MOVD	ZR, R19
	MOVD	ZR, 96(R0)

dloop:
	CMP	R6, R2
	BGE	ddone
	MOVD	(R1)(R2), R20
	MUL	R24, R20, R13
	LSR	$50, R13, R13
	AND	$0xFFFFFFFFFF, R20, R14
	MUL	R25, R14, R14
	LSR	$49, R14, R14
	MOVWU	(R4)(R13<<2), R11
	MOVWU	(R5)(R14<<2), R12
	ORRW	R8, R2, R15
	MOVW	R15, (R4)(R13<<2)
	MOVW	R15, (R5)(R14<<2)
	EORW	R8, R11, R11
	CMPW	R9, R11
	CSELW	HI, ZR, R11, R11
	EORW	R8, R12, R12
	CMPW	R9, R12
	CSELW	HI, ZR, R12, R12
	MOVD	$-1, R16
	MOVD	ZR, R17
	// The 8-byte table.
	CBZW	R11, dnolong
	SUBW	R11, R2, R13
	CMPW	R10, R13
	BLO	dnolong
	LSRW	$16, R13, R13
	CBNZW	R13, dnolong
	MOVD	(R1)(R11), R13
	CMP	R20, R13
	BNE	dnolong
	MOVD	R11, R16
	MOVD	$8, R17
dlml8:
	ADD	R2, R17, R13
	ADD	$8, R13, R14
	CMP	R7, R14
	BHI	dlml1
	MOVD	(R1)(R13), R14
	ADD	R16, R17, R13
	MOVD	(R1)(R13), R13
	EOR	R13, R14, R14
	CBNZ	R14, dlmlx
	ADD	$8, R17
	B	dlml8
dlmlx:
	RBIT	R14, R14
	CLZ	R14, R14
	ADD	R14>>3, R17, R17
	B	dnolong
dlml1:
	ADD	R2, R17, R13
	CMP	R7, R13
	BHS	dnolong
	MOVBU	(R1)(R13), R14
	ADD	R16, R17, R13
	MOVBU	(R1)(R13), R13
	CMPW	R13, R14
	BNE	dnolong
	ADD	$1, R17
	B	dlml1
dnolong:
	// The last offset: no table can lose it, and on records it runs longest.
	CBZ	R19, dnorep
	SUB	R19, R2, R13
	CMPW	R11, R13
	BEQ	dnorep
	MOVD	(R1)(R13), R14
	CMP	R20, R14
	BNE	dnorep
	MOVD	$8, R15
drml8:
	ADD	R2, R15, R14
	ADD	$8, R14, R21
	CMP	R7, R21
	BHI	drml1
	MOVD	(R1)(R14), R21
	ADD	R13, R15, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R21, R21
	CBNZ	R21, drmlx
	ADD	$8, R15
	B	drml8
drmlx:
	RBIT	R21, R21
	CLZ	R21, R21
	ADD	R21>>3, R15, R15
	B	drdone
drml1:
	ADD	R2, R15, R14
	CMP	R7, R14
	BHS	drdone
	MOVBU	(R1)(R14), R21
	ADD	R13, R15, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R21
	BNE	drdone
	ADD	$1, R15
	B	drml1
drdone:
	CMP	R17, R15
	BLE	dnorep
	MOVD	R13, R16
	MOVD	R15, R17
dnorep:
	TBZ	$63, R16, dmatch
	// The 5-byte table, when nothing else matched.
	CBZW	R12, dmiss
	SUBW	R12, R2, R13
	CMPW	R10, R13
	BLO	dmiss
	LSRW	$16, R13, R13
	CBNZW	R13, dmiss
	MOVD	(R1)(R12), R13
	EOR	R20, R13, R13
	LSL	$24, R13, R13
	CBNZ	R13, dmiss
	MOVD	R12, R16
	MOVD	$5, R17
dsml8:
	ADD	R2, R17, R13
	ADD	$8, R13, R14
	CMP	R7, R14
	BHI	dsml1
	MOVD	(R1)(R13), R14
	ADD	R16, R17, R13
	MOVD	(R1)(R13), R13
	EOR	R13, R14, R14
	CBNZ	R14, dsmlx
	ADD	$8, R17
	B	dsml8
dsmlx:
	RBIT	R14, R14
	CLZ	R14, R14
	ADD	R14>>3, R17, R17
	B	dmatch
dsml1:
	ADD	R2, R17, R13
	CMP	R7, R13
	BHS	dmatch
	MOVBU	(R1)(R13), R14
	ADD	R16, R17, R13
	MOVBU	(R1)(R13), R13
	CMPW	R13, R14
	BNE	dmatch
	ADD	$1, R17
	B	dsml1

dmiss:
	SUB	R3, R2, R13
	LSR	$4, R13, R13
	ADD	$1, R13, R13
	SUB	R2, R6, R14
	CMP	R14, R13
	BLO	dstepped
	MOVD	$1, R13
dstepped:
	ADD	R13, R2, R2
	B	dloop

dmatch:
	// Lazy: 8 equal bytes at ip + 1 that run longer take over.
	CMP	$16, R17
	BGE	dlazied
	ADD	$1, R2, R21
	CMP	R6, R21
	BGE	dlazied
	MOVD	(R1)(R21), R22
	MUL	R24, R22, R13
	LSR	$50, R13, R13
	MOVWU	(R4)(R13<<2), R11
	EORW	R8, R11, R11
	CMPW	R9, R11
	CSELW	HI, ZR, R11, R11
	CBZW	R11, dlazied
	SUBW	R11, R21, R14
	CMPW	R10, R14
	BLO	dlazied
	LSRW	$16, R14, R14
	CBNZW	R14, dlazied
	MOVD	(R1)(R11), R14
	CMP	R22, R14
	BNE	dlazied
	MOVD	$8, R15
dnml8:
	ADD	R21, R15, R14
	ADD	$8, R14, R23
	CMP	R7, R23
	BHI	dnml1
	MOVD	(R1)(R14), R23
	ADD	R11, R15, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R23, R23
	CBNZ	R23, dnmlx
	ADD	$8, R15
	B	dnml8
dnmlx:
	RBIT	R23, R23
	CLZ	R23, R23
	ADD	R23>>3, R15, R15
	B	dndone
dnml1:
	ADD	R21, R15, R14
	CMP	R7, R14
	BHS	dndone
	MOVBU	(R1)(R14), R23
	ADD	R11, R15, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R23
	BNE	dndone
	ADD	$1, R15
	B	dnml1
dndone:
	CMP	R17, R15
	BLE	dlazied
	ORRW	R8, R21, R14
	MOVW	R14, (R4)(R13<<2)
	ADD	$1, R2, R2
	MOVD	R11, R16
	MOVD	R15, R17
dlazied:
	// End probe: the 8 bytes that straddle the match end name a candidate
	// that covers this match and runs past it.
	CMP	$64, R17
	BGE	dprobed
	ADD	R2, R17, R21
	SUB	$4, R21, R21 // qpos = ip + back
	CMP	R6, R21
	BGT	dprobed
	MOVD	(R1)(R21), R13
	MUL	R24, R13, R13
	LSR	$50, R13, R13
	MOVWU	(R4)(R13<<2), R11
	EORW	R8, R11, R11
	CMPW	R9, R11
	CSELW	HI, ZR, R11, R11
	SUB	$4, R17, R13 // back
	CMPW	R13, R11
	BLS	dprobed
	CBZW	R11, dprobed
	SUBW	R11, R21, R14
	CMPW	R10, R14
	BLO	dprobed
	LSRW	$16, R14, R14
	CBNZW	R14, dprobed
	SUB	R13, R11, R11 // cand
	CMP	R16, R11
	BEQ	dprobed
	MOVD	(R1)(R11), R14
	MOVD	(R1)(R2), R15
	CMP	R14, R15
	BNE	dprobed
	MOVD	$8, R15
deml8:
	ADD	R2, R15, R14
	ADD	$8, R14, R23
	CMP	R7, R23
	BHI	deml1
	MOVD	(R1)(R14), R23
	ADD	R11, R15, R14
	MOVD	(R1)(R14), R14
	EOR	R14, R23, R23
	CBNZ	R23, demlx
	ADD	$8, R15
	B	deml8
demlx:
	RBIT	R23, R23
	CLZ	R23, R23
	ADD	R23>>3, R15, R15
	B	dedone
deml1:
	ADD	R2, R15, R14
	CMP	R7, R14
	BHS	dedone
	MOVBU	(R1)(R14), R23
	ADD	R11, R15, R14
	MOVBU	(R1)(R14), R14
	CMPW	R14, R23
	BNE	dedone
	ADD	$1, R15
	B	deml1
dedone:
	CMP	R17, R15
	BLE	dprobed
	MOVD	R11, R16
	MOVD	R15, R17
dprobed:
dback:
	CMP	R3, R2
	BLE	dbackdone
	CBZ	R16, dbackdone
	SUB	$1, R2, R12
	MOVBU	(R1)(R12), R13
	SUB	$1, R16, R12
	MOVBU	(R1)(R12), R14
	CMPW	R13, R14
	BNE	dbackdone
	SUB	$1, R2, R2
	SUB	$1, R16, R16
	ADD	$1, R17, R17
	B	dback
dbackdone:

	// The sequence: literals, token, offset, extras.
	SUB	R16, R2, R19 // the offset, the next last offset
	SUB	R3, R2, R12
	ADD	R1, R3, R26 // source
	MOVD	64(R0), R15 // destination
	CMP	$16, R12
	BLO	dlclt16
	MOVD	$0, R13
dlcl16:
	ADD	R13, R26, R14
	LDP	(R14), (R21, R22)
	ADD	R13, R15, R14
	STP	(R21, R22), (R14)
	ADD	$16, R13, R13
	ADD	$16, R13, R14
	CMP	R12, R14
	BLS	dlcl16
	ADD	R12, R26, R14
	SUB	$16, R14, R14
	LDP	(R14), (R21, R22)
	ADD	R12, R15, R14
	SUB	$16, R14, R14
	STP	(R21, R22), (R14)
	B	dlcldone
dlclt16:
	CMP	$8, R12
	BLO	dlclt8
	MOVD	(R26), R21
	ADD	R12, R26, R14
	MOVD	-8(R14), R22
	MOVD	R21, (R15)
	ADD	R12, R15, R14
	MOVD	R22, -8(R14)
	B	dlcldone
dlclt8:
	CMP	$4, R12
	BLO	dlclt4
	MOVWU	(R26), R21
	ADD	R12, R26, R14
	MOVWU	-4(R14), R22
	MOVW	R21, (R15)
	ADD	R12, R15, R14
	MOVW	R22, -4(R14)
	B	dlcldone
dlclt4:
	CBZ	R12, dlcldone
	MOVBU	(R26), R21
	MOVB	R21, (R15)
	ADD	R12, R26, R14
	MOVBU	-1(R14), R21
	ADD	R12, R15, R14
	MOVB	R21, -1(R14)
	CMP	$3, R12
	BLO	dlcldone
	MOVBU	1(R26), R21
	MOVB	R21, 1(R15)
dlcldone:
	ADD	R12, R15, R15
	MOVD	R15, 64(R0)
	SUB	$5, R17, R13 // ml
	MOVD	$15, R14
	CMP	R14, R12
	CSEL	LO, R12, R14, R21
	CMP	R14, R13
	CSEL	LO, R13, R14, R22
	ORR	R21<<4, R22, R21
	MOVD	72(R0), R14
	MOVB	R21, (R14)
	ADD	$1, R14, R14
	MOVD	R14, 72(R0)
	SUB	$1, R19, R21
	MOVD	80(R0), R14
	MOVH	R21, (R14)
	ADD	$2, R14, R14
	MOVD	R14, 80(R0)
	MOVD	96(R0), R14
	CMP	R14, R21
	BLS	dmaxed
	MOVD	R21, 96(R0)
dmaxed:
	MOVD	88(R0), R14
	SUBS	$15, R12, R12
	BLO	dexml
	CMP	$0x80, R12
	BHS	dxlv2
	MOVB	R12, (R14)
	ADD	$1, R14
	B	dxlvdone
dxlv2:
	CMP	$0x4000, R12
	BHS	dxlv3
	ANDW	$0x3F, R12, R15
	ORRW	$0x80, R15, R15
	MOVB	R15, (R14)
	LSRW	$6, R12, R15
	MOVB	R15, 1(R14)
	ADD	$2, R14
	B	dxlvdone
dxlv3:
	ANDW	$0x1F, R12, R15
	ORRW	$0xC0, R15, R15
	MOVB	R15, (R14)
	LSRW	$5, R12, R15
	MOVB	R15, 1(R14)
	LSRW	$13, R12, R15
	MOVB	R15, 2(R14)
	ADD	$3, R14
dxlvdone:
dexml:
	SUBS	$15, R13, R13
	BLO	dexdone
	CMP	$0x80, R13
	BHS	dxmv2
	MOVB	R13, (R14)
	ADD	$1, R14
	B	dxmvdone
dxmv2:
	CMP	$0x4000, R13
	BHS	dxmv3
	ANDW	$0x3F, R13, R15
	ORRW	$0x80, R15, R15
	MOVB	R15, (R14)
	LSRW	$6, R13, R15
	MOVB	R15, 1(R14)
	ADD	$2, R14
	B	dxmvdone
dxmv3:
	ANDW	$0x1F, R13, R15
	ORRW	$0xC0, R15, R15
	MOVB	R15, (R14)
	LSRW	$5, R13, R15
	MOVB	R15, 1(R14)
	LSRW	$13, R13, R15
	MOVB	R15, 2(R14)
	ADD	$3, R14
dxmvdone:
dexdone:
	MOVD	R14, 88(R0)

	// Index the head and the tail of the match: without a chain, these are
	// the positions later matches start from.
	ADD	R2, R17, R26 // end
	CMP	R6, R26
	BGT	dadvance
	ADD	$1, R2, R21
	MOVD	(R1)(R21), R14
	MUL	R24, R14, R13
	LSR	$50, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R4)(R13<<2)
	MOVD	(R1)(R21), R14
	AND	$0xFFFFFFFFFF, R14, R13
	MUL	R25, R13, R13
	LSR	$49, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R5)(R13<<2)
	ADD	$2, R2, R21
	MOVD	(R1)(R21), R14
	MUL	R24, R14, R13
	LSR	$50, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R4)(R13<<2)
	SUB	$5, R26, R21
	MOVD	(R1)(R21), R14
	MUL	R24, R14, R13
	LSR	$50, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R4)(R13<<2)
	SUB	$3, R26, R21
	MOVD	(R1)(R21), R14
	MUL	R24, R14, R13
	LSR	$50, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R4)(R13<<2)
	SUB	$2, R26, R21
	MOVD	(R1)(R21), R14
	MUL	R24, R14, R13
	LSR	$50, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R4)(R13<<2)
	MOVD	(R1)(R21), R14
	AND	$0xFFFFFFFFFF, R14, R13
	MUL	R25, R13, R13
	LSR	$49, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R5)(R13<<2)
	SUB	$1, R26, R21
	MOVD	(R1)(R21), R14
	AND	$0xFFFFFFFFFF, R14, R13
	MUL	R25, R13, R13
	LSR	$49, R13, R13
	ORRW	R8, R21, R15
	MOVW	R15, (R5)(R13<<2)
dadvance:
	ADD	R17, R2, R2
	MOVD	R2, R3
	B	dloop

ddone:
	MOVD	R3, 104(R0)
	RET
