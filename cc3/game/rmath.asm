; Math. Bit-exact with tools/gbc_room.py (the CPC's rmath.asm); MUL replaces the quarter squares.
 SECTION "rmath", res

; D (s16) * trig -> D = sign * ((|D| * |m|) >> 7). X -> the multiplier: signed byte, absolute value.
; Keeps X, Y, U.
SMul16
 std <zMv
 eora ,x
 sta <hSign
 ldd <zMv
 bpl .p
 NEGD
 std <zMv
.p
 lda 1,x
 mul                                ; low * m
 std <hT1                           ; t1, t0
 lda <zMv
 ldb 1,x
 mul
 addb <hT1
 adca #0
 lsl <hT2
 rolb
 rola
 tst <hSign
 bpl .r
 NEGD
.r
 rts

; D = Z (>= 256): hR = RecipTab[Z >> s], zShJ = ladder entry for s. Clobbers D, X.
SetRecip
 ldx #PmEnd
.l
 leax -2,x
 lsra
 rorb
 tsta
 bne .l
 stx <zShJ
 ldx #RecipTab-128
 abx
 lda ,x
 sta <hR
 rts

; D (s16) -> D = sign * ((|D| * hR) >> (8 + s)). Keeps X, Y, U.
ProjectMul
 sta <hSign
 bpl .p
 NEGD
.p
 std <zMv
 lda <hR
 mul
 sta <hT1
 lda <zMv
 beq .small
 ldb <hR
 mul
 addb <hT1
 adca #0
 jmp [zShJ]
.small
 ldb <hT1
 jmp [zShJ]
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
PmEnd
 tst <hSign
 bpl .r
 NEGD
.r
 rts

; zN / zD (s16, |n| <= |d|) -> zT = min(255, round(|n| * 256 / |d|)), zTs its sign (0 for d = 0).
; Clobbers D, zN, zD.
LerpT
 lda <zN
 eora <zD
 sta <zTs
 ldd <zN
 bpl .np
 NEGD
 std <zN
.np
 ldd <zD
 bpl .dp
 NEGD
.dp
 tsta
 beq .shr
.s
 lsr <zN
 ror <zN+1
 lsra
 rorb
 tsta
 bne .s
.shr
 tstb
 beq .set                           ; d = 0: t = 0
 stb <zD+1
 lda <zN+1
 cmpa <zD+1
 bhs .full
 clrb
LDIV macro
 lslb
 lsla
 bcs a@
 cmpa <zD+1
 blo b@
a@
 suba <zD+1
 incb
b@
 endm
 LDIV
 LDIV
 LDIV
 LDIV
 LDIV
 LDIV
 LDIV
 LDIV
 lsla                               ; round up when the remainder is >= d / 2
 bcs .up
 cmpa <zD+1
 blo .set
.up
 incb
 bne .set
.full
 ldb #255
.set
 stb <zT
 rts

; D (s16) -> D = sign * ((|D| * zT) >> 8). Keeps X, Y, U.
LerpMul
 std <zMv
 eora <zTs
 sta <hSign
 ldd <zMv
 bpl .p
 NEGD
 std <zMv
.p
 lda <zT
 mul
 sta <hT1
 lda <zMv
 ldb <zT
 mul
 addb <hT1
 adca #0
 tst <hSign
 bpl .r
 NEGD
.r
 rts

; hT0:hT1:hT2 = 24-bit numerator, hT3 = divisor, quotient must fit 16 bits (hT0 < hT3).
; -> D = floor(N / C), hT0 = remainder. Keeps X, Y, U.
Div24x8
 lda <hT0
 bne .full
 lda <hT1
 cmpa <hT3
 bhs .clear
 ldb <hT2                           ; D < C: eight bits left
 stb <hT1
 clr <hT2
 bra .half
.clear
 clra
.full
 bsr .eight
.half
 bsr .eight
 sta <hT0
 ldd <hT1
 rts
.eight
 ldb #8
.e
 lsl <hT2
 rol <hT1
 rola
 bcs .s
 cmpa <hT3
 blo .n
.s
 suba <hT3
 inc <hT2
.n
 decb
 bne .e
 rts
