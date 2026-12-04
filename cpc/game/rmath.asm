; Renderer and game math, hand-written Z80 from the spike (cpc/math.asm) with the register contracts
; of gbc/math.asm. Spec: tools/gbc_room.py (bit-exact). A' is scratch; the interrupt leaves it alone.
INCLUDE "hw.inc"
INCLUDE "z80.inc"

SECTION "rmath", ROM0

; A * B (unsigned) -> HL. B preserved. Clobbers A, C, D, E.
Mul8u::
    ld l, a
    sub b
    jr nc, .p
    NEGA
.p:
    ld e, a                         ; |a-b|
    ld a, l
    add b
    ld l, a
    ld a, HIGH(SqLo)
    adc 0
    ld h, a                         ; HL -> sq[a+b]
    ld d, HIGH(SqLo)                ; DE -> sq[|a-b|]
    ld a, [de]
    ld c, a
    ld a, [hl]
    sub c
    ld c, a
    inc d
    inc d
    inc h
    inc h
    ld a, [de]
    ld e, a
    ld a, [hl]
    sbc e
    ld h, a
    ld l, c
    ret

; DE (s16) * C (s8) >> 7, sign-magnitude truncation -> DE. Clobbers A, BC, HL, A'.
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
    bit 7, d
    jr z, .dpos
    NEG_DE_
.dpos:
    ld a, d
    EXAF                            ; A' = value high
    ld a, e
    ld e, c                         ; E = |m|
    MUL8I                           ; lo * |m|
    push hl
    EXAF
    MUL8I                           ; hi * |m|
    pop bc                          ; B = t1, C = t0
    ld a, l
    add b
    ld e, a
    ld a, h
    adc 0
    ld d, a                         ; DE = t2:t1
    rl c                            ; carry = t0 bit 7
    rl e
    rl d                            ; DE = t >> 7
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE_
    ret

; DE = Z (>= 256). hS = shift s (zn = Z >> s in 128..255), hR = RecipTab[zn - 128]. Keeps B.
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

; DE (s16) -> DE = sign * ((|DE| * hR) >> (8 + hS)), hS >= 1. Clobbers A, BC, HL, A'.
ProjectMul::
    ld a, d
    ldh [hSign], a
    bit 7, d
    jr z, .pos
    NEG_DE_
.pos:
    ld a, d
    EXAF                            ; A' = v high
    ldh a, [hR]
    ld c, a
    ld a, e
    ld e, c                         ; E = M
    MUL8I                           ; vl * M
    ld a, h
    EXAF                            ; A' = its high byte, A = v high
    MUL8I                           ; vh * M
    EXAF
    add l
    ld l, a
    adc h
    sub l
    ld h, a
    ldh a, [hS]
    ld b, a
.sh:
    srl h
    rr l
    dec b
    jr nz, .sh
    EXDEHL
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE_
    ret

; DE = Y, BC = n, HL = d (s16), |n| <= |d| -> DE = sign * ((|Y| * t) >> 8), t = round(|n| * 256 / |d|)
; capped at 255, n and d shrunk to d <= 255 first. Clobbers all.
Lerp16::
    ld a, d
    xor b
    xor h
    ldh [hSign], a
    bit 7, d
    jr z, .ypos
    NEG_DE_
.ypos:
    bit 7, b
    jr z, .npos
    xor a
    sub c
    ld c, a
    sbc a
    sub b
    ld b, a
.npos:
    bit 7, h
    jr z, .dpos
    xor a
    sub l
    ld l, a
    sbc a
    sub h
    ld h, a
.dpos:
    ld a, h
    and a
    jr z, .shrunk
    srl h
    rr l
    srl b
    rr c
    jr .dpos
.shrunk:
    ld a, l
    and a
    jr z, .zero
    ld a, c
    cp l
    jr nc, .full
    ld bc, $0800                    ; B = bits, C = quotient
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
    add a                           ; round up when the remainder is >= d/2
    jr c, .up
    cp l
    jr c, .mul
.up:
    inc c
    jr nz, .mul
.full:
    ld c, 255
.mul:
    ld a, d
    EXAF                            ; A' = Y high
    ld a, e
    ld e, c                         ; E = t
    MUL8I
    ld a, h
    EXAF
    MUL8I
    EXAF
    add l
    ld l, a
    adc h
    sub l
    ld h, a
    EXDEHL
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE_
    ret
.zero:
    ld de, 0
    ret

; B:D:E = 24-bit numerator (B high), C = divisor, quotient must fit 16 bits (B < C).
; DE = floor(N / C), B = remainder. Clobbers A, H. Unrolled: A = remainder, HL = dividend / quotient.
; The enemies' sight tests divide small numbers many times a frame, so when B:D < C the eight leading
; zero quotient bits are skipped.
MACRO DIVBIT
    add hl, hl
    rla
    jr c, .s\@
    cp c
    jr c, .n\@
.s\@:
    sub c
    inc l
.n\@:
ENDM

Div24x8::
    push hl
    EXDEHL                          ; HL = D:E
    ld a, b
    and a
    jr nz, .full
    ld a, h
    cp c
    jr nc, .clear
    ld h, l                         ; A = D < C: eight bits left
    ld l, 0
    jp .half
.clear:
    xor a
.full:
    REPT 8
    DIVBIT
    ENDR
.half:
    REPT 8
    DIVBIT
    ENDR
    ld b, a
    EXDEHL                          ; DE = quotient
    pop hl
    ld h, 0
    ret
