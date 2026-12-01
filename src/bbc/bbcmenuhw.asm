; BBC menu hardware layer (sourced by menu.asm when PLATFORM = PLAT_BBC).
; Screen: one buffer in main RAM at BM_FB (CRTC, no shadow). Rows 0-6 MODE 5 (logo),
; rows 7-24 MODE 4 (text). Text is the A8 40x19 character matrix (BM_SCR) flushed to
; 8-byte glyph cells every frame. Each text row has its own paper / ink, applied by the
; T1 hop chain (one hop per row). Runs with the MOS taken over, like the game.
!source "bbc/bbchw.asm"
!source "menu_title.asm"
!source "uifont_data.asm"
!zone bbcmenuhw

BM_SCR		= $4800			; A8_SCR: 19 rows x 40 font indices
BM_LAST		= $4C00			; what the screen shows for each text cell
BM_FB		= $5000
A8_TEXT0	= MENU_TITLE_ROWS
A8_ROWS		= 24
MENU_FONT_B	= uifont_udgs + 32 * 8
MUS_BSS		= $4800
bm_sl		= $f0			; zero page (not $fc: MOS IRQ A-save)
bm_sh		= $f1
bm_dl		= $f2
bm_dh		= $f3

; split timing (see bbcirq.asm): lines from the first displayed line
VS_TO_DISP	= 64
VS_LAT		= 3*64
D0		= (VS_TO_DISP + A8_TEXT0*8 + 3)*64 - VS_LAT	; first hop: mid row 7
D1		= 8*64 - 2					; then one hop per 8 lines
D1A		= 4*64 - 2					; hop 1 lands on the last line of row 7, ahead of each row

bm_vbi		!byte 0
bm_hop		!byte 0
bm_cur_on	!byte 0
bm_row_p	!fill A8_ROWS, BBC_BLACK	; BBC paper per row
bm_row_i	!fill A8_ROWS, BBC_YELLOW	; BBC ink per row
bm_cur_p	!byte $ff			; palette currently loaded (MODE 4)
bm_cur_i	!byte $ff
bm_save		!fill 8, 0
bm_saved	!byte 0
bm_zp		!fill 16, 0			; MOS ZP $F0-$FF (ROMSEL copy at $F4, ...) saved at start
bm_logo_pal	!byte BBC_BLACK, BBC_RED, BBC_YELLOW, BBC_WHITE
!macro pe .i, .c { !byte (.i<<4) | (.c XOR 7) }

; A8 colour index (a8_c64pal order) -> BBC colour.
bm_c64map	!byte BBC_BLACK, BBC_WHITE, BBC_RED, BBC_CYAN, BBC_MAGENTA, BBC_GREEN, BBC_BLUE, BBC_YELLOW
		!byte BBC_RED, BBC_BLUE, BBC_RED, BBC_BLACK, BBC_WHITE, BBC_GREEN, BBC_CYAN, BBC_WHITE

; Paper per A8 colour: menu box (9), hint bar (8) and light red stay black; the story panel
; (7, yellow) and black surround (0) keep theirs.
bm_paper_map	!byte BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_YELLOW
		!byte BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK

set_video_ms
	lda #20
	sta video_ms
	rts
menu_sfx_init
menu_sfx_done
menu_raster_off
a8_setup_pm
a8_cursor_erase
a8_blit_z
a8_blit_nd
	rts

; Text pages call this: no cursor (the skull cells are erased on the next frame).
a8_menu_blank
	lda #0
	sta hint_spr_en
	sta cursor_spr_en
	rts

CURSOR_FRAMES	= 2
str_hint_a8	!scr "DoomBBC by Steve McCrea 2026",0

; Display off / on through the CRTC (R8 bits 4-5 = display blanking).
bbc_blank_screen
	lda #8
	sta CRTC_A
	lda #$30
	sta CRTC_D
	rts
a8_menu_unblank
	lda #8
	sta CRTC_A
	lda #0
	sta CRTC_D
	rts

; --- video bring-up ------------------------------------------------------------
a8_init_vic
	lda bm_saved
	bne .saved
	lda #1
	sta bm_saved
	ldx #15
