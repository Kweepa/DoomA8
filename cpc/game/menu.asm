; Main menu (gbc/menu.asm, itself src/menu.asm): the same tree, input rules and text pages.
;   main: New game, Options, Controls, Read this!, Credits, Quit (a reset: back to BASIC / AMSDOS)
;   each submenu ends in Back
;   New game -> episode (E1 -> skill, E2 / E3 -> the order pages) -> skill (starts on Hurt me plenty)
;   Options: Volume 0..15 (left / right, wraps)
; Up / down move (wrap), fire selects, strafe (Shift, joystick fire 2) or Esc goes back. Text pages: fire, strafe,
; next weapon or Esc turns the page; back leaves. After E1M8 (wGameDone) the ending pages come first.
;
; The screen is split as the BBC menu's is: mode 0 for the logo, mode 1 below it for the 8 x 8 Doom
; font and the skull (platform.asm MenuSplit). 40 columns, on the game's 80 byte rows.
;
; The code is an overlay in GB bank 13: screen B's page (&4000, RAM configuration 0). The menu draws
; in screen A only. The level, if any, stays in page 4. The disk build loads the overlay each time;
; the snapshot starts with it in place and runs it once.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "ovgfx.inc"
INCLUDE "unpack.inc"

DEF MN_DATA EQU $5000              ; tools/cpc_dsk.py MENU_DATA
DEF SKULL_BLINK EQU 24              ; 60 Hz ticks per skull frame
DEF PAD_UP EQU $04
DEF PAD_DOWN EQU $08
DEF PAD_SELECT EQU $10
DEF PAD_BACK EQU $A0                ; strafe or Esc
DEF PAD_PAGE EQU $F0
DEF NM_BACK EQU $F0
DEF NM_START EQU $F1
DEF NM_ORDER EQU $F2
DEF NM_CTRL EQU $F3
DEF NM_HELP EQU $F4
DEF NM_CREDITS EQU $F5
DEF NM_QUIT EQU $F6

SECTION "menustub", ROM0

; Every ink and the border black.
AllBlack::
    ld e, 16
.i:
    ld b, $7F
    ld a, e
    OUTC_A
    ld a, $54
    OUTC_A
    dec e
    bit 7, e
    jr z, .i
    ret

; Run the menu: sets wDifficulty / wEffectsVol.
MenuRun::
IF DEF(DISK)
    call AllBlack                   ; (screen B may be showing)
    ld a, 13
    call OvLoad
ENDC
    ld a, 13
    ld [rROMB0], a
    call MenuRunB
    xor a                           ; split off, mode 0 again
    ld [wSplit], a
    OUTI_PORT $7F8C
    call AllBlack
    ret

; A = byte of the music stream at HL (it lives in the AI's page; the caller is the menu overlay, from
; the interrupt: nothing else in the menu changes the mapping).
MusPeek::
    ld a, 11
    ld [rROMB0], a
    ld a, [hl]
    push af
    ld a, 13
    ld [rROMB0], a
    pop af
    ret

