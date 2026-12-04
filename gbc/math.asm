; Fixed-point math for the renderer. Spec: tools/gbc_room.py (bit-exact).
; Tables (SinTab, RecipTab, SqLo, SqHi) come from room_tables.inc, page aligned.

INCLUDE "hw.inc"

; DE = -DE
MACRO NEG_DE
    xor a
    sub e
    ld e, a
    ld a, 0
    sbc d
    ld d, a
ENDM

; Inline A * B (unsigned) -> HL, via sq[a+b] - sq[|a-b|]. B preserved. Clobbers A, C, D, E.
MACRO MUL8U
    ld c, a
    add b
    ld l, a
    ld a, HIGH(SqLo)
    adc 0
    ld h, a
    ld e, [hl]
    inc h
    inc h
    ld d, [hl]                      ; DE = sq[a+b]
    ld a, c
    sub b
    jr nc, .mpos\@
    cpl
    inc a
.mpos\@:
    ld l, a
    ld h, HIGH(SqLo)
    ld a, e
    sub [hl]
    ld e, a
    inc h
    inc h
    ld a, d
    sbc [hl]
    ld h, a
    ld l, e
ENDM

SECTION "math", ROM0

; A * B (unsigned) -> HL, via sq[a+b] - sq[|a-b|]. B preserved. Clobbers A, C, D, E.
Mul8u::
    MUL8U
    ret

; DE (s16) * C (s8) >> 7, sign-magnitude truncation -> DE. Clobbers all but nothing saved.
SMul16::
    ld a, d
    xor c
    ldh [hSign], a
    bit 7, c
    jr z, .mpos
    xor a
    sub c
    ld c, a
.mpos:
    ld b, c
    bit 7, d
    jr z, .dpos
    NEG_DE
.dpos:
    push de
    ld a, e
    call Mul8u                      ; HL = lo * |m|
    ld a, l
    ldh [hT0], a
    ld a, h
    ldh [hT1], a
    pop de
    ld a, d
    call Mul8u                      ; HL = hi * |m|
    ldh a, [hT1]
    add l
    ld e, a
    ld a, h
    adc 0
    ld d, a                         ; DE = t2:t1
    ldh a, [hT0]
    add a                           ; carry = t0 bit 7
    ld a, e
    adc a
    ld e, a
    ld a, d
    adc a
    ld d, a                         ; DE = (t2:t1:t0) >> 7
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE
    ret

; DE = Z (>= 256). hS = shift s (zn = Z >> s in 128..255), hR = RecipTab[zn - 128].
SetRecip::
    ld c, 0
.l:
    srl d
    rr e
    inc c
    ld a, d
    and a
    jr nz, .l
    ld a, c
    ldh [hS], a
    ld l, e                         ; RecipTab is ALIGN[8, $80], e in 128..255
    ld h, HIGH(RecipTab)
    ld a, [hl]
    ldh [hR], a
    ret

; DE (s16) -> DE = sign * ((|DE| * hR) >> (8 + hS)), hS >= 1.
ProjectMul::
    ld a, d
    ldh [hSign], a
    bit 7, d
    jr z, .pos
    NEG_DE
.pos:
    ldh a, [hR]
    ld b, a                         ; B = M (preserved by MUL8U)
    push de
    ld a, e
    MUL8U                           ; HL = vl * M
    ld a, h
    ldh [hT0], a                    ; (vl * M) >> 8
    pop de
    ld a, d
    MUL8U                           ; HL = vh * M
    ldh a, [hT0]
    add l
    ld e, a
    ld a, h
    adc 0
    ld d, a                         ; DE = (|v| * M) >> 8
    ldh a, [hS]
    ld c, a
.sh:
    srl d
    rr e
    dec c
    jr nz, .sh
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE
    ret

; DE = Y (s16), BC = n (s16), HL = d (s16), |n| <= |d|.
; DE = Y * n / d, n and d shrunk until |d| <= 255 first. Clobbers all.
Lerp16::
    ld a, d
    xor b
    xor h
    ldh [hSign], a
    bit 7, d
    jr z, .ypos
    NEG_DE
.ypos:
    bit 7, b
    jr z, .npos
    xor a
    sub c
    ld c, a
    ld a, 0
    sbc b
    ld b, a
.npos:
    bit 7, h
    jr z, .dpos
    xor a
    sub l
    ld l, a
    ld a, 0
    sbc h
    ld h, a
.dpos:
.shr:
    ld a, h
    and a
    jr z, .shrunk
    srl h
    rr l
    srl b
    rr c
    jr .shr
.shrunk:
    ld a, l
    and a
    jr z, .zero
    ld a, c                         ; A = an, L = ad
    cp l
    jr nc, .full
    ld b, 8
    ld c, 0
.dv:
    sla c
    add a
    jr c, .dsub
    cp l
    jr c, .dnext
.dsub:
    sub l
    inc c
.dnext:
    dec b
    jr nz, .dv
    add a                           ; round up if 2 * rem >= ad
    jr c, .up
    cp l
    jr c, .mul
.up:
    inc c
    jr nz, .mul
.full:
    ld c, 255
.mul:
    ld b, c                         ; B = t (preserved by Mul8u)
    push de
    ld a, e
    call Mul8u                      ; HL = Y_lo * t
    ld a, h
    ldh [hT0], a
    pop de
    ld a, d
    call Mul8u                      ; HL = Y_hi * t
    ldh a, [hT0]
    add l
    ld e, a
    ld a, h
    adc 0
    ld d, a                         ; DE = (|Y| * t) >> 8
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE
    ret
.zero:
    ld de, 0
    ret

; B:D:E = 24-bit numerator (B high), C = divisor, quotient must fit 16 bits (B < C).
; DE = floor(N / C). Clobbers A, B, H.
Div24x8::
    ld h, 16
.div:
    sla e
    rl d
    rl b
    jr c, .sub
    ld a, b
    cp c
    jr c, .nosub
.sub:
    ld a, b
    sub c
    ld b, a
    inc e
.nosub:
    dec h
    jr nz, .div
    ret
