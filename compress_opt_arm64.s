//go:build !purego

#include "textflag.h"

// Optimal parser of levels 6 and 7: the dynamic program of optimalDP with
// optFindMatch inline (compress_opt.go), set up by newOptFind
// (compress_opt_asm.go), whose comment gives the proof of the accesses.
// Positions are window positions ip; dp, parentLen and parentOff are
// addressed through values biased by -start, so that entry ip - start is
// at ip. A rejected candidate takes one branch, back to its loop head.
//
// Registers, the whole function: R0 st   R1 src   R2 ip   R7 iend
//   R4 head   R5 tags   R6 chain   R8 epochMark   R25 offsetMask
//   R24 sufficient
// search: R3 the 4 bytes at ip   R10 best ref (-1 none)   R11 best length
//   R12 idx5   R13 idx8   R19 R20 the attempts of the 5-byte and 8-byte
//   walks   R21 another tag   R22 the budget of the short walk
//   R23 a stop length   R9 a chain base   R14-R17 R26 scratch
// F0 F1: the hash multipliers 0x2545F4914F6CDD1D and 0x9E3779B97F4A7C15
// relaxation: R15 dp   R12 parentLen   R13 parentOff   R19 offset - 1
//   R20 dp[ip]   R23 lMax   R16 L   R17 lMax + 1   R21 range end
//   R14 range bound   R26 cost   R9 R22 scratch
// In st: the DP arrays, litCost, limit, skipUntil, lastOff, prevP, prevLen.

// func optDPAsm(st *optFindState)
TEXT ·optDPAsm(SB), NOSPLIT, $0-8
	MOVD	st+0(FP), R0
	MOVD	0(R0), R1
	MOVD	8(R0), R7
	MOVD	16(R0), R4
	MOVD	24(R0), R5
	MOVD	32(R0), R6
	MOVD	40(R0), R8
	MOVD	48(R0), R25
	MOVD	120(R0), R24
	MOVD	128(R0), R2
	// The hash multipliers, at hand in F0 and F1.
	MOVD	$0x2545F4914F6CDD1D, R16
	FMOVD	R16, F0
	MOVD	$0x9E3779B97F4A7C15, R16
	FMOVD	R16, F1

oloop:
	MOVD	192(R0), R14
	CMP	R14, R2
	BGE	otail
	MOVD	160(R0), R15
	MOVWU	(R15)(R2<<2), R16
	CMNW	$1, R16
	BEQ	onext
	// The literal: dp[ip+1] = dp[ip] + litCost when lower.
	ADD	$1, R2, R17
	MOVWU	184(R0), R26
	ADDW	R26, R16, R26
	MOVWU	(R15)(R17<<2), R14
	CMPW	R14, R26
	BHS	olit
	MOVW	R26, (R15)(R17<<2)
	MOVD	168(R0), R14
	MOVH	ZR, (R14)(R17<<1)
olit:
	MOVD	200(R0), R14
	CMP	R14, R2
	BLT	onext

	MOVD	(R1)(R2), R14
	MOVWU	R14, R3

	// The 5-byte chain: hash, tag, head and link.
	AND	$0xFFFFFFFFFF, R14, R15
	FMOVD	F0, R16
	MUL	R16, R15, R15
	LSR	$49, R15, R15
	MOVBU	(R5)(R15), R21
	EORW	R3>>16, R3, R16
	ANDW	$0xFF, R16, R16 // the tag
	MOVB	R16, (R5)(R15)
	CMPW	R21, R16
	CSETW	NE, R21 // 1: another tag
	MOVWU	(R4)(R15<<2), R12
	ORRW	R8, R2, R16
	MOVW	R16, (R4)(R15<<2)
	EORW	R8, R12, R12
	CMPW	R25, R12
	CSELW	HI, ZR, R12, R12 // idx5
	SUBW	R12, R2, R16
	TSTW	$0xFFFF0000, R16
	CCMPW	EQ, R12, $0, $4
	CSELW	EQ, ZR, R16, R16
	ANDW	$0xFFFF, R2, R17
	MOVH	R16, (R6)(R17<<1)

	// The 8-byte chain, fed here: nearly every search needs its head.
	FMOVD	F1, R15
	MUL	R14, R15, R15
	MOVD	96(R0), R16
	LSR	R16, R15, R15
	MOVD	56(R0), R16
	MOVWU	(R16)(R15<<2), R13
	MOVD	88(R0), R17
	ORRW	R17, R2, R26
	MOVW	R26, (R16)(R15<<2)
	EORW	R17, R13, R13
	CMPW	R25, R13
	CSELW	HI, ZR, R13, R13 // idx8
	MOVD	72(R0), R9
	SUBW	R13, R2, R16
	TSTW	$0xFFFF0000, R16
	CCMPW	EQ, R13, $0, $4
	CSELW	EQ, ZR, R16, R16
	ANDW	$0xFFFF, R2, R17
	MOVH	R16, (R9)(R17<<1)

	MOVD	$-1, R10
	MOVD	$4, R11

	// The previous offset first.
	MOVD	136(R0), R14
	CBZ	R14, norep
	CMP	R2, R14
	BHI	norep
	SUB	R14, R2, R15
	MOVWU	(R1)(R15), R16
	CMPW	R3, R16
	BNE	norep
	// Its length, with pointers: R19 into ip, R20 into the reference, R22
	// the last start of an 8-byte compare, R23 the end.
	ADD	R1, R2, R19
	ADD	$4, R19
	ADD	R1, R15, R20
	ADD	$4, R20
	ADD	R1, R7, R23
	SUB	$8, R23, R22
	CMP	R22, R19
	BHI	rpml1