-	lda $f0,x
	sta bm_zp,x
	dex
	bpl -
	lda SV_IER
	sta bm_save
	lda UV_IER
	sta bm_save+1
	lda UV_ACR
	sta bm_save+2
	lda SV_DDRA
	sta bm_save+3
	lda IRQ1V
	sta bm_save+4
	lda IRQ1V+1
	sta bm_save+5
.saved
	sei
	lda #$7f
	sta SV_IER
	sta UV_IER
	sta SV_IFR
	sta UV_IFR
	lda #$40
	sta UV_ACR
	lda #$7f
	sta SV_DDRA
	lda #$03
	sta SV_ORB			; keyboard auto-scan off
	lda #<bm_irq
	sta IRQ1V
	lda #>bm_irq
	sta IRQ1V+1
	; CRTC: 25 rows, vsync row 31, no cursor, screen at BM_FB
	ldx #13
-	stx CRTC_A
	lda bm_crtc,x
	sta CRTC_D
	dex
	bpl -
	lda ACCCON
	and #$7f-ACC_D-ACC_X		; display and CPU use main RAM
	sta ACCCON
	lda #32
	sta bm_np
	lda #<BM_FB
	ldx #>BM_FB
	jsr bm_zero_screen
	lda #$82
	sta SV_IER
	lda #$c0
	sta UV_IER
	cli
	rts
bm_crtc		!byte 63, 40, 49, $24, 38, 0, 25, 31, 0, 7, $20, 0, >(BM_FB/8), <(BM_FB/8)

bm_zero_screen				; A/X = start lo/hi, bm_np = pages to clear
	sta bm_dl
	stx bm_dh
	ldx bm_np
	lda #0
	tay
-	sta (bm_dl),y
	iny
	bne -
	inc bm_dh
	dex
	bne -
	rts
bm_np	!byte 0

; --- IRQ -----------------------------------------------------------------------
bm_irq
	txa
	pha
	tya
	pha
	lda SV_IFR
	and #$02
	beq .t1
	sta SV_IFR
	inc bm_vbi
	lda #<D0
	sta UV_T1CL
	lda #>D0
	sta UV_T1CH
	lda #<D1A
	sta UV_T1LL
	lda #>D1A
	sta UV_T1LH
	lda #$c0
	sta UV_IER
	lda #0
	sta bm_hop
	lda #$ff
	sta bm_cur_p
	lda #ULA_MODE5
	sta ULA_CTL
	ldx #15
-	txa
	lsr				; MODE 5 index -> logical colour: hi = bit 3, lo = bit 1
	and #$03
	tay
	lda bm_lcol,x
	tay
	lda bm_logo_pal,y
	eor #7
	sta bm_it
	txa
	asl
	asl
	asl
	asl
	ora bm_it
	sta ULA_PAL
	dex
	bpl -
	jmp .out
.t1
	lda UV_IFR
	and #$40
	bne .t1go
	jmp .out
.t1go
	lda UV_T1CL
	ldx bm_hop
	inc bm_hop
	cpx #0
	bne .row
	lda #<D1				; normal period from hop 1 on
	sta UV_T1LL
	lda #>D1
	sta UV_T1LH
.row
	lda bm_hop
	clc
	adc #A8_TEXT0-1			; hop n loads row 7+n-1... hop 1 -> row 7
	tax
	cpx #A8_ROWS
	bcc .rowok
	lda #$40
	sta UV_IER			; chain done
	jmp .out
.rowok
	lda bm_row_i,x
	cmp bm_cur_i
	bne .set
	lda bm_row_p,x
	cmp bm_cur_p
	bne .set
	jmp .out
.set
	lda bm_row_i,x
	sta bm_cur_i
	asl
	asl
	asl
	sta bm_wi			; ink colour * 8 into bm_pali
	lda bm_row_p,x
	cmp bm_cur_p
	beq .inkonly			; menus: paper stays black, only the ink changes (8 writes)
	sta bm_cur_p
	asl
	asl
	asl
	tay				; paper colour * 8 into bm_palp (text screens, first hop)
