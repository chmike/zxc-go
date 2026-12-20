//go:build !purego

#include "textflag.h"

// Row parse of the SPL encoder, levels 4 and 5: rowParse (compress_row.go),
// called through rowParseFast (compress_row_amd64.go), whose comment gives
// the proof of the accesses. The tags of a row are compared 8 (level 4) or
// 32 at a time (level 5) with SSE2.
//
// Registers: R14 st   SI src   DI ip   R15 anchor   R8 tags   R9 rows
//   R10 ref (-1 none)   R11 match length   AX BX CX DX R12 R13 scratch
// Frame: the last offset, the positions searched and probed, the next
// position after a miss, the arguments and state of a row search, and the
// state of the lazy step from the match end.

// func rowEncAsm(st *rowState)
TEXT ·rowEncAsm(SB), NOSPLIT, $160-8
	MOVQ	st+0(FP), R14
	MOVQ	0(R14), SI
	MOVQ	24(R14), R8
	MOVQ	32(R14), R9
	XORL	DI, DI
	XORL	R15, R15
	MOVQ	$0, 0(SP)
	MOVQ	$0, 136(R14)

loop:
	CMPQ	DI, 16(R14)
	JGE	done
	MOVQ	(SI)(DI*1), AX
	SHLQ	$24, AX
	MOVQ	$0x2545F4914F6CDD1D, DX
	IMULQ	DX, AX
	MOVQ	56(R14), CX
	SHRQ	CX, AX
	MOVQ	AX, 80(SP)
hashed:
	// The step after a miss, 1 when it reaches the limit, and the prefetch
	// of the next position's row (ip + step < limit: its load stays in src).
	MOVQ	DI, AX
	SUBQ	R15, AX
	MOVQ	64(R14), CX
	SHRQ	CX, AX
	INCQ	AX
	MOVQ	16(R14), DX
	SUBQ	DI, DX
	CMPQ	AX, DX
	JB	stepped
	MOVL	$1, AX
stepped:
	ADDQ	DI, AX
	MOVQ	AX, 24(SP)
	MOVQ	AX, BX
	MOVQ	(SI)(BX*1), AX
	SHLQ	$24, AX
	MOVQ	$0x2545F4914F6CDD1D, DX
	IMULQ	DX, AX
	MOVQ	56(R14), CX
	SHRQ	CX, AX
	MOVQ	AX, 152(SP) // a miss reuses it
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	PREFETCHT0	(R8)(R12*1)
	PREFETCHT0	(R9)(R12*2)

	MOVQ	DI, 8(SP)
	MOVQ	$-1, R10
	MOVL	$4, R11 // any match beats it
	// The last offset first: no row can lose it.
	MOVQ	0(SP), R13
	TESTQ	R13, R13
	JZ	nolast
	MOVQ	DI, BX
	SUBQ	R13, BX
	MOVL	(SI)(BX*1), CX
	CMPL	CX, (SI)(DI*1)
	JNE	nolast
	MOVL	$4, CX
loml8:
	LEAQ	8(DI)(CX*1), DX
	CMPQ	DX, 8(R14)
	JHI	loml1
	LEAQ	(DI)(CX*1), DX
	MOVQ	(SI)(DX*1), R12
	LEAQ	(BX)(CX*1), DX
	XORQ	(SI)(DX*1), R12
	JNZ	lomlx
	ADDQ	$8, CX
	JMP	loml8
lomlx:
	BSFQ	R12, R12
	SHRQ	$3, R12
	ADDQ	R12, CX
	JMP	lodone
loml1:
	LEAQ	(DI)(CX*1), DX
	CMPQ	DX, 8(R14)
	JAE	lodone
	MOVBLZX	(SI)(DX*1), R12
	LEAQ	(BX)(CX*1), DX
	CMPB	R12, (SI)(DX*1)
	JNE	lodone
	INCQ	CX
	JMP	loml1
lodone:
	CMPQ	CX, $5
	JLT	nolast
	MOVQ	BX, R10
	MOVQ	CX, R11
nolast:
	// Nothing beats a match that reaches the end of the block.
	CMPQ	R11, 80(R14)
	JGE	searched
	LEAQ	(DI)(R11*1), CX
	CMPQ	CX, 8(R14)
	JGE	searched
	MOVQ	DI, BX
	MOVQ	R15, 144(SP)
	MOVQ	80(R14), CX
	MOVQ	CX, 48(SP)
	MOVQ	80(SP), AX
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVQ	R12, R15
	MOVBLZX	AL, R13
	MOVL	$1, CX
	TESTL	R13, R13
	CMOVLEQ	CX, R13 // the tag, never 0
	MOVQ	$0x0101010101010101, DX
	IMULQ	R13, DX
	MOVQ	DX, X2
	PUNPCKLQDQ	X2, X2
	MOVBLZX	(R8)(R12*1), CX
	ANDL	48(R14), CX
	CMPQ	40(R14), $3
	JNE	sm32
	MOVQ	(R8)(R12*1), X0
	PCMPEQB	X2, X0
	PMOVMSKB	X0, AX
	ANDL	$0xFE, AX
	RORB	CX, AX
	MOVBLZX	AX, AX
	MOVQ	CX, R8
	JMP	smdone
sm32:
	MOVOU	(R8)(R12*1), X0
	MOVOU	16(R8)(R12*1), X1
	PCMPEQB	X2, X0
	PCMPEQB	X2, X1
	PMOVMSKB	X0, AX
	PMOVMSKB	X1, DX
	SHLL	$16, DX
	ORL	DX, AX
	ANDL	$-2, AX
	RORL	CX, AX
	MOVQ	CX, R8
