; Level-end map card overlay (BBC). Assembled by tools/build_bbc.py with the game's symbols (mapsyms.asm)
; to MAPC, loaded at QS_OVL over the LO pure span by bbc_map_card (bbcstats.asm) and run once.
; The map itself (MAPD: 28 rows of real MODE 5 screen bytes) is already in shadow RAM at CARD_B + 4 rows,
; loaded there by OSFILE with OSBYTE &6C routing the transfer to shadow RAM. Here:
;   screen 1 (CARD_B, 32 rows): a red splat on every finished level, "<level> / Finished", fire
;   screen 2 (A): the same picture copied, "Entering / <level>", the "you are here" arrow + text
;                 (logical colour 2, blinking), fire
; Everything that touches the shadow screen runs here (LO); everything it reads there is in LO or low RAM.
; ZP is free: the game is between levels.
!zone bbcmapov

!source "mapsyms.asm"

CAP_BYTES	= 4 * 320			; the four caption rows

*= QS_OVL
	jmp ov_main

!source "bbcmap_data.asm"

pm_all		!byte $88, $44, $22, $11
pm_hi		!byte $80, $40, $20, $10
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
ov_bs		!byte 0			; buffer being drawn: 0 = A, 2 = CARD_B (32 rows)
ov_s0		!byte 0
ov_s1		!byte 0

ov_main
	lda #2				; screen 1 is CARD_B, with the map already in it; A (the stats) stays up
	sta ov_bs
	jsr ov_base
	jsr ov_clear4
	lda #0				; splats for the levels before this one
	sta ov_s0
	ldx level_num
	dex
	stx ov_s1
	jsr ov_splats
	lda #2				; the finished level, white
	sta sgl_c
	ldx level_num
	dex
	jsr ov_namep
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
	ldx #50				; one second, then the new splat
.pz
	txa
	pha
	jsr ov_frame
	pla
	tax
	dex
	bne .pz
	ldx level_num
	dex
	stx ov_s0
	inx
	stx ov_s1
	jsr ov_splats
	lda #SOUND_RXPLOD		; the new splat lands
	jsr play_sound
	lda #0
	sta ov_bl
	jsr ov_wait
	lda #SOUND_SGCOCK		; on to "Entering" / you are here
	jsr play_sound
	; ---- screen 2: A = the map + splats copied, captions, arrow; CARD_B = the same without the arrow
	lda #0
	sta ov_bs
	jsr ov_base
	jsr ov_clear4
	jsr ov_copy
	jsr ov_caps2
	jsr ov_arrow
	lda ov_bs
	sta show_buf
	lda #2
	sta ov_bs
	jsr ov_base
	jsr ov_clear4
	jsr ov_caps2
	lda #1
	sta ov_bl
	jsr ov_wait
	lda #SOUND_SGCOCK		; into the level
	jsr play_sound
	lda #0
	sta view_hide
	lda #BBC_RED			; ov_show made logical 2 white; play uses it for blood
	sta vp_col+2
	lda #6				; back to the game's BUF_ROWS rows
	sta CRTC_A
	lda #BUF_ROWS
	sta CRTC_D
	lda #7
	sta CRTC_A
	lda #GAME_R7
	sta CRTC_D
	rts

; "Entering" (red) / the next level (white) into the buffer set by ov_base.
ov_caps2
	lda #3
	sta sgl_c
	lda #<ov_s_enter
	sta src_ptr
	lda #>ov_s_enter
	sta src_ptr+1
	lda #6
	ldx #0
	jsr ov_text
	lda #2
	sta sgl_c
	ldx level_num
	jsr ov_namep
	ldx #2
	jmp ov_text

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

; Zero the four caption rows of the buffer at dst_ptr.
ov_clear4
	lda #ACC_DRAW
	sta ACCCON
	lda dst_ptr
	sta init_ptr
	lda dst_ptr+1
	sta init_ptr+1
	ldx #5
	lda #0
	tay
.cl
	sta (init_ptr),y
	iny
	bne .cl
	inc init_ptr+1
	dex
	bne .cl
	lda #ACC_PLAY
	sta ACCCON
	rts

; The map rows of CARD_B -> the same rows of A (28 rows = 35 pages).
ov_copy
	lda #ACC_DRAW
	sta ACCCON
	lda #<(CARD_B + CAP_BYTES)
	sta src_ptr
	lda #>(CARD_B + CAP_BYTES)
	sta src_ptr+1
	lda #<(BUF_A + CAP_BYTES)
	sta init_ptr
	lda #>(BUF_A + CAP_BYTES)
	sta init_ptr+1
	ldx #35
	ldy #0
.cp
	lda (src_ptr),y
	sta (init_ptr),y
	iny
	bne .cp
	inc src_ptr+1
	inc init_ptr+1
	dex
	bne .cp
	lda #ACC_PLAY
	sta ACCCON
	rts

; A splat on levels ov_s0 .. ov_s1-1.
ov_splats
	lda #ACC_DRAW
	sta ACCCON
	ldx ov_s0
.sp
	cpx ov_s1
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

; The next level's arrow and "you are here" text.
ov_arrow
	lda #ACC_DRAW
	sta ACCCON
	ldx level_num			; the next level's node (0-based index)
	stx ov_i
	lda #3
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

; Palette (0 black, 1 green, 2 white, 3 red), a full 32-row screen, show the buffer ov_bs.
ov_show
	lda #BBC_BLACK
	sta vp_col
	lda #BBC_GREEN
	sta vp_col+1
	lda #BBC_WHITE
	sta vp_col+2
	lda #BBC_RED
	sta vp_col+3
	lda #6				; CRTC R6 / R7: a full 32-row screen from here on
	sta CRTC_A
	lda #CARD_ROWS
	sta CRTC_D
	lda #7
	sta CRTC_A
	lda #34
	sta CRTC_D
	lda ov_bs
	sta show_buf
	lda #4
	sta view_hide
	rts

; Fire to continue; ov_bl = 1 blinks the arrow by flipping between A (with it) and CARD_B (without).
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
	lda #0				; arrow on (buffer A) for 20 frames of 32, off (CARD_B) for 12
	bcc +
	lda #2
+	sta show_buf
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
ov_b	!byte 0

; X = pixel x (0..159), Y = pixel y (0..255), ov_c = 2 (hi plane) / 3 (both). ACC_DRAW set.
ov_plot
	cpx #160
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
	rts
ov_x2	!byte 0
ov_y2	!byte 0
ov_t2	!byte 0

ov_end
!if ov_end > QS_OVL + $700 {
	!error "map overlay runs past the LO pure span: end=", ov_end
}