rpml8:
	MOVD.P	8(R19), R16
	MOVD.P	8(R20), R17
	EOR	R17, R16, R16
	CBNZ	R16, rpmlx
	CMP	R22, R19
	BLS	rpml8
rpml1:
	CMP	R23, R19
	BHS	rpend
	MOVBU.P	1(R19), R16
	MOVBU.P	1(R20), R17
	CMPW	R17, R16
	BEQ	rpml1
	SUB	$1, R19
	B	rpend
rpmlx:
	RBIT	R16, R16
	CLZ	R16, R16
	SUB	$8, R19
	ADD	R16>>3, R19, R19
rpend:
	SUB	R1, R19, R16
	SUB	R2, R16, R16
rpdone:
	MOVD	R15, R10
	MOVD	R16, R11
	CMP	R24, R16
	BGE	ofound
	ADD	R2, R16, R17
	CMP	R7, R17
	BGE	ofound
norep:
	// A match of 32 bytes or more goes on with the 32-byte chain alone.
	CMP	$32, R11
	BLT	short
	ADD	$32, R2, R14
	CMP	R7, R14
	BGT	short
	MOVD	112(R0), R19
	LSR	$1, R19, R19
	// insert(1, ip): the pending positions of the 32-byte chain, from
	// max(next, ip - 65535), and the predecessor of ip into R12.
	MOVD	104(R0), R14
	MOVWU	(R14), R13 // q
	SUBW	R13, R2, R15
	MOVW	$65535, R16
	CMPW	R16, R15
	BLS	l2from
	SUBW	R16, R2, R13
l2from:
	MOVW	ZR, R12
l2loop:
	CMPW	R2, R13
	BHI	l2done
	ADD	R1, R13, R15
	MOVD	8(R15), R16
	ROR	$41, R16, R16
	MOVD	(R15), R17
	EOR	R17, R16, R16
	FMOVD	F0, R17
	MUL	R17, R16, R16
	MOVD	24(R15), R26
	ROR	$41, R26, R26
	MOVD	16(R15), R17
	EOR	R17, R26, R26
	FMOVD	F1, R17
	MUL	R17, R26, R26
	EOR	R26>>32, R16, R16
	EOR	R26<<7, R16, R16
	MOVD	96(R0), R17
	LSR	R17, R16, R16 // h
	MOVD	64(R0), R17
	MOVWU	(R17)(R16<<2), R12
	MOVD	88(R0), R26
	ORRW	R26, R13, R15
	MOVW	R15, (R17)(R16<<2)
	EORW	R26, R12, R12
	CMPW	R25, R12
	CSELW	HI, ZR, R12, R12 // prev
	MOVD	80(R0), R9
	SUBW	R12, R13, R15
	TSTW	$0xFFFF0000, R15
	CCMPW	EQ, R12, $0, $4
	CSELW	EQ, ZR, R15, R15
	ANDW	$0xFFFF, R13, R16
	MOVH	R15, (R9)(R16<<1)
	ADDW	$1, R13, R13
	B	l2loop