smdone:
sloop:
	TESTL	AX, AX
	JZ	sdone
	BSFL	AX, CX
	LEAL	-1(AX), DX
	ANDL	DX, AX
	ADDQ	R8, CX
	ANDQ	48(R14), CX
	ADDQ	R15, CX
	MOVWLZX	(R9)(CX*2), CX
	MOVL	BX, DX
	SUBL	CX, DX
	MOVWLZX	DX, DX // the distance
	CMPQ	DX, 72(R14)
	JB	snext
	MOVQ	BX, R13
	SUBQ	DX, R13 // the candidate
	LEAQ	-3(R13)(R11*1), CX
	MOVL	(SI)(CX*1), CX
	LEAQ	-3(BX)(R11*1), DX
	CMPL	CX, (SI)(DX*1)
	JNE	snext
	MOVL	(SI)(R13*1), CX
	CMPL	CX, (SI)(BX*1)
	JNE	snext
	MOVL	$4, CX
sml8:
	LEAQ	8(BX)(CX*1), DX
	CMPQ	DX, 8(R14)
	JHI	sml1
	LEAQ	(BX)(CX*1), DX
	MOVQ	(SI)(DX*1), R12
	LEAQ	(R13)(CX*1), DX
	XORQ	(SI)(DX*1), R12
	JNZ	smlx
	ADDQ	$8, CX
	JMP	sml8
smlx:
	BSFQ	R12, R12
	SHRQ	$3, R12
	ADDQ	R12, CX
	JMP	smld
sml1:
	LEAQ	(BX)(CX*1), DX
	CMPQ	DX, 8(R14)
	JAE	smld
	MOVBLZX	(SI)(DX*1), R12
	LEAQ	(R13)(CX*1), DX
	CMPB	R12, (SI)(DX*1)
	JNE	smld
	INCQ	CX
	JMP	sml1
smld:
	CMPQ	CX, R11
	JLE	snext
	MOVQ	CX, R11
	MOVQ	R13, R10
	CMPQ	CX, 48(SP)
	JGE	sdone
	ADDQ	BX, CX
	CMPQ	CX, 8(R14)
	JGE	sdone
snext:
	JMP	sloop
sdone:
	MOVQ	144(SP), R15
	MOVQ	24(R14), R8
searched:
	MOVQ	80(SP), AX
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVBLZX	(R8)(R12*1), CX
	DECL	CX
	ANDL	48(R14), CX
	JNZ	p0slot
	MOVL	48(R14), CX
p0slot:
	MOVB	CX, (R8)(R12*1)
	MOVBLZX	AL, DX
	MOVL	$1, R13
	TESTL	DX, DX
	CMOVLEQ	R13, DX
	LEAQ	(R12)(CX*1), R13
	MOVB	DX, (R8)(R13*1)
	MOVW	DI, (R9)(R13*2)
	TESTQ	R10, R10
	JNS	match
	MOVQ	24(SP), DI
	CMPQ	DI, 16(R14)
	JGE	done
	MOVQ	152(SP), AX
	MOVQ	AX, 80(SP)
	JMP	hashed

match:
	// Lazy at ip + 1, shortest matches only: a longer match there takes over.
	MOVQ	$-1, 16(SP)
	CMPQ	R11, 88(R14)
	JGE	lazied
	LEAQ	1(DI), BX
	CMPQ	BX, 16(R14)
	JGE	lazied
	MOVQ	BX, 16(SP)
	MOVQ	(SI)(BX*1), AX
	SHLQ	$24, AX
	MOVQ	$0x2545F4914F6CDD1D, DX
	IMULQ	DX, AX
	MOVQ	56(R14), CX
	SHRQ	CX, AX
	MOVQ	AX, 80(SP)
	MOVQ	R10, 128(SP)
	MOVQ	R11, 136(SP)
	MOVQ	$-1, R10
	LEAQ	1(DI), BX
	MOVQ	R15, 144(SP)
	MOVQ	$0x7FFFFFFFFFFFFFFF, CX
	MOVQ	CX, 48(SP)
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVQ	R12, R15
	MOVBLZX	AL, R13
	MOVL	$1, CX
	TESTL	R13, R13
	CMOVLEQ	CX, R13 // the tag, never 0
	MOVQ	$0x0101010101010101, DX
	IMULQ	R13, DX
	MOVQ	DX, X2
	PUNPCKLQDQ	X2, X2
	MOVBLZX	(R8)(R12*1), CX
	ANDL	48(R14), CX
	CMPQ	40(R14), $3
	JNE	nm32
	MOVQ	(R8)(R12*1), X0
	PCMPEQB	X2, X0
	PMOVMSKB	X0, AX
	ANDL	$0xFE, AX
	RORB	CX, AX
	MOVBLZX	AX, AX
	MOVQ	CX, R8
	JMP	nmdone
nm32:
	MOVOU	(R8)(R12*1), X0
	MOVOU	16(R8)(R12*1), X1
	PCMPEQB	X2, X0
	PCMPEQB	X2, X1
	PMOVMSKB	X0, AX
	PMOVMSKB	X1, DX
	SHLL	$16, DX
	ORL	DX, AX
	ANDL	$-2, AX
	RORL	CX, AX
	MOVQ	CX, R8
nmdone:
nloop:
	TESTL	AX, AX
	JZ	ndone
	BSFL	AX, CX
	LEAL	-1(AX), DX
	ANDL	DX, AX
	ADDQ	R8, CX
	ANDQ	48(R14), CX
	ADDQ	R15, CX
	MOVWLZX	(R9)(CX*2), CX
	MOVL	BX, DX
	SUBL	CX, DX
	MOVWLZX	DX, DX // the distance
	CMPQ	DX, 72(R14)
	JB	nnext
	MOVQ	BX, R13
	SUBQ	DX, R13 // the candidate
	LEAQ	-3(R13)(R11*1), CX
	MOVL	(SI)(CX*1), CX
	LEAQ	-3(BX)(R11*1), DX
	CMPL	CX, (SI)(DX*1)
	JNE	nnext
	MOVL	(SI)(R13*1), CX
	CMPL	CX, (SI)(BX*1)
	JNE	nnext
	MOVL	$4, CX
