; BBC menu hardware layer (sourced by menu.asm when PLATFORM = PLAT_BBC).
; Screen: 28 rows x 640 bytes in SHADOW RAM at BM_SH ($3000, ACCCON D), CRTC at 2 MHz.
; Rows 0-9 MODE 2 (the logo, 16 logical colours: the A8 per-scanline colours are baked into the
; pixels by build_bbc.py). Rows 10-27 MODE 1 (text, 4 colours: black / yellow / white / red).
; Text is the A8 40x19 character matrix (BM_SCR) flushed to 16-byte glyph cells every frame;
; the ink / paper of a row is just the pixel values used to draw it, so there is no per-row
; palette work: one MODE 2 -> MODE 1 switch (ULA mode + palette) in the blank row 10.
; The shadow screen is only reachable with ACCCON X set, which hides main RAM $3000-$7FFF (menu
; code and data), so every screen write goes through small routines kept in low RAM (BM_LEAF).
!source "bbc/bbchw.asm"
!source "menu_title.asm"
!source "uifont_data.asm"
!source "bbc_cursor.asm"		; bm_cursp: the skull cursor cells (tools/gen_bbc_cursor.py)
!zone bbcmenuhw

BM_SCR		= $0400			; low RAM (free while the menu runs), 3 pages			; A8_SCR: 19 rows x 40 font indices
BM_LAST		= $0900			; low RAM, 3 pages; NOT over $08FC-$08FF (level_num, effects_vol, game_complete, difficulty)			; what the screen shows for each text cell
BM_SH		= $3000			; shadow screen
BM_STAGE	= $0C00			; 16-byte cell staged here (low RAM), copied by bm_leaf_copy16
BM_ACC_PLAY	= $0C10			; ACCCON: display shadow, CPU on main RAM
BM_ACC_DRAW	= $0C11			; ACCCON: display shadow, CPU on the shadow screen
BM_LEAF		= $0C20			; screen-writing routines run from here
A8_TEXT0	= MENU_TITLE_ROWS
A8_CUR_CH0	= 96			; text-matrix codes 96-104: the 3x3 skull cells
A8_ROWS		= 28
MENU_FONT_B	= uifont_udgs + 32 * 8
bm_sl		= $f0			; zero page (not $fc: MOS IRQ A-save)
bm_sh		= $f1
bm_dl		= $f2
bm_dh		= $f3

; Mode switch lands in the middle of row 10 (blank in both modes): lines from the first displayed line.
VS_TO_DISP	= 64
VS_LAT		= 3*64
D0		= (VS_TO_DISP + A8_TEXT0*8 + 3)*64 - VS_LAT

bm_vbi		!byte 0
bm_row_ink	!fill A8_ROWS, 1		; logical colour (0-3) the row's glyphs are drawn in
bm_row_pap	!fill A8_ROWS, 0		; logical colour of the row's background
bm_save		!fill 8, 0
bm_saved	!byte 0
bm_acc0		!byte 0			; ACCCON at start
bm_zp		!fill 16, 0			; MOS ZP $F0-$FF (ROMSEL copy at $F4, ...) saved at start

; Logical colours of the text area (MODE 1 palette): 0 black, 1 yellow, 2 white, 3 red.
; A8 colour index (a8_c64pal order) -> logical ink / paper.
bm_ink_log	!byte 0, 2, 3, 1, 1, 1, 1, 1,  1, 1, 3, 0, 2, 1, 1, 2
bm_pap_log	!byte 0, 0, 0, 0, 0, 0, 0, 1,  0, 0, 0, 0, 0, 0, 0, 0

; MODE 2 (logo) palette: logical n -> physical colour n AND 7, flash off.
bm_pal2		!for n, 0, 15 { !byte (n<<4) | ((n & 7) XOR 7) }
; MODE 1 (text) palette: index bit 3 = high, bit 1 = low bit of the logical colour.
!macro pal1 .n, .c { !byte (.n<<4) | (.c XOR 7) }
bm_pal1
	!for n, 0, 15 {
		!set lc = ((n >> 2) & 2) | ((n >> 1) & 1)
		!if lc = 0 { +pal1 n, BBC_BLACK }
		!if lc = 1 { +pal1 n, BBC_YELLOW }
		!if lc = 2 { +pal1 n, BBC_WHITE }
		!if lc = 3 { +pal1 n, BBC_RED }
	}

set_video_ms
	lda #20
	sta video_ms
	rts
menu_raster_off
a8_setup_pm
a8_cursor_erase
a8_blit_z
a8_blit_nd
	rts

