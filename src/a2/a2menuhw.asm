; Apple IIe menu hardware layer (sourced by menu.asm when PLATFORM = PLAT_A2), in double
; hi-res. The menu is a program of its own: the boot loader brings in only this, and
; a8_menu_exit hands back to the loader, which loads the game (a2boot.asm).
; The screen is the A8's 40 x 24 layout drawn cell by cell: a cell is one auxiliary and one
; main byte (14 dots). Art: tools/a2_menu.py. Auxiliary screen bytes are written with RAMWRT.
; Must leave $0300-$06FF (boot ROM tables, loader) and $0800-$0803 alone.
!zone a2menuhw

LOAD_GAME	= $0480			; a2boot.asm load_vector
KBD		= $c000
AKD		= $c010
RDVBL		= $c019
SPEAKER		= $c030
PB0		= $c061			; Open-Apple / joystick button 0
PB1		= $c062			; Closed-Apple / button 1
PDL0		= $c064
PDL1		= $c065
PTRIG		= $c070

A8_TEXT0	= 0			; every text row goes through a8_text_putc
A2M_ROWS	= 24
A2M_BRAND	= 7			; menu.asm BRAND_KEEP_ROWS

m_scr		= $e0			; menu only: screen line pointer
m_art		= $e2			; source pointer
m_pap		= $e4			; paper matrix row pointer

CURSOR_FRAMES	= 2
CURSOR_BLINK	= 20			; vertical blanks a frame

; A8 colour index (menu.asm, C64 order) -> double hi-res colour
a2m_colour	!byte 0, 15, 1, 14, 3, 4, 2, 13, 9, 8, 11, 5, 10, 12, 7, 10
; first line of each text row
!macro a2m_row .r { !word $2000 + (.r AND 7)*$80 + (.r >> 3)*$28 }
a2m_rows	!for r, 0, A2M_ROWS-1 { +a2m_row r }

cell_c		!byte 0			; a8_bmp_cell_addr column
m_c		!byte 0			; cell being drawn
m_r		!byte 0
m_ink		!byte 0			; double hi-res colours
m_col		!byte 0
aux_xor		!byte 0
aux_pap		!byte 0
main_xor	!byte 0
main_pap	!byte 0
m_i		!byte 0
m_j		!byte 0
sx		!byte 0
sy		!byte 0

; --- video ---------------------------------------------------------------------
a8_init_vic
	sta $c000			; 80STORE off
	jsr a8_clear_all
	sta $c00d			; 80 columns, needed for double hi-res
	sta $c05e			; double hi-res on
	sta $c050			; graphics
	sta $c052			; full screen
	sta $c054			; page 1
	sta $c057			; hi-res
	rts

a8_clear_screen
	ldx #A2M_BRAND
	bne a2m_clear			; always
a8_clear_all
	ldx #0
!zone
a2m_clear
	stx m_r
	lda #$ff
	sta cur_orow			; the cursor is gone with the rows
.row
	jsr a2m_row_ptrs
	ldy #39
	lda #0
-	sta (m_pap),y
	dey
	bpl -
	ldx #8
.line
	ldy #39
	lda #0
-	sta (m_scr),y
	sta $c005			; auxiliary
	sta (m_scr),y
	sta $c004
	dey
	bpl -
	lda m_scr+1
	clc
	adc #4
	sta m_scr+1
	dex
	bne .line
	inc m_r
	lda m_r
	cmp #A2M_ROWS
	bcc .row
	rts

; m_r = row -> m_scr = its first line, m_pap = its paper cells. Clobbers A, X.
a2m_row_ptrs
	lda m_r
	asl
	tax
	lda a2m_rows,x
	sta m_scr
	lda a2m_rows+1,x
	sta m_scr+1
	lda pap_rows,x
	sta m_pap
	lda pap_rows+1,x
	sta m_pap+1
	rts

; --- cells ---------------------------------------------------------------------
; Glyph A (font index) at cell m_c, m_r in colour m_ink on that cell's paper.
!zone
a2m_draw
	ldx #0
	stx m_art+1
	asl
	rol m_art+1
	asl
	rol m_art+1
	asl
	rol m_art+1
	asl
	rol m_art+1
	clc
	adc #<a2m_font
	sta m_art
	lda m_art+1
	adc #>a2m_font
	sta m_art+1
	jsr a2m_row_ptrs
	jsr a2m_cell_colours
	ldy #0
	sty m_i