nml8:
	LEAQ	8(BX)(CX*1), DX
	CMPQ	DX, 8(R14)
	JHI	nml1
	LEAQ	(BX)(CX*1), DX
	MOVQ	(SI)(DX*1), R12
	LEAQ	(R13)(CX*1), DX
	XORQ	(SI)(DX*1), R12
	JNZ	nmlx
	ADDQ	$8, CX
	JMP	nml8
nmlx:
	BSFQ	R12, R12
	SHRQ	$3, R12
	ADDQ	R12, CX
	JMP	nmld
nml1:
	LEAQ	(BX)(CX*1), DX
	CMPQ	DX, 8(R14)
	JAE	nmld
	MOVBLZX	(SI)(DX*1), R12
	LEAQ	(R13)(CX*1), DX
	CMPB	R12, (SI)(DX*1)
	JNE	nmld
	INCQ	CX
	JMP	nml1
nmld:
	CMPQ	CX, R11
	JLE	nnext
	MOVQ	CX, R11
	MOVQ	R13, R10
	CMPQ	CX, 48(SP)
	JGE	ndone
	ADDQ	BX, CX
	CMPQ	CX, 8(R14)
	JGE	ndone
nnext:
	JMP	nloop
ndone:
	MOVQ	144(SP), R15
	MOVQ	24(R14), R8
	MOVQ	80(SP), AX
	MOVQ	16(SP), BX
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVBLZX	(R8)(R12*1), CX
	DECL	CX
	ANDL	48(R14), CX
	JNZ	p1slot
	MOVL	48(R14), CX
p1slot:
	MOVB	CX, (R8)(R12*1)
	MOVBLZX	AL, DX
	MOVL	$1, R13
	TESTL	DX, DX
	CMOVLEQ	R13, DX
	LEAQ	(R12)(CX*1), R13
	MOVB	DX, (R8)(R13*1)
	MOVW	BX, (R9)(R13*2)
	TESTQ	R10, R10
	JS	lazyrestore
	INCQ	DI
	JMP	lazied
lazyrestore:
	MOVQ	128(SP), R10
	MOVQ	136(SP), R11
lazied:
back1:
	CMPQ	DI, R15
	JLE	back1done
	TESTQ	R10, R10
	JZ	back1done
	MOVBLZX	-1(SI)(DI*1), AX
	CMPB	AX, -1(SI)(R10*1)
	JNE	back1done
	DECQ	DI
	DECQ	R10
	INCQ	R11
	JMP	back1
back1done:

	// Lazy from the end: a candidate at the 5 bytes that end 3 past the
	// match, aligned with ip + 1 or ip + 2, takes over when it runs longer.
	CMPQ	R11, 96(R14)
	JGE	ended
	LEAQ	-2(DI)(R11*1), BX // q
	CMPQ	BX, 16(R14)
	JGT	ended
	MOVQ	BX, 112(SP)
	LEAQ	-4(R11), CX
	MOVQ	CX, 120(SP)
	MOVQ	$6, 88(SP)
	MOVQ	$0, 96(SP)
	MOVQ	$-1, 104(SP)
	MOVQ	R15, 144(SP)
	MOVQ	(SI)(BX*1), AX
	SHLQ	$24, AX
	MOVQ	$0x2545F4914F6CDD1D, DX
	IMULQ	DX, AX
	MOVQ	56(R14), CX
	SHRQ	CX, AX
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVQ	R12, R15
	MOVBLZX	AL, R13
	MOVL	$1, CX
	TESTL	R13, R13
	CMOVLEQ	CX, R13 // the tag, never 0
	MOVQ	$0x0101010101010101, DX
	IMULQ	R13, DX
	MOVQ	DX, X2
	PUNPCKLQDQ	X2, X2
	MOVBLZX	(R8)(R12*1), CX
	ANDL	48(R14), CX
	CMPQ	40(R14), $3
	JNE	em32
	MOVQ	(R8)(R12*1), X0
	PCMPEQB	X2, X0
	PMOVMSKB	X0, AX
	ANDL	$0xFE, AX
	RORB	CX, AX
	MOVBLZX	AX, AX
	MOVQ	CX, R8
	JMP	emdone
em32:
	MOVOU	(R8)(R12*1), X0
	MOVOU	16(R8)(R12*1), X1
	PCMPEQB	X2, X0
	PCMPEQB	X2, X1
	PMOVMSKB	X0, AX
	PMOVMSKB	X1, DX
	SHLL	$16, DX
	ORL	DX, AX
	ANDL	$-2, AX
	RORL	CX, AX
	MOVQ	CX, R8
emdone:
eloop:
	TESTL	AX, AX
	JZ	edone
	BSFL	AX, CX
	LEAL	-1(AX), DX
	ANDL	DX, AX
	MOVL	AX, 56(SP)
	ADDQ	R8, CX
	ANDQ	48(R14), CX
	ADDQ	R15, CX
	MOVWLZX	(R9)(CX*2), CX
	MOVL	112(SP), DX
	SUBL	CX, DX
	MOVWLZX	DX, DX // the distance
	CMPQ	DX, 72(R14)
	JB	enext
	// One byte must exist before the aligned candidate.
	MOVL	DX, CX
	ADDL	120(SP), CX
	CMPL	CX, 112(SP)
	JAE	enext
	MOVQ	112(SP), R13
	SUBQ	DX, R13 // c
	MOVL	(SI)(R13*1), CX
	MOVQ	112(SP), BX
	CMPL	CX, (SI)(BX*1)
	JNE	enext
	MOVQ	R13, BX
	SUBQ	120(SP), BX // s2, aligned with ip + 2
	// matchReaches(ip + 2, s2, 0, span)
	XORL	CX, CX
