; Level-end map card overlay (BBC). Assembled by tools/build_bbc.py with the game's symbols (mapsyms.asm)
; to MAPC, loaded at QS_OVL over the LO pure span by bbc_map_card (bbcstats.asm) and run once:
;   - expands the 1 bpp map (MAPD, loaded at end_game) into buffer A as MODE 5 pixels, logical colour 1 (white)
;   - a red splat (colour 3) on every finished level, the "you are here" arrow + text (colour 2) on the next
;   - screen 1: <level> / Finished; fire; screen 2: Entering / <level> with colour 2 blinking; fire
; Everything that touches the shadow screen runs here (LO), everything it reads there is in LO or low RAM.
; ZP is free: the game is between levels.
!zone bbcmapov

!source "mapsyms.asm"

BOUNCE		= $1400			; 160 B: one character row of the map, staged below $3000
MAPD		= end_game

*= QS_OVL
	jmp ov_main

!source "bbcmap_data.asm"

pm_all		!byte $88, $44, $22, $11
pm_hi		!byte $80, $40, $20, $10
ov_row		!byte 0
ov_k		!byte 0
ov_l		!byte 0
ov_b		!byte 0
ov_i		!byte 0
ov_c		!byte 0
ov_x		!byte 0
ov_y		!byte 0
ov_w		!byte 0
ov_h		!byte 0
ov_bx		!byte 0
ov_t		!byte 0
ov_col		!byte 0
ov_bl		!byte 0
ov_bs		!byte 0			; buffer being drawn / shown: 0 = A, 2 = CARD_B (29 rows)

ov_main
	lda #2				; screen 1 into CARD_B while A (the stats) stays up
	sta ov_bs
	jsr ov_draw
	lda #1
	sta sgl_c
	ldx level_num
	dex
	jsr ov_namep			; the finished level, white
	ldx #0
	jsr ov_text
	lda #3
	sta sgl_c
	lda #<ov_s_fin
	sta src_ptr
	lda #>ov_s_fin
	sta src_ptr+1
	lda #6
	ldx #2
	jsr ov_text
	jsr ov_show
	lda #0
	sta ov_bl
	jsr ov_wait
	lda #0				; screen 2 into buffer A, behind screen 1
	sta ov_bs
	jsr ov_draw
	jsr ov_arrow
	lda #3
	sta sgl_c
	lda #<ov_s_enter
	sta src_ptr
	lda #>ov_s_enter
	sta src_ptr+1
	lda #6
	ldx #0
	jsr ov_text
	lda #1
	sta sgl_c
	ldx level_num
	jsr ov_namep			; the next level, white
	ldx #2
	jsr ov_text
	jsr ov_show
	lda #1
	sta ov_bl
	jsr ov_wait
	lda #0
	sta view_hide
	lda #6				; back to 25 rows
	sta CRTC_A
	lda #25
	sta CRTC_D
	rts

; Map and a splat on every finished level, buffer A. Ends with ACC_PLAY.
ov_draw
	; ---- map -> buffer A
	lda #<MAPD
	sta src_ptr
	lda #>MAPD
	sta src_ptr+1
	jsr ov_base
	lda #ACC_DRAW			; clear the four caption rows; dst_ptr ends on the map
	sta ACCCON
	ldx #5
	lda #0
	tay
.cl
	sta (dst_ptr),y
	iny
	bne .cl
	inc dst_ptr+1
	dex
	bne .cl
	lda #ACC_PLAY
	sta ACCCON
	lda #25
	sta ov_row
.row
	ldy #159
.bn
	lda (src_ptr),y
	sta BOUNCE,y
	dey
	cpy #$ff
	bne .bn
	clc
	lda src_ptr
	adc #160
	sta src_ptr
	bcc +
	inc src_ptr+1
+	lda dst_ptr
	sta init_ptr
	lda dst_ptr+1
	sta init_ptr+1
	lda #ACC_DRAW
	sta ACCCON
	lda #0
	sta ov_k
