; Drawing for the menu and intermission overlays on the Spectrum: screen 0 (&4000, bank 5, always
; mapped; the overlay itself is in bank 6). Same routines and names as cpc/game/ovgfx.inc. Colour is
; per character cell: \1Colour is the attribute each character gets. \2 = how text is drawn:
;   0: the 8 x 8 font at double height on the BBC / CPC card's 20 columns, centred in the 32 (columns
;      6-25) (intermission)
;   1: 32 columns of the 8 x 8 font (menu)
DEF OV_SCREEN EQU $4000
DEF OV_ATTRS EQU $5800
DEF INK_WHITE EQU $07               ; intermission: none bright, as the map (tools/zx_genmenu.py)
DEF INK_YELLOW EQU $06
DEF INK_RED EQU $02
DEF MN_INK_WHITE EQU $47            ; menu
DEF MN_INK_YELLOW EQU $46
DEF IM_COL0 EQU 6                   ; screen column of the card's column 0

MACRO OVGFX
\1Colour:   db 0

; Show screen 0, blank, black attributes and border.
\1Setup:
    call AllBlack
    ; fall through
\1Clear:
    ld hl, OV_SCREEN
    ld de, OV_SCREEN + 1
    ld bc, $1AFF
    ld [hl], 0
    LDIR_
    ret

; D = character row, E = text column -> DE = screen address (top line). Clobbers A.
\1At:
IF \2 == 0
    ld a, e
    add IM_COL0
    ld e, a
ENDC
    ld a, d
    and 7
    rrca
    rrca
    rrca
    add e
    ld e, a
    ld a, d
    and $18
    add HIGH(OV_SCREEN)
    ld d, a
    ret

; DE = screen address -> the line below. Clobbers A.
\1Down:
    inc d
    ld a, d
    and 7
    ret nz
    ld a, e
    add 32
    ld e, a
    ret c
    ld a, d
    sub 8
    ld d, a
    ret

; DE = screen address of a cell's top line -> HL = its attribute. Clobbers A.
\1AttrOf:
    ld a, d
    rrca
    rrca
    rrca
    and 3
    add HIGH(OV_ATTRS)
    ld h, a
    ld l, e
    ret

; A = character, DE = screen address (top line); attribute \1Colour. Returns DE one column on. Keeps HL, BC.
\1Char:
    push hl
    push bc
    push de
    ld b, a
    call \1AttrOf
    ld a, [\1Colour]
    ld [hl], a
IF \2 == 0
    ld c, a                         ; double height: the cell below as well
    ld a, l
    add 32
    ld l, a
    jr nc, .a
    inc h
.a:
    ld [hl], c
ENDC
    ld a, b
    sub 32
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld bc, \1Font
    add hl, bc
    ld b, 8
.row:
    ld a, [hl]
    ld [de], a
    call \1Down
IF \2 == 0
    ld a, [hl]
    ld [de], a
    call \1Down
ENDC
    inc hl
    dec b
    jr nz, .row
    pop de
    inc de
    pop bc
    pop hl
    ret

; HL = NUL-terminated string, DE = screen address. Returns HL past the NUL.
\1Text:
    ld a, [hl+]
    and a
    ret z
    call \1Char
    jr \1Text

IF \2 == 0
; HL = string, D = row: centred on the 20 columns.
\1Centre:
    push hl
    ld b, 0
.len:
    ld a, [hl+]
    and a
    jr z, .got
    inc b
    jr .len
.got:
    ld a, 20
    sub b
    srl a
    ld e, a
    call \1At
    pop hl
    jr \1Text
ENDC

; HL = pixels, DE = screen address, B = lines, C = bytes a line.
\1Blit:
    push de
    push bc
.x:
    ld a, [hl+]
    ld [de], a
    inc de
    dec c
    jr nz, .x
    pop bc
    pop de
    call \1Down
    dec b
    jr nz, \1Blit
    ret

; HL = attributes, DE = attribute address, B = rows, C = bytes a row.
\1AttrBlit:
    push de
    push bc
.x:
    ld a, [hl+]
    ld [de], a
    inc de
    dec c
    jr nz, .x
    pop bc
    pop de
    ld a, e
    add 32
    ld e, a
    jr nc, .n
    inc d
.n:
    dec b
    jr nz, \1AttrBlit
    ret

; Fill B lines of C bytes with 0 from DE.
\1Erase:
    push de
    push bc
    xor a
.x:
    ld [de], a
    inc de
    dec c
    jr nz, .x
    pop bc
    pop de
    call \1Down
    dec b
    jr nz, \1Erase
    ret

; Wait for the next 60 Hz tick.
\1Wait:
    ldh a, [hFrame]
    ld b, a
.w:
    ldh a, [hFrame]
    cp b
    jr z, .w
    ret
ENDM
