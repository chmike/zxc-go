//go:build !purego

#include "textflag.h"

// Match search of the optimal parser, levels 6 and 7: optFindMatch
// (compress_opt.go) for one position, called through optFind
// (compress_opt_amd64.go), whose comment gives the proof of the accesses.
//
// Registers: R14 st   SI src   DI ip   R8 the 4 bytes at ip
//   R10 best ref (-1 none)   R11 best length   R12 R13 chain candidates
//   R9 a chain base   AX BX CX DX R15 scratch
// Frame: the attempts of the 5-byte and 8-byte walks, the stored tag, the
// candidates, the budget and stop length of a walk.

// func optFindAsm(st *optFindState)
TEXT ·optFindAsm(SB), NOSPLIT, $72-8
	MOVQ	st+0(FP), R14
	MOVQ	0(R14), SI
	MOVQ	128(R14), DI
	MOVQ	(SI)(DI*1), AX
	MOVL	AX, R8

	// The 5-byte chain: hash, tag, head and link.
	MOVQ	$0xFFFFFFFFFF, BX
	ANDQ	AX, BX
	MOVQ	$0x2545F4914F6CDD1D, CX
	IMULQ	CX, BX
	SHRQ	$49, BX
	MOVQ	24(R14), R9
	MOVBLZX	(R9)(BX*1), CX
	MOVQ	CX, 16(SP)
	MOVL	R8, CX
	SHRL	$16, CX
	XORL	R8, CX // the tag
	MOVB	CX, (R9)(BX*1)
	CMPB	CX, 16(SP)
	SETNE	CX
	MOVBLZX	CX, CX
	MOVQ	CX, 16(SP) // 1: another tag
	MOVQ	16(R14), R9
	MOVL	(R9)(BX*4), R12
	MOVL	DI, CX
	ORL	40(R14), CX
	MOVL	CX, (R9)(BX*4)
	XORL	40(R14), R12
	XORL	CX, CX
	CMPL	R12, 48(R14)
	CMOVLHI	CX, R12 // idx5
	MOVL	DI, DX
	SUBL	R12, DX
	CMPL	DX, $65536
	CMOVLCC	CX, DX
	TESTL	R12, R12
	CMOVLEQ	CX, DX
	MOVQ	32(R14), R9
	MOVL	DI, BX
	ANDL	$0xFFFF, BX
	MOVW	DX, (R9)(BX*2)

	// The 8-byte chain, fed here: nearly every search needs its head.
	MOVQ	$0x9E3779B97F4A7C15, BX
	IMULQ	AX, BX
	MOVQ	96(R14), CX
	SHRQ	CX, BX
	MOVQ	56(R14), R9
	MOVL	(R9)(BX*4), R13
	MOVL	DI, CX
	ORL	88(R14), CX
	MOVL	CX, (R9)(BX*4)
	XORL	88(R14), R13
	XORL	CX, CX
	CMPL	R13, 48(R14)
	CMOVLHI	CX, R13 // idx8
	MOVL	DI, DX
	SUBL	R13, DX
	CMPL	DX, $65536
	CMOVLCC	CX, DX
	TESTL	R13, R13
	CMOVLEQ	CX, DX
	MOVQ	72(R14), R9
	MOVL	DI, BX
	ANDL	$0xFFFF, BX
	MOVW	DX, (R9)(BX*2)

	MOVQ	$-1, R10
	MOVL	$4, R11

	// The previous offset first.
	MOVQ	136(R14), BX
	TESTQ	BX, BX
	JZ	norep
	CMPQ	BX, DI
	JHI	norep
	NEGQ	BX
	ADDQ	DI, BX
	MOVL	(SI)(BX*1), CX
	CMPL	CX, R8
	JNE	norep
	MOVL	$4, CX
