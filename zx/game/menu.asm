; Main menu on the Spectrum: cpc/game/menu.asm (itself gbc/menu.asm, src/menu.asm) with the drawing
; changed for screen 0 (zx/game/ovgfx.inc): the same tree, input rules and text pages.
;   main: New game, Options, Controls, Read this!, Credits (no Quit on the ZX: tools/zx_genmenu.py)
;   each submenu ends in Back
;   New game -> episode (E1 -> skill, E2 / E3 -> the order pages) -> skill (starts on Hurt me plenty)
;   Options: 1 (or fire on the row) steps Volume 0..15, wrapping; 2 (or fire, left, right) switches
;   Joystick between Kempston and Sinclair 1. Left / right on the volume row step it down / up.
; Items are numbered (tools/zx_genmenu.py) and the current one is white. Up / down move (wrap), fire
; selects, a digit key 1-5 picks and selects its item, Symbol Shift goes back. Text pages: fire or
; Symbol Shift turns the page; back leaves. After E1M8 (wGameDone) the ending
; pages come first.
;
; Logo in rows 0-9 (1bpp + attributes, tools/zx_genmenu.py), 32 columns of the 8 x 8 Doom font below.
; The code is an overlay in GB bank 13 (ZX bank 6) with the menu music player. The disk build loads it
; each time; the snapshot starts with it in place.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "zx80.inc"
INCLUDE "ovgfx.inc"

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
DEF NM_JOY EQU $F6
DEF NM_VOL EQU $F7

SECTION "menustub", ROM0

; Border black, screen 0 shown with every attribute black (the game draws into screen 1 next).
AllBlack::
    xor a
    OUTN_A $FE
    ld [wFlipReq], a                ; (first: the interrupt flips only on request)
    ld [wScr], a
    ld a, $C0
    ld [wDrawHi], a
    call OutPage
    ld hl, $5800
    ld de, $5801
    ld bc, $2FF
    ld [hl], 0
    LDIR_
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
    jp AllBlack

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

IF DEF(DISK) || DEF(SNAMENU)
SECTION "menu", ROMX, BANK[13]
INCLUDE "menuov.inc"
MnFont:
INCLUDE "menufont.inc"

wMenuId:      db 0
wMenuItem:    db 0
wMenuSize:    db 0
wMenuTextCol: db 0
wMenuRow0:    db 0
wMenuStride:  db 0
wMenuStackD:  db 0
wMenuStkM:    ds 4
wMenuStkI:    ds 4
wMenuPadPrev: db 0
wMenuPressed: db 0
wMenuItemsOn: db 0                  ; a menu (not a text page) is shown: digit keys pick items
wMenuPages:   db 0
wMenuPage:    db 0
wMenuText:    dw 0                  ; page table of the text being shown
wMenuLine:    db 0

    OVGFX Mn, 1

MenuRunB:
    xor a
    ld [wMenuId], a
    ld [wMenuItem], a
    ld [wMenuStackD], a
    ld [wMenuItemsOn], a
    ld [wWpnKey], a                 ; (KeyScan latches 1-5)
    call MnSetup                    ; (attributes black)
    ld hl, MenuLogo
    ld de, OV_SCREEN + MENU_LOGO_X
    ld b, MENU_LOGO_H
    ld c, MENU_LOGO_BYTES
    call MnBlit
    ld hl, MenuLogoAttr
    ld de, OV_ATTRS + MENU_LOGO_X
    ld b, MENU_LOGO_H / 8
    ld c, MENU_LOGO_BYTES
    call MnAttrBlit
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
    call z, MenuOptInput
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
    ld [wWpnKey], a                 ; no weapon change from a menu digit
    ret

; One 60 Hz tick: newly pressed keys. A digit 1-5 on a menu makes its item current and selects it.
MenuFrame:
    call MnWait
    ld a, [wPadLive]
    ld b, a
    ld a, [wMenuPadPrev]
    cpl
    and b
    ld [wMenuPressed], a
    ld a, b
    ld [wMenuPadPrev], a
    ld a, [wWpnKey]
    and a
    ret z
    ld b, a
    xor a
    ld [wWpnKey], a
    ld a, [wMenuItemsOn]
    and a
    ret z
    ld a, [wMenuSize]
    cp b
    ret c                           ; no such item
    ld a, b
    dec a
    call MenuSetItem
    ld a, PAD_SELECT
    ld [wMenuPressed], a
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

