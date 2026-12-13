; ZX video: 256 x 192 1bpp + attributes. View 224 x 160 hi-res in character rows 0-19, bytes 2..29
; (square coordinates, no halving: tools/cpc_spec.py's 224 x 160 is the pixel grid). HUD in rows 20-23.
; Screens: 0 at &4000 (bank 5) and 1 at &C000 (bank 7, mapped by ScreenIn). wDrawHi is the high byte
; of the one being drawn, as on the CPC.
;
; Colour is per attribute cell: the view has the room's paper and ink (A8 hue, tools/zx_gamedata.py
; RoomAttr), the byte columns either side of it are the border colour on itself (ClearView's interrupt
; can leave two stray bytes there), the HUD has the A8 HUD colours. Everything drawn in the view is ink.
;
; The routines that write the screen run with bank 7 mapped, so their code and tables are in GB bank 16
; (ZX bank 7 above screen 1); the entry points here in resident memory map it around them.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "zx80.inc"
INCLUDE "a8const.inc"

DEF VIEW_X      EQU 2               ; first byte of the view in a row
DEF VIEW_BYTES  EQU 28
DEF VIEW_CROWS  EQU 20
DEF HUD_CROW    EQU 20
DEF ATTRS       EQU $1800           ; attribute offset in a screen
DEF FACE_COL    EQU 14              ; BBC face: 4 cells x 3 rows (21-23), between health and armour
DEF FACE_CROW   EQU 21
DEF KEY_COL     EQU 27              ; HUD column 16 (key cards) on screen

SECTION "zxtabres", ROM0
INCLUDE "zxtabres.inc"              ; InkTab, RoomAttr, HUD attributes (read from banked HUD code)

SECTION "video", ROM0

; Interrupts off. Border black, draw buffer screen 1 (screen 0 is shown).
VideoInit::
    ld a, $C0
    ld [wDrawHi], a
    xor a
    ld [wCpcHud0], a
    ld [wCpcHud1], a
    ld [wBorderC], a
    OUTN_A $FE
    ld [wBorderAttr], a
    ld a, $07
    ld [wViewAttr], a
    ld a, 1
    ld [wFaceLook], a
    ret

; Both screens to paper 0 and black attributes; everything (attributes, HUD, face) redrawn into each
; buffer the next time it is drawn.
ClearScreens::
    ld hl, wCpcShown
    ld b, 2 * 80
.hud:
    ld [hl], $FF
    inc hl
    dec b
    jr nz, .hud
    ld a, 3
    ld [wAttrDirty], a
    ld [wFaceFull], a
    call ScreenIn
    ld h, $40
    call .one
    ld h, $C0
    call .one
    jp ScreenOut
.one:
    ld l, 0
    ld d, h
    ld e, 1
    ld bc, $1AFF
    ld [hl], 0
    LDIR_
    ret

; Show the buffer just drawn: the interrupt switches at the next frame start. Then the other one is the
; draw buffer, still on screen until FlipWait.
Flip::
    ld a, 1
    ld [wFlipReq], a
    ld a, [wDrawHi]
    xor $80
    ld [wDrawHi], a
    ret

; Until the interrupt has made the flip. Returns at once if it already has.
FlipWait::
    ld hl, wFlipReq
.v:
    ld a, [hl]
    and a
    jr nz, .v
    ret

; Wait for the next interrupt. Interrupts must be on.
WaitVSync::
    ld hl, wVsyncs
    ld a, [hl]
.v:
    cp [hl]
    jr z, .v
    ret

ClearView::
    call ScreenIn
    call ClearBody
    call RedRestore
    jp ScreenOut

; B = x0, C = y0, D = x1, E = y1 (224 x 160, inside it). Ink ORed. Clobbers all.
DrawLine::
    ld a, [wDrawHi]
    cp $40
    jp z, LineBody                  ; screen 0: nothing to map
    call ScreenIn
    call LineBody
    jp ScreenOut

; B = x (0..223), C = y (0..159): one pixel. Clobbers A, E, HL.
PlotInk::
    call ScreenIn
    call PlotBody
    jp ScreenOut

; BC = image (splats bank 7, enemy muzzles resident): db wb, h, ox, oy then wb columns of h bytes, at byte column
; wStampCol of the view, row wStampY.
StampImage::
    call ScreenIn
    call StampBody
    call StampRed
    jp ScreenOut

