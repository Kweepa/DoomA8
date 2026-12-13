; Video: GIME 160 x 192 x 16, 80 bytes a row; the 160 x 160 fat-pixel view in rows 0-159, HUD in
; rows 160-191. Two buffers (blocks $30 and $32), mapped at W1 in task 1. Pens as the CPC's: 0 paper, 1 ink,
; 2 and 3 red (red over ink stays red), 4 HUD paper, 5 HUD ink, 6 message ink, 8 muzzle flash, 9 surround,
; 15 weapon (all bits set: drawn with ORs).
 SECTION "video", res
HUD_ROW equ W1+160*ROWB
FACE_X  equ 36                      ; byte column: 8 bytes = 16 fat pixels, centred

; Both buffers to the surround pen, the stat rows to HUD paper; nothing counts as shown.
ClearScreens
 bsr ClearOne
 bsr Flip
 bsr FlipWait
 bsr ClearOne
 ldx #wHudShown                     ; no buffer shows any HUD cell now
 lda #$FF
 ldb #160
.f
 sta ,x+
 decb
 bne .f
 sta wFaceShown
 sta wFaceShown+1
 ldx #wHudShown+20                  ; cells no field uses count as shown: their blanks must not hit the face
 bsr .unused
 ldx #wHudShown+100
 bsr .unused
 lda #1
 sta wFaceLook
 lda <hFrame
 adda #13
 sta wFaceDue
 rts
.unused
 lda #3
.r
 clr 8,x
 clr 9,x
 clr 10,x
 clr 11,x
 clr 16,x
 clr 19,x
 leax 20,x
 deca
 bne .r
 rts
ClearOne
 lda #T1
 sta INIT1
 ldx #W1
 ldd #$9999
.a
 std ,x++
 cmpx #W1+168*ROWB
 blo .a
 ldd #$4444
.b
 std ,x++
 cmpx #W1+192*ROWB
 blo .b
 jmp LineOut

; Show the buffer just drawn at the next vertical border and draw into the other. FlipWait before writing to
; it: it stays on screen until then.
Flip
 lda wDrawBlk
 tfr a,b
 eora #SCR_A^SCR_B
 sta wDrawBlk
 sta MMU1+1
 inca
 sta MMU1+2
 subb #SCR_A                        ; block $30 -> $C0, $32 -> $C8 (address / 2048)
 lslb
 lslb
 addb #$C0
 stb wFlipTo                        ; the interrupt writes it and clears this
 rts
FlipWait
 tst wFlipTo
 bne FlipWait
 rts
WaitVSync
 lda <hFrame
.v
 cmpa <hFrame
 beq .v
 rts

; The draw buffer's view to paper: pushes of 7 zero bytes, bottom up. DP is 0 and stays it, so interrupts can
; stay on. 160 wide it is one block: 114 * 112 + 32 bytes.
ClearView
 lda #T1
 sta INIT1
 ldu #W1+159*ROWB+VIEW_X+VIEW_B
 ldx #0
 leay ,x
 clra
 clrb
 ifeq VIEW_FAT-160
 pshu x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 endif
.row
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 ifne VIEW_FAT-160
 leau VIEW_B-ROWB,u
 endif
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 pshu d,dp,x,y
 ifne VIEW_FAT-160
 leau VIEW_B-ROWB,u
 endif
 cmpu #W1
 bhi .row
 jmp LineOut

; A = fat x, B = y, in the view: one red pixel. Clobbers D, X.
PlotInk
 ldx #RowTab
 abx
 abx
 ldx ,x
 ldb #$20
 lsra
 bcc .l
 ldb #$02
.l
 leax a,x
 lda #T1
 sta INIT1
 orb ,x
 stb ,x
 lda #T0
 sta INIT1
 rts

; U = image (fcb bytes a row, rows, ox, oy; rows): ORed in at byte column wStampCol * 2, row wStampY, as ink
; (wStampPlane 0) or red (1), or put over what is there in yellow (2).
StampImage
 ldb wStampY
 ldx #RowTab
 abx
 abx
 ldx ,x
 ldb wStampCol
 lslb
 abx
 lda #T1
 sta INIT1
 ldd ,u
 stb <zLn
 sta <zLm
 leau 4,u
.row
 lda <zLm
 sta <zMask
 pshs x
 ldb wStampPlane
 beq .ink
 decb
 beq .red
.yel
 ldb ,u+
 pshs b
 lda #15                            ; each pixel's bit -> its nibble
 mul
 comb
 andb ,x
 puls a
 lsla
 lsla
 lsla
 sta ,x
 orb ,x
 stb ,x+
 dec <zMask
 bne .yel
 bra .next
.ink
 lda ,u+
 ora ,x
 sta ,x+
 dec <zMask
 bne .ink
 bra .next
.red
 lda ,u+
 lsla
 ora ,x
 sta ,x+
 dec <zMask
 bne .red
.next
 puls x
 leax ROWB,x
 dec <zLn
 bne .row
 jmp LineOut

; ---- weapon: compiled sprites (tools/cc3_gamedata.py compile_sprite), run from the logic bank ----
WpnDraw
 lda wHP
 beq .ret
 lda wBodyFrame
 cmpa #$FF
 beq .ret
 ldb #BANK_LOGIC
 jsr SetBankB
 lda wBodyFrame
 bsr .frame
 lda #160
 suba 1,u
 adda wWpnDy                        ; A8 pixels = lines, down positive
 sta wWpnTop
 bsr WpnBlit
 lda wFlashFrame
 cmpa #$FF
 beq .ret
 bsr .frame
 lda wWpnTop                        ; A8: the flash rect 11 lines above the body's top
 suba #11
 bra WpnBlit