!for k, 0, 7 {
	lda bm_palp+k,y
	sta ULA_PAL
}
.inkonly
	ldx bm_wi
!for k, 0, 7 {
	lda bm_pali+k,x
	sta ULA_PAL
}
	lda bm_hop
	cmp #1
	bne .out
	lda #ULA_MODE4			; after the palette, so no half-switched line
	sta ULA_CTL
.out
	pla
	tay
	pla
	tax
	lda $fc
	rti
bm_it	!byte 0
bm_wi	!byte 0
; MODE 5 palette index -> logical colour (bit 3 = hi, bit 1 = lo)
bm_lcol		!for i, 0, 15 { !byte ((i >> 2) & 2) | ((i >> 1) & 1) }

; MODE 4 palette bytes per colour c: index<<4 | (c EOR 7). Paper = entries 0-7, ink = 8-15.
bm_palp	!for c, 0, 7 { !for y, 0, 7 { !byte (y<<4) | (c XOR 7) } }
bm_pali	!for c, 0, 7 { !for y, 0, 7 { !byte ((y|8)<<4) | (c XOR 7) } }
bm_t	!byte 0
bm_cnt	!byte 0

; --- screen / text -------------------------------------------------------------
a8_clear_all
	lda #32
	sta bm_np
	lda #<BM_FB
	ldx #>BM_FB
	jsr bm_zero_screen
	jmp bm_clear_text_rows
a8_clear_screen
	lda #23				; (25-7) rows * 320 = 5760 bytes, rounded up
	sta bm_np
	lda #<(BM_FB + A8_TEXT0*320)
	ldx #>(BM_FB + A8_TEXT0*320)
	jsr bm_zero_screen
bm_clear_text_rows
	lda #<BM_SCR
	sta bm_dl
	lda #>BM_SCR
	sta bm_dh
	ldx #4
	lda #0
	tay
-	sta (bm_dl),y
	iny
	bne -
	inc bm_dh
	dex
	bne -
	ldx #A8_ROWS-A8_TEXT0
	lda #$ff
-	sta BM_LAST,x
	dex
	bpl -
	; force every text cell to redraw
	lda #<BM_LAST
	sta bm_dl
	lda #>BM_LAST
	sta bm_dh
	ldx #4
	lda #$ff
	ldy #0
-	sta (bm_dl),y
	iny
	bne -
	inc bm_dh
	dex
	bne -
	ldx #A8_TEXT0
.cr
	stx pr_row
	lda clear_bg
	jsr a8_note_col
	inx
	cpx #A8_ROWS
	bcc .cr
	rts

; A = (ink<<4)|paper (a8_c64pal indices), pr_row = row. Keeps X, Y.
a8_note_col
	stx bm_sx
	sty bm_sy
	ldx pr_row
	cpx #A8_TEXT0
	bcc .nx
	cpx #A8_ROWS
	bcs .nx
	pha
	and #$0f
	tay
	lda bm_paper_map,y
	sta bm_row_p,x
	pla
	lsr
	lsr
	lsr
	lsr
	tay
	lda bm_c64map,y
	sta bm_row_i,x
.nx
	ldx bm_sx
	ldy bm_sy
	rts
bm_sx	!byte 0
bm_sy	!byte 0

; Logo rows live in the bitmap; the glyph-in-bitmap routines are not used by the BBC menu.
a8_bmp_cell_addr
	sta pr_col
	stx pr_row
	rts
a8_blank_cell
	rts

; A = !scr byte. One cell on the text row; notes the row colour.
a8_text_putc
	pha
	lda pr_setcol
	beq .nc
	lda ui_text_col
	asl
	asl
	asl
	asl
	ora cell_bg
	jsr a8_note_col
.nc
	pla
	jsr scr_to_font
	sta bm_gb
	lda pr_col
	cmp #40
	bcs .drop
	lda pr_row
	cmp #A8_TEXT0
	bcc .drop
	jsr bm_scr_row2
	ldy pr_col
	lda bm_gb
	sta (bm_dl),y
	inc pr_col
