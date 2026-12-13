; CPC video: mode 0, 80 bytes per CRTC row, 112 x 160 fat-pixel view in rows 0-19 (bytes 12..67), HUD in
; rows 20-23. Two buffers at &4000 and &C000. The renderer works in 224 x 160 square coordinates and x
; is halved at the pixel. Pens: 0 paper, 1 ink, 2 and 3 red (so red over ink stays red), 4 HUD paper,
; 5 HUD ink, 6 message ink, 7 face, 8 muzzle flash and HUD yellow, 10 hair, 11 armour, 12 blue key,
; 9 surround, 15 weapon (all bits set: drawn with ORs).
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "a8const.inc"

DEF ROW_BYTES   EQU 80              ; CRTC R1 = 40
DEF VIEW_X      EQU 12              ; first byte of the view in a row
DEF VIEW_BYTES  EQU 56
DEF HUD_X       EQU 0               ; 20 glyphs of 4 bytes: the whole width
DEF CHAR_ROWS   EQU 25

SECTION "tables_video", ROM0, ALIGN[8]
INCLUDE "cpctables.inc"             ; RowLo, RowHi (256 each), StampL, StampR, InkTab, CrtcTab, HudGlyphs
INCLUDE "cpcface.inc"               ; FaceGfx

SECTION "video", ROM0

; Interrupts off. CRTC, palette to black, both screens cleared to the surround pen (9).
VideoInit::
    ld hl, CrtcTab
    ld d, 0
.crtc:
    ld bc, $BC00
    ld c, d
    OUTC_C
    ld b, $BD
    ld a, [hl+]
    OUTC_A
    inc d
    ld a, d
    cp 14
    jr nz, .crtc
    ld a, $C0
    ld [wDrawHi], a
    ld a, $FF
    ld [wBufBodyId], a
    ld [wBufBodyId + 1], a
    ld [wBufFlashId], a
    xor a
    ld [wCpcHud0], a
    ld [wCpcHud1], a
    ld d, $10                       ; pens 0..15 and the border ($10): black
.ink:
    ld b, $7F
    ld a, d
    OUTC_A
    ld a, $54
    OUTC_A
    ld a, d
    dec d
    and a
    jr nz, .ink
    ret                             ; (screen B may hold the menu overlay: not cleared here)

; Both buffers to the surround pen 9. Maps configuration 0 (restores the mapped bank).
ClearScreens::
    ld hl, wCpcShown                ; neither buffer shows any HUD cell now
    ld b, 2 * 80
.hud:
    ld [hl], $FF
    inc hl
    dec b
    jr nz, .hud
    ld a, $C3
    call FillScreens
    ; the stat rows in HUD paper all the way across: the gaps between their fields are never drawn
    call ScreenIn
    ld hl, $4000 + 20 * ROW_BYTES
    call .paper
    ld hl, $C000 + 20 * ROW_BYTES
    call .paper
    ; the cells no field uses count as shown, so that their blanks never draw over the face
    ld hl, wCpcShown + 20
    ld c, 6                         ; 3 rows x 2 buffers
.row:
    xor a
    ld de, 8
    add hl, de
    REPT 4
    ld [hl+], a                     ; cells 8-11
    ENDR
    ld de, 4
    add hl, de
    ld [hl+], a                     ; 16 (frame time builds draw here)
    inc hl
    inc hl
    ld [hl+], a                     ; 19
    ld a, c
    cp 4                            ; after buffer &4000's last row: skip the other one's message row
    jr nz, .next
    ld de, 20
    add hl, de
.next:
    dec c
    jr nz, .row
    ld a, 1
    ld [wFaceLook], a
    ld a, $FF                       ; neither buffer has a face
    ld [wFaceShown], a
    ld [wFaceShown + 1], a
    ld a, [wVsyncs]
    add 13
    ld [wFaceDue], a
    jp ScreenOut
; HL = scanline 0 of stat row 1: 3 character rows of HUD paper.
.paper:
    ld b, 8
.line:
    push bc
    push hl
    ld d, h
    ld e, l
    inc de
    ld [hl], $30
    ld bc, 3 * ROW_BYTES - 1
    LDIR_
    pop hl
    ld de, $800
    add hl, de
    pop bc
    dec b
    jr nz, .line
    ret