; ---- weapon ------------------------------------------------------------------------------------
; The Game Boy build's sprites at their own size (tools/zx_gamedata.py weapons) as row runs in bank 7,
; ORed in as the GBC's OBJs are (no mask). Placement as gbc/wpn.asm WpnVBlankBody: body bottom on the
; view's bottom + dy, flash 15 pixels above the body's top (chainsaw: on it).
WpnDraw::
    ld a, [wHP]
    and a
    ret z
    ld a, [wBodyFrame]
    cp $FF
    ret z
    call ScreenIn
    call WpnArt
    inc hl
    ld d, [hl]                      ; height
    dec hl
    ld a, [wWpnDy]                  ; pixels (signed), down positive
    ld e, a
    ld a, 160
    sub d
    add e
    ld [wWpnTop], a                 ; may be >= 160: rows below the view are skipped
    call WpnBlit
    ld a, [wFlashFrame]
    cp $FF
    jp z, ScreenOut
    call WpnArt
    ld a, [wWpnCur]
    cp 5                            ; WPN_SAW: the flash sits on the body
    ld b, 0
    jr z, .fdy
    ld b, 15
.fdy:
    ld a, [wWpnTop]
    sub b
    ld [wWpnTop], a
    call WpnBlit
    jp ScreenOut

; A = frame id -> HL = its art.
WpnArt:
    add a
    ld l, a
    ld h, 0
    ld de, WpnFrameTab
    add hl, de
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ret

; ---- HUD ---------------------------------------------------------------------------------------
; gbc/hud.asm keeps wHudRows (4 rows of 20 characters, ASCII - 32) and flags changed rows in wHudDirty;
; each buffer redraws a flagged row the next time it is drawn, only the cells that differ from what it
; shows (wCpcShown, 80 per buffer). Attributes and the face are redrawn per buffer the same way.
HudBlit::
    ld a, [wHudDirty]
    ld b, a
    ld hl, wCpcHud0
    or [hl]
    ld [hl+], a
    ld a, b
    or [hl]
    ld [hl], a
    xor a
    ld [wHudDirty], a
    call ScreenIn
    call HudBody
    jp ScreenOut

; gbc/hud.asm PaletteUpdate: A = the room's A8 paper byte; wPalBorder = A8 surround colour. Called from
; banked code: it only sets the colours and marks both buffers' attributes for redrawing; the border is
; written at once.
CpcPalette::
    ld c, a
    and $FE                         ; the A8 ignores bit 0
    ld a, $07                       ; black paper stays black (white ink)
    jr z, .attr
    ld a, c
    swap a
    and $0F
    ld e, a
    ld d, 0
    ld hl, RoomAttr
    add hl, de
    ld a, [hl]
.attr:
    ld [wRoomAttr], a
    call RoomTintAttr
    ld [wViewAttr], a
    ld a, [wPalBorder]
    srl a
    ld e, a
    ld d, 0
    ld hl, InkTab
    add hl, de
    ld a, [hl]
    and 7
    ld [wBorderC], a
    OUTN_A $FE
    ld b, a
    add a
    add a
    add a
    or b
    ld [wBorderAttr], a             ; paper = ink = border
    ld a, 3
    ld [wAttrDirty], a
    ret

; HL = HUD cell: the last game frame in ms as three digits (wRawDt "VBlanks" * 16.7, 999 max).
CpcFrameMs::
    push hl
    ld a, [wRawDt]
    cp 59
    jr c, .ok
    ld a, 59
.ok:
    ld e, a                         ; ms = 17 n - n / 4
    ld d, 0
    ld h, d
    ld l, a
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, de
    srl a
    srl a
    ld e, a
    ld a, l
    sub e
    ld l, a
    jr nc, .nb
    dec h
.nb:
    ld d, h
    ld e, l                         ; DE = ms
    pop hl
    ld bc, -100
    call .digit
    ld bc, -10
    call .digit
    ld a, e
    add "0" - 32
    ld [hl+], a
    ret
.digit:                             ; DE / -BC -> character at HL, DE = remainder
    ld a, "0" - 32 - 1
.d:
    inc a
    push hl
    ld h, d
    ld l, e
    add hl, bc
    bit 7, h
    jr nz, .over
    ld d, h
    ld e, l
    pop hl
    jr .d
.over:
    pop hl
    ld [hl+], a
    ret

; ---- the BBC face (src/bbc/bbcface.asm) ----------------------------------------------------------
; Looks left / centre / right with odds 1:2:1 after a wait of 13 + rnd * 3 / 16 interrupts (260-1200
; ms at 50 Hz, as the BBC counts vsyncs). Only the eye row changes; each buffer redraws it once.
FaceInit::
    ld a, 1
    ld [wFaceLook], a
    ld a, 3
    ld [wFaceFull], a
    xor a
    ld [wFaceEyes], a
    ld a, [wVsyncs]
    add 13
    ld [wFaceDue], a
    ret