; Clear everything below the logo; MENU_ATTR in every cell there (text sets its own).
MenuClearLower:
    ld d, MENU_ROW0 - 1
    ld e, 0
    call MnAt
    ld b, (25 - MENU_ROW0) * 8
    ld c, 32
    call MnErase
    ld hl, OV_ATTRS + (MENU_ROW0 - 1) * 32
    ld bc, (25 - MENU_ROW0) * 32
.a:
    ld [hl], MENU_ATTR
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .a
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
    ld [wMenuRow0], a
    ld a, [hl+]
    ld [wMenuStride], a
    ld a, 1
    ld [wMenuItemsOn], a
    call MenuItems
    ld a, [wPadLive]                ; no press carried over the redraw
    ld [wMenuPadPrev], a
    ret

; Title and items, the current one in white.
MenuItems:
    call MenuDef
    ld de, 4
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
    call MenuVolDigits
    jp MenuJoyName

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

; A = the new current item: redraw the items.
MenuSetItem:
    ld [wMenuItem], a
    jp MenuItems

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

MenuOptInput:
    call MenuVolInput
    ; fall through
; Left / right on the joystick row: the next / previous joystick.
MenuJoyInput:
    ld a, [wMenuItem]
    cp MENU_JOY_ITEM
    ret nz
    ld a, [wMenuPressed]
    and $03
    ret z
    ld b, a
    ld a, [wJoyMode]                ; left or right: the other one
    xor 1
    ld [wJoyMode], a
    call MenuJoyName
    ; fall through
; After a joystick change the same keys may mean something else (Sinclair 2's right is the digit 2):
; nothing more until every key is up.
MenuJoyRelease:
    call MnWait
    ld a, [wPadLive]
    and a
    jr nz, MenuJoyRelease
    ld bc, $F7FE
    IN_A_C
    cpl
    and $1F
    jr nz, MenuJoyRelease
    xor a
    ld [wWpnKey], a
    ld [wMenuPadPrev], a
    ret

; The joystick's name on its Options row.
MenuJoyName:
    ld a, MN_INK_YELLOW
    ld [MnColour], a
    ld a, [wMenuItem]
    cp MENU_JOY_ITEM
    jr nz, .ink
    ld a, MN_INK_WHITE
    ld [MnColour], a
.ink:
    ld a, [wMenuStride]
    ld b, a
    ld a, [wMenuRow0]
    add b
    ld d, a
    ld a, [wMenuTextCol]
    add MENU_JOY_NAME
    ld e, a
    ld hl, JoyNames
    ld a, [wJoyMode]
    and a
    jr z, .at
    ld hl, JoyNames + 11
.at:
    push hl
    call MnAt                       ; (DE: the screen address MnText draws at)
    pop hl
    jp MnText
JoyNames:                           ; 10 characters each
    db "Kempston  ", 0
    db "Sinclair 1", 0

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
    cp NM_VOL
    jr nz, .nv
    ld a, [wEffectsVol]             ; 1 or fire on the volume row: one louder, 15 -> 0
    inc a
    and $0F
    ld [wEffectsVol], a
    call MenuVolDigits
    and a
    ret
.nv:
    cp NM_JOY
    jr nz, .nj
    ld a, [wJoyMode]                ; 2 or fire on the joystick row: the other one
    xor 1
    ld [wJoyMode], a
    call MenuJoyName
    call MenuJoyRelease
    and a
    ret
.nj:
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

; menu id * 8 + item
MenuNext:
    db 1, 3, NM_CTRL, NM_HELP, NM_CREDITS, 0, 0, 0
    db 2, NM_ORDER, NM_ORDER, NM_BACK, 0, 0, 0, 0
    db NM_START, NM_START, NM_START, NM_BACK, 0, 0, 0, 0
    db NM_VOL, NM_JOY, NM_BACK, 0, 0, 0, 0, 0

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
    ld [wMenuItemsOn], a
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
ENDC
