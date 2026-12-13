; Z80 instructions the Spectrum layer needs beyond cpc/game/z80.inc.
IF !DEF(ZX80_INC)
DEF ZX80_INC EQU 1
MACRO LD_SP_MEM                     ; ld sp, (nn)
    db $ED, $7B
    dw \1
ENDM
MACRO LD_I_A                        ; ld i, a
    db $ED, $47
ENDM
MACRO IM2_                          ; im 2
    db $ED, $5E
ENDM
MACRO OUTC_A_B                      ; out (c), b
    db $ED, $41
ENDM
MACRO OUTN_A                        ; out (n), a
    db $D3, \1
ENDM
MACRO INN_A                         ; in a, (n)
    db $DB, \1
ENDM
MACRO EXX_
    db $D9
ENDM
MACRO DJNZ_                         ; djnz e
    db $10
    db LOW(\1 - @ - 1)
ENDM
ENDC