l2done:
	ADDW	$1, R2, R15
	MOVW	R15, (R14)
	MOVD	80(R0), R9
	ADD	R2, R11, R14
	SUB	$3, R14, R14
	MOVWU	(R1)(R14), R21
w2loop:
	CBZW	R12, w2zero
	SUBW	R12, R2, R14
	LSRW	$16, R14, R14
	CBNZW	R14, w2zero // more than 65535 bytes behind
	SUBS	$1, R19, R19
	BLT	ofound // no attempt left: resume at idx
	MOVWU	R12, R15 // ref
	ANDW	$0xFFFF, R12, R16
	MOVHU	(R9)(R16<<1), R16 // delta
	SUBSW	R16, R12, R17 // next: 0 when delta >= idx or delta = 0
	CSELW	LO, ZR, R17, R17
	CMPW	$0, R16
	CSELW	EQ, ZR, R17, R12
	ADD	R1, R12, R26
	ADD	R11, R26, R26
	PRFM	(R26), PLDL1KEEP // the next candidate's gate
	ADD	R1, R15, R26
	ADD	R11, R26, R26
	MOVWU	-3(R26), R26
	CMPW	R21, R26
	BNE	w2loop
	MOVWU	(R1)(R15), R16
	CMPW	R3, R16
	BNE	w2loop
	MOVD	$4, R16
w2ml8:
	ADD	R2, R16, R17
	ADD	$8, R17, R26
	CMP	R7, R26
	BHI	w2ml1
	MOVD	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVD	(R1)(R17), R17
	EOR	R17, R26, R26
	CBNZ	R26, w2mlx
	ADD	$8, R16
	B	w2ml8
w2mlx:
	RBIT	R26, R26
	CLZ	R26, R26
	ADD	R26>>3, R16, R16
	B	w2mld
w2ml1:
	ADD	R2, R16, R17
	CMP	R7, R17
	BHS	w2mld
	MOVBU	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVBU	(R1)(R17), R17
	CMPW	R17, R26
	BNE	w2mld
	ADD	$1, R16
	B	w2ml1
w2mld:
	CMP	R11, R16
	BLE	w2loop
	MOVD	R16, R11
	MOVD	R15, R10
	CMP	R24, R16
	BGE	ofound
	ADD	R2, R16, R17
	CMP	R7, R17
	BGE	ofound
	SUB	$3, R17, R17
	MOVWU	(R1)(R17), R21
	B	w2loop
w2zero:
	MOVW	ZR, R12
	B	ofound

short:
	MOVD	112(R0), R19
	MOVD	R19, R20
	CMP	$8, R11
	BGE	long8half
	CBZW	R12, ofound
	CBZW	R21, sametag
	ANDW	$0xFFFF, R12, R14
	MOVHU	(R6)(R14<<1), R14
	SUBW	R14, R12, R15
	CMPW	$0, R14
	CSELW	EQ, ZR, R15, R12
	SUB	$1, R19, R19
sametag:
	MOVD	$8, R22
	MOVD	$8, R23
	MOVD	R6, R9
	ADD	R2, R11, R14
	SUB	$3, R14, R14
	MOVWU	(R1)(R14), R21
w5aloop:
	CBZW	R12, w5azero
	SUBW	R12, R2, R14
	LSRW	$16, R14, R14
	CBNZW	R14, w5azero // more than 65535 bytes behind
	SUBS	$1, R22, R22
	BLT	w5adone // no attempt left: resume at idx
	MOVWU	R12, R15 // ref
	ANDW	$0xFFFF, R12, R16
	MOVHU	(R9)(R16<<1), R16 // delta
	SUBSW	R16, R12, R17 // next: 0 when delta >= idx or delta = 0
	CSELW	LO, ZR, R17, R17
	CMPW	$0, R16
	CSELW	EQ, ZR, R17, R12
	ADD	R1, R12, R26
	ADD	R11, R26, R26
	PRFM	(R26), PLDL1KEEP // the next candidate's gate
	ADD	R1, R15, R26
	ADD	R11, R26, R26
	MOVWU	-3(R26), R26
	CMPW	R21, R26
	BNE	w5aloop
	MOVWU	(R1)(R15), R16
	CMPW	R3, R16
	BNE	w5aloop
	MOVD	$4, R16
