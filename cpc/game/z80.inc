; Z80 instructions RGBDS (an SM83 assembler) does not know. Everything else common to both CPUs is
; written normally; tools/cpc_game.py rewrites the SM83-only forms (ldh, [hl+], ld [nn], swap, reti).
MACRO OUTC_A                        ; out (c), a
    db $ED, $79
ENDM
MACRO OUTC_C                        ; out (c), c
    db $ED, $49
ENDM
MACRO IN_A_C                        ; in a, (c)
    db $ED, $78
ENDM
MACRO NEGA                          ; neg
    db $ED, $44
ENDM
MACRO IM1
    db $ED, $56
ENDM
MACRO LDIR_
    db $ED, $B0
ENDM
MACRO EXAF                          ; ex af, af'
    db $08
ENDM
MACRO LD_NN_SP                      ; ld (nn), sp
    db $ED, $73
    dw \1
ENDM
MACRO OUTI_PORT                     ; ld bc, \1 : out (c), c
    ld bc, \1
    OUTC_C
ENDM
MACRO OUTC_A_E                      ; out (c), e
    db $ED, $59
ENDM
MACRO OUTC_A_D                      ; out (c), d
    db $ED, $51
ENDM

; ---- for the hand-written renderer (rmath / rrender / rentity.asm) -----------------------------
MACRO EXDEHL                        ; ex de, hl
    db $EB
ENDM
MACRO SBC_HL_DE
    db $ED, $52
ENDM
MACRO SBC_HL_BC
    db $ED, $42
ENDM
MACRO JP_M_                         ; jp m, nn (the SM83 has no sign flag)
    db $FA
    dw \1
ENDM
MACRO JP_P_                         ; jp p, nn
    db $F2
    dw \1
ENDM
MACRO LDI_                          ; (de) <- (hl), both up, bc down
    db $ED, $A0
ENDM
MACRO LD_HL_MEM                     ; ld hl, (nn)
    db $2A
    dw \1
ENDM
MACRO LD_MEM_HL                     ; ld (nn), hl
    db $22
    dw \1
ENDM
MACRO LD_DE_MEM                     ; ld de, (nn)
    db $ED, $5B
    dw \1
ENDM
MACRO LD_MEM_DE                     ; ld (nn), de
    db $ED, $53
    dw \1
ENDM
MACRO LD_BC_MEM                     ; ld bc, (nn)
    db $ED, $4B
    dw \1
ENDM
MACRO NEG_DE_
    xor a
    sub e
    ld e, a
    sbc a
    sub d
    ld d, a
ENDM

; A * E (unsigned) -> HL via sq[a+e] - sq[|a-e|]. Keeps E. Clobbers A, BC, D.
MACRO MUL8I
    ld l, a
    sub e
    jr nc, .mi\@
    NEGA
.mi\@:
    ld d, a                         ; |a-e|
    ld a, l
    add e
    ld c, a
    ld a, HIGH(SqLo)
    adc 0
    ld b, a                         ; BC -> sq[a+e]
    ld l, d
    ld h, HIGH(SqLo)                ; HL -> sq[|a-e|]
    ld a, [bc]
    sub [hl]
    ld d, a
    inc b
    inc b                           ; inc keeps the borrow
    inc h
    inc h
    ld a, [bc]
    sbc [hl]
    ld h, a
    ld l, d
ENDM