SECTION "menures", WRAM0
wMusOn::    ds 1                    ; the menu music owns the AY: no effect ticks
wMusIrq::   ds 1                    ; nonzero: the interrupt calls MusTickB (the menu's bank is mapped)
wMusBusy::  ds 1                    ; it is in there now
wSplit::    ds 1                    ; nonzero: the interrupt splits the screen into mode 0 / mode 1
wSplitN::   ds 1                    ; interrupts since the one in vsync
wSplitInks:: ds 6                   ; pens 1..3 above the split, then below

IF DEF(DISK) || DEF(SNAMENU)
SECTION "menu", ROMX, BANK[13]
INCLUDE "menucon.inc"
wMenuId:      db 0
wMenuItem:    db 0
wMenuSize:    db 0
wMenuTextCol: db 0
wMenuSkullX:  db 0                  ; byte column of the skull
wMenuRow0:    db 0
wMenuStride:  db 0
wMenuStackD:  db 0
wMenuStkM:    ds 4
wMenuStkI:    ds 4
wMenuPadPrev: db 0
wMenuPressed: db 0
wMenuFrame:   db 0                  ; skull frame 0 closed / 1 eyes
wMenuTick:    db 0
wMenuSkullOn: db 0
wMenuPages:   db 0
wMenuPage:    db 0
wMenuText:    dw 0                  ; page table of the text being shown
wMenuLine:    db 0

    OVGFX Mn, 1

IF DEF(DISK)
    ZXUNPACK Mn

MnPack:   dw 0, 0                   ; the packed data's address and length (tools/cpc_dsk.py)

; The file holds the data packed, straight after the code: move it to the end of the page, then unpack
; it to where it was linked (MN_DATA), which it may overlap from below.
MnLoadData:
    ld a, [MnPack]
    ld l, a
    ld a, [MnPack + 1]
    ld h, a
    ld a, [MnPack + 2]
    ld c, a
    ld a, [MnPack + 3]
    ld b, a
    add hl, bc
    dec hl                          ; its last byte
    ld de, $7FFF
.m:
    ld a, [hl-]
    ld [de], a
    dec de
    dec bc
    ld a, b
    or c
    jr nz, .m
    ld h, d
    ld l, e
    inc hl
    ld de, MN_DATA
    jp MnUnpack
ENDC

MenuRunB:
IF DEF(DISK)
    call MnLoadData
ENDC
    xor a
    ld [wMenuId], a
    ld [wMenuItem], a
    ld [wMenuStackD], a
    ld [wMenuFrame], a
    ld [wMenuTick], a
    ld [wMenuSkullOn], a
    call MnSetup                    ; (every ink black)
    ld hl, MenuLogo
    ld de, OV_SCREEN + MENU_LOGO_X
    ld b, MENU_LOGO_H
    ld c, MENU_LOGO_BYTES
    call MnBlit
    ld hl, MenuPal
    call MnInks
    ld hl, MenuSplitInks
    ld de, wSplitInks
    ld b, 6
.inks:
    ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .inks
    ld a, $80                       ; nothing until a vsync has been seen
    ld [wSplitN], a
    ld a, 1
    ld [wSplit], a
    call MusStartB
    ld a, 1                         ; from here the interrupt ticks it, so drawing does not stall it
    ld [wMusIrq], a
    ld a, [wPadLive]
    ld [wMenuPadPrev], a
    ld a, [wGameDone]
    and a
    jr z, .menu
    xor a
    ld [wGameDone], a
    ld hl, TextEnding
    call MenuPages
.menu:
    call MenuDraw
.loop:
    call MenuFrame
    ld a, [wMenuPressed]
    and a
    jr z, .loop
    bit 2, a                        ; up
    call nz, MenuUp
    ld a, [wMenuPressed]
    bit 3, a                        ; down
    call nz, MenuDown
    ld a, [wMenuId]
    cp MENU_VOL_MENU
    call z, MenuVolInput
    ld a, [wMenuPressed]
    and PAD_BACK
    call nz, MenuEsc
    ld a, [wMenuPressed]
    and PAD_SELECT
    jr z, .loop
    call MenuSelect
    jr nc, .loop
    xor a
    ld [wMusIrq], a
    call MusStopB
    xor a
    ld [wPadLatch], a
    ret

; One 60 Hz tick: skull blink, newly pressed keys.
MenuFrame:
    call MnWait
    ld hl, wMenuTick
    inc [hl]
    ld a, [hl]
    cp SKULL_BLINK
    jr c, .pad
    ld [hl], 0
    ld hl, wMenuFrame
    ld a, [hl]
    xor 1
    ld [hl], a
    ld a, [wMenuSkullOn]
    and a
    call nz, MenuSkull
.pad:
    ld a, [wPadLive]
    ld b, a
    ld a, [wMenuPadPrev]
    cpl
    and b
    ld [wMenuPressed], a
    ld a, b
    ld [wMenuPadPrev], a
    ret

; A = item -> A = its row. Clobbers B, D.
MenuItemRow:
    ld b, a
    ld a, [wMenuStride]
    ld d, a
    ld a, [wMenuRow0]
    inc b
    jr .t
.l:
    add d
.t:
    dec b
    jr nz, .l
    ret

; DE = the skull's top left: 5 lines above the current item's text.
MenuSkullAt:
    ld a, [wMenuItem]
    call MenuItemRow
    dec a
    ld d, a
    ld e, 0
    call MnAt
    ld a, d
    add 3 * 8                       ; scanline 3 of the row above
    ld d, a
    ld a, [wMenuSkullX]
    add e
    ld e, a
    ret nc
    inc d
    ret

; The skull (current frame) beside the current item.
MenuSkull:
    call MenuSkullAt
    ld hl, MenuSkullArt
    ld a, [wMenuFrame]
    and a
    jr z, .draw
    ld hl, MenuSkullArt + MENU_SKULL_BYTES * MENU_SKULL_H
.draw:
    ld b, MENU_SKULL_H
    ld c, MENU_SKULL_BYTES
    jp MnBlit

; Clear everything below the logo (from the row the top item's skull reaches into).
MenuClearLower:
    ld hl, OV_SCREEN + (MENU_ROW0 - 1) * MN_ROW_BYTES   ; character rows 12..24, all 8 scanline blocks
    ld c, 8
.block:
    push hl
    ld de, (26 - MENU_ROW0) * MN_ROW_BYTES
.b:
    ld [hl], 0
    inc hl
    dec de
    ld a, d
    or e
    jr nz, .b
    pop hl
    ld a, h
    add 8
    ld h, a
    dec c
    jr nz, .block
    ret

; HL -> the current menu's definition.
MenuDef:
    ld a, [wMenuId]
    add a
    ld e, a
    ld d, 0
    ld hl, MenuDefs
    add hl, de
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ret

MenuDraw:
    call MenuClearLower
    call MenuDef
    ld a, [hl+]
    ld [wMenuSize], a
    ld a, [hl+]
    ld [wMenuTextCol], a
    ld a, [hl+]
    ld [wMenuSkullX], a
    ld a, [hl+]
    ld [wMenuRow0], a
    ld a, [hl+]
    ld [wMenuStride], a
    ld a, 1
    ld [wMenuSkullOn], a
    call MenuItems
    call MenuSkull
    ld a, [wPadLive]                ; no press carried over the redraw
    ld [wMenuPadPrev], a
    ret

; Title and items, the current one in white.
MenuItems:
    call MenuDef
    ld de, 5
    add hl, de
    ld a, MN_INK_YELLOW
    ld [MnColour], a
    ld a, [hl+]                     ; title row (0 = none)
    and a
    jr z, .items
    ld d, a
    ld a, [hl+]
    ld e, a
    push hl
    call MnAt
    pop hl
    call MnText
.items:
    ld c, 0
.item:
    ld a, [wMenuItem]
    cp c
    ld a, MN_INK_YELLOW
    jr nz, .ink
    ld a, MN_INK_WHITE
.ink:
    ld [MnColour], a
    push bc
    push hl
    ld a, c
    call MenuItemRow
    ld d, a
    ld a, [wMenuTextCol]
    ld e, a
    push de
    call MnAt
    pop bc                          ; B = row, C = column
    pop hl
    push bc
    call MnText                     ; line 1
    pop bc
    ld d, b
    inc d
    ld e, c
    push hl
    call MnAt
    pop hl
    call MnText                     ; line 2 (often empty)
    pop bc
    inc c
    ld a, [wMenuSize]
    cp c
    jr nz, .item
    ld a, [wMenuId]
    cp MENU_VOL_MENU
    ret nz
    ; fall through

; The volume digits on the Options row.
MenuVolDigits:
    ld a, MN_INK_YELLOW
    ld [MnColour], a
    ld a, [wMenuItem]
    cp MENU_VOL_ITEM
    jr nz, .ink
    ld a, MN_INK_WHITE
    ld [MnColour], a
.ink:
    ld a, [wMenuRow0]
    ld d, a
    ld a, [wMenuTextCol]
    add MENU_VOL_DIGITS
    ld e, a
    call MnAt
    ld a, [wEffectsVol]
    ld b, ' '
    cp 10
    jr c, .one
    sub 10
    ld b, '1'
.one:
    add '0'
    ld c, a
    ld a, b
    call MnChar
    ld a, c
    jp MnChar

; Move the skull: erase it, change the item, redraw.
MenuSetItem:
    push af
    call MenuSkullErase
    pop af
    ld [wMenuItem], a
    call MenuItems
    jp MenuSkull

MenuSkullErase:
    call MenuSkullAt
    ld b, MENU_SKULL_H
    ld c, MENU_SKULL_BYTES
    jp MnErase

MenuUp:
    ld a, [wMenuItem]
    and a
    jr nz, .dec
    ld a, [wMenuSize]
.dec:
    dec a
    jr MenuSetItem

MenuDown:
    ld a, [wMenuItem]
    inc a
    ld hl, wMenuSize
    cp [hl]
    jr c, .set
    xor a
.set:
    jp MenuSetItem

; Left / right on the volume row, 0..15 wrapping.
MenuVolInput:
    ld a, [wMenuItem]
    cp MENU_VOL_ITEM
    ret nz
    ld a, [wMenuPressed]
    and $03
    ret z
    ld b, a
    ld a, [wEffectsVol]
    bit 0, b                        ; right
    jr z, .l
    inc a
.l:
    bit 1, b                        ; left
    jr z, .st
    dec a
.st:
    and $0F
    ld [wEffectsVol], a
    jp MenuVolDigits

; Pop the menu stack.
MenuEsc:
    ld a, [wMenuStackD]
    and a
    ret z
    dec a
    ld [wMenuStackD], a
    ld c, a
    ld b, 0
    ld hl, wMenuStkM
    add hl, bc
    ld a, [hl]
    ld [wMenuId], a
    ld hl, wMenuStkI
    add hl, bc
    ld a, [hl]
    ld [wMenuItem], a
    jp MenuDraw

; Carry set = start the game (skill in wDifficulty).
MenuSelect:
    ld a, [wMenuId]
    add a
    add a
    add a
    ld b, a
    ld a, [wMenuItem]
    add b
    ld e, a
    ld d, 0
    ld hl, MenuNext
    add hl, de
    ld a, [hl]
    cp NM_BACK
    jr nz, .nb
    call MenuEsc
    and a
    ret
.nb:
    cp NM_QUIT
    jr z, MenuQuit
    cp NM_START
    jr nz, .ns
    ld a, [wMenuItem]
    ld [wDifficulty], a
    scf
    ret
.ns:
    ld hl, TextOrder
    cp NM_ORDER
    jr z, .pages
    ld hl, TextControls
    cp NM_CTRL
    jr z, .pages
    ld hl, TextReadthis
    cp NM_HELP
    jr z, .pages
    ld hl, TextCredits
    cp NM_CREDITS
    jr z, .pages
    ld hl, wMenuId                  ; a menu id
    cp [hl]
    jr z, .none
    ld c, a
    ld a, [wMenuStackD]             ; push
    ld e, a
    ld d, 0
    inc a
    ld [wMenuStackD], a
    ld hl, wMenuStkM
    add hl, de
    ld a, [wMenuId]
    ld [hl], a
    ld hl, wMenuStkI
    add hl, de
    ld a, [wMenuItem]
    ld [hl], a
    ld a, c
    ld [wMenuId], a
    cp 2                            ; skill: the cursor starts on Hurt me plenty
    ld a, 0
    jr nz, .it
    inc a
.it:
    ld [wMenuItem], a
    call MenuDraw
.none:
    and a
    ret
.pages:
    call MenuPages
    call MenuDraw
    and a
    ret

; Reset the machine: the firmware starts again and leaves the BASIC prompt, disk and all. This code is
; above &4000, so it carries on when the lower ROM covers the game's at &0000.
MenuQuit:
    xor a
    ld [wMusIrq], a
    call MusStopB                   ; the AY silent
    di
    call AllBlack
    OUTI_PORT $7FC0                 ; the base 64K
    OUTI_PORT $7F89                 ; lower ROM on, upper off, mode 1
    jp $0000

; menu id * 8 + item
MenuNext:
    db 1, 3, NM_CTRL, NM_HELP, NM_CREDITS, NM_QUIT, 0, 0
    db 2, NM_ORDER, NM_ORDER, NM_BACK, 0, 0, 0, 0
    db NM_START, NM_START, NM_START, NM_BACK, 0, 0, 0, 0
    db 3, NM_BACK, 0, 0, 0, 0, 0, 0

; MnText, with '^' switching between yellow and white.
MenuMarked:
    ld a, [hl+]
    and a
    ret z
    cp '^'
    jr z, .mark
    call MnChar
    jr MenuMarked
.mark:
    ld a, [MnColour]
    xor MN_INK_YELLOW ^ MN_INK_WHITE
    ld [MnColour], a
    jr MenuMarked

; HL = text (db pages; dw page...). Page: db lines, first row; per line db column, string.
MenuPages:
    ld a, [hl+]
    ld [wMenuPages], a
    ld a, l
    ld [wMenuText], a
    ld a, h
    ld [wMenuText + 1], a
    xor a
    ld [wMenuPage], a
    ld [wMenuSkullOn], a
.page:
    call MenuClearLower
    ld a, [wMenuPage]
    add a
    ld c, a
    ld b, 0
    ld a, [wMenuText]
    ld l, a
    ld a, [wMenuText + 1]
    ld h, a
    add hl, bc
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, [hl+]
    ld c, a                         ; lines
    ld a, [hl+]
    ld [wMenuLine], a
    ld a, MN_INK_YELLOW
    ld [MnColour], a
    ld a, c
    and a
    jr z, .wait
.line:
    ld a, [wMenuLine]
    ld d, a
    inc a
    ld [wMenuLine], a
    ld a, [hl+]
    ld e, a
    push hl
    push bc
    call MnAt
    pop bc
    pop hl
    call MenuMarked
    ld a, MN_INK_YELLOW
    ld [MnColour], a
    dec c
    jr nz, .line
.wait:
    ld a, [wPadLive]
    ld [wMenuPadPrev], a
.w:
    call MenuFrame
    ld a, [wMenuPressed]
    and PAD_PAGE
    jr z, .w
    and PAD_BACK
    ret nz
    ld hl, wMenuPage
    inc [hl]
    ld a, [wMenuPages]
    cp [hl]
    jp nz, .page
    ret

SECTION "menudata", ROMX[MN_DATA], BANK[13]
INCLUDE "menuov.inc"
MnFont:
INCLUDE "menufont.inc"
ENDC