.line
	ldy m_i
	lda (m_art),y
	and aux_xor
	eor aux_pap
	ldy m_c
	sta $c005
	sta (m_scr),y
	sta $c004
	ldy m_i
	iny
	lda (m_art),y
	and main_xor
	eor main_pap
	ldy m_c
	sta (m_scr),y
	lda m_scr+1
	clc
	adc #4
	sta m_scr+1
	inc m_i
	inc m_i
	lda m_i
	cmp #16
	bcc .line
	rts

; The cell's paper and m_ink as bytes for its column. Needs m_pap.
a2m_cell_colours
	ldy m_c
	lda (m_pap),y
	jsr a2m_pat_index
	lda a2m_pat,x
	sta aux_pap
	lda a2m_pat+1,x
	sta main_pap
	lda m_ink
	jsr a2m_pat_index
	lda a2m_pat,x
	eor aux_pap
	sta aux_xor
	lda a2m_pat+1,x
	eor main_pap
	sta main_xor
	rts
; A = colour -> X = its two pattern bytes for column m_c.
a2m_pat_index
	asl
	asl
	sta m_col
	lda m_c
	and #1
	asl
	ora m_col
	tax
	rts

; A = colour: paint cell m_c, m_r blank in it. Boxes are hundreds of cells: no glyph.
a2m_paint
	pha
	jsr a2m_row_ptrs
	pla
	ldy m_c
	sta (m_pap),y
; Blank cell m_c, m_r on its paper. Needs a2m_row_ptrs.
a2m_fill
	ldy m_c
	lda (m_pap),y
	jsr a2m_pat_index
	ldy m_c
	lda a2m_pat+1,x
	sta main_pap
	lda a2m_pat,x
	sta aux_pap
	ldx #8
-	lda aux_pap
	sta $c005
	sta (m_scr),y
	sta $c004
	lda main_pap
	sta (m_scr),y
	lda m_scr+1
	clc
	adc #4
	sta m_scr+1
	dex
	bne -
	rts

; --- menu.asm drawing hooks ----------------------------------------------------
; A = column, X = row: where a8_note_col / a8_blank_cell start.
a8_bmp_cell_addr
	sta cell_c
	sta pr_col
	stx pr_row
	rts

; A = (ink<<4)|paper, Y = cells right of the start: paint that cell of row pr_row.
; Keeps X, Y.
!zone
a8_note_col
	stx sx
	sty sy
	and #$0f
	tax
	tya
	clc
	adc cell_c
	cmp #40
	bcs .nx
	sta m_c
	lda pr_row
	cmp #A2M_ROWS
	bcs .nx
	sta m_r
	lda a2m_colour,x
	jsr a2m_paint
.nx	ldx sx
	ldy sy
	rts

; Blank cell Y of the start row on its paper. Keeps Y.
a8_blank_cell
	sty sy
	tya
	clc
	adc cell_c
	cmp #40
	bcs +
	sta m_c
	lda pr_row
	sta m_r
	jsr a2m_row_ptrs
	jsr a2m_fill
+	ldy sy
	rts

; A = !scr byte at pr_col, pr_row.
!zone
a8_text_putc
	jsr scr_to_font
	pha
	lda pr_col
	cmp #40
	bcs .drop
	sta m_c
	lda pr_row
	cmp #A2M_ROWS
	bcs .drop
	sta m_r
	lda ui_text_col
	and #$0f
	tax
	lda a2m_colour,x
	sta m_ink
	lda pr_setcol
	beq +				; story panel: the cell keeps its paper
	jsr a2m_row_ptrs
	lda cell_bg
	and #$0f
	tax
	lda a2m_colour,x
	ldy m_c
	sta (m_pap),y
+	pla
	jsr a2m_draw
	inc pr_col
	rts
.drop	pla
	rts

; 8 "pixels" a character (menu.asm centres in 320).
!zone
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

; Bottom row: the strapline, pre-drawn in the Doom font (menuhint.bin), white on black.
!zone
a8_draw_hint
	lda #HINT_ROW
	sta m_r
	lda #39
	sta m_c
-	lda #0
	jsr a2m_paint			; the paper matrix, for text drawn later
	dec m_c
	bpl -
	lda #<a2m_hint
	sta m_art
	lda #>a2m_hint
	sta m_art+1
	jsr a2m_row_ptrs
	lda #8
	sta m_j
.line
	ldy #0
	sty m_c
.cell
	lda (m_art),y			; auxiliary
	sty m_i
	ldy m_c
	sta $c005
	sta (m_scr),y
	sta $c004
	ldy m_i
	iny
	lda (m_art),y
	sty m_i
	ldy m_c
	sta (m_scr),y
	ldy m_i
	iny
	inc m_c
	cpy #80
	bcc .cell
	lda m_art
	clc
	adc #80
	sta m_art
	bcc +
	inc m_art+1