FillScreens:
    call ScreenIn
    ld hl, $4000
    ld de, $4001
    ld bc, $3FFF
    ld [hl], a
    push af
    LDIR_
    pop af
    ld hl, $C000
    ld de, $C001
    ld bc, $3FFF
    ld [hl], a
    LDIR_
    jp ScreenOut

; Show the buffer just drawn (the CRTC takes R12 at the next frame) and make the other one the draw
; buffer. It is still on screen until a vsync has passed: FlipWait before writing to it.
Flip::
    ld a, [wDrawHi]
    ld e, $30                       ; R12 for &C000
    cp $C0
    jr z, .r12
    ld e, $10                       ; &4000
.r12:
    OUTI_PORT $BC0C
    ld b, $BD
    ld a, e
    OUTC_A
    ld a, [wVsyncs]                 ; read after R12: a vsync in between only costs a frame
    ld [wFlipSeen], a
    ld a, [wDrawHi]
    xor $80
    ld [wDrawHi], a
    ret

; Until a vsync has passed since Flip. Returns at once if one already has.
FlipWait::
    ld a, [wFlipSeen]
    ld hl, wVsyncs
.v:
    cp [hl]
    jr z, .v
    ret

; Wait for the next vsync (counted by the interrupt). Interrupts must be on.
WaitVSync::
    ld hl, wVsyncs
    ld a, [hl]
.v:
    cp [hl]
    jr z, .v
    ret

; Fill the draw buffer's view with paper. One pass per scanline-in-row (8), pushing the char rows bottom
; up in two halves; SP points into the screen, so interrupts are off for each half (~1.2 ms).
DEF VIEW_CROWS EQU 20
ClearView::
    call ScreenIn
    ld a, [wDrawHi]
    ld h, a
    ld l, 0
    ld de, (VIEW_CROWS - 1) * ROW_BYTES + VIEW_X + VIEW_BYTES
    add hl, de                      ; end of the last row, scanline 0
    ld de, 0                        ; paper
    ld a, 8
.pass:
    EXAF
    ld bc, -ROW_BYTES
    call .rows
    call .rows
    ld bc, VIEW_CROWS * ROW_BYTES + $800
    add hl, bc                      ; end of the last row, next scanline
    EXAF
    dec a
    jp nz, .pass
    jp ScreenOut
.rows:
    ld a, VIEW_CROWS / 2
    di
    LD_NN_SP .sp + 1
.row:
    ld sp, hl
    REPT VIEW_BYTES / 2
    push de
    ENDR
    add hl, bc
    dec a
    jp nz, .row
.sp:
    ld sp, 0
    ei
    ret

; HL = screen offset of row C (0..159) in the draw buffer, + byte A of the view. Clobbers A, HL.
MACRO ROWADDR                       ; HL = draw-buffer address of view row C, byte A
    ld l, c
    ld h, HIGH(RowLo)
    add [hl]
    inc h
    ld h, [hl]
    ld l, a
    jr nc, .ra\@
    inc h
.ra\@:
    ld a, [wDrawHi]
    add h
    ld h, a
ENDM

; HL one scanline down (either buffer).
MACRO SCANDOWN
    ld a, h
    add 8
    ld h, a
    and $38
    jr nz, .sd\@
    ld a, l
    add ROW_BYTES
    ld l, a
    ld a, h
    adc $C0
    ld h, a
.sd\@:
ENDM

; ---- lines -------------------------------------------------------------------------------------
; B = x0, C = y0, D = x1, E = y1 (224 x 160, inside it). Pen 1 ORed. Clobbers all.
DrawLine::
    call ScreenIn
    call LineBody
    jp ScreenOut

LineBody:
    srl b
    srl d
    ld a, d
    sub b
    jr nc, .ordered
    NEGA
    ld h, b
    ld b, d
    ld d, h
    ld h, c
    ld c, e
    ld e, h
.ordered:
    and a
    jp z, VLine
    ld l, a                         ; dx
    ld h, 0                         ; kind: down
    ld a, e
    sub c
    jr nc, .down
    NEGA
    ld h, 2                         ; kind: up (kind * 2)