; Text pages call this: no cursor (the skull cells are erased on the next frame).
a8_menu_blank
	jsr bm_cur_off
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


; --- screen-writing routines: copied to BM_LEAF (low RAM) at init ----------------------
; Interrupts are off while ACCCON X is set (the IRQ handler lives above $3000).
bm_leaf_src
!pseudopc BM_LEAF {
bm_leaf_copy16				; BM_STAGE -> 16 bytes at (bm_dl)
	php
	sei
	lda BM_ACC_DRAW
	sta ACCCON
	!for i, 0, 15 {
	ldy #i
	lda BM_STAGE+i
	sta (bm_dl),y
	}
	lda BM_ACC_PLAY
	sta ACCCON
	plp
	rts
bm_leaf_set16				; A -> 16 bytes at (bm_dl)
	php
	sei
	ldy BM_ACC_DRAW
	sty ACCCON
	ldy #15
-	sta (bm_dl),y
	dey
	bpl -
	lda BM_ACC_PLAY
	sta ACCCON
	plp
	rts
bm_leaf_fill				; X pages of zero at (bm_dl)
	php
	sei
	lda BM_ACC_DRAW
	sta ACCCON
	lda #0
	tay
-	sta (bm_dl),y
	iny
	bne -
	inc bm_dh
	dex
	bne -
	lda BM_ACC_PLAY
	sta ACCCON
	plp
	rts
}
bm_leaf_end
BM_LEAF_LEN	= bm_leaf_end - bm_leaf_src
BM_LEAF_TOP = $0E00		; LOCODE: the menu loads here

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
	lda ACCCON
	and #$7f
	sta bm_acc0
.saved
	sei
	ldx #BM_LEAF_LEN		; up to 256 bytes (not bpl: the leaf is over 128)
-	lda bm_leaf_src-1,x
	sta BM_LEAF-1,x
	dex
	bne -
!if BM_LEAF_LEN > 256 | BM_LEAF_TOP < BM_LEAF + BM_LEAF_LEN { !error "BM_LEAF too long" }
	lda bm_acc0
	and #$ff-ACC_X-ACC_D
	ora #ACC_D
	sta BM_ACC_PLAY
	ora #ACC_X
	sta BM_ACC_DRAW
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
	; CRTC at 2 MHz (MODE 1/2 timing): 25 rows, vsync row 31, no cursor, screen at BM_SH
	ldx #13
-	stx CRTC_A
	lda bm_crtc,x
	sta CRTC_D
	dex
	bpl -
	lda BM_ACC_PLAY
	sta ACCCON			; display the shadow screen
	jsr a8_clear_all
	lda #$82
	sta SV_IER
	lda #$c0
	sta UV_IER
	cli
	rts
bm_crtc		!byte 127, 80, 98, $28, 38, 0, A8_ROWS, 31, 0, 7, $20, 0, >(BM_SH/8), <(BM_SH/8)

; --- IRQ -----------------------------------------------------------------------
; vsync: MODE 2 for the logo rows; one T1 shot in the blank row 7 switches to MODE 1.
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
	lda #$c0
	sta UV_IER
	lda #ULA_MODE2
	sta ULA_CTL
	ldx #15
-	lda bm_pal2,x
	sta ULA_PAL
	dex
	bpl -
	jsr a8_music_tick
	jmp .out
.t1
	lda UV_IFR
	and #$40
	beq .out
	lda UV_T1CL
	lda #$40
	sta UV_IER			; one shot per frame
	ldx #15
-	lda bm_pal1,x
	sta ULA_PAL
	dex
	bpl -
	lda #ULA_MODE1			; mode after the palette (row 7 is blank in both)
	sta ULA_CTL
.out
	pla
	tay
	pla
	tax
	lda $fc
	rti

bm_t	!byte 0
bm_cnt	!byte 0

; --- clears --------------------------------------------------------------------
a8_clear_all
	lda #<BM_SH
	sta bm_dl
	lda #>BM_SH
	sta bm_dh
	ldx #(A8_ROWS * 640) / 256	; 28 rows * 640 = 17920 bytes = 70 pages
	jsr bm_leaf_fill
	jmp bm_clear_text_rows
a8_clear_screen
	lda #<(BM_SH + A8_TEXT0*640)
	sta bm_dl
	lda #>(BM_SH + A8_TEXT0*640)
	sta bm_dh
	ldx #((A8_ROWS - A8_TEXT0) * 640) / 256	; the text rows (18 * 640 = 45 pages)
	jsr bm_leaf_fill