+	lda m_scr+1
	clc
	adc #4
	sta m_scr+1
	dec m_j
	bne .line
	rts

!zone
a8_blit_title
	lda #<a2m_logo
	sta m_art
	lda #>a2m_logo
	sta m_art+1
	lda #0
	sta m_r
.row
	jsr a2m_row_ptrs
	lda #8
	sta m_j
.line
	lda #LOGO_CELL
	sta m_c
	ldy #0
.cell
	lda (m_art),y			; auxiliary
	sty m_i
	ldy m_c
	sta $c005
	sta (m_scr),y
	sta $c004
	ldy m_i
	iny
	lda (m_art),y
	sty m_i
	ldy m_c
	sta (m_scr),y
	ldy m_i
	iny
	inc m_c
	cpy #LOGO_CELLS*2
	bcc .cell
	lda m_art
	clc
	adc #LOGO_CELLS*2
	sta m_art
	bcc +
	inc m_art+1
+	lda m_scr+1
	clc
	adc #4
	sta m_scr+1
	dec m_j
	bne .line
	inc m_r
	lda m_r
	cmp #LOGO_H/8
	bcc .row
	rts

; --- skull cursor --------------------------------------------------------------
; 3 x 3 cells from the row above the item, at cursor_col. Menu text starts to the right.
cur_orow	!byte $ff			; $ff = not on screen
cur_ocol	!byte 0
cur_frame	!byte 0
cur_n		!byte 0

!zone
a8_stamp_cursor
	lda cursor_spr_en
	bne +
	rts
+	lda cursor_row
	sec
	sbc #1
	cmp cur_orow
	bne .moved
	lda cursor_col
	cmp cur_ocol
	beq .draw
.moved
	jsr a8_cursor_erase
.draw
	lda cursor_row
	sec
	sbc #1
	sta cur_orow
	lda cursor_col
	sta cur_ocol
	; art = a2m_cursor + odd column * 576 + frame * 288, 32 bytes a cell
	lda cur_ocol
	and #1
	asl
	ora cur_frame
	asl
	tax
	lda cur_base,x
	sta m_art
	lda cur_base+1,x
	sta m_art+1
	lda #0
	sta cur_n
.cell
	ldx cur_n
	lda cur_orow
	clc
	adc cur_dr,x
	cmp #A2M_ROWS
	bcs .next
	sta m_r
	lda cur_ocol
	clc
	adc cur_dc,x
	cmp #40
	bcs .next
	sta m_c
	jsr a2m_row_ptrs
	lda #0
	sta m_ink
	jsr a2m_cell_colours
	ldy #0
	sty m_i
.line
	jsr cur_byte			; auxiliary: art | paper where no art
	ora aux_pap
	jsr cur_merge
	ldy m_c
	sta $c005
	sta (m_scr),y
	sta $c004
	jsr cur_byte
	ora main_pap
	jsr cur_merge
	ldy m_c
	sta (m_scr),y
	lda m_scr+1
	clc
	adc #4
	sta m_scr+1
	lda m_i
	cmp #32
	bcc .line
.next
	lda m_art
	clc
	adc #32
	sta m_art
	bcc +
	inc m_art+1
+	inc cur_n
	lda cur_n
	cmp #9
	bcc .cell
	rts
; Fetch (art, mask) at m_i: m_j = art, A = mask.
cur_byte
	ldy m_i
	lda (m_art),y
	sta m_j
	iny
	lda (m_art),y
	iny
	sty m_i
	sta sy
	lda #0
	rts
; A = paper byte -> art over it through the mask (sy).
cur_merge
	sta sx
	lda sy
	eor #$ff
	and sx
	ora m_j
	rts
cur_dr		!byte 0,0,0, 1,1,1, 2,2,2
cur_dc		!byte 0,1,2, 0,1,2, 0,1,2
cur_base	!word a2m_cursor, a2m_cursor + 288, a2m_cursor + 576, a2m_cursor + 864

; Repaint the cursor's cells as blank paper.
!zone
a8_cursor_erase
	lda cur_orow
	cmp #$ff
	beq .done
	ldx #8
-	stx cur_n
	lda cur_orow
	clc
	adc cur_dr,x
	cmp #A2M_ROWS
	bcs +
	sta m_r
	lda cur_ocol
	clc
	adc cur_dc,x
	cmp #40
	bcs +
	sta m_c
	jsr a2m_row_ptrs
	jsr a2m_fill
+	ldx cur_n
	dex
	bpl -
	lda #$ff
	sta cur_orow
.done	rts

; --- frames and input ----------------------------------------------------------
; Callers count frames in X: keep X, Y.
a8_wait_frame
	txa
	pha
	tya
	pha