; Once per game frame.
FaceTick::
    ld a, [wFaceDue]
    ld b, a
    ld a, [wVsyncs]
    sub b
    bit 7, a
    ret nz                          ; not yet
    call Rnd
    ld b, a
    rlca
    rlca
    and 3                           ; rnd >> 6: 0 left, 1 / 3 centre, 2 right
    cp 3
    jr nz, .look
    ld a, 1
.look:
    ld c, a
    ld a, b                         ; wait 13 + rnd * 3 / 16
    ld l, a
    ld h, 0
    add hl, hl
    ld e, b
    ld d, 0
    add hl, de
    ld a, l
    srl h
    rra
    srl h
    rra
    srl h
    rra
    srl h
    rra
    add 13
    ld b, a
    ld a, [wVsyncs]
    add b
    ld [wFaceDue], a
    ld a, [wFaceLook]
    cp c
    ret z
    ld a, c
    ld [wFaceLook], a
    ld a, 3
    ld [wFaceEyes], a
    ret

; HL = draw-buffer address of view row C, byte A (0..31). Clobbers A.
MACRO ROWADDR
    ld l, c
    ld h, HIGH(RowLo)
    add [hl]
    inc h
    ld h, [hl]
    ld l, a
    ld a, [wDrawHi]
    add h
    ld h, a
ENDM

; HL one pixel row down / up (either buffer). Clobbers A.
MACRO SCANDOWN
    inc h
    ld a, h
    and 7
    jr nz, .sd\@
    ld a, l
    add 32
    ld l, a
    jr c, .sd\@
    ld a, h
    sub 8
    ld h, a
.sd\@:
ENDM
MACRO SCANUP
    ld a, h
    dec h
    and 7
    jr nz, .su\@
    ld a, l
    sub 32
    ld l, a
    jr c, .su\@
    ld a, h
    add 8
    ld h, a
.su\@:
ENDM

; ---- lines (tools/gbc_genlines.py ref_line, x not halved): resident, so a frame drawn into screen 0
; maps nothing --------------------------------------------------------------------------------------
SECTION "zxrows", ROM0, ALIGN[8]
INCLUDE "zxrows.inc"                ; RowLo, RowHi (256 each), MaskTab

SECTION "lines", ROM0
INCLUDE "zxlines.inc"               ; XDown, XUp (+ entry tables)

LineBody:
    ld a, d
    sub b
    jr nc, .ordered
    ld h, b
    ld b, d
    ld d, h
    ld h, c
    ld c, e
    ld e, h
    ld a, d
    sub b
.ordered:
    ld d, a                         ; D = dx
    ld a, e
    sub c
    jr nc, .down
    NEGA
    ld e, a                         ; E = dy
    ld a, d
    and a
    jr nz, .up
    ld a, c                         ; vertical going up: draw it down from the top end
    sub e
    ld c, a
    jr .vert
.up:
    ld a, 1
    jr .dir
.down:
    ld e, a
    ld a, d
    and a
    jr z, .vert
    xor a
.dir:
    ld [wLup], a
    push de
    call .start                     ; HL = first byte, C = mask
    pop de
    ld a, d
    cp e
    jr c, .ymajor
    ; x-major: A = err dx / 2, B = dx + 1 pixels, C = dy, D = dx, E = the byte being collected
    push hl
    ld hl, XDownTab
    ld a, [wLup]
    and a
    jr z, .xt
    ld hl, XUpTab
.xt:
    ld a, [wLx]
    and 7
    add a
    add l
    ld l, a
    jr nc, .xn
    inc h
.xn:
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    LD_MEM_HL .jp + 1
    pop hl
    ld a, d
    inc a
    ld b, a
    ld c, e
    ld a, d
    srl a
    ld e, 0
.jp:
    jp 0
.ymajor:                            ; B = dy + 1, D = dy, err E = dy / 2, the loop subtracts dx
    ld a, d
    ld [YDown.s + 1], a
    ld [YUp.s + 1], a
    ld a, e
    inc a
    ld b, a
    ld d, e
    srl e
    ld a, [wLup]
    and a
    jp z, YDown
    jp YUp
.vert:                              ; B = x, C = top y, E = dy
    inc e
    ld a, c
    ld [wLy], a
    push de
    call .start
    pop de
    ld b, e
    jp VLine