.col
	ldx ov_k
	lda #0
	sta ov_l
.line
	ldy ov_l
	lda BOUNCE,x
	sta ov_b
	lsr
	lsr
	lsr
	lsr
	sta (init_ptr),y
	tya
	ora #8
	tay
	lda ov_b
	and #15
	sta (init_ptr),y
	txa
	clc
	adc #20
	tax
	inc ov_l
	lda ov_l
	cmp #8
	bcc .line
	clc
	lda init_ptr
	adc #16
	sta init_ptr
	bcc +
	inc init_ptr+1
+	inc ov_k
	lda ov_k
	cmp #20
	bcc .col
	lda #ACC_PLAY
	sta ACCCON
	clc
	lda dst_ptr
	adc #<320
	sta dst_ptr
	lda dst_ptr+1
	adc #>320
	sta dst_ptr+1
	dec ov_row
	beq +
	jmp .row
+
	lda #ACC_DRAW
	sta ACCCON
	ldx #0
.sp
	cpx level_num
	bcs .spd
	stx ov_i
	lda nsx,x
	sta ov_x
	lda nsy,x
	sta ov_y
	lda #<spr_splat
	sta src_ptr
	lda #>spr_splat
	sta src_ptr+1
	lda #2
	sta ov_w
	lda #SPLAT_H
	sta ov_h
	lda #3
	sta ov_c
	jsr ov_spr
	ldx ov_i
	inx
	bne .sp
.spd
	lda #ACC_PLAY
	sta ACCCON
	rts

; dst_ptr, sgl_bl/bh = the buffer being drawn (ov_bs).
ov_base
	lda #<BUF_A
	ldx #>BUF_A
	ldy ov_bs
	beq +
	lda #<CARD_B
	ldx #>CARD_B
+	sta dst_ptr
	sta sgl_bl
	stx dst_ptr+1
	stx sgl_bh
	rts

; The next level's arrow and "you are here" text.
ov_arrow
	lda #ACC_DRAW
	sta ACCCON
	ldx level_num			; the next level's node (0-based index)
	stx ov_i
	lda #2
	sta ov_c
	lda nax,x
	sta ov_x
	lda nay,x
	sta ov_y
	lda #<spr_arrow0
	sta src_ptr
	lda #>spr_arrow0
	sta src_ptr+1
	lda nside,x
	beq +
	lda #<spr_arrow1
	sta src_ptr
	lda #>spr_arrow1
	sta src_ptr+1
+	lda #1
	sta ov_w
	lda #ARROW_H
	sta ov_h
	jsr ov_spr
	ldx ov_i
	lda ntx,x
	sta ov_x
	lda nty,x
	sta ov_y
	lda #<spr_text
	sta src_ptr
	lda #>spr_text
	sta src_ptr+1
	lda #3
	sta ov_w
	lda #TEXT_H
	sta ov_h
	jsr ov_spr
	lda #ACC_PLAY
	sta ACCCON
	rts

; X = level index -> src_ptr = its name, A = column that centres it.
ov_namep
	lda name_lo,x
	sta src_ptr
	lda name_hi,x
	sta src_ptr+1
	ldy #0
.nl
	lda (src_ptr),y
	beq .nd
	iny
	bne .nl
.nd
	sty ov_t
	lda #20
	sec
	sbc ov_t
	lsr
	rts

ov_show
	lda #BBC_BLACK
	sta vp_col
	lda #BBC_WHITE
	sta vp_col+1
	lda #BBC_RED
	sta vp_col+2
	sta vp_col+3
	lda #6				; CRTC R6: 29 rows from here on
	sta CRTC_A
	lda #CARD_ROWS
	sta CRTC_D
	lda ov_bs
	sta show_buf
	lda #4
	sta view_hide
	rts

; Fire to continue; ov_bl = 1 blinks colour 2 (arrow and text).
ov_wait
.rel
	lda #0
	sta in_fire
	jsr ov_frame
	lda in_fire
	bne .rel
	sta ov_t