ereach:
	CMPQ	CX, 120(SP)
	JAE	ereached
	MOVQ	8(R14), DX
	SUBQ	DI, DX
	SUBQ	$2, DX
	SUBQ	CX, DX
	CMPQ	DX, $8
	JB	ereach1
	LEAQ	2(DI)(CX*1), DX
	MOVQ	(SI)(DX*1), DX
	LEAQ	(BX)(CX*1), R12
	XORQ	(SI)(R12*1), DX
	JNZ	ereachx
	ADDQ	$8, CX
	JMP	ereach
ereachx:
	BSFQ	DX, DX
	SHRQ	$3, DX
	ADDQ	DX, CX
	CMPQ	CX, 120(SP)
	JAE	ereached
	JMP	enext
ereach1:
	CMPQ	CX, 120(SP)
	JAE	ereached
	LEAQ	2(DI)(CX*1), DX
	MOVBLZX	(SI)(DX*1), DX
	LEAQ	(BX)(CX*1), R12
	CMPB	DX, (SI)(R12*1)
	JNE	enext
	INCQ	CX
	JMP	ereach1
ereached:
	// one: the byte before s2 equals ip[1]; score = its length from q + 2*one.
	XORL	DX, DX
	MOVBLZX	-1(SI)(BX*1), CX
	CMPB	CX, 1(SI)(DI*1)
	SETEQ	DX
	MOVQ	DX, 128(SP) // one
	MOVQ	BX, 136(SP) // s2
	MOVQ	112(SP), BX
	MOVL	$4, CX
eqml8:
	LEAQ	8(BX)(CX*1), DX
	CMPQ	DX, 8(R14)
	JHI	eqml1
	LEAQ	(BX)(CX*1), DX
	MOVQ	(SI)(DX*1), R12
	LEAQ	(R13)(CX*1), DX
	XORQ	(SI)(DX*1), R12
	JNZ	eqmlx
	ADDQ	$8, CX
	JMP	eqml8
eqmlx:
	BSFQ	R12, R12
	SHRQ	$3, R12
	ADDQ	R12, CX
	JMP	eqdone
eqml1:
	LEAQ	(BX)(CX*1), DX
	CMPQ	DX, 8(R14)
	JAE	eqdone
	MOVBLZX	(SI)(DX*1), R12
	LEAQ	(R13)(CX*1), DX
	CMPB	R12, (SI)(DX*1)
	JNE	eqdone
	INCQ	CX
	JMP	eqml1
eqdone:
	MOVQ	128(SP), DX
	LEAQ	(CX)(DX*2), CX // score
	CMPQ	CX, 88(SP)
	JLE	enext
	MOVQ	CX, 88(SP)
	MOVQ	DX, 96(SP)
	MOVQ	136(SP), CX
	SUBQ	DX, CX
	MOVQ	CX, 104(SP)
enext:
	MOVL	56(SP), AX
	JMP	eloop
edone:
	MOVQ	144(SP), R15
	MOVQ	24(R14), R8
	MOVQ	104(SP), CX
	TESTQ	CX, CX
	JS	ended
	MOVQ	CX, R10
	MOVQ	96(SP), DX
	ADDQ	$2, DI
	SUBQ	DX, DI
	MOVQ	120(SP), R11
	ADDQ	88(SP), R11
	SUBQ	DX, R11
back2:
	CMPQ	DI, R15
	JLE	back2done
	TESTQ	R10, R10
	JZ	back2done
	MOVBLZX	-1(SI)(DI*1), AX
	CMPB	AX, -1(SI)(R10*1)
	JNE	back2done
	DECQ	DI
	DECQ	R10
	INCQ	R11
	JMP	back2
back2done:
ended:

	// The sequence: literals, token, offset, extras.
	MOVQ	DI, AX
	SUBQ	R10, AX // offset
	MOVQ	AX, 0(SP)
	MOVQ	DI, CX
	SUBQ	R15, CX // literal length
	LEAQ	(SI)(R15*1), AX
	MOVQ	104(R14), DX
	CMPQ	CX, $16
	JB	lclt16
	XORL	BX, BX
lcl16:
	MOVOU	(AX)(BX*1), X0
	MOVOU	X0, (DX)(BX*1)
	ADDQ	$16, BX
	LEAQ	16(BX), R12
	CMPQ	R12, CX
	JBE	lcl16
	MOVOU	-16(AX)(CX*1), X0
	MOVOU	X0, -16(DX)(CX*1)
	JMP	lcldone
lclt16:
	CMPQ	CX, $8
	JB	lclt8
	MOVQ	(AX), BX
	MOVQ	-8(AX)(CX*1), R12
	MOVQ	BX, (DX)
	MOVQ	R12, -8(DX)(CX*1)
	JMP	lcldone
lclt8:
	CMPQ	CX, $4
	JB	lclt4
	MOVL	(AX), BX
	MOVL	-4(AX)(CX*1), R12
	MOVL	BX, (DX)
	MOVL	R12, -4(DX)(CX*1)
	JMP	lcldone
lclt4:
	TESTQ	CX, CX
	JZ	lcldone
	MOVB	(AX), BX
	MOVB	BX, (DX)
	MOVB	-1(AX)(CX*1), BX
	MOVB	BX, -1(DX)(CX*1)
	CMPQ	CX, $3
	JB	lcldone
	MOVB	1(AX), BX
	MOVB	BX, 1(DX)
lcldone:
	ADDQ	CX, DX
	MOVQ	DX, 104(R14)
	LEAQ	-5(R11), BX // ml
	MOVL	$15, DX
	MOVQ	CX, R12
	CMPQ	R12, DX
	CMOVQCC	DX, R12
	SHLQ	$4, R12
	MOVQ	BX, R13
	CMPQ	R13, DX
	CMOVQCC	DX, R13
	ORQ	R13, R12
	MOVQ	112(R14), DX
	MOVB	R12, (DX)
	INCQ	DX
	MOVQ	DX, 112(R14)
	MOVQ	0(SP), AX
	DECQ	AX
	MOVQ	120(R14), DX
	MOVW	AX, (DX)
	ADDQ	$2, DX
	MOVQ	DX, 120(R14)
	CMPQ	AX, 136(R14)
	JBE	maxed
	MOVQ	AX, 136(R14)