-	lda RDVBL
	bpl -				; leave the blank
-	lda RDVBL
	bmi -				; until it starts
	inc cursor_tick
	lda cursor_tick
	cmp #CURSOR_BLINK
	bcc +
	lda #0
	sta cursor_tick
	lda cur_orow
	cmp #$ff
	beq +				; not on screen (text pages)
	lda cur_frame
	eor #1
	sta cur_frame
	jsr a8_stamp_cursor
+	pla
	tay
	pla
	tax
	rts

key_codes	!byte $0b, $0a, $08, $15, $0d, $20, $1b
key_bits	!byte UI_UP, UI_DOWN, UI_LEFT, UI_RIGHT, UI_SELECT, UI_SELECT, UI_ESC
joy_armed	!byte 0			; the stick has been seen centred
joy_x		!byte 0
joy_y		!byte 0
joy_bits	!byte 0

a8_ui_read
	lda ui_keys
	sta ui_old
	jsr a2m_poll
	sta ui_keys
	lda ui_old
	eor #$ff
	and ui_keys
	sta ui_pressed
	rts

; A = UI_* bits down now: the one held key, the buttons and the stick.
!zone
a2m_poll
	jsr a2m_joy
	lda PB0
	bpl +
	lda joy_bits
	ora #UI_SELECT
	sta joy_bits
+	lda PB1
	bpl +
	lda joy_bits
	ora #UI_ESC
	sta joy_bits
+	ldx KBD				; a tap between two polls still counts
	lda AKD
	bmi +
	txa
	bpl .nokey
+	lda KBD
	and #$7f
	ldx #6
-	cmp key_codes,x
	beq .key
	dex
	bpl -
.nokey
	lda joy_bits
	rts
.key
	lda joy_bits
	ora key_bits,x
	rts

; Both axes against two thresholds, as a2input.asm. A stick never seen centred is ignored.
a2m_joy
	sta PTRIG
	ldx #140
-	dex
	bne -
	lda PDL0
	sta joy_x
	lda PDL1
	sta joy_y
	ldy #2
--	ldx #139
-	dex
	bne -
	dey
	bne --
	lda #0
	ldx PDL1
	bpl +
	ora #UI_DOWN
+	ldx joy_y
	bmi +
	ora #UI_UP
+	ldx PDL0
	bpl +
	ora #UI_RIGHT
+	ldx joy_x
	bmi +
	ora #UI_LEFT
+	tax
	bne +
	lda #1
	sta joy_armed
	txa
+	ldx joy_armed
	bne +
	txa
+	sta joy_bits
	rts

; Text pages: wait for everything up, then a press, then up again.
!zone
a8_wait_any
	jsr .up
	bit AKD				; drop the strobe
-	jsr a8_wait_frame
	jsr a2m_any
	beq -
.up
-	jsr a8_wait_frame
	jsr a2m_any
	bne -
	rts
; Z clear while a key, button or stick is down.
a2m_any
	jsr a2m_poll
	bne +
	lda AKD
	and #$80
+	rts

; --- hand-over -----------------------------------------------------------------
; Black screen in plain hi-res (so what loads into auxiliary memory is not seen), then
; the loader brings in the game.
a8_menu_exit
	jsr a8_clear_all
	sta $c05f			; double hi-res off
	sta $c00c			; 40 columns
	jmp LOAD_GAME

; Quit: Applesoft.
a8_quit
	sei
	lda $c082			; ROM in
	sta $c05f
	sta $c00c
	sta $c051			; text
	sta $c054
	jsr $fe89			; keyboard in
	jsr $fe93			; screen out
	jsr $fb2f			; text window
	jsr $fc58			; home
	jmp $e000

; --- no equivalent on this machine ---------------------------------------------
set_video_ms
	lda #17
	sta video_ms
	rts
menu_sfx_init				; no volume: 0 = sound off, kept by the loader's memory
	lda #15
	sta effects_vol
menu_raster_off
a8_setup_pm
a8_blit_z
a8_blit_nd
a8_menu_blank
a8_menu_unblank
bbc_blank_screen
menu_sfx_done
a8_music_stop
	rts

pap_rows	!for r, 0, A2M_ROWS-1 { !word cell_paper + r*40 }
cell_paper	!fill A2M_ROWS*40, 0

!source "menuart.asm"
a2m_pat		!binary "menupat.bin"
a2m_font	!binary "menufont.bin"
a2m_logo	!binary "menulogo.bin"
a2m_hint	!binary "menuhint.bin"
a2m_cursor	!binary "menucursor.bin"
!source "uifont_data.asm"