.wt
	jsr ov_frame
	lda ov_bl
	beq .nb
	inc ov_t
	lda ov_t
	and #31
	cmp #20
	lda #BBC_RED
	bcc +
	lda #BBC_BLACK
+	sta vp_col+2
.nb
	lda in_fire
	beq .wt
	lda #0
	sta in_fire
	rts

ov_frame
	lda frame_flag
-	cmp frame_flag
	beq -
	rts

; A = column, X = row, src_ptr = string, sgl_c = ink.
ov_text
	sta ov_col
	stx ov_y
	ldy #0
.ot
	sty ov_t
	lda (src_ptr),y
	beq .ot_d
	ldx ov_col
	ldy ov_y
	jsr bbc_stat_glyph
	inc ov_col
	ldy ov_t
	iny
	bne .ot
.ot_d
	rts
ov_s_enter	!text "Entering",0
ov_s_fin	!text "Finished",0

; src_ptr = bitmap (ov_w bytes per row, ov_h rows, MSB left), ov_x / ov_y = top left pixel, ov_c = 2 / 3.
; ACC_DRAW set.
ov_spr
	lda #0
	sta ov_t			; row
	sta ov_ro			; row * ov_w
.sr
	lda #0
	sta ov_bx
.sb
	lda ov_ro
	clc
	adc ov_bx
	tay
	lda (src_ptr),y
	sta ov_b
	lda ov_bx
	asl
	asl
	asl
	clc
	adc ov_x
	sta ov_px
	lda #0
	sta ov_bit
.sx
	asl ov_b
	bcc .sn
	lda ov_px
	clc
	adc ov_bit
	tax
	lda ov_y
	clc
	adc ov_t
	tay
	jsr ov_plot
.sn
	inc ov_bit
	lda ov_bit
	cmp #8
	bcc .sx
	inc ov_bx
	lda ov_bx
	cmp ov_w
	bcc .sb
	clc
	lda ov_ro
	adc ov_w
	sta ov_ro
	inc ov_t
	lda ov_t
	cmp ov_h
	bcc .sr
	rts
ov_ro	!byte 0
ov_px	!byte 0
ov_bit	!byte 0

; X = pixel x (0..159), Y = pixel y (0..199), ov_c = 2 (hi plane) / 3 (both). ACC_DRAW set.
ov_plot
	cpx #160
	bcc +
	rts
+	cpy #232
	bcc +
	rts
+
	stx ov_x2
	sty ov_y2
	tya
	lsr
	lsr
	lsr
	sta ov_t2
	asl
	asl
	clc
	adc ov_t2			; (y >> 3) * 5
	sta ov_t2
	lsr
	lsr
	sta init_ptr+1
	lda ov_t2
	asl
	asl
	asl
	asl
	asl
	asl
	sta init_ptr
	lda ov_x2
	lsr
	lsr
	sta ov_t2			; x >> 2
	asl
	asl
	asl
	clc
	adc init_ptr
	sta init_ptr
	bcc +
	inc init_ptr+1
+	lda ov_t2
	lsr
	lsr
	lsr
	lsr
	lsr
	clc
	adc init_ptr+1
	sta init_ptr+1
	clc
	lda init_ptr
	adc sgl_bl
	sta init_ptr
	lda init_ptr+1
	adc sgl_bh
	sta init_ptr+1
	lda ov_y2
	and #7
	tay
	lda ov_x2
	and #3
	tax
	lda pm_all,x
	eor #$ff
	and (init_ptr),y
	sta ov_t2
	lda ov_c
	cmp #3
	lda pm_hi,x
	bcc +
	lda pm_all,x
+	ora ov_t2
	sta (init_ptr),y
.pl_r
	rts
ov_x2	!byte 0
ov_y2	!byte 0
ov_t2	!byte 0

ov_end
!if ov_end > BOUNCE {
	!error "map overlay runs into the bounce buffer: end=", ov_end
}