w5aml8:
	ADD	R2, R16, R17
	ADD	$8, R17, R26
	CMP	R7, R26
	BHI	w5aml1
	MOVD	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVD	(R1)(R17), R17
	EOR	R17, R26, R26
	CBNZ	R26, w5amlx
	ADD	$8, R16
	B	w5aml8
w5amlx:
	RBIT	R26, R26
	CLZ	R26, R26
	ADD	R26>>3, R16, R16
	B	w5amld
w5aml1:
	ADD	R2, R16, R17
	CMP	R7, R17
	BHS	w5amld
	MOVBU	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVBU	(R1)(R17), R17
	CMPW	R17, R26
	BNE	w5amld
	ADD	$1, R16
	B	w5aml1
w5amld:
	CMP	R11, R16
	BLE	w5aloop
	MOVD	R16, R11
	MOVD	R15, R10
	CMP	R23, R16
	BGE	w5adone
	ADD	R2, R16, R17
	CMP	R7, R17
	BGE	w5adone
	SUB	$3, R17, R17
	MOVWU	(R1)(R17), R21
	B	w5aloop
w5azero:
	MOVW	ZR, R12
	B	w5adone
w5adone:
	CMP	$0, R22
	CSEL	LT, ZR, R22, R14
	SUB	$8, R14, R14
	ADD	R14, R19, R19 // attempts5 -= 8 - max(budget, 0)
	ADD	R2, R11, R14
	CMP	R7, R14
	BGE	ofound
	CMP	$8, R11
	BGE	walk8
	CBZW	R12, ofound
	B	walk8
long8half:
	MOVD	112(R0), R20
	LSR	$1, R20, R20
walk8:
	MOVD	72(R0), R9
	ADD	R2, R11, R14
	SUB	$3, R14, R14
	MOVWU	(R1)(R14), R21
w8loop:
	CBZW	R13, w8zero
	SUBW	R13, R2, R14
	LSRW	$16, R14, R14
	CBNZW	R14, w8zero // more than 65535 bytes behind
	SUBS	$1, R20, R20
	BLT	w8done // no attempt left: resume at idx
	MOVWU	R13, R15 // ref
	ANDW	$0xFFFF, R13, R16
	MOVHU	(R9)(R16<<1), R16 // delta
	SUBSW	R16, R13, R17 // next: 0 when delta >= idx or delta = 0
	CSELW	LO, ZR, R17, R17
	CMPW	$0, R16
	CSELW	EQ, ZR, R17, R13
	ADD	R1, R13, R26
	ADD	R11, R26, R26
	PRFM	(R26), PLDL1KEEP // the next candidate's gate
	ADD	R1, R15, R26
	ADD	R11, R26, R26
	MOVWU	-3(R26), R26
	CMPW	R21, R26
	BNE	w8loop
	MOVWU	(R1)(R15), R16
	CMPW	R3, R16
	BNE	w8loop
	MOVD	$4, R16
w8ml8:
	ADD	R2, R16, R17
	ADD	$8, R17, R26
	CMP	R7, R26
	BHI	w8ml1
	MOVD	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVD	(R1)(R17), R17
	EOR	R17, R26, R26
	CBNZ	R26, w8mlx
	ADD	$8, R16
	B	w8ml8
w8mlx:
	RBIT	R26, R26
	CLZ	R26, R26
	ADD	R26>>3, R16, R16
	B	w8mld
w8ml1:
	ADD	R2, R16, R17
	CMP	R7, R17
	BHS	w8mld
	MOVBU	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVBU	(R1)(R17), R17
	CMPW	R17, R26
	BNE	w8mld
	ADD	$1, R16
	B	w8ml1
w8mld:
	CMP	R11, R16
	BLE	w8loop
	MOVD	R16, R11
	MOVD	R15, R10
	CMP	R24, R16
	BGE	w8done
	ADD	R2, R16, R17
	CMP	R7, R17
	BGE	w8done
	SUB	$3, R17, R17
	MOVWU	(R1)(R17), R21
	B	w8loop
w8zero:
	MOVW	ZR, R13
	B	w8done
w8done:
	CMP	$8, R11
	BGE	ofound
	MOVD	$7, R23
	CBZW	R13, stopset
	MOVD	R24, R23
stopset:
	CMP	R23, R11
	BGE	ofound
	CBZW	R12, ofound
	MOVD	R6, R9
	ADD	R2, R11, R14
	SUB	$3, R14, R14
	MOVWU	(R1)(R14), R21