.drop
	rts
bm_gb	!byte 0

; bm_dl/dh = BM_SCR + (A - A8_TEXT0) * 40
bm_scr_row2
	sec
	sbc #A8_TEXT0
	tax
	lda #<BM_SCR
	sta bm_dl
	lda #>BM_SCR
	sta bm_dh
	cpx #0
	beq .r0
-	clc
	lda bm_dl
	adc #40
	sta bm_dl
	bcc +
	inc bm_dh
+	dex
	bne -
.r0
	rts

a8_pix_len
	lda #0
	sta pr_len
	sta pr_len_h
	sta pr_mono
	ldy #0
.pl
	lda (ui_str_l),y
	beq .pd
	cmp #MARK_CARET
	beq .ps
	lda pr_len
	clc
	adc #8
	sta pr_len
	bcc .ps
	inc pr_len_h
.ps
	iny
	bne .pl
.pd
	rts

; Hint bar: orange (here red) paper, text only (no key sprites on the BBC).
a8_draw_hint
	ldx #HINT_ROW
	stx pr_row
	lda #TEXT_COL
	asl
	asl
	asl
	asl
	ora #HINT_BG
	jsr a8_note_col
	lda #HINT_BG
	sta cell_bg
	lda #TEXT_COL
	sta ui_text_col
	ldx #HINT_ROW
	lda #<str_hint_a8
	ldy #>str_hint_a8
	jmp print_centered

; --- logo: cell-ordered title art -> MODE 5 cells at rows 0..6 ---------------------
a8_blit_title
	lda #<menu_title_data
	sta bm_sl
	lda #>menu_title_data
	sta bm_sh
	lda #<(BM_FB + MENU_TITLE_LEFT*8)
	sta bm_dl
	lda #>(BM_FB + MENU_TITLE_LEFT*8)
	sta bm_dh
	ldx #MENU_TITLE_ROWS
.tr
	ldy #0
	stx bm_t
	ldx #MENU_TITLE_COLS
.tc
	ldy #7
-	lda (bm_sl),y
	sta (bm_dl),y
	dey
	bpl -
	clc
	lda bm_sl
	adc #8
	sta bm_sl
	bcc +
	inc bm_sh
+	clc
	lda bm_dl
	adc #8
	sta bm_dl
	bcc +
	inc bm_dh
+	dex
	bne .tc
	; next char row: + 320 - MENU_TITLE_COLS*8
	clc
	lda bm_dl
	adc #<(320 - MENU_TITLE_COLS*8)
	sta bm_dl
	lda bm_dh
	adc #>(320 - MENU_TITLE_COLS*8)
	sta bm_dh
	ldx bm_t
	dex
	bne .tr
	rts

; --- text flush + cursor -------------------------------------------------------------
; Redraw changed cells of the text matrix into the screen.
bm_flush
	lda #<BM_SCR
	sta bm_sl
	lda #>BM_SCR
	sta bm_sh
	lda #<BM_LAST
	sta bm_dl
	lda #>BM_LAST
	sta bm_dh
	lda #0
	sta bm_fr
.fr
	lda #0
	sta bm_fc
.fc
	ldy bm_fc
	lda (bm_sl),y
	cmp (bm_dl),y
	beq .fnx
	sta (bm_dl),y
	jsr bm_glyph
.fnx
	inc bm_fc
	lda bm_fc
	cmp #40
	bcc .fc
	clc
	lda bm_sl
	adc #40
	sta bm_sl
	bcc +
	inc bm_sh
+	clc
	lda bm_dl
	adc #40
	sta bm_dl
	bcc +
	inc bm_dh
+	inc bm_fr
	lda bm_fr
	cmp #A8_ROWS-A8_TEXT0
	bcc .fr
	rts
bm_fr	!byte 0
bm_fc	!byte 0