bm_clear_text_rows
	lda #<BM_SCR
	sta bm_dl
	lda #>BM_SCR
	sta bm_dh
	ldx #3
	lda #0
	tay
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
	; The fill left every text cell as zero bytes, which is a drawn space on paper 0: those rows
	; start "seen" as spaces (nothing to draw until text lands); other papers redraw every cell.
	lda #A8_TEXT0
	sta bm_clr
.cl
	lda bm_clr
	jsr bm_scr_row2			; X = text row, marks it dirty
	lda bm_dh
	clc
	adc #>(BM_LAST-BM_SCR)
	sta bm_dh
	lda bm_row_pap+A8_TEXT0,x
	beq +
	lda #$ff
+	ldy #39
-	sta (bm_dl),y
	dey
	bpl -
	inc bm_clr
	lda bm_clr
	cmp #A8_ROWS
	bcc .cl
	rts

; A = (ink<<4)|paper (a8_c64pal indices), pr_row = row. Keeps X, Y. Redraws the row if its colours change.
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
	lda bm_pap_log,y
	sta bm_np
	pla
	lsr
	lsr
	lsr
	lsr
	tay
	lda bm_ink_log,y
	bne .ink
	ldy bm_np
	bne .ink			; black ink stays on a coloured (text screen) paper
	lda #1				; black on black would be invisible: default yellow
.ink
	cmp bm_row_ink,x
	bne .chg
	lda bm_np
	cmp bm_row_pap,x
	beq .nx
	lda bm_row_ink,x
.chg
	sta bm_row_ink,x
	lda bm_np
	sta bm_row_pap,x
	txa
	jsr bm_invalidate_row
.nx
	ldx bm_sx
	ldy bm_sy
	rts
bm_sx	!byte 0
bm_sy	!byte 0
bm_np	!byte 0
bm_clr	!byte 0

; A = row (>= A8_TEXT0): mark its cells unseen so the flush redraws them.
bm_invalidate_row
	jsr bm_scr_row2			; bm_dl/dh -> BM_SCR row
	clc
	lda bm_dh
	adc #>(BM_LAST-BM_SCR)
	sta bm_dh
	ldy #39
	lda #$ff
-	sta (bm_dl),y
	dey
	bpl -
	rts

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

; bm_dl/dh = BM_SCR + (A - A8_TEXT0) * 40, X = A - A8_TEXT0. Every BM_SCR / BM_LAST writer comes
; through here, so this is where the row is marked for the flush.
bm_scr_row2
	sec
	sbc #A8_TEXT0
	tax
	lda #1
	sta bm_rdirty,x
	lda bm_scrlo,x
	sta bm_dl
	lda bm_scrhi,x
	sta bm_dh
	rts
BM_TROWS	= A8_ROWS - A8_TEXT0
bm_rdirty	!fill BM_TROWS, 1
bm_scrlo	!for r, 0, BM_TROWS-1 { !byte <(BM_SCR + r*40) }
bm_scrhi	!for r, 0, BM_TROWS-1 { !byte >(BM_SCR + r*40) }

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


; --- logo: cell-ordered MODE 2 art -> shadow rows 0..6 ----------------------------------
; menu_title_data: per char row, 32 chars x 8 bytes (64 px), built by build_bbc.py menu_data.
BM_LOGO_X	= 24*8			; 24 chars (48 px) from the left
a8_blit_title
	lda #<menu_title_data
	sta bm_sl
	lda #>menu_title_data
	sta bm_sh
	lda #<(BM_SH + BM_LOGO_X)
	sta bm_dl
	lda #>(BM_SH + BM_LOGO_X)
	sta bm_dh
	lda #MENU_TITLE_ROWS
	sta bm_cnt
.row
	lda #16				; 16 pairs of chars per row
	sta bm_t
.pair
	ldy #15
-	lda (bm_sl),y
	sta BM_STAGE,y
	dey
	bpl -
	jsr bm_leaf_copy16
	clc
	lda bm_sl
	adc #16
	sta bm_sl
	bcc +
	inc bm_sh
+	clc
	lda bm_dl
	adc #16
	sta bm_dl
	bcc +
	inc bm_dh
+	dec bm_t
	bne .pair
	; next char row: + 640 - 256
	clc
	lda bm_dl
	adc #<(640-256)
	sta bm_dl
	lda bm_dh
	adc #>(640-256)
	sta bm_dh
	dec bm_cnt
	bne .row
	rts