maxed:
	MOVQ	128(R14), DX
	SUBQ	$15, CX
	JB	exml
	CMPQ	CX, $0x80
	JAE	xlv2
	MOVB	CX, (DX)
	INCQ	DX
	JMP	xlvdone
xlv2:
	CMPQ	CX, $0x4000
	JAE	xlv3
	MOVL	CX, AX
	ANDL	$0x3F, AX
	ORL	$0x80, AX
	MOVB	AX, (DX)
	MOVL	CX, AX
	SHRL	$6, AX
	MOVB	AX, 1(DX)
	ADDQ	$2, DX
	JMP	xlvdone
xlv3:
	MOVL	CX, AX
	ANDL	$0x1F, AX
	ORL	$0xC0, AX
	MOVB	AX, (DX)
	MOVL	CX, AX
	SHRL	$5, AX
	MOVB	AX, 1(DX)
	MOVL	CX, AX
	SHRL	$13, AX
	MOVB	AX, 2(DX)
	ADDQ	$3, DX
xlvdone:
exml:
	SUBQ	$15, BX
	JB	exdone
	CMPQ	BX, $0x80
	JAE	xmv2
	MOVB	BX, (DX)
	INCQ	DX
	JMP	xmvdone
xmv2:
	CMPQ	BX, $0x4000
	JAE	xmv3
	MOVL	BX, AX
	ANDL	$0x3F, AX
	ORL	$0x80, AX
	MOVB	AX, (DX)
	MOVL	BX, AX
	SHRL	$6, AX
	MOVB	AX, 1(DX)
	ADDQ	$2, DX
	JMP	xmvdone
xmv3:
	MOVL	BX, AX
	ANDL	$0x1F, AX
	ORL	$0xC0, AX
	MOVB	AX, (DX)
	MOVL	BX, AX
	SHRL	$5, AX
	MOVB	AX, 1(DX)
	MOVL	BX, AX
	SHRL	$13, AX
	MOVB	AX, 2(DX)
	ADDQ	$3, DX
xmvdone:
exdone:
	MOVQ	DX, 128(R14)

	// Index the head and the tail of the match: later matches start there.
	LEAQ	(DI)(R11*1), BX // end
	CMPQ	BX, 16(R14)
	JGT	advance
	LEAQ	1(DI), BX
	CMPQ	BX, 8(SP)
	JEQ	tail
	CMPQ	BX, 16(SP)
	JEQ	tail
	MOVQ	(SI)(BX*1), AX
	SHLQ	$24, AX
	MOVQ	$0x2545F4914F6CDD1D, DX
	IMULQ	DX, AX
	MOVQ	56(R14), CX
	SHRQ	CX, AX
	LEAQ	1(DI), BX
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVBLZX	(R8)(R12*1), CX
	DECL	CX
	ANDL	48(R14), CX
	JNZ	p2slot
	MOVL	48(R14), CX
p2slot:
	MOVB	CX, (R8)(R12*1)
	MOVBLZX	AL, DX
	MOVL	$1, R13
	TESTL	DX, DX
	CMOVLEQ	R13, DX
	LEAQ	(R12)(CX*1), R13
	MOVB	DX, (R8)(R13*1)
	MOVW	BX, (R9)(R13*2)
tail:
	LEAQ	-2(DI)(R11*1), BX
	MOVQ	(SI)(BX*1), AX
	SHLQ	$24, AX
	MOVQ	$0x2545F4914F6CDD1D, DX
	IMULQ	DX, AX
	MOVQ	56(R14), CX
	SHRQ	CX, AX
	LEAQ	-2(DI)(R11*1), BX
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVBLZX	(R8)(R12*1), CX
	DECL	CX
	ANDL	48(R14), CX
	JNZ	p3slot
	MOVL	48(R14), CX
p3slot:
	MOVB	CX, (R8)(R12*1)
	MOVBLZX	AL, DX
	MOVL	$1, R13
	TESTL	DX, DX
	CMOVLEQ	R13, DX
	LEAQ	(R12)(CX*1), R13
	MOVB	DX, (R8)(R13*1)
	MOVW	BX, (R9)(R13*2)
	LEAQ	-1(DI)(R11*1), BX
	MOVQ	(SI)(BX*1), AX
	SHLQ	$24, AX
	MOVQ	$0x2545F4914F6CDD1D, DX
	IMULQ	DX, AX
	MOVQ	56(R14), CX
	SHRQ	CX, AX
	LEAQ	-1(DI)(R11*1), BX
	MOVL	AX, R12
	SHRL	$8, R12
	MOVQ	40(R14), CX
	SHLL	CX, R12
	MOVBLZX	(R8)(R12*1), CX
	DECL	CX
	ANDL	48(R14), CX
	JNZ	p4slot
	MOVL	48(R14), CX
p4slot:
	MOVB	CX, (R8)(R12*1)
	MOVBLZX	AL, DX
	MOVL	$1, R13
	TESTL	DX, DX
	CMOVLEQ	R13, DX
	LEAQ	(R12)(CX*1), R13
	MOVB	DX, (R8)(R13*1)
	MOVW	BX, (R9)(R13*2)
advance:
	ADDQ	R11, DI
	MOVQ	DI, R15
	JMP	loop

done:
	MOVQ	R15, 144(R14)
	RET