; B = x, C = y -> HL = byte, C = mask; wLx = x.
.start:
    ld a, b
    ld [wLx], a
    and 7
    add LOW(MaskTab)
    ld l, a
    ld h, HIGH(MaskTab)
    ld e, [hl]
    ld a, b
    rrca
    rrca
    rrca
    and $1F
    add VIEW_X
    ROWADDR
    ld c, e
    ret

YDown:
    ld a, [hl]
    or c
    ld [hl], a
    SCANDOWN
    ld a, e
.s:
    sub 0
    jr nc, .k
    add d
    rrc c
    jr nc, .k
    inc l
.k:
    ld e, a
    DJNZ_ YDown
    ret

YUp:
    ld a, [hl]
    or c
    ld [hl], a
    SCANUP
    ld a, e
.s:
    sub 0
    jr nc, .k
    add d
    rrc c
    jr nc, .k
    inc l
.k:
    ld e, a
    DJNZ_ YUp
    ret

; HL = top byte, C = mask, B = pixels, wLy = top row. Inside a character row the 8 scanlines differ
; only in H bits 0-2 and are visited in Gray code order (0 1 3 2 6 7 5 4).
MACRO VPIX
    ld a, [hl]
    or c
    ld [hl], a
ENDM
VLine:
    ld a, [wLy]
    and 7
    jr z, .rows
.head:
    VPIX
    dec b
    ret z
    inc h
    ld a, h
    and 7
    jr nz, .head
    ld a, l
    add 32
    ld l, a
    jr c, .rows
    ld a, h
    sub 8
    ld h, a
.rows:
    ld a, b
    sub 8
    jr c, .tail
    ld b, a
    VPIX
    set 0, h
    VPIX
    set 1, h
    VPIX
    res 0, h
    VPIX
    set 2, h
    VPIX
    set 0, h
    VPIX
    res 1, h
    VPIX
    res 0, h
    VPIX
    res 2, h
    ld a, b
    and a
    ret z
    ld a, l
    add 32
    ld l, a
    jr nc, .rows
    ld a, h
    add 8
    ld h, a
    jr .rows
.tail:
    ld a, b
    and a
    ret z
.t:
    VPIX
    inc h
    DJNZ_ .t
    ret

; ================================================================================================
; Bank 7: everything below runs with screen 1's bank mapped (inside ScreenIn).
SECTION "zxtables", ROMX, BANK[16]
INCLUDE "zxtables.inc"              ; HudGlyphs

SECTION "zxface", ROMX, BANK[16]
INCLUDE "zxface.inc"                ; FaceGfx

SECTION "video7", ROMX, BANK[16]

; Fill the draw buffer's view with paper: per third, one pass per scanline, 14 pushes a row. SP is in
; the screen, interrupts on (the interrupt switches stacks; its return address lands in the not yet
; cleared part of the row or in bytes 0-1, which the attributes hide).
ClearBody:
    LD_NN_SP .sp + 1
    ld a, [wDrawHi]
    ld h, a
    ld l, VIEW_X + VIEW_BYTES       ; end of row 0
    ld de, 0
    ld c, 16                        ; thirds 0 and 1: 8 scanlines of 8 character rows
.full:
    ld b, 8
.f:
    ld sp, hl
    REPT VIEW_BYTES / 2
    push de
    ENDR
    ld a, l
    add 32
    ld l, a
    DJNZ_ .f
    ld l, VIEW_X + VIEW_BYTES
    inc h
    dec c
    jr nz, .full
    ld c, 8                         ; third 2: character rows 16-19
.part:
    ld b, 4
.p:
    ld sp, hl
    REPT VIEW_BYTES / 2
    push de
    ENDR
    ld a, l
    add 32
    ld l, a
    DJNZ_ .p
    ld l, VIEW_X + VIEW_BYTES
    inc h
    dec c
    jr nz, .part
.sp:
    ld sp, 0
    ret

PlotBody:
    ld a, b
    and 7
    ld e, a
    ld a, LOW(MaskTab)
    add e
    ld l, a
    ld h, HIGH(MaskTab)
    ld e, [hl]
    ld a, b
    rrca
    rrca
    rrca
    and $1F
    add VIEW_X
    ROWADDR
    ld a, [hl]
    or e
    ld [hl], a
    ret

StampBody:
    ld a, [bc]
    inc bc
    ld [wStampWB], a
    ld a, [bc]
    inc bc
    ld [wStampH], a
    inc bc
    inc bc
    xor a
.colk:
    ld [wStampK], a
    ld e, a
    ld a, [wStampCol]
    add e
    add VIEW_X
    push bc
    ld d, a
    ld a, [wStampY]
    ld c, a
    ld a, d
    ROWADDR
    pop bc
    ld a, [wStampH]
    ld d, a