w5bloop:
	CBZW	R12, w5bzero
	SUBW	R12, R2, R14
	LSRW	$16, R14, R14
	CBNZW	R14, w5bzero // more than 65535 bytes behind
	SUBS	$1, R19, R19
	BLT	ofound // no attempt left: resume at idx
	MOVWU	R12, R15 // ref
	ANDW	$0xFFFF, R12, R16
	MOVHU	(R9)(R16<<1), R16 // delta
	SUBSW	R16, R12, R17 // next: 0 when delta >= idx or delta = 0
	CSELW	LO, ZR, R17, R17
	CMPW	$0, R16
	CSELW	EQ, ZR, R17, R12
	ADD	R1, R12, R26
	ADD	R11, R26, R26
	PRFM	(R26), PLDL1KEEP // the next candidate's gate
	ADD	R1, R15, R26
	ADD	R11, R26, R26
	MOVWU	-3(R26), R26
	CMPW	R21, R26
	BNE	w5bloop
	MOVWU	(R1)(R15), R16
	CMPW	R3, R16
	BNE	w5bloop
	MOVD	$4, R16
w5bml8:
	ADD	R2, R16, R17
	ADD	$8, R17, R26
	CMP	R7, R26
	BHI	w5bml1
	MOVD	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVD	(R1)(R17), R17
	EOR	R17, R26, R26
	CBNZ	R26, w5bmlx
	ADD	$8, R16
	B	w5bml8
w5bmlx:
	RBIT	R26, R26
	CLZ	R26, R26
	ADD	R26>>3, R16, R16
	B	w5bmld
w5bml1:
	ADD	R2, R16, R17
	CMP	R7, R17
	BHS	w5bmld
	MOVBU	(R1)(R17), R26
	ADD	R15, R16, R17
	MOVBU	(R1)(R17), R17
	CMPW	R17, R26
	BNE	w5bmld
	ADD	$1, R16
	B	w5bml1
w5bmld:
	CMP	R11, R16
	BLE	w5bloop
	MOVD	R16, R11
	MOVD	R15, R10
	CMP	R23, R16
	BGE	ofound
	ADD	R2, R16, R17
	CMP	R7, R17
	BGE	ofound
	SUB	$3, R17, R17
	MOVWU	(R1)(R17), R21
	B	w5bloop
w5bzero:
	MOVW	ZR, R12
	B	ofound

ofound:
	TBNZ	$63, R10, onext

	// A match: lastOff, lMax = min(len, iend-ip, 65535), offset - 1.
	SUB	R10, R2, R19
	MOVD	R19, 136(R0)
	SUB	$1, R19
	SUB	R2, R7, R26
	CMP	R26, R11
	CSEL	LO, R11, R26, R23
	MOVD	$65535, R26
	CMP	R26, R23
	CSEL	LO, R23, R26, R23
	MOVD	160(R0), R15
	MOVD	168(R0), R12
	MOVD	176(R0), R13
	MOVWU	(R15)(R2<<2), R20

	// Covered: the previous position relaxed longer lengths and dp[ip] >=
	// dp[ip-1]; only lengths 19 and 147 can still win.
	MOVD	216(R0), R21
	MOVD	208(R0), R22
	MOVD	R2, 208(R0)
	MOVD	R23, 216(R0)
	CMP	R23, R21
	BLS	onotcov
	ADD	$1, R22
	CMP	R2, R22
	BNE	onotcov
	SUB	$1, R2, R16
	MOVWU	(R15)(R16<<2), R16
	CMPW	R16, R20
	BLO	onotcov
	ADDW	$24, R20, R26
	CMP	$19, R23
	BLT	oskip
	ADD	$19, R2, R22
	MOVWU	(R15)(R22<<2), R9
	CMPW	R9, R26
	BHS	ocov2
	MOVD	$19, R16
	MOVW	R26, (R15)(R22<<2)
	MOVH	R16, (R12)(R22<<1)
	MOVH	R19, (R13)(R22<<1)
ocov2:
	CMP	$147, R23
	BLT	oskip
	ADDW	$8, R26
	ADD	$147, R2, R22
	MOVWU	(R15)(R22<<2), R9
	CMPW	R9, R26
	BHS	oskip
	MOVD	$147, R16
	MOVW	R26, (R15)(R22<<2)
	MOVH	R16, (R12)(R22<<1)
	MOVH	R19, (R13)(R22<<1)
	B	oskip