// Dual-hash parse of the SPL encoder, level 3: dualParse (compress_row.go),
// called through dualParseFast (compress_row_amd64.go), whose comment gives
// the proof of the accesses: one probe in a table hashed on 8 bytes and one
// in the table hashed on 5, no chain walk; the offset of the last match, the
// 8 bytes at ip + 1 and the 8 bytes that straddle the match end stand in
// for the chain.
//
// Registers: R14 st   SI src   DI ip   R15 anchor   R8 long   R9 short
//   R10 ref (-1 none)   R11 match length   R12 il   R13 is
//   AX BX CX DX scratch
// Frame: the last offset, v, a scratch slot.

// func dualEncAsm(st *dualState)
TEXT ·dualEncAsm(SB), NOSPLIT, $24-8
	MOVQ	st+0(FP), R14
	MOVQ	0(R14), SI
	MOVQ	24(R14), R8
	MOVQ	32(R14), R9
	XORL	DI, DI
	XORL	R15, R15
	MOVQ	$0, 0(SP)
	MOVQ	$0, 96(R14)

dloop:
	CMPQ	DI, 16(R14)
	JGE	ddone
	MOVQ	(SI)(DI*1), AX
	MOVQ	AX, 8(SP)
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	MOVQ	$0xFFFFFFFFFF, DX
	ANDQ	AX, DX
	MOVQ	$0x2545F4914F6CDD1D, CX
	IMULQ	CX, DX
	SHRQ	$49, DX
	MOVL	(R8)(BX*4), R12
	MOVL	(R9)(DX*4), R13
	MOVL	DI, AX
	ORL	40(R14), AX
	MOVL	AX, (R8)(BX*4)
	MOVL	AX, (R9)(DX*4)
	XORL	40(R14), R12
	CMPL	R12, 48(R14)
	MOVL	$0, CX
	CMOVLHI	CX, R12
	XORL	40(R14), R13
	CMPL	R13, 48(R14)
	MOVL	$0, CX
	CMOVLHI	CX, R13
	MOVQ	$-1, R10
	XORL	R11, R11
	// The 8-byte table.
	TESTL	R12, R12
	JZ	dnolong
	MOVL	DI, AX
	SUBL	R12, AX
	CMPL	AX, 56(R14)
	JB	dnolong
	CMPL	AX, $65535
	JA	dnolong
	MOVQ	(SI)(R12*1), AX
	CMPQ	AX, 8(SP)
	JNE	dnolong
	MOVQ	R12, R10
	MOVL	$8, R11
dlml8:
	LEAQ	8(DI)(R11*1), AX
	CMPQ	AX, 8(R14)
	JHI	dlml1
	LEAQ	(DI)(R11*1), AX
	MOVQ	(SI)(AX*1), BX
	LEAQ	(R10)(R11*1), AX
	XORQ	(SI)(AX*1), BX
	JNZ	dlmlx
	ADDQ	$8, R11
	JMP	dlml8
dlmlx:
	BSFQ	BX, BX
	SHRQ	$3, BX
	ADDQ	BX, R11
	JMP	dnolong
dlml1:
	LEAQ	(DI)(R11*1), AX
	CMPQ	AX, 8(R14)
	JAE	dnolong
	MOVBLZX	(SI)(AX*1), BX
	LEAQ	(R10)(R11*1), AX
	CMPB	BX, (SI)(AX*1)
	JNE	dnolong
	INCQ	R11
	JMP	dlml1
dnolong:
	// The last offset: no table can lose it, and on records it runs longest.
	MOVQ	0(SP), BX
	TESTQ	BX, BX
	JZ	dnorep
	NEGQ	BX
	ADDQ	DI, BX // ip - lastOff
	CMPL	BX, R12
	JEQ	dnorep
	MOVQ	(SI)(BX*1), AX
	CMPQ	AX, 8(SP)
	JNE	dnorep
	MOVL	$8, CX