.down:
    ld e, a                         ; dy
    ld a, l
    cp e
    jr nc, .xmajor
    ld d, e                         ; D = M = dy
    ld e, l                         ; E = m = dx
    ld a, h
    add 4                           ; Y-major
    ld h, a
    jr .kind
.xmajor:
    ld d, l                         ; D = M = dx, E = m = dy
.kind:
    ld a, b
    and 1
    add h                           ; kind * 2 + phase
    add a
    ld l, a
    ld h, 0
    push de                         ; M, m
    ld de, LineTable
    add hl, de
    ld e, [hl]
    inc hl
    ld d, [hl]                      ; DE = body
    ld a, b
    srl a
    add VIEW_X
    ROWADDR
    pop bc                          ; B = M, C = m
    push de                         ; entry: `ret` jumps to it
    ld d, b
    inc d                           ; pixel count
    ld a, b
    srl a                           ; err = M / 2
    ret

; Vertical: B = fat x, C / E = the two ys. One byte column, so inside a character row the 8 scanlines
; differ only in H bits 3-5 and are visited in Gray code order (0 1 3 2 6 7 5 4).
VLine:
    ld a, e
    sub c
    jr nc, .down
    NEGA
    ld c, e                         ; start at the upper end
.down:
    inc a
    ld d, a                         ; D = pixels left
    ld a, b
    srl a
    add VIEW_X
    ROWADDR
    ld e, $80                       ; E = pixel mask: pen 1, left pixel
    bit 0, b
    jr z, .masked
    ld e, $40
.masked:
    ld a, c
    and 7
    jr z, .rows
.head:
    ld a, [hl]                      ; down to the next character row (or the end)
    or e
    ld [hl], a
    dec d
    ret z
    ld a, h
    add 8
    ld h, a
    and $38
    jr nz, .head
    ld a, l                         ; scanline 7 -> scanline 0 of the next row
    add ROW_BYTES
    ld l, a
    ld a, h
    adc $C0
    ld h, a
.rows:
    ld a, d
    sub 8
    jr c, .tail
    ld d, a
MACRO VPIX
    ld a, [hl]
    or e
    ld [hl], a
ENDM
    VPIX
    set 3, h                        ; scanline 0 -> 1
    VPIX
    set 4, h                        ; 1 -> 3
    VPIX
    res 3, h                        ; 3 -> 2
    VPIX
    set 5, h                        ; 2 -> 6
    VPIX
    set 3, h                        ; 6 -> 7
    VPIX
    res 4, h                        ; 7 -> 5
    VPIX
    res 3, h                        ; 5 -> 4
    VPIX
    res 5, h                        ; 4 -> 0
    ld a, d
    and a
    ret z
    ld bc, ROW_BYTES
    add hl, bc
    jp .rows
.tail:
    ld a, d                         ; 0..7 left
    and a
    ret z
.t:
    ld a, [hl]
    or e
    ld [hl], a
    dec d
    ret z
    ld a, h
    add 8
    ld h, a
    jr .t

INCLUDE "gen_lines.inc"

; ---- single pixels and stamps ------------------------------------------------------------------
; B = x (0..223), C = y (0..159): one red pixel. Clobbers A, E, HL.
PlotInk::
    call ScreenIn
    ld a, b
    srl a
    srl a                           ; screen byte = (x / 2) / 2
    add VIEW_X
    ROWADDR
    ld e, $08                       ; pen 2, left pixel
    bit 1, b
    jr z, .l
    ld e, $04
.l:
    ld a, [hl]
    or e
    ld [hl], a
    jp ScreenOut

; BC = image (resident): db wb, h, ox, oy then wb columns of h bytes (bit 7 = left, 8 hires px wide),
; at byte column wStampCol (8 hires px = 2 screen bytes), row wStampY, plane wStampPlane (0 ink, 1 red).
StampImage::
    call ScreenIn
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
    add a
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
    and a
    jr z, .skip
    push bc
    ld c, a
    ld b, HIGH(StampL)
    ld a, [bc]
    call .plane
    or [hl]
    ld [hl+], a
    inc b                           ; StampR
    ld a, [bc]
    call .plane
    or [hl]
    ld [hl-], a
    pop bc
.skip:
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
    jp ScreenOut