; --- text flush ------------------------------------------------------------------------
; Redraw changed cells of the text matrix into the screen: each glyph line becomes two bytes of
; MODE 1 pixels (4 px each) through the row's 16-entry nibble table in bm_ntabs. Only rows marked
; in bm_rdirty (by bm_scr_row2) are compared, so an idle frame costs a few hundred cycles.
bm_flush
	ldx #0
.fr
	lda bm_rdirty,x
	bne .frow
.fnr
	inx
	cpx #BM_TROWS
	bcc .fr
	rts
.frow
	lda #0
	sta bm_rdirty,x
	stx bm_fr
	lda bm_scrlo,x
	sta .fs+1
	sta .fl1+1
	sta .fl2+1
	lda bm_scrhi,x
	sta .fs+2
	clc
	adc #>(BM_LAST-BM_SCR)
	sta .fl1+2
	sta .fl2+2
	; nibble table of the row's (ink, paper): bm_ntabs + (ink*4 + paper) * 16
	lda bm_row_ink+A8_TEXT0,x
	asl
	asl
	ora bm_row_pap+A8_TEXT0,x
	asl
	asl
	asl
	asl
	clc
	adc #<bm_ntabs
	sta bm_gnh+1
	sta bm_gnl+1
	sta bm_gnb+1
	lda #>bm_ntabs
	adc #0
	sta bm_gnh+2
	sta bm_gnl+2
	sta bm_gnb+2
	lda bm_rowlo+A8_TEXT0,x
	sta bm_rbl
	lda bm_rowhi+A8_TEXT0,x
	sta bm_rbh
	ldy #39
.fc
.fs	lda $ffff,y
.fl1	cmp $ffff,y
	beq .fnx
.fl2	sta $ffff,y
	jsr bm_glyph
	ldy bm_fc
.fnx
	dey
	bpl .fc
	ldx bm_fr
	jmp .fnr
bm_fr	!byte 0
bm_fc	!byte 0
bm_rbl	!byte 0
bm_rbh	!byte 0
bm_gi	!byte 0

; bm_ntabs[(ink*4 + paper)*16 + n] = MODE 1 byte for 4 pixels with bit pattern n (bit 3 = leftmost).
; MODE 1 pixel p (0-3) of logical colour v: high bit at 7-p, low bit at 3-p.
bm_ntabs
!for c, 0, 15 {
	!for n, 0, 15 {
		!set nt_b = 0
		!for p, 0, 3 {
			!set nt_v = (c & 3) + ((n >> (3 - p)) & 1) * ((c >> 2) - (c & 3))
			!set nt_b = nt_b | ((nt_v >> 1) << (7 - p)) | ((nt_v & 1) << (3 - p))
		}
		!byte nt_b
	}
}

; A = font index, Y = column of row bm_fr (screen row base bm_rbl/h). Keeps nothing; bm_fc = column.
bm_glyph
	sty bm_fc
	sta bm_gi
	; cell address = row base + col * 16
	tya
	lsr
	lsr
	lsr
	lsr
	tax
	tya
	asl
	asl
	asl
	asl
	clc
	adc bm_rbl
	sta bm_dl
	txa
	adc bm_rbh
	sta bm_dh
	lda bm_gi
	bne .gnb
bm_gnb	lda $ffff			; space: 16 bytes of paper
	jmp bm_leaf_set16
.gnb
	cmp #A8_CUR_CH0
	bcc @font
	cmp #A8_CUR_CH0 + 9
	bcs @font
	sbc #A8_CUR_CH0 - 1		; C=0 here
	asl
	asl
	asl
	asl
	sta @cs + 1
	lda cursor_frame
	clc
	adc #>bm_cursp
	sta @cs + 2
	ldx #15
@cs	lda $ffff,x
	sta BM_STAGE,x
	dex
	bpl @cs
	jmp bm_leaf_copy16
@font
	ldx #0
	stx bm_g+1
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
	ldx #7
.gs	lda $ffff,x
	pha
	lsr
	lsr
	lsr
	lsr
	tay
bm_gnh	lda $ffff,y
	sta BM_STAGE,x
	pla
	and #15
	tay
bm_gnl	lda $ffff,y
	sta BM_STAGE+8,x
	dex
	bpl .gs
	jmp bm_leaf_copy16
bm_g	!word 0
bm_rowlo	!for r, 0, A8_ROWS { !byte <(BM_SH + r*640) }
bm_rowhi	!for r, 0, A8_ROWS { !byte >(BM_SH + r*640) }