.rows:
    ld a, [bc]
    inc bc
    or [hl]
    ld [hl], a
    SCANDOWN
    dec d
    jr nz, .rows
    ld a, [wStampK]
    inc a
    ld e, a
    ld a, [wStampWB]
    cp e
    ld a, e
    jr nz, .colk
    ret

; After StampBody: a red stamp (wStampPlane 1: blood, enemy muzzle) turns the ink of its cells red,
; paper kept (the room's lines in those cells go red too). The rows touched are remembered per buffer.
StampRed:
    ld a, [wStampPlane]
    and a
    ret z
    ld a, [wStampY]
    ld c, a
    ld a, [wStampH]
    add c
    dec a
    rrca
    rrca
    rrca
    and $1F
    cp VIEW_CROWS
    jr c, .in
    ld a, VIEW_CROWS - 1            ; (never into the HUD)
.in:
    ld b, a                         ; last character row
    ld a, c
    rrca
    rrca
    rrca
    and $1F
    ld c, a                         ; first
    ld a, b
    sub c
    inc a
    ld b, a                         ; rows
    ld a, [wStampCol]
    ld d, a
    ld a, [wStampWB]
    ld e, a
    ; fall through
; C = first character row, B = rows, D = first view byte column, E = columns: red ink there in the draw
; buffer, paper kept; the rows are remembered for RedRestore.
RedCells:
    push de
    call RedRows                    ; HL = this buffer's record
    ld a, [hl]                      ; widen it: first row min, last row max
    cp c
    jr c, .lo
    ld [hl], c
.lo:
    inc hl
    ld a, c
    add b
    cp [hl]
    jr c, .hi
    ld [hl], a                      ; (one past the last)
.hi:
    pop de
    ld l, c                         ; HL = attribute of row C, column D
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, d
    add VIEW_X
    add l
    ld l, a
    ld a, [wDrawHi]
    add HIGH(ATTRS)
    add h
    ld h, a
    ld a, [wViewAttr]
    and $F8
    or 2                            ; red ink
    ld d, a
.row:
    push hl
    ld c, e
.c:
    ld [hl], d
    inc l
    dec c
    jr nz, .c
    pop hl
    ld a, l
    add 32
    ld l, a
    jr nc, .n
    inc h
.n:
    DJNZ_ .row
    ret

; HL = the draw buffer's red rows record (first row, one past the last; first >= last: none).
RedRows:
    ld hl, wRed0
    ld a, [wDrawHi]
    cp $40
    ret z
    inc hl
    inc hl
    ret

; At the start of a buffer's frame: its red rows back to the view attribute.
RedRestore:
    call RedRows
    ld a, [hl]
    ld [hl], 32                     ; empty again
    inc hl
    ld b, [hl]
    ld [hl], 0
    ld c, a
    ld a, b
    sub c
    ret c
    ret z
    ld b, a                         ; rows
    ld l, c
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, l
    add VIEW_X
    ld l, a
    ld a, [wDrawHi]
    add HIGH(ATTRS)
    add h
    ld h, a
    ld a, [wViewAttr]
    ld e, a
.row:
    ld c, VIEW_BYTES
.c:
    ld [hl], e
    inc l
    dec c
    jr nz, .c
    ld a, l
    add 32 - VIEW_BYTES
    ld l, a
    jr nc, .n
    inc h
.n:
    DJNZ_ .row
    ret

; HL = art (db first view byte, rows; then per row runs `db gap, n, n bytes`, ended by $FF), top row
; wWpnTop (rows 0..159 are drawn).
WpnBlit:
    ld a, [hl+]
    add VIEW_X
    ld e, a                         ; E = screen byte of the left edge
    ld a, [hl+]
    ld b, a                         ; B = rows
    ld a, [wWpnTop]
    ld c, a
    ld a, 160
    sub c
    ret c
    ret z                           ; all of it below the view
    cp b
    jr c, .clip
    ld a, b
.clip:
    ld b, a                         ; rows to draw
    push hl
    ld a, e
    ROWADDR
    EXDEHL                          ; DE = screen address of the left edge
    pop hl                          ; HL = runs
.row:
    push de
.run:
    ld a, [hl+]
    cp $FF
    jr z, .eol
    add e                           ; (inside one screen line: no carry)
    ld e, a
    ld c, [hl]
    inc hl
.b:
    ld a, [de]
    or [hl]
    ld [de], a
    inc hl
    inc e
    dec c
    jr nz, .b
    jr .run
.eol:
    pop de
    EXDEHL
    SCANDOWN
    EXDEHL
    DJNZ_ .row
    ret

; ---- HUD, attributes, face for the draw buffer ------------------------------------------------------
HudBody:
    ld a, [wDrawHi]
    cp $C0
    ld a, 1
    jr nz, .bit
    inc a
.bit:
    ld [wBufBit], a
    ld b, a
    ld a, [wAttrDirty]
    and b
    call nz, AttrBody
    call HudColAttr
    ld a, [wBufBit]
    ld b, a
    ld a, [wFaceFull]
    and b
    call nz, FaceFullBody
    ld a, [wBufBit]
    ld b, a
    ld a, [wFaceEyes]
    and b
    call nz, FaceEyesBody
    ld hl, wCpcHud0
    ld a, [wBufBit]
    cp 1
    jr z, .buf
    inc hl
.buf:
    ld a, [hl]
    and a
    ret z
    ld [hl], 0
    ld [wHudTodo], a
    xor a
.row:
    ld [wHudRow], a
    ld hl, wHudTodo
    ld c, a
    ld a, [hl]
    srl a
    ld [hl], a
    call c, HudDrawRow
    ld a, [wHudRow]
    inc a
    cp 4
    jr nz, .row
    ret

; C = HUD row 0..3 -> character row 20 + C of the draw buffer. Row 0 (message) is columns 6-25; the stat
; rows spread their columns over the screen by StatCol (ammo, health, face, armour, keys).
HudDrawRow:
    ld a, c
    add a
    add a
    ld b, a
    add a
    add a
    add b                           ; 20 * row
    ld e, a
    ld d, 0
    ld hl, wHudRows
    add hl, de
    LD_MEM_HL wHudText
    ld hl, wCpcShown                ; the same cells of this buffer's copy
    add hl, de
    ld a, [wBufBit]
    cp 1
    jr z, .shown
    ld de, 80
    add hl, de
.shown:
    LD_MEM_HL wCpcShownPtr
    ld a, [wDrawHi]                 ; character rows 16-23 are the last third: &1000 + (row - 16) * 32
    add $10
    ld h, a
    ld a, c
    add HUD_CROW - 16
    rrca
    rrca
    rrca
    ld l, a                         ; (row - 16) * 32
    ld [wHudRowL], a
    ld a, c
    and a
    ld a, 6
    jr z, .first
    ld a, [StatCol]
.first:
    add l
    ld l, a
    LD_MEM_HL wHudScr
    xor a
.ch:
    ld [wHudCol], a
    LD_HL_MEM wHudText
    ld a, [hl+]
    LD_MEM_HL wHudText
    LD_HL_MEM wCpcShownPtr
    cp [hl]
    ld [hl], a
    inc hl
    LD_MEM_HL wCpcShownPtr
    jr z, .next                     ; already on screen
    ld b, a
    LD_HL_MEM wHudScr
    ld d, h
    ld e, l
    ld a, b
    and a
    jr z, .blank
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld bc, HudGlyphs
    add hl, bc
    ld b, 8
.line:
    ld a, [hl+]
    ld [de], a
    inc d
    dec b
    jr nz, .line
    jr .next
.blank:
    ld b, 8
    xor a
.bl:
    ld [de], a
    inc d
    dec b
    jr nz, .bl
.next:
    LD_HL_MEM wHudScr
    inc l
    ld a, [wHudRow]
    and a
    jr z, .step
    ld a, [wHudCol]                 ; stat row: the next column's place
    inc a
    ld e, a
    ld d, 0
    ld hl, StatCol
    add hl, de
    ld a, [wHudRowL]
    add [hl]
    LD_HL_MEM wHudScr
    ld l, a
.step:
    LD_MEM_HL wHudScr
    ld a, [wHudCol]
    inc a
    cp 20
    jr nz, .ch
    ret

; Screen column of each stat-row HUD column (hud.asm as tools/zx_game.py zx_hud lays it out): ammo icon
; and digits, health, armour (the face, FACE_COL, between them), keys; 17-19 unused. One more for the
; step past the last.
StatCol:
    db 1, 2, 3, 4
    db 7, 8, 9, 10, 11, 12
    db 19, 20, 21, 22, 23, 24
    db 27
    db 28, 29, 30, 31

; The stat rows' health columns red, the armour's green or (combat armour) cyan, over AttrBody's yellow.
; Every frame: 36 cells, and the armour's kind need not be watched.
HudColAttr:
    ld a, [wDrawHi]
    add HIGH(ATTRS + FACE_CROW * 32)
    ld h, a
    ld l, LOW(ATTRS + FACE_CROW * 32) + 7       ; columns 7-12 and 19-24 (StatCol)
    ld a, [wArmorKind]
    and a
    ld e, HUD_ATTR_ARM_GREEN
    jr z, .kind
    ld e, HUD_ATTR_ARM_BLUE
.kind:
    ld d, 3
.row:
    ld a, HUD_ATTR_HEALTH
    ld b, 6
.h:
    ld [hl+], a
    dec b
    jr nz, .h
    ld a, l
    add 6
    ld l, a
    ld a, e
    ld b, 6
.a:
    ld [hl+], a
    dec b
    jr nz, .a
    ld a, l
    add 32 - 18
    ld l, a
    dec d
    jr nz, .row
    ret

; This buffer's 768 attributes: view rows (border, room, border), HUD rows, key and face cells.
AttrBody:
    ld a, [wBufBit]
    cpl
    ld b, a
    ld a, [wAttrDirty]
    and b
    ld [wAttrDirty], a
    ld a, [wDrawHi]
    add HIGH(ATTRS)
    ld h, a
    ld l, 0
    ld a, [wBorderAttr]
    ld d, a
    ld a, [wViewAttr]
    ld e, a
    ld c, VIEW_CROWS
.vrow:
    ld [hl], d
    inc hl
    ld [hl], d
    inc hl
    ld b, VIEW_BYTES
.v:
    ld [hl], e
    inc hl
    dec b
    jr nz, .v
    ld [hl], d
    inc hl
    ld [hl], d
    inc hl
    dec c
    jr nz, .vrow
    ld b, 32
    ld a, HUD_ATTR_MSG
.m:
    ld [hl+], a
    dec b
    jr nz, .m
    ld b, 3 * 32
    ld a, HUD_ATTR_STAT
.s:
    ld [hl+], a
    dec b
    jr nz, .s
    ld a, [wDrawHi]                 ; key cards: blue, yellow, red
    add HIGH(ATTRS + FACE_CROW * 32)
    ld h, a
    ld l, LOW(ATTRS + FACE_CROW * 32) + KEY_COL
    ld [hl], HUD_ATTR_KEY0
    ld l, LOW(ATTRS + FACE_CROW * 32) + 32 + KEY_COL
    ld [hl], HUD_ATTR_KEY1
    ld l, LOW(ATTRS + FACE_CROW * 32) + 64 + KEY_COL
    ld [hl], HUD_ATTR_KEY2
    ld l, LOW(ATTRS + FACE_CROW * 32) + FACE_COL
    ld c, 3
.fr:
    ld b, 4
    ld a, HUD_ATTR_FACE
.fc:
    ld [hl+], a
    dec b
    jr nz, .fc
    ld a, l
    add 28
    ld l, a
    dec c
    jr nz, .fr
    ret

; DE = screen byte of the face's top-left cell in character row 21 + A.
FaceCell:
    ld e, a
    add FACE_CROW - 16
    rrca
    rrca
    rrca
    add FACE_COL
    ld e, a
    ld a, [wDrawHi]
    add $10
    ld d, a
    ret

; HL = 32 bytes (4 cells x 8 lines), A = face row 0..2.
FaceRow:
    push hl
    call FaceCell
    pop hl
    ld c, 4
.cell:
    push de
    ld b, 8
.line:
    ld a, [hl+]
    ld [de], a
    inc d
    dec b
    jr nz, .line
    pop de
    inc e
    dec c
    jr nz, .cell
    ret

FaceFullBody:
    ld a, [wBufBit]
    cpl
    ld b, a
    ld a, [wFaceFull]
    and b
    ld [wFaceFull], a
    ld hl, FaceGfx                  ; head
    xor a
    call FaceRow
    ld hl, FaceGfx + 4 * 32         ; mouth
    ld a, 2
    call FaceRow
    ; and the eyes
FaceEyesBody:
    ld a, [wBufBit]
    cpl
    ld b, a
    ld a, [wFaceEyes]
    and b
    ld [wFaceEyes], a
    ld a, [wFaceLook]
    inc a
    add a
    add a
    add a
    add a
    add a                           ; 32 * (look + 1)
    ld e, a
    ld d, 0
    ld hl, FaceGfx
    add hl, de
    ld a, 1
    jp FaceRow

; ---- cold, in bank 5 (always mapped) ---------------------------------------------------------------
SECTION "video5", ROMX, BANK[17]

; Once per game frame, after the game logic: the room's paper is never red while a live enemy is in it
; (magenta instead); both buffers' attributes are redrawn when that changes.
RoomTint::
    call RoomTintAttr
    ld hl, wViewAttr
    cp [hl]
    ret z
    ld [hl], a
    ld a, 3
    ld [wAttrDirty], a
    ret

; -> A = wRoomAttr, red paper made magenta if an enemy that is not dead or gone is in wRoom. Clobbers BC,
; DE, HL.
RoomTintAttr:
    ld a, [wRoomAttr]
    and $38
    cp 2 << 3                       ; red paper?
    jr nz, .own
    ld a, [wEnN]
    and a
    jr z, .own
    ld b, a
    ld a, [wRoom]
    ld c, a
    ld hl, wEnRoom
    ld de, wEnState - wEnRoom
.en:
    ld a, [hl]
    cp c
    jr nz, .next
    add hl, de
    ld a, [hl]
    and a
    SBC_HL_DE
    cp EN_DEAD                      ; (EN_GONE above it)
    jr c, .magenta
.next:
    inc hl
    dec b
    jr nz, .en
.own:
    ld a, [wRoomAttr]
    ret
.magenta:
    ld a, [wRoomAttr]
    and $C7
    or 3 << 3
    ret

; objects.asm DrawCircle, after the circle (fireballs, rockets): red ink in the cells of its bounding box
; (wCirCX / wCirCY centre, wCirR radius; the circle is known to touch the view), clipped to the view.
CirRed::
    ld a, [wCirR]
    ld e, a
    ld d, 0                         ; DE = R
    LD_HL_MEM wCirCX
    push hl
    and a
    SBC_HL_DE                       ; cx - R
    ld a, 0
    bit 7, h
    jr nz, .x0                      ; off the left: column 0
    ld a, l
.x0:
    rrca
    rrca
    rrca
    and $1F
    ld b, a                         ; first column
    pop hl
    add hl, de                      ; cx + R
    ld a, h
    and a
    ld a, 223
    jr nz, .x1                      ; off the right
    ld a, l
    cp 224
    jr c, .x1
    ld a, 223
.x1:
    rrca
    rrca
    rrca
    and $1F
    sub b
    inc a
    ld c, a                         ; columns
    push bc
    LD_HL_MEM wCirCY
    push hl
    and a
    SBC_HL_DE                       ; cy - R
    ld a, 0
    bit 7, h
    jr nz, .y0
    ld a, l
.y0:
    rrca
    rrca
    rrca
    and $1F
    ld c, a                         ; first row
    pop hl
    add hl, de                      ; cy + R
    ld a, h
    and a
    ld a, VIEW_CROWS * 8 - 1
    jr nz, .y1
    ld a, l
    cp VIEW_CROWS * 8
    jr c, .y1
    ld a, VIEW_CROWS * 8 - 1
.y1:
    rrca
    rrca
    rrca
    and $1F
    sub c
    inc a
    ld b, a                         ; rows
    pop de                          ; D = first column, E = columns
    call ScreenIn
    call RedCells
    jp ScreenOut

SECTION "videovars", WRAM0
wDrawHi::    ds 1                   ; high byte of the buffer being drawn
wWpnTop:     ds 1
wCpcHud0::   ds 1                   ; HUD rows buffer &4000 / &C000 still has to draw
wCpcHud1::   ds 1
wHudTodo:    ds 1
wHudRow:     ds 1
wHudCol:     ds 1
wHudRowL:    ds 1                   ; low byte of the row's first screen byte
wHudText:    ds 2
wHudScr:     ds 2
wCpcShownPtr: ds 2
wCpcShown:   ds 2 * 80              ; characters on screen: buffer &4000, then &C000
wBufBit:     ds 1                   ; 1 buffer &4000, 2 buffer &C000
wAttrDirty:  ds 1                   ; per buffer: attributes to redraw
wViewAttr:   ds 1                   ; view attribute now (RoomTint)
wRoomAttr:   ds 1                   ; the room's own
wRed0:       ds 2                   ; buffer &4000: red rows (first, one past the last)
wRed1:       ds 2                   ; buffer &C000
wBorderC::   ds 1
wBorderAttr: ds 1
wFaceFull:   ds 1                   ; per buffer: whole face to draw
wFaceEyes:   ds 1                   ; per buffer: eye row to draw
wFaceLook:   ds 1                   ; 0 left, 1 centre, 2 right
wFaceDue:    ds 1                   ; wVsyncs of the next look
wLx:         ds 1
wLy:         ds 1
wLup:        ds 1
wStampK:     ds 1
