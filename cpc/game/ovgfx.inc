; Drawing for the menu and intermission overlays: screen A only (the overlay itself sits in screen B's
; page), 200 lines. OVGFX emits the routines with label prefix \1; each overlay has its own
; copy. \2 = how text is drawn:
;   0: mode 0, 20 columns of 8 fat pixels, the 8 x 8 font at double height (intermission)
;   1: mode 1, 40 columns of 8 pixels, 8 x 8 font (menu, below the mode split);
;      inks MN_INK_*
DEF OV_SCREEN EQU $C000
DEF MN_ROW_BYTES EQU 80             ; CRTC R1 = 40 (video.asm ROW_BYTES)
DEF INK_WHITE EQU $C0               ; both pixels of a byte in pen 1
DEF INK_YELLOW EQU $0C              ; pen 2
DEF INK_RED EQU $CC                 ; pen 3
DEF MN_INK_WHITE EQU $F0            ; mode 1: all four pixels of a byte in pen 1
DEF MN_INK_YELLOW EQU $0F           ; pen 2

MACRO OVGFX
\1Colour:   db 0
\1Rows:     db 0

; Show screen A, blank and with every ink black.
\1Setup:
    call AllBlack
    call WaitVSync
    OUTI_PORT $BC0C
    OUTI_PORT $BD30
    ld a, $40                       ; the game draws in &4000 next
    ld [wDrawHi], a
    ; fall through
\1Clear:
    ld hl, OV_SCREEN
    ld bc, $4000
.c:
    ld [hl], 0
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .c
    ret

; HL = 17 Gate Array values: pens 0..15, border.
\1Inks:
    ld e, 0
.i:
    ld b, $7F
    ld a, e
    OUTC_A
    ld a, [hl+]
    OUTC_A
    inc e
    ld a, e
    cp 17
    jr nz, .i
    ret

; D = character row, E = text column -> DE = screen address.
\1At:                                  ; clobbers BC
    ld l, d
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld b, h                         ; x 16
    ld c, l
    add hl, hl
    add hl, hl                      ; x 64: + x 16 = x 80
    add hl, bc
    ld a, e
    add a                           ; 2 bytes a column (mode 1)
IF \2 == 0
    add a                           ; 4 (mode 0)
ENDC
    ld c, a
    ld b, 0
    add hl, bc
    ld a, h
    add HIGH(OV_SCREEN)
    ld d, a
    ld e, l
    ret

; DE = screen address -> the scanline below. Clobbers A.
\1Down:
    ld a, d
    add 8
    ld d, a
    ret nc
    ld a, e                         ; past the last scanline: next character row
    add LOW($C000 + MN_ROW_BYTES)
    ld e, a
    ld a, d
    adc HIGH($C000 + MN_ROW_BYTES)
    ld d, a
    ret

; A = character, DE = screen address (top line); ink \1Colour. Returns DE one column on. Keeps HL, BC.
IF \2 == 1
\1Char:
    push hl
    push bc
    push de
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
    ld a, [hl]                      ; left four pixels, in both nibbles (the ink picks the pen's bits)
    and $F0
    ld c, a
    rrca
    rrca
    rrca
    rrca
    or c
    ld c, a
    ld a, [\1Colour]
    and c
    ld [de], a
    inc de
    ld a, [hl+]                     ; right four
    and $0F
    ld c, a
    rlca
    rlca
    rlca
    rlca
    or c
    ld c, a
    ld a, [\1Colour]
    and c
    ld [de], a
    dec de
    call \1Down
    dec b
    jr nz, .row
    pop de
    inc de
    inc de
    pop bc
    pop hl
    ret
ELSE
\1Char:
    push hl
    push bc
    push de
    sub 32
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld bc, \1Font
    add hl, bc
    ld a, 8
    ld [\1Rows], a
.row:                               ; each font row on two scanlines of one character row
    ld a, [hl+]
    ld b, a
    push de
    REPT 4                          ; two font pixels a byte
    ld c, 0
    sla b
    jr nc, .l\@
    ld c, $AA
.l\@:
    sla b
    jr nc, .r\@
    ld a, c
    or $55
    ld c, a
.r\@:
    ld a, [\1Colour]
    and c
    ld [de], a
    ld c, a
    ld a, d
    add 8                           ; the scanline below (characters start on even ones)
    ld d, a
    ld a, c
    ld [de], a
    ld a, d
    sub 8
    ld d, a
    inc de
    ENDR
    pop de
    call \1Down
    call \1Down
    ld a, [\1Rows]
    dec a
    ld [\1Rows], a
    jr nz, .row
    pop de
    inc de
    inc de
    inc de
    inc de
    pop bc
    pop hl
    ret
ENDC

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
    ld a, c
.x:
    push af
    ld a, [hl+]
    ld [de], a
    inc de
    pop af
    dec a
    jr nz, .x
    pop de
    call \1Down
    dec b
    jr nz, \1Blit
    ret

; As \1Blit, pen 0 pixels left alone.
\1Masked:
    push de
    push bc
.x:
    ld a, [hl+]
    ld b, a
    push hl
    ld h, 0
    and $AA
    jr z, .l
    ld h, $AA
.l:
    ld a, b
    and $55
    jr z, .r
    ld a, h
    or $55
    ld h, a
.r:
    ld a, h
    cpl
    ld h, a
    ld a, [de]
    and h
    or b
    ld [de], a
    inc de
    pop hl
    dec c
    jr nz, .x
    pop bc
    pop de
    call \1Down
    dec b
    jr nz, \1Masked
    ret

; Fill B lines of C bytes with 0 from DE.
\1Erase:
    push de
    ld a, c
.x:
    push af
    xor a
    ld [de], a
    inc de
    pop af
    dec a
    jr nz, .x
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