; Skull cursor: 3x3 cells of the text matrix (codes A8_CUR_CH0..+8, drawn by bm_glyph from bm_cursp) with the
; A8's placement: the skull's top is 6 px above the selected row, so its cells are rows cursor_row-1..+1, columns
; cursor_col..+2. Cells that hold real text are left alone. Called after every item change and every frame.
a8_stamp_cursor
	lda cursor_spr_en
	bne @on
	rts
@on
	lda cursor_row
	sec
	sbc #1
	cmp bm_cur_orow
	bne @mv
	lda cursor_col
	cmp bm_cur_ocol
	beq @same
@mv
	jsr bm_cur_off
@same
	lda cursor_row
	sec
	sbc #1
	sta bm_cur_orow
	lda cursor_col
	sta bm_cur_ocol
	lda #A8_CUR_CH0
	jsr bm_cur_cells
	lda cursor_frame
	sta bm_cur_fr
	rts

bm_cur_off
	lda bm_cur_orow
	cmp #$ff
	beq @x
	lda #0
	jsr bm_cur_cells
	lda #$ff
	sta bm_cur_orow
@x	rts

; A = first cell code, or 0 to clear the cursor cells at bm_cur_orow / bm_cur_ocol. Changing the animation frame
; marks the cells unseen so the flush redraws them.
bm_cur_cells
	sta bm_cc
	lda #0
	sta bm_cr
@r
	lda bm_cur_orow
	clc
	adc bm_cr
	cmp #A8_TEXT0
	bcc @nr
	cmp #A8_ROWS
	bcs @nr
	jsr bm_scr_row2
	ldx #0
@c
	txa
	clc
	adc bm_cur_ocol
	cmp #40
	bcs @nr
	tay
	lda (bm_dl),y
	beq @w
	cmp #A8_CUR_CH0
	bcc @nc
	cmp #A8_CUR_CH0 + 9
	bcs @nc
@w
	lda bm_cc
	beq @st
	clc
	adc bm_cr
	adc bm_cr
	adc bm_cr
	stx bm_ct
	adc bm_ct
@st
	sta (bm_dl),y
	lda cursor_frame
	cmp bm_cur_fr
	beq @nc
	lda bm_dh
	pha
	clc
	adc #>(BM_LAST - BM_SCR)
	sta bm_dh
	lda #$ff
	sta (bm_dl),y
	pla
	sta bm_dh
@nc
	inx
	cpx #3
	bcc @c
@nr
	inc bm_cr
	lda bm_cr
	cmp #3
	bcc @r
	rts
bm_cur_orow	!byte $ff
bm_cur_ocol	!byte 0
bm_cur_fr	!byte 0
bm_cc		!byte 0
bm_cr		!byte 0
bm_ct		!byte 0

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
	lda cursor_spr_en
	beq @nocur
	jsr a8_stamp_cursor
@nocur
	jsr bm_flush
	rts

; X = key number. C=1 if down.
bm_key
	php
	sei				; the music IRQ writes port A (SN76489 data bus)
	stx SV_ORA_NH
	lda SV_ORA_NH
	and #$80
	sta bm_kt
	plp
	lda bm_kt
	asl				; C = key down
	rts
bm_kt	!byte 0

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
.kne	jsr bm_joy
	lda ui_old
	eor #$ff
	and ui_keys
	sta ui_pressed
	rts
; Joystick (ch 0 X, ch 1 Y, PB4 fire) when joy_en, as bbcjoy.asm: one ADC
; conversion per call.
bm_joy
	lda ADC_ST
	bmi .jb
	and #3
	tax
	lda ADC_HI
	cpx #2
	bcs +
	sta bm_jax,x
+	txa
	and #1
	eor #1
	sta ADC_ST
.jb	lda joy_en
	beq .jr
	lda SV_ORB
	and #$10
	bne .jnf
	lda #UI_SELECT
	jsr bm_or
.jnf
	lda bm_jax+1
	cmp #JOY_HI
	bcc +
	lda #UI_UP
	jsr bm_or
+	lda bm_jax+1
	cmp #JOY_LO
	bcs +
	lda #UI_DOWN
	jsr bm_or
+	lda bm_jax
	cmp #JOY_HI
	bcc +
	lda #UI_LEFT
	jsr bm_or
+	lda bm_jax
	cmp #JOY_LO
	bcs .jr
	lda #UI_RIGHT
	jmp bm_or
.jr	rts
bm_jax		!byte $80, $80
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
	lda bm_acc0
	sta ACCCON				; display / CPU back on main RAM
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
	jsr a8_music_stop		; music tick off, all four SN channels silent
	jsr a8_menu_exit
	ldx #<.cmd
	ldy #>.cmd
	jmp OSCLI
.cmd	!text "BASIC", 13