rpml8:
	LEAQ	8(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	rpml1
	LEAQ	(DI)(CX*1), AX
	MOVQ	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	XORQ	(SI)(AX*1), DX
	JNZ	rpmlx
	ADDQ	$8, CX
	JMP	rpml8
rpmlx:
	BSFQ	DX, DX
	SHRQ	$3, DX
	ADDQ	DX, CX
	JMP	rpdone
rpml1:
	LEAQ	(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	rpdone
	MOVBLZX	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	CMPB	DX, (SI)(AX*1)
	JNE	rpdone
	INCQ	CX
	JMP	rpml1
rpdone:
	MOVQ	BX, R10
	MOVQ	CX, R11
	CMPQ	CX, 120(R14)
	JGE	done
	ADDQ	DI, CX
	CMPQ	CX, 8(R14)
	JGE	done
norep:
	// A match of 32 bytes or more goes on with the 32-byte chain alone.
	CMPQ	R11, $32
	JLT	short
	LEAQ	32(DI), CX
	CMPQ	CX, 8(R14)
	JGT	short
	MOVQ	112(R14), AX
	SHRQ	$1, AX
	MOVQ	AX, 0(SP)
	MOVQ	R13, 32(SP)
	MOVQ	R12, 24(SP)
	// insert(1, ip): the pending positions of the 32-byte chain, from
	// max(next, ip - 65535), and the predecessor of ip into R12.
	MOVQ	104(R14), AX
	MOVL	(AX), R13 // q
	MOVL	DI, CX
	SUBL	R13, CX
	CMPL	CX, $65535
	JBE	l2from
	LEAL	-65535(DI), R13
l2from:
	XORL	R12, R12
l2loop:
	CMPL	R13, DI
	JA	l2done
	MOVQ	8(SI)(R13*1), AX
	ROLQ	$23, AX
	XORQ	(SI)(R13*1), AX
	MOVQ	$0x2545F4914F6CDD1D, CX
	IMULQ	CX, AX
	MOVQ	24(SI)(R13*1), BX
	ROLQ	$23, BX
	XORQ	16(SI)(R13*1), BX
	MOVQ	$0x9E3779B97F4A7C15, CX
	IMULQ	CX, BX
	MOVQ	BX, DX
	SHRQ	$32, DX
	XORQ	DX, AX
	SHLQ	$7, BX
	XORQ	BX, AX
	MOVQ	96(R14), CX
	SHRQ	CX, AX // h
	MOVQ	64(R14), R9
	MOVL	(R9)(AX*4), R12
	MOVL	R13, CX
	ORL	88(R14), CX
	MOVL	CX, (R9)(AX*4)
	XORL	88(R14), R12
	XORL	CX, CX
	CMPL	R12, 48(R14)
	CMOVLHI	CX, R12 // prev
	MOVL	R13, DX
	SUBL	R12, DX
	CMPL	DX, $65536
	CMOVLCC	CX, DX
	TESTL	R12, R12
	CMOVLEQ	CX, DX
	MOVQ	80(R14), R9
	MOVL	R13, BX
	ANDL	$0xFFFF, BX
	MOVW	DX, (R9)(BX*2)
	INCL	R13
	JMP	l2loop
l2done:
	MOVQ	104(R14), AX
	LEAL	1(DI), CX
	MOVL	CX, (AX)
	MOVQ	80(R14), R9
w2loop:
	TESTL	R12, R12
	JZ	w2zero
	MOVL	DI, AX
	SUBL	R12, AX
	CMPL	AX, $65535
	JA	w2zero
	MOVQ	0(SP), AX
	DECQ	0(SP)
	TESTQ	AX, AX
	JLE	done
	MOVL	R12, BX // ref
	MOVL	R12, CX
	ANDL	$0xFFFF, CX
	MOVWLZX	(R9)(CX*2), CX // delta
	MOVL	R12, DX
	SUBL	CX, DX // next
	XORL	AX, AX
	TESTL	CX, CX
	CMOVLEQ	AX, DX
	CMPL	CX, R12
	CMOVLCC	AX, DX
	MOVL	DX, R12
	LEAQ	-3(DX)(R11*1), CX
	PREFETCHT0	(SI)(CX*1) // the next candidate's gate
	LEAQ	-3(BX)(R11*1), CX
	MOVL	(SI)(CX*1), CX
	LEAQ	-3(DI)(R11*1), DX
	CMPL	CX, (SI)(DX*1)
	JNE	w2loop
	MOVL	(SI)(BX*1), CX
	CMPL	CX, R8
	JNE	w2loop
	MOVL	$4, CX
w2ml8:
	LEAQ	8(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	w2ml1
	LEAQ	(DI)(CX*1), AX
	MOVQ	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	XORQ	(SI)(AX*1), DX
	JNZ	w2mlx
	ADDQ	$8, CX
	JMP	w2ml8
w2mlx:
	BSFQ	DX, DX
	SHRQ	$3, DX
	ADDQ	DX, CX
	JMP	w2mld
w2ml1:
	LEAQ	(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	w2mld
	MOVBLZX	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	CMPB	DX, (SI)(AX*1)
	JNE	w2mld
	INCQ	CX
	JMP	w2ml1
w2mld:
	CMPQ	CX, R11
	JLE	w2loop
	MOVQ	CX, R11
	MOVQ	BX, R10
	CMPQ	CX, 120(R14)
	JGE	done
	ADDQ	DI, CX
	CMPQ	CX, 8(R14)
	JGE	done
	JMP	w2loop
w2zero:
	XORL	R12, R12
	JMP	done

short:
	MOVQ	112(R14), AX
	MOVQ	AX, 0(SP)
	MOVQ	AX, 8(SP)
	CMPQ	R11, $8
	JGE	long8half
	TESTL	R12, R12
	JZ	done
	CMPQ	16(SP), $0
	JEQ	sametag
	MOVQ	32(R14), R9
	MOVL	R12, CX
	ANDL	$0xFFFF, CX
	MOVWLZX	(R9)(CX*2), CX
	SUBL	CX, R12
	TESTL	CX, CX
	JNZ	tagged
	XORL	R12, R12
tagged:
	DECQ	0(SP)
sametag:
	MOVQ	$8, 48(SP)
	MOVQ	$8, 56(SP)
	MOVQ	32(R14), R9
w5aloop:
	TESTL	R12, R12
	JZ	w5azero
	MOVL	DI, AX
	SUBL	R12, AX
	CMPL	AX, $65535
	JA	w5azero
	MOVQ	48(SP), AX
	DECQ	48(SP)
	TESTQ	AX, AX
	JLE	w5adone
	MOVL	R12, BX // ref
	MOVL	R12, CX
	ANDL	$0xFFFF, CX
	MOVWLZX	(R9)(CX*2), CX // delta
	MOVL	R12, DX
	SUBL	CX, DX // next
	XORL	AX, AX
	TESTL	CX, CX
	CMOVLEQ	AX, DX
	CMPL	CX, R12
	CMOVLCC	AX, DX
	MOVL	DX, R12
	LEAQ	-3(DX)(R11*1), CX
	PREFETCHT0	(SI)(CX*1) // the next candidate's gate
	LEAQ	-3(BX)(R11*1), CX
	MOVL	(SI)(CX*1), CX
	LEAQ	-3(DI)(R11*1), DX
	CMPL	CX, (SI)(DX*1)
	JNE	w5aloop
	MOVL	(SI)(BX*1), CX
	CMPL	CX, R8
	JNE	w5aloop
	MOVL	$4, CX
w5aml8:
	LEAQ	8(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	w5aml1
	LEAQ	(DI)(CX*1), AX
	MOVQ	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	XORQ	(SI)(AX*1), DX
	JNZ	w5amlx
	ADDQ	$8, CX
	JMP	w5aml8
w5amlx:
	BSFQ	DX, DX
	SHRQ	$3, DX
	ADDQ	DX, CX
	JMP	w5amld
w5aml1:
	LEAQ	(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	w5amld
	MOVBLZX	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	CMPB	DX, (SI)(AX*1)
	JNE	w5amld
	INCQ	CX
	JMP	w5aml1
w5amld:
	CMPQ	CX, R11
	JLE	w5aloop
	MOVQ	CX, R11
	MOVQ	BX, R10
	CMPQ	CX, 56(SP)
	JGE	w5adone
	ADDQ	DI, CX
	CMPQ	CX, 8(R14)
	JGE	w5adone
	JMP	w5aloop
w5azero:
	XORL	R12, R12
	JMP	w5adone
w5adone:
	MOVQ	48(SP), AX
	XORL	CX, CX
	TESTQ	AX, AX
	CMOVQLT	CX, AX
	SUBQ	$8, AX
	ADDQ	AX, 0(SP) // attempts5 -= 8 - max(budget, 0)
	LEAQ	(DI)(R11*1), CX
	CMPQ	CX, 8(R14)
	JGE	done
	CMPQ	R11, $8
	JGE	walk8
	TESTL	R12, R12
	JZ	done
	JMP	walk8
long8half:
	MOVQ	112(R14), AX
	SHRQ	$1, AX
	MOVQ	AX, 8(SP)
walk8:
	MOVQ	R12, 24(SP)
	MOVQ	72(R14), R9
w8loop:
	TESTL	R13, R13
	JZ	w8zero
	MOVL	DI, AX
	SUBL	R13, AX
	CMPL	AX, $65535
	JA	w8zero
	MOVQ	8(SP), AX
	DECQ	8(SP)
	TESTQ	AX, AX
	JLE	w8done
	MOVL	R13, BX // ref
	MOVL	R13, CX
	ANDL	$0xFFFF, CX
	MOVWLZX	(R9)(CX*2), CX // delta
	MOVL	R13, DX
	SUBL	CX, DX // next
	XORL	AX, AX
	TESTL	CX, CX
	CMOVLEQ	AX, DX
	CMPL	CX, R13
	CMOVLCC	AX, DX
	MOVL	DX, R13
	LEAQ	-3(DX)(R11*1), CX
	PREFETCHT0	(SI)(CX*1) // the next candidate's gate
	LEAQ	-3(BX)(R11*1), CX
	MOVL	(SI)(CX*1), CX
	LEAQ	-3(DI)(R11*1), DX
	CMPL	CX, (SI)(DX*1)
	JNE	w8loop
	MOVL	(SI)(BX*1), CX
	CMPL	CX, R8
	JNE	w8loop
	MOVL	$4, CX
w8ml8:
	LEAQ	8(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	w8ml1
	LEAQ	(DI)(CX*1), AX
	MOVQ	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	XORQ	(SI)(AX*1), DX
	JNZ	w8mlx
	ADDQ	$8, CX
	JMP	w8ml8
w8mlx:
	BSFQ	DX, DX
	SHRQ	$3, DX
	ADDQ	DX, CX
	JMP	w8mld
w8ml1:
	LEAQ	(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	w8mld
	MOVBLZX	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	CMPB	DX, (SI)(AX*1)
	JNE	w8mld
	INCQ	CX
	JMP	w8ml1
w8mld:
	CMPQ	CX, R11
	JLE	w8loop
	MOVQ	CX, R11
	MOVQ	BX, R10
	CMPQ	CX, 120(R14)
	JGE	w8done
	ADDQ	DI, CX
	CMPQ	CX, 8(R14)
	JGE	w8done
	JMP	w8loop
w8zero:
	XORL	R13, R13
	JMP	w8done
w8done:
	CMPQ	R11, $8
	JGE	done
	MOVQ	$7, 56(SP)
	TESTL	R13, R13
	JZ	stopset
	MOVQ	120(R14), AX
	MOVQ	AX, 56(SP)
stopset:
	CMPQ	R11, 56(SP)
	JGE	done
	MOVQ	24(SP), R12
	TESTL	R12, R12
	JZ	done
	MOVQ	32(R14), R9
w5bloop:
	TESTL	R12, R12
	JZ	w5bzero
	MOVL	DI, AX
	SUBL	R12, AX
	CMPL	AX, $65535
	JA	w5bzero
	MOVQ	0(SP), AX
	DECQ	0(SP)
	TESTQ	AX, AX
	JLE	done
	MOVL	R12, BX // ref
	MOVL	R12, CX
	ANDL	$0xFFFF, CX
	MOVWLZX	(R9)(CX*2), CX // delta
	MOVL	R12, DX
	SUBL	CX, DX // next
	XORL	AX, AX
	TESTL	CX, CX
	CMOVLEQ	AX, DX
	CMPL	CX, R12
	CMOVLCC	AX, DX
	MOVL	DX, R12
	LEAQ	-3(DX)(R11*1), CX
	PREFETCHT0	(SI)(CX*1) // the next candidate's gate
	LEAQ	-3(BX)(R11*1), CX
	MOVL	(SI)(CX*1), CX
	LEAQ	-3(DI)(R11*1), DX
	CMPL	CX, (SI)(DX*1)
	JNE	w5bloop
	MOVL	(SI)(BX*1), CX
	CMPL	CX, R8
	JNE	w5bloop
	MOVL	$4, CX
w5bml8:
	LEAQ	8(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JHI	w5bml1
	LEAQ	(DI)(CX*1), AX
	MOVQ	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	XORQ	(SI)(AX*1), DX
	JNZ	w5bmlx
	ADDQ	$8, CX
	JMP	w5bml8
w5bmlx:
	BSFQ	DX, DX
	SHRQ	$3, DX
	ADDQ	DX, CX
	JMP	w5bmld
w5bml1:
	LEAQ	(DI)(CX*1), AX
	CMPQ	AX, 8(R14)
	JAE	w5bmld
	MOVBLZX	(SI)(AX*1), DX
	LEAQ	(BX)(CX*1), AX
	CMPB	DX, (SI)(AX*1)
	JNE	w5bmld
	INCQ	CX
	JMP	w5bml1
w5bmld:
	CMPQ	CX, R11
	JLE	w5bloop
	MOVQ	CX, R11
	MOVQ	BX, R10
	CMPQ	CX, 56(SP)
	JGE	done
	ADDQ	DI, CX
	CMPQ	CX, 8(R14)
	JGE	done
	JMP	w5bloop
w5bzero:
	XORL	R12, R12
	JMP	done

done:
	MOVQ	R10, 144(R14)
	MOVQ	R11, 152(R14)
	RET