; A = font index, cell (bm_fr, bm_fc). Preserves nothing but bm_fc/bm_fr/bm_sl..bm_dh.
bm_glyph
	cmp #BM_SKULL0
	bcc .font
	sec
	sbc #BM_SKULL0
	asl
	asl
	asl
	clc
	adc #<bm_skull8
	sta .gs+1
	lda #>bm_skull8
	adc #0
	sta .gs+2
	jmp .cell
.font
	sta bm_g
	lda #0
	sta bm_g+1
	lda bm_g
	asl
	rol bm_g+1
	asl
	rol bm_g+1
	asl
	rol bm_g+1
	clc
	adc #<MENU_FONT_B
	sta .gs+1
	lda bm_g+1
	adc #>MENU_FONT_B
	sta .gs+2
	; cell address = BM_FB + (row+A8_TEXT0)*320 + col*8
.cell
	lda bm_fr
	clc
	adc #A8_TEXT0
	tax
	lda bm_rowlo,x
	sta .gd+1
	lda bm_rowhi,x
	sta .gd+2
	lda #0
	sta bm_g+1
	lda bm_fc
	asl
	rol bm_g+1
	asl
	rol bm_g+1
	asl
	rol bm_g+1			; col*8 is 16-bit: columns 32+ carry
	clc
	adc .gd+1
	sta .gd+1
	lda .gd+2
	adc bm_g+1
	sta .gd+2
	ldx #7
.gs	lda $ffff,x
.gd	sta $ffff,x
	dex
	bpl .gs
	rts
bm_g	!word 0
bm_rowlo	!for r, 0, 24 { !byte <(BM_FB + r*320) }
bm_rowhi	!for r, 0, 24 { !byte >(BM_FB + r*320) }

; Cursor: an 8x8 skull glyph (font slots 96 / 97, blink frames) in the text matrix on each side of
; the selected row: left at cursor_col+2 (the gap column before the text), right mirrored about the
; screen centre. It is ordinary matrix content, so the flush draws it and any redraw erases it.
BM_SKULL0	= 96
a8_stamp_cursor
	rts

bm_cur_row	!byte 0
bm_cur_l	!byte 0
bm_cur_r	!byte 0

; A = row (>= A8_TEXT0), Y = column -> bm_dl/dh = matrix cell address (Y kept).
bm_cell_ptr
	sty bm_cy
	jsr bm_scr_row2
	clc
	lda bm_dl
	adc bm_cy
	sta bm_dl
	bcc +
	inc bm_dh
+	rts
bm_cy	!byte 0

; Put the skull on the cursor row (or take it away).
bm_cursor_cells
	lda bm_cur_on
	beq .place
	lda bm_cur_row			; erase only cells still holding a skull
	ldy bm_cur_l
	jsr bm_cell_ptr
	ldy #0
	lda (bm_dl),y
	cmp #BM_SKULL0
	bcc +
	lda #0
	sta (bm_dl),y
+	lda bm_cur_row
	ldy bm_cur_r
	jsr bm_cell_ptr
	ldy #0
	lda (bm_dl),y
	cmp #BM_SKULL0
	bcc .place
	lda #0
	sta (bm_dl),y
.place
	lda #0
	sta bm_cur_on
	lda cursor_spr_en
	beq .done
	lda cursor_row
	cmp #A8_TEXT0
	bcc .done
	cmp #A8_ROWS
	bcs .done
	sta bm_cur_row
	lda cursor_col
	clc
	adc #2
	sta bm_cur_l
	sec
	lda #39
	sbc bm_cur_l
	sta bm_cur_r
	lda cursor_frame
	and #1
	clc
	adc #BM_SKULL0
	sta bm_g			; frame glyph code
	lda bm_cur_row
	ldy bm_cur_l
	jsr bm_cell_ptr
	ldy #0
	lda (bm_dl),y
	bne +				; leave real text alone (as a8_cur_cells)
	lda bm_g
	sta (bm_dl),y
+
	lda bm_cur_row
	ldy bm_cur_r
	jsr bm_cell_ptr
	ldy #0
	lda (bm_dl),y
	bne +				; leave real text alone (as a8_cur_cells)
	lda bm_g
	sta (bm_dl),y
+
	lda #1
	sta bm_cur_on