.plane:                             ; A = ink bits of two pixels ($80 / $40) -> red bits ($08 / $04)
    ld e, a
    ld a, [wStampPlane]
    and a
    ld a, e
    ret z
    swap a
    ret

; ---- weapon ------------------------------------------------------------------------------------
; The BBC build's sprites as compiled code (tools/cpc_gamedata.py compile_sprite; wpn.inc, bank 1). The
; code runs from a resident buffer, because screen B hides behind the bank window. Two body buffers, so
; a weapon's two frames (chaingun, shotgun pump, fist) are not recopied while they alternate; the one
; flash is loaded once.

; Draw the weapon (and muzzle flash) from the state WpnUpdate left. Maps bank 1.
WpnDraw::
    ld a, [wHP]
    and a
    ret z
    ld a, [wBodyFrame]
    cp $FF
    ret z
    ld c, a
    ld a, [wBufBodyId]
    cp c
    jr z, .slot0
    ld a, [wBufBodyId + 1]
    cp c
    jr z, .slot1
    ld a, [wBufUsed]                ; miss: replace the buffer not drawn last
    and a
    jr z, .load1
    ld a, c
    ld [wBufBodyId], a
    ld de, wWpnBuf
    call WpnLoad
.slot0:
    xor a
    ld hl, wWpnBuf
    jr .have
.load1:
    ld a, c
    ld [wBufBodyId + 1], a
    ld de, wWpnBuf1
    call WpnLoad
.slot1:
    ld a, 1
    ld hl, wWpnBuf1
.have:
    ld [wBufUsed], a
    inc hl
    ld d, [hl]                      ; height
    dec hl
    ld a, [wWpnDy]                  ; A8 pixels = lines (signed), down positive
    ld e, a
    ld a, 160
    sub d
    add e
    ld [wWpnTop], a                 ; may be >= 160: rows below the view are skipped
    call WpnBlit
    ld a, [wFlashFrame]
    cp $FF
    ret z
    ld hl, wBufFlashId
    cp [hl]
    jr z, .haveFlash
    ld a, [hl]
    inc a
    jr nz, .haveFlash               ; both flash ids are the same art
    ld a, [wFlashFrame]
    ld [hl], a
    ld de, wFlashBuf
    call WpnLoad
.haveFlash:
    ld a, [wWpnTop]                 ; A8: the flash rect 11 lines above the body's top
    sub 11
    ld [wWpnTop], a
    ld hl, wFlashBuf
    jp WpnBlit

; A = frame id, DE = buffer: copy the frame (db first view byte, rows; code).
WpnLoad:
    push de
    add a
    add a
    ld l, a
    ld h, 0
    ld bc, WpnFrameTab
    add hl, bc
    ld a, 1
    ld [rROMB0], a
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a                         ; DE = source
    ld a, [hl+]
    ld c, a
    ld b, [hl]                      ; BC = length
    ld h, d
    ld l, e
    pop de
    LDIR_
    ret

; HL = frame buffer, top row wWpnTop (rows 0..159 are drawn).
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
    ld [wWpnLeft], a
    push hl                         ; the code
    ld a, e
    ROWADDR
    LD_MEM_HL wWpnLine
    call ScreenIn
    pop de
    LD_HL_MEM wWpnLine
    call .run
    jp ScreenOut
.run:
    push de                         ; `ret` enters the code
    ld bc, $AA55
    ld d, 0
    ret

; Called at the end of each row of a compiled sprite: HL = the next line's start. After the last visible
; row it drops the return into the sprite, which ends the draw. Keeps BC, D.
WpnNextRow::
    ld hl, wWpnLeft
    dec [hl]
    jr z, .done
    LD_HL_MEM wWpnLine
    ld a, h
    add 8
    ld h, a
    and $38
    jr nz, .ok
    ld a, l
    add ROW_BYTES
    ld l, a
    ld a, h
    adc $C0
    ld h, a
.ok:
    LD_MEM_HL wWpnLine
    ret
.done:
    pop hl
    ret

SECTION "hudram", ROM0
INCLUDE "cpchud.inc"                ; HudNibs and the other colour tables, FaceHair