onotcov:
	// Lengths 5 to lMax by cost ranges: below 20 no escape (+24 bits),
	// below 148 a 1-byte escape (+32), below 16404 2 bytes (+40), above 3
	// (+48).
	MOVD	$5, R16
	ADD	$1, R23, R17
	ADDW	$24, R20, R26
	MOVD	$20, R14
orange:
	CMP	R17, R14
	CSEL	LO, R14, R17, R21
orloop:
	CMP	R21, R16
	BHS	orend
	ADD	R2, R16, R22
	MOVWU	(R15)(R22<<2), R9
	CMPW	R9, R26
	BHS	orskip
	MOVW	R26, (R15)(R22<<2)
	MOVH	R16, (R12)(R22<<1)
	MOVH	R19, (R13)(R22<<1)
orskip:
	ADD	$1, R16
	B	orloop
orend:
	CMP	R17, R16
	BHS	oskip
	ADDW	$8, R26
	CMP	$20, R14
	BEQ	ob148
	CMP	$148, R14
	BEQ	ob16404
	MOVD	$65536, R14
	B	orange
ob148:
	MOVD	$148, R14
	B	orange
ob16404:
	MOVD	$16404, R14
	B	orange

oskip:
	// No search inside a match of 256 bytes or more, and the skipped
	// positions enter no chain.
	CMP	$256, R23
	BLT	onext
	ADD	R2, R23, R9
	SUB	$1, R9
	MOVD	R9, 200(R0) // skipUntil
	MOVD	104(R0), R14
	MOVWU	(R14), R13
	CMPW	R2, R13
	BHI	oskipped
	ADD	$32, R2, R13
	CMP	R7, R13
	BGT	oskipped
	MOVD	R23, R22 // insert1 keeps R22
	MOVD	104(R0), R14
	MOVWU	(R14), R13 // q
	SUBW	R13, R2, R15
	MOVW	$65535, R16
	CMPW	R16, R15
	BLS	k1from
	SUBW	R16, R2, R13
k1from:
	MOVW	ZR, R12
k1loop:
	CMPW	R2, R13
	BHI	k1done
	ADD	R1, R13, R15
	MOVD	8(R15), R16
	ROR	$41, R16, R16
	MOVD	(R15), R17
	EOR	R17, R16, R16
	FMOVD	F0, R17
	MUL	R17, R16, R16
	MOVD	24(R15), R26
	ROR	$41, R26, R26
	MOVD	16(R15), R17
	EOR	R17, R26, R26
	FMOVD	F1, R17
	MUL	R17, R26, R26
	EOR	R26>>32, R16, R16
	EOR	R26<<7, R16, R16
	MOVD	96(R0), R17
	LSR	R17, R16, R16 // h
	MOVD	64(R0), R17
	MOVWU	(R17)(R16<<2), R12
	MOVD	88(R0), R26
	ORRW	R26, R13, R15
	MOVW	R15, (R17)(R16<<2)
	EORW	R26, R12, R12
	CMPW	R25, R12
	CSELW	HI, ZR, R12, R12 // prev
	MOVD	80(R0), R9
	SUBW	R12, R13, R15
	TSTW	$0xFFFF0000, R15
	CCMPW	EQ, R12, $0, $4
	CSELW	EQ, ZR, R15, R15
	ANDW	$0xFFFF, R13, R16
	MOVH	R15, (R9)(R16<<1)
	ADDW	$1, R13, R13
	B	k1loop
k1done:
	MOVD	R22, R23
oskipped:
	ADD	R2, R23, R9
	SUB	$1, R9
	MOVD	104(R0), R14
	MOVW	R9, (R14) // next[1] = skipUntil
onext:
	ADD	$1, R2
	B	oloop

otail:
	// The last positions: literals only.
	CMP	R7, R2
	BGE	odone
	MOVD	160(R0), R15
	MOVWU	(R15)(R2<<2), R16
	CMNW	$1, R16
	BEQ	otnext
	ADD	$1, R2, R17
	MOVWU	184(R0), R26
	ADDW	R26, R16, R26
	MOVWU	(R15)(R17<<2), R14
	CMPW	R14, R26
	BHS	otnext
	MOVW	R26, (R15)(R17<<2)
	MOVD	168(R0), R14
	MOVH	ZR, (R14)(R17<<1)
otnext:
	ADD	$1, R2
	B	otail
odone:
	RET