drml8:
	LEAQ	8(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	drml1
	LEAQ	(DI)(CX*1), AX
	MOVQ	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	XORQ	(SI)(AX*1), DX
	JNZ	drmlx
	ADDQ	$8, CX
	JMP	drml8
drmlx:
	BSFQ	DX, DX
	SHRQ	$3, DX
	ADDQ	DX, CX
	JMP	drdone
drml1:
	LEAQ	(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	drdone
	MOVBLZX	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	CMPB	DX, (SI)(AX*1)
	JNE	drdone
	INCQ	CX
	JMP	drml1
drdone:
	CMPQ	CX, R11
	JLE	dnorep
	MOVQ	BX, R10
	MOVQ	CX, R11
dnorep:
	TESTQ	R10, R10
	JNS	dmatch
	// The 5-byte table, when nothing else matched.
	TESTL	R13, R13
	JZ	dmiss
	MOVL	DI, AX
	SUBL	R13, AX
	CMPL	AX, 56(R14)
	JB	dmiss
	CMPL	AX, $65535
	JA	dmiss
	MOVQ	(SI)(R13*1), AX
	XORQ	8(SP), AX
	SHLQ	$24, AX
	JNZ	dmiss
	MOVQ	R13, R10
	MOVL	$5, R11
dsml8:
	LEAQ	8(DI)(R11*1), AX
	CMPQ	AX, 8(R14)
	JHI	dsml1
	LEAQ	(DI)(R11*1), AX
	MOVQ	(SI)(AX*1), BX
	LEAQ	(R10)(R11*1), AX
	XORQ	(SI)(AX*1), BX
	JNZ	dsmlx
	ADDQ	$8, R11
	JMP	dsml8
dsmlx:
	BSFQ	BX, BX
	SHRQ	$3, BX
	ADDQ	BX, R11
	JMP	dmatch
dsml1:
	LEAQ	(DI)(R11*1), AX
	CMPQ	AX, 8(R14)
	JAE	dmatch
	MOVBLZX	(SI)(AX*1), BX
	LEAQ	(R10)(R11*1), AX
	CMPB	BX, (SI)(AX*1)
	JNE	dmatch
	INCQ	R11
	JMP	dsml1

dmiss:
	MOVQ	DI, AX
	SUBQ	R15, AX
	SHRQ	$4, AX
	INCQ	AX
	MOVQ	16(R14), DX
	SUBQ	DI, DX
	CMPQ	AX, DX
	JB	dstepped
	MOVL	$1, AX
dstepped:
	ADDQ	AX, DI
	JMP	dloop

dmatch:
	// Lazy: 8 equal bytes at ip + 1 that run longer take over.
	CMPQ	R11, $16
	JGE	dlazied
	LEAQ	1(DI), DX
	CMPQ	DX, 16(R14)
	JGE	dlazied
	MOVQ	(SI)(DX*1), AX
	MOVQ	AX, 16(SP)
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	MOVL	(R8)(BX*4), R12
	XORL	40(R14), R12
	CMPL	R12, 48(R14)
	MOVL	$0, CX
	CMOVLHI	CX, R12
	TESTL	R12, R12
	JZ	dlazied
	MOVL	DX, AX
	SUBL	R12, AX
	CMPL	AX, 56(R14)
	JB	dlazied
	CMPL	AX, $65535
	JA	dlazied
	MOVQ	(SI)(R12*1), AX
	CMPQ	AX, 16(SP)
	JNE	dlazied
	MOVL	$8, CX
dnml8:
	LEAQ	8(DX)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	dnml1
	LEAQ	(DX)(CX*1), AX
	MOVQ	(SI)(AX*1), R13
	LEAQ	(R12)(CX*1), AX
	XORQ	(SI)(AX*1), R13
	JNZ	dnmlx
	ADDQ	$8, CX
	JMP	dnml8
dnmlx:
	BSFQ	R13, R13
	SHRQ	$3, R13
	ADDQ	R13, CX
	JMP	dndone
dnml1:
	LEAQ	(DX)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	dndone
	MOVBLZX	(SI)(AX*1), R13
	LEAQ	(R12)(CX*1), AX
	CMPB	R13, (SI)(AX*1)
	JNE	dndone
	INCQ	CX
	JMP	dnml1
dndone:
	CMPQ	CX, R11
	JLE	dlazied
	LEAQ	1(DI), DX
	ORL	40(R14), DX
	MOVL	DX, (R8)(BX*4)
	INCQ	DI
	MOVQ	R12, R10
	MOVQ	CX, R11
dlazied:
	// End probe: the 8 bytes that straddle the match end name a candidate
	// that covers this match and runs past it.
	CMPQ	R11, $64
	JGE	dprobed
	LEAQ	-4(DI)(R11*1), DX // qpos = ip + back
	CMPQ	DX, 16(R14)
	JGT	dprobed
	MOVQ	(SI)(DX*1), AX
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	MOVL	(R8)(BX*4), R12
	XORL	40(R14), R12
	CMPL	R12, 48(R14)
	MOVL	$0, CX
	CMOVLHI	CX, R12
	LEAQ	-4(R11), BX // back
	CMPL	R12, BX
	JBE	dprobed
	TESTL	R12, R12
	JZ	dprobed
	MOVL	DX, AX
	SUBL	R12, AX
	CMPL	AX, 56(R14)
	JB	dprobed
	CMPL	AX, $65535
	JA	dprobed
	SUBQ	BX, R12 // cand
	CMPQ	R12, R10
	JEQ	dprobed
	MOVQ	(SI)(R12*1), AX
	CMPQ	AX, (SI)(DI*1)
	JNE	dprobed
	MOVL	$8, CX
deml8:
	LEAQ	8(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	deml1
	LEAQ	(DI)(CX*1), AX
	MOVQ	(SI)(AX*1), R13
	LEAQ	(R12)(CX*1), AX
	XORQ	(SI)(AX*1), R13
	JNZ	demlx
	ADDQ	$8, CX
	JMP	deml8
demlx:
	BSFQ	R13, R13
	SHRQ	$3, R13
	ADDQ	R13, CX
	JMP	dedone
deml1:
	LEAQ	(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	dedone
	MOVBLZX	(SI)(AX*1), R13
	LEAQ	(R12)(CX*1), AX
	CMPB	R13, (SI)(AX*1)
	JNE	dedone
	INCQ	CX
	JMP	deml1
dedone:
	CMPQ	CX, R11
	JLE	dprobed
	MOVQ	R12, R10
	MOVQ	CX, R11
dprobed:
dback:
	CMPQ	DI, R15
	JLE	dbackdone
	TESTQ	R10, R10
	JZ	dbackdone
	MOVBLZX	-1(SI)(DI*1), AX
	CMPB	AX, -1(SI)(R10*1)
	JNE	dbackdone
	DECQ	DI
	DECQ	R10
	INCQ	R11
	JMP	dback
dbackdone:

	// The sequence: literals, token, offset, extras.
	MOVQ	DI, AX
	SUBQ	R10, AX
	MOVQ	AX, 0(SP)
	MOVQ	DI, CX
	SUBQ	R15, CX // literal length
	LEAQ	(SI)(R15*1), AX
	MOVQ	64(R14), DX
	CMPQ	CX, $16
	JB	dlclt16
	XORL	BX, BX
dlcl16:
	MOVOU	(AX)(BX*1), X0
	MOVOU	X0, (DX)(BX*1)
	ADDQ	$16, BX
	LEAQ	16(BX), R12
	CMPQ	R12, CX
	JBE	dlcl16
	MOVOU	-16(AX)(CX*1), X0
	MOVOU	X0, -16(DX)(CX*1)
	JMP	dlcldone
dlclt16:
	CMPQ	CX, $8
	JB	dlclt8
	MOVQ	(AX), BX
	MOVQ	-8(AX)(CX*1), R12
	MOVQ	BX, (DX)
	MOVQ	R12, -8(DX)(CX*1)
	JMP	dlcldone
dlclt8:
	CMPQ	CX, $4
	JB	dlclt4
	MOVL	(AX), BX
	MOVL	-4(AX)(CX*1), R12
	MOVL	BX, (DX)
	MOVL	R12, -4(DX)(CX*1)
	JMP	dlcldone
dlclt4:
	TESTQ	CX, CX
	JZ	dlcldone
	MOVB	(AX), BX
	MOVB	BX, (DX)
	MOVB	-1(AX)(CX*1), BX
	MOVB	BX, -1(DX)(CX*1)
	CMPQ	CX, $3
	JB	dlcldone
	MOVB	1(AX), BX
	MOVB	BX, 1(DX)
dlcldone:
	ADDQ	CX, DX
	MOVQ	DX, 64(R14)
	LEAQ	-5(R11), BX // ml
	MOVL	$15, DX
	MOVQ	CX, R12
	CMPQ	R12, DX
	CMOVQCC	DX, R12
	SHLQ	$4, R12
	MOVQ	BX, R13
	CMPQ	R13, DX
	CMOVQCC	DX, R13
	ORQ	R13, R12
	MOVQ	72(R14), DX
	MOVB	R12, (DX)
	INCQ	DX
	MOVQ	DX, 72(R14)
	MOVQ	0(SP), AX
	DECQ	AX
	MOVQ	80(R14), DX
	MOVW	AX, (DX)
	ADDQ	$2, DX
	MOVQ	DX, 80(R14)
	CMPQ	AX, 96(R14)
	JBE	dmaxed
	MOVQ	AX, 96(R14)
dmaxed:
	MOVQ	88(R14), DX
	SUBQ	$15, CX
	JB	dexml
	CMPQ	CX, $0x80
	JAE	dxlv2
	MOVB	CX, (DX)
	INCQ	DX
	JMP	dxlvdone
dxlv2:
	CMPQ	CX, $0x4000
	JAE	dxlv3
	MOVL	CX, AX
	ANDL	$0x3F, AX
	ORL	$0x80, AX
	MOVB	AX, (DX)
	MOVL	CX, AX
	SHRL	$6, AX
	MOVB	AX, 1(DX)
	ADDQ	$2, DX
	JMP	dxlvdone
dxlv3:
	MOVL	CX, AX
	ANDL	$0x1F, AX
	ORL	$0xC0, AX
	MOVB	AX, (DX)
	MOVL	CX, AX
	SHRL	$5, AX
	MOVB	AX, 1(DX)
	MOVL	CX, AX
	SHRL	$13, AX
	MOVB	AX, 2(DX)
	ADDQ	$3, DX
dxlvdone:
dexml:
	SUBQ	$15, BX
	JB	dexdone
	CMPQ	BX, $0x80
	JAE	dxmv2
	MOVB	BX, (DX)
	INCQ	DX
	JMP	dxmvdone
dxmv2:
	CMPQ	BX, $0x4000
	JAE	dxmv3
	MOVL	BX, AX
	ANDL	$0x3F, AX
	ORL	$0x80, AX
	MOVB	AX, (DX)
	MOVL	BX, AX
	SHRL	$6, AX
	MOVB	AX, 1(DX)
	ADDQ	$2, DX
	JMP	dxmvdone
dxmv3:
	MOVL	BX, AX
	ANDL	$0x1F, AX
	ORL	$0xC0, AX
	MOVB	AX, (DX)
	MOVL	BX, AX
	SHRL	$5, AX
	MOVB	AX, 1(DX)
	MOVL	BX, AX
	SHRL	$13, AX
	MOVB	AX, 2(DX)
	ADDQ	$3, DX
dxmvdone:
dexdone:
	MOVQ	DX, 88(R14)

	// Index the head and the tail of the match: without a chain, these are
	// the positions later matches start from.
	LEAQ	(DI)(R11*1), R12 // end
	CMPQ	R12, 16(R14)
	JGT	dadvance
	LEAQ	1(DI), DX
	MOVQ	(SI)(DX*1), AX
	MOVQ	AX, R13
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	ORL	40(R14), DX
	MOVL	DX, (R8)(BX*4)
	MOVQ	$0xFFFFFFFFFF, BX
	ANDQ	R13, BX
	MOVQ	$0x2545F4914F6CDD1D, CX
	IMULQ	CX, BX
	SHRQ	$49, BX
	MOVL	DX, (R9)(BX*4)
	LEAQ	2(DI), DX
	MOVQ	(SI)(DX*1), AX
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	ORL	40(R14), DX
	MOVL	DX, (R8)(BX*4)
	LEAQ	-5(R12), DX
	MOVQ	(SI)(DX*1), AX
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	ORL	40(R14), DX
	MOVL	DX, (R8)(BX*4)
	LEAQ	-3(R12), DX
	MOVQ	(SI)(DX*1), AX
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	ORL	40(R14), DX
	MOVL	DX, (R8)(BX*4)
	LEAQ	-2(R12), DX
	MOVQ	(SI)(DX*1), AX
	MOVQ	AX, R13
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	SHRQ	$50, BX
	ORL	40(R14), DX
	MOVL	DX, (R8)(BX*4)
	MOVQ	$0xFFFFFFFFFF, BX
	ANDQ	R13, BX
	MOVQ	$0x2545F4914F6CDD1D, CX
	IMULQ	CX, BX
	SHRQ	$49, BX
	MOVL	DX, (R9)(BX*4)
	LEAQ	-1(R12), DX
	MOVQ	(SI)(DX*1), AX
	MOVQ	$0xFFFFFFFFFF, BX
	ANDQ	AX, BX
	MOVQ	$0x2545F4914F6CDD1D, CX
	IMULQ	CX, BX
	SHRQ	$49, BX
	ORL	40(R14), DX
	MOVL	DX, (R9)(BX*4)
dadvance:
	ADDQ	R11, DI
	MOVQ	DI, R15
	JMP	dloop

ddone:
	MOVQ	R15, 104(R14)
	RET