; ---- HUD ---------------------------------------------------------------------------------------
; gbc/hud.asm keeps wHudRows (4 rows of 20 characters, ASCII - 32) and flags changed rows in wHudDirty;
; each of the two buffers redraws a flagged row the next time it is drawn. Only the cells that differ
; from what that buffer shows (wCpcShown, 80 per buffer) are drawn: the frame time changes a few digits
; of its row every frame.
HudBlit::
    call HudPens
    call FaceTick
    call HudText
    jp FaceDraw

HudText:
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
    ld a, [wDrawHi]
    cp $C0
    ld hl, wCpcHud0
    jr nz, .buf
    inc hl
.buf:
    ld a, [hl]
    and a
    ret z
    ld [hl], 0
    ld [wHudTodo], a
    call ScreenIn
    xor a
.row:
    ld [wHudRow], a
    ld hl, wHudTodo
    ld c, a
    ld a, [hl]
    srl a
    ld [hl], a
    jr nc, .nextRow
    call HudDrawRow
.nextRow:
    ld a, [wHudRow]
    inc a
    cp 4
    jr nz, .row
    jp ScreenOut

; C = HUD row 0..3 -> character row 20 + C of the draw buffer.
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
    push hl                         ; text
    ld hl, wCpcShown                ; the same cells of this buffer's copy
    add hl, de
    ld a, [wDrawHi]
    cp $C0
    jr nz, .shown
    ld de, 80
    add hl, de
.shown:
    LD_MEM_HL wCpcShownPtr
    ld a, c
    add a
    add a
    add a                           ; row * 8 ...
    add 160                         ; ... + 160 = its first scanline
    ld c, a
    ld a, HUD_X
    ROWADDR
    ld d, h
    ld e, l                         ; DE = screen
    ld hl, StatDelta                ; (the message row steps 4 and leaves it be)
    LD_MEM_HL wHudDelta
    pop hl
    ld b, 20
.ch:
    ld a, [hl+]
    push hl
    push bc
    LD_HL_MEM wCpcShownPtr
    cp [hl]
    ld [hl], a
    inc hl
    LD_MEM_HL wCpcShownPtr          ; (flags kept: Z = already on screen)
    jp z, .same
    and a
    jp z, .blank
    ld c, a                         ; its colour: a key card's, the message's, or the column's
    sub HUD_CH_KEY_RED - 32
    cp 3
    jr c, .key
    ld a, [wHudRow]
    and a
    ld a, NIB_MSG
    jr z, .ink
    ld a, b                         ; B = columns left, 20..1
    add LOW(HudColNib - 1)
    jr .look
.key:
    add LOW(HudKeyNib)
.look:
    ld l, a
    ld h, HIGH(HudNibs)
    ld a, [hl]
.ink:
    ld [wHudNib], a
    ld l, c
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld bc, HudGlyphs
    add hl, bc
    call HudGlyph
    jp .chDone
;  (a space: most cells of the rows that change are blank)
.blank:
    ld c, $30                       ; paper
    ld b, 8
.fill:
    ld a, c
    ld [de], a
    inc de
    ld [de], a
    inc de
    ld [de], a
    inc de
    ld [de], a
    dec de
    dec de
    dec de
    ld a, d
    add 8
    ld d, a
    dec b
    jr nz, .fill
.chDone:
    ld a, d
    sub $40                         ; back to scanline 0 (8 x &800)
    ld d, a
.same:
    ld a, [wHudRow]
    and a
    ld a, 4
    jr z, .step
    LD_HL_MEM wHudDelta
    ld a, [hl+]
    LD_MEM_HL wHudDelta
.step:
    add e
    ld e, a
    jr nc, .adv
    inc d
.adv:
    pop bc
    pop hl
    dec b
    jp nz, .ch
    ret