.done
	rts

; 8x8 skulls: eyes open / eyes shut.
bm_skull8
	!byte $3c, $7e, $db, $ff, $7e, $3c, $24, $00
	!byte $3c, $7e, $ff, $ff, $7e, $3c, $24, $00

; --- frame wait, input, exit ---------------------------------------------------------
; Callers count frames in X / Y (wait_frames_x): preserve both.
a8_wait_frame
	txa
	pha
	tya
	pha
	jsr bm_wait_frame_body
	pla
	tay
	pla
	tax
	rts

bm_wait_frame_body
	lda bm_vbi
.wf
	cmp bm_vbi
	beq .wf
	inc cursor_tick
	lda cursor_tick
	cmp #20				; skull blink
	bcc .draw
	lda #0
	sta cursor_tick
	inc cursor_frame
	lda cursor_frame
	cmp #CURSOR_FRAMES
	bcc .draw
	lda #0
	sta cursor_frame
.draw
	jsr bm_cursor_cells
	jsr bm_flush
	rts

; X = key number. C=1 if down.
bm_key
	stx SV_ORA_NH
	lda SV_ORA_NH
	asl
	rts

a8_ui_read
	lda ui_keys
	sta ui_old
	lda #0
	sta ui_keys
	ldx #$39
	jsr bm_key
	bcc .knu
	lda #UI_UP
	jsr bm_or
.knu	ldx #$29
	jsr bm_key
	bcc .knd
	lda #UI_DOWN
	jsr bm_or
.knd	ldx #$19
	jsr bm_key
	bcc .knl
	lda #UI_LEFT
	jsr bm_or
.knl	ldx #$79
	jsr bm_key
	bcc .knr
	lda #UI_RIGHT
	jsr bm_or
.knr	ldx #$49			; Return
	jsr bm_key
	bcs .ksel
	ldx #$62			; Space
	jsr bm_key
	bcc .kns
.ksel	lda #UI_SELECT
	jsr bm_or
.kns	ldx #$70			; Escape
	jsr bm_key
	bcc .kne
	lda #UI_ESC
	jsr bm_or
.kne	lda ui_old
	eor #$ff
	and ui_keys
	sta ui_pressed
	rts
bm_or
	ora ui_keys
	sta ui_keys
	rts

; C=1 while any key is down.
a8_idle
	txa
	pha
	ldx #2
-	jsr bm_key
	bcs .busy
	inx
	bpl -
	pla
	tax
	clc
	rts
.busy
	pla
	tax
	sec
	rts

a8_wait_any
.wau
	jsr a8_wait_frame
	jsr a8_idle
	bcs .wau
	ldx #2
.was
	jsr a8_wait_frame
	jsr a8_idle
	bcs .wau
	dex
	bne .was
.wad
	jsr a8_wait_frame
	jsr a8_idle
	bcc .wad
.war
	jsr a8_wait_frame
	jsr a8_idle
	bcs .war
	rts

; Give the machine back to the MOS (boot loads the game next, with the MOS running).
a8_menu_exit
	sei
	ldx #15
-	lda bm_zp,x
	sta $f0,x
	dex
	bpl -
	lda #$7f
	sta SV_IER
	sta UV_IER
	sta SV_IFR
	sta UV_IFR
	lda bm_save+4
	sta IRQ1V
	lda bm_save+5
	sta IRQ1V+1
	lda bm_save+2
	sta UV_ACR
	lda bm_save+3
	sta SV_DDRA
	lda #$0b
	sta SV_ORB			; keyboard auto-scan on
	lda bm_save
	ora #$80
	sta SV_IER
	lda bm_save+1
	ora #$80
	sta UV_IER
	cli					; the MOS mode change waits for a vsync interrupt
	lda #22
	jsr OSWRCH
	lda #7
	jsr OSWRCH			; MODE 7: resets CRTC / ULA / palette
	rts

a8_quit
	jsr a8_menu_exit
	ldx #<.cmd
	ldy #>.cmd
	jmp OSCLI
.cmd	!text "BASIC", 13