.frame
 lsla
 ldx #WpnFrameTab
 ldu a,x
.ret
 rts

; U = frame, A = top row (rows 0..159 are drawn).
WpnBlit
 cmpa #160
 bhs .ret
 tfr a,b
 ldx #RowTab
 abx
 abx
 nega
 adda #160
 cmpa 1,u
 bls .clip
 lda 1,u
.clip
 sta <zLn
 ldx ,x
 ldb ,u+
 abx
 lda #T1
 sta INIT1
 leay 2,u                           ; the code, after rows and pixel value
 lda 1,u
 ldu #$FFFF
 jmp ,y
.ret
 rts
; End of a sprite row: X a line down; after the last visible row the draw ends. Keeps A, B, U.
WpnNextRow
 leax ROWB,x
 dec <zLn
 beq .done
 rts
.done
 leas 2,s
 lda #T0
 sta INIT1
 rts

; ---- HUD -----------------------------------------------------------------------------------------------
; wHudRows (4 rows of 20, ASCII - 32): the cells that differ from what this buffer shows are drawn.
HudBlit
 bsr FaceTick
 ldb #BANK_LOGIC                    ; glyphs, face
 jsr SetBankB
 lda #T1
 sta INIT1
 ldu #wHudShown
 lda wDrawBlk
 cmpa #SCR_A
 beq .buf
 leau 80,u
.buf
 ldx #wHudRows
.l
 ldd ,x++
 cmpd ,u++
 bne .diff
.c
 cmpx #wHudRows+80
 bne .l
 bra FaceDraw
.diff
 cmpa -2,u
 beq .second
 sta -2,u
 pshs d,x,u
 leax -2,x
 bsr HudCell
 puls d,x,u
.second
 cmpb -1,u
 beq .c
 stb -1,u
 pshs x,u
 leax -1,x
 tfr b,a
 bsr HudCell
 puls x,u
 bra .c

; X -> cell in wHudRows, A = character: draw it.
HudCell
 pshs a
 tfr x,d
 subd #wHudRows
 ldx #HudPos
 abx
 abx
 ldy ,x                             ; screen address
 lda ,s
 suba #HUD_CH_KEY_RED-32
 cmpa #3
 blo .key
 ldx #NibMsg
 subb #20
 bcs .msg
.col
 subb #20                           ; column on the stat rows
 bcc .col
 addb #20
 ldx #HudInks
 bra .ink
.key
 tfr a,b
 ldx #KeyInks
.ink
 abx
 abx
 ldx ,x
.msg
 puls a
 ldb #8
 mul
 addd #HudGlyphs
 tfr d,u
; U = 8 rows of a 1-bit glyph, Y = screen, X = nibble table. Leaves U and Y past it.
HudGlyph
 lda #8
 sta <zLn
.r
 ldb ,u
 andb #$F0
 lsrb
 lsrb
 lsrb
 ldd b,x
 std ,y
 ldb ,u+
 andb #$0F
 lslb
 ldd b,x
 std 2,y
 leay ROWB,y
 dec <zLn
 bne .r
 rts

; The face looks left / centre / right with odds 1:2:1 after 13 + (rnd & 63) frames.
FaceTick
 lda <hFrame
 suba wFaceDue
 bmi .ret
 jsr Rnd
 lsra
 lsra
 lsra
 lsra
 lsra
 lsra
 cmpa #3
 bne .look
 lda #1
.look
 sta wFaceLook
 lda <hRnd
 anda #63
 adda <hFrame
 adda #13
 sta wFaceDue
.ret
 rts

; Bring the draw buffer's face up to date (logic bank, task 1); ends the HUD.
FaceDraw
 ldu #wFaceShown
 lda wDrawBlk
 cmpa #SCR_A
 beq .buf
 leau 1,u
.buf
 lda wFaceLook
 ldb ,u
 cmpa ,u
 beq .done
 sta ,u
 pshs b
 inca                               ; eyes: FaceGfx + 16 * (1 + look)
 ldb #16
 mul
 addd #FaceGfx
 tfr d,u
 ldy #W1+176*ROWB+FACE_X
 bsr .piece
 puls b
 incb
 bne .done                          ; $FF: nothing there yet
 ldu #FaceTop                       ; hair: two colours
 ldy #W1+168*ROWB+FACE_X
 lda #8
 sta <zLn
.top
 pulu d,x
 std ,y
 stx 2,y
 pulu d,x
 std 4,y
 stx 6,y
 leay ROWB,y
 dec <zLn
 bne .top
 ldu #FaceGfx+4*16
 ldy #W1+184*ROWB+FACE_X
 bsr .piece
.done
 jmp LineOut
.piece
 ldx #NibFace
 bsr HudGlyph
 leay 4-8*ROWB,y
 bra HudGlyph

 SECTION "videovars", ram
wDrawBlk rmb 1                      ; first block of the buffer being drawn
wFlipTo rmb 1                       ; $FF9D value for the next border (0: none pending)
wWpnTop rmb 1
wFaceLook rmb 1                     ; 0 left, 1 centre, 2 right
wFaceDue rmb 1
wFaceShown rmb 2                    ; by buffer ($FF: nothing)
wHudShown rmb 160                   ; characters on screen: buffer $30, then $32
wPal    rmb 16                      ; palette for the next border
wPalBord rmb 1
wPalGo  rmb 1
wMonitor rmb 1                      ; 0 RGB, 1 composite