; Bytes from each cell to the next on the stat rows (the message row is 20 cells side by side): ammo at
; byte 0, health 18, the face at 36 (screen centre), armour 46, keys 68 (tools/cpc_patches.py
; cpc_hud_layout; cells 8-11, 16 and 19 are never drawn but for the frame time's 16).
StatDelta:
    db 4, 4, 4, 6, 4, 4, 4, 4, 2, 4, 4, 2, 4, 4, 4, 4, 6, 4, 4, 4

; ---- HUD face ----------------------------------------------------------------------------------
; Looks left / centre / right with odds 1:2:1 after a wait of 13 + (rnd & 63) vsyncs (the BBC's
; src/bbc/bbcface.asm). Only the eye row changes; each buffer redraws it when it is next drawn.
DEF FACE_X      EQU 36              ; byte column: 8 bytes = 16 fat pixels, centred
DEF FACE_SCAN   EQU 168             ; character rows 21-23, the three stat rows

FaceTick:
    ld a, [wFaceDue]
    ld b, a
    ld a, [wVsyncs]
    sub b
    add a
    ret c                           ; not yet
    call Rnd
    ld b, a
    rlca
    rlca
    and 3                           ; rnd >> 6: 0 left, 1 / 3 centre, 2 right
    cp 3
    jr nz, .look
    ld a, 1
.look:
    ld [wFaceLook], a
    ld a, b                         ; wait 13 + (rnd & 63)
    and 63
    ld hl, wVsyncs
    add [hl]
    add 13
    ld [wFaceDue], a
    ret

; Bring the draw buffer's face up to date.
FaceDraw:
    ld hl, wFaceShown
    ld a, [wDrawHi]
    cp $C0
    jr nz, .buf
    inc hl
.buf:
    ld a, [wFaceLook]
    cp [hl]
    ret z
    ld b, [hl]                      ; $FF: nothing there yet
    ld [hl], a
    push bc
    call ScreenIn
    ld a, NIB_FACE
    ld [wHudNib], a
    ld a, [wFaceLook]               ; eyes: FaceGfx + 16 * (1 + look)
    inc a
    add a
    add a
    add a
    add a
    ld e, a
    ld d, 0
    ld hl, FaceGfx
    add hl, de
    ld c, FACE_SCAN + 8
    call .piece
    pop bc
    inc b
    jr nz, .done
    ld hl, FaceGfx                  ; head
    ld c, FACE_SCAN
    call .piece
    call .hair
    ld hl, FaceGfx + 4 * 16         ; mouth
    ld c, FACE_SCAN + 16
    call .piece
.done:
    jp ScreenOut
.hair:
    ld c, FACE_SCAN
    ld a, FACE_X
    ROWADDR
    ld d, h
    ld e, l
    ld hl, FaceHair
    call HudHair
    ld a, d
    sub $40
    ld d, a
    inc de
    inc de
    inc de
    inc de
    jp HudHair

; HL = two glyphs side by side, C = first scanline.
.piece:
    push hl
    ld a, FACE_X
    ROWADDR
    ld d, h
    ld e, l
    pop hl
    call HudGlyph
    ld a, d
    sub $40
    ld d, a
    inc de
    inc de
    inc de
    inc de
    jp HudGlyph

; HL = 8 rows of a 1-bit glyph, DE = screen address: the colour at HudNibs + wHudNib (tools/
; cpc_gamedata.py hud: a byte for each pair of font bits). Leaves HL past the glyph and DE eight
; scanlines down. Clobbers A, BC.
HudGlyph:
    ld a, [wHudNib]
    ld b, a
    ld a, 8
    ld [wHudLines], a
.line:
    ld a, [hl+]
    push hl
    ld c, a
    ld h, HIGH(HudNibs)
    REPT 4
    ld a, c
    rlca
    rlca
    ld c, a
    and 3
    or b
    ld l, a
    ld a, [hl]
    ld [de], a
    inc de
    ENDR
    pop hl
    dec de
    dec de
    dec de
    dec de
    ld a, d
    add 8
    ld d, a
    ld a, [wHudLines]
    dec a
    ld [wHudLines], a
    jr nz, .line
    ret

; The hair over the head's two glyphs: HL = 8 rows of mask, DE = screen address. Set pixels go olive.
HudHair:
    ld b, 8
.line:
    ld a, [hl+]
    push hl
    ld c, a
    ld h, HIGH(HudNibs)
    REPT 4
    ld a, c
    rlca
    rlca
    ld c, a
    and 3
    add LOW(HairKeep)
    ld l, a
    ld a, [de]
    and [hl]
    inc l
    inc l
    inc l
    inc l                           ; HairSet
    or [hl]
    ld [de], a
    inc de
    ENDR
    pop hl
    dec de
    dec de
    dec de
    dec de
    ld a, d
    add 8
    ld d, a
    dec b
    jr nz, .line
    ret

; The HUD's own pens; the armour's follows its kind (green, or blue for combat armour).
HudPens:
    ld hl, HudPenTab
.p:
    ld a, [hl+]
    cp $FF
    jr z, .arm
    ld b, $7F
    OUTC_A
    ld a, [hl+]
    OUTC_A
    jr .p
.arm:
    ld b, $7F
    ld a, PEN_ARMOUR
    OUTC_A
    ld a, [wArmorKind]
    and a
    ld a, GA_ARMOUR_GREEN
    jr z, .set
    ld a, GA_ARMOUR_BLUE
.set:
    OUTC_A
    ret

SECTION "videopal", ROM0

; gbc/hud.asm PaletteUpdate: A = the room's A8 paper byte; wPalBorder = A8 surround colour.
CpcPalette::
    ld c, a                         ; room colours by hue (PaperHue / InkHue)
    ld a, c
    swap a
    and $0F
    ld hl, PaperHue
    add l
    ld l, a
    jr nc, .p
    inc h
.p:
    ld d, [hl]
    ld a, c
    and $FE                         ; the A8 ignores bit 0
    jr nz, .notblk
    ld d, $54                       ; pure black paper stays black
.notblk:
    ld e, 0
    call .set
    ld de, InkHue - PaperHue
    add hl, de
    ld d, [hl]
    ld e, 1
    call .set
    ld a, $46                       ; A8 blood red
    call .ink
    ld d, a
    ld e, 2
    call .set
    ld e, 3
    call .set
    ld a, [wPalBorder]
    call .ink
    ld d, a
    ld e, 9
    call .set
    ld e, $10
    call .set
    ld a, HUD_PF2_STAT
    call .ink
    ld d, a
    ld e, 4
    call .set
    ld a, (HUD_PF2_STAT & $F0) | HUD_PF1_STAT
    call .ink
    ld d, a
    ld e, 5
    call .set
    ld a, (HUD_PF2_STAT & $F0) | HUD_PF1_MSG
    call .ink
    ld d, a
    ld e, 6
    call .set
    ld d, $4B                       ; weapon: bright white
    ld e, 15
    call .set
    ld d, $4A                       ; flash: bright yellow
    ld e, 8
    jp .set
.ink:                               ; A8 colour byte -> Gate Array colour
    srl a
    ld l, a
    ld h, 0
    push de
    ld de, InkTab
    add hl, de
    pop de
    ld a, [hl]
    ret
.set:                               ; pen E = colour D
    ld b, $7F
    ld a, e
    OUTC_A
    ld a, d
    OUTC_A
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

SECTION "videovars", WRAM0
wDrawHi::    ds 1                   ; high byte of the buffer being drawn
wFlipSeen:   ds 1                   ; wVsyncs at the last Flip
wStampK:     ds 1
wBufBodyId::  ds 2                  ; frames in wWpnBuf / wWpnBuf1 ($FF none)
wBufFlashId:: ds 1                  ; $FF until the flash is loaded
wBufUsed:    ds 1                   ; body buffer drawn last
wWpnTop:     ds 1
wWpnLeft:    ds 1                   ; sprite rows still to draw
wWpnLine:    ds 2                   ; screen address of the current one
wCpcHud0::   ds 1                   ; HUD rows buffer &4000 / &C000 still has to draw
wCpcHud1::   ds 1
wHudTodo:    ds 1
wHudRow:     ds 1
wCpcShownPtr: ds 2
wHudNib:     ds 1                   ; HudGlyph's colour
wHudLines:   ds 1
wHudDelta:   ds 2
wFaceLook:   ds 1                   ; 0 left, 1 centre, 2 right
wFaceDue:    ds 1                   ; wVsyncs of the next look
wFaceShown:  ds 2                   ; what each buffer shows ($FF: nothing)
wCpcShown:   ds 2 * 80              ; characters on screen: buffer &4000, then &C000
SECTION "wpnbufs", WRAM0
wWpnBuf::    ds WPN_BODY_MAX
wWpnBuf1::   ds WPN_BODY_MAX
wFlashBuf::  ds WPN_FLASH_MAX
