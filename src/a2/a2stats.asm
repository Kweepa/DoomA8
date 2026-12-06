; Level-end stats card, main side (the logic is auxiliary: a2auxstats.asm). The card is hi-res
; page 1, white on black, text at double size in the BBC's 20-column layout: rows in units of 8
; lines, a glyph two rows tall and two bytes wide.
!zone a2stats

card_rows
!for .r, 0, 23 {
	+hud_row_addr .r
}

sg_g		!byte 0
sg_ab		!byte 0, 0
sg_row		!byte 0
sg_col2		!byte 0
sg_l		!byte 0
sg_page		= sgl_bh		; 0 page 1, $20 page 2 (BBC viewport variable, unused here)

; Called once per frame (doom_main.asm) after calc_frame_dt.
st_time_tick
	clc
	lda st_ms_l
	adc dt_ms
	sta st_ms_l
	lda st_ms_h
	adc dt_msh
	sta st_ms_h
	cmp #>1000
	bcc .rts
	bne .sub
	lda st_ms_l
	cmp #<1000
	bcc .rts
.sub
	sec
	lda st_ms_l
	sbc #<1000
	sta st_ms_l
	lda st_ms_h
	sbc #>1000
	sta st_ms_h
	inc st_tl
	bne .rts
	inc st_th
.rts
	rts

st_wait_frame
	lda vbi_count_l
-	jsr tick_poll
	cmp vbi_count_l
	beq -
	rts

; A = sound id: queue it and play it whole.
st_play
	jsr play_sound
	jmp a2_play

; Show a black page 1.
a2_card_begin
	jsr .clear
	sta $c050			; graphics
	sta $c052			; full screen
	sta $c057			; hi-res
	sta $c054			; page 1
	lda #0
	sta show_buf
	rts

; Back to the game: black page 1, every HUD cell and the side strips to be redrawn.
a2_card_end
	jsr .clear
	sta $c054			; page 1
	lda #0
	sta show_buf
	lda #1
	sta draw_buf
	lda #HGR_FLIP
	sta a2_page
	rts

; init_hud: the pages may hold no HUD (the card cleared one), so draw every cell, and the side strips.
a2_hud_dirty
	lda #$ff
	ldx #HF_N-1
-	sta hud_last,x
	dex
	cpx #$ff
	bne -
!if HUD_FRAME_MS = 1 {
	ldx #HF_FMS_N-1
-	sta hud_fms_last,x
	dex
	bpl -
}
	lda #$ff			; unknown: a2_border redraws them
	sta bord_now
	rts

.clear
	lda #>HGR1
	sta .cl+2
	lda #0
	tay
.cl	sta $ff00,y
	iny
	bne .cl
	inc .cl+2
	ldx .cl+2
	cpx #(>HGR1) + $40
	bne .cl
	rts

; A = character, X = column 0..19, Y = row (8-line units; the glyph takes this row and the next).
bbc_stat_glyph
	stx sg_col2
	asl sg_col2			; two bytes a column
	sty sg_row
	jsr hud_src			; source -> hc_src
	lda hc_src+1
	sta .gs+1
	lda hc_src+2
	sta .gs+2
	ldy #0
.line
.gs	lda $ffff,y
	sty sg_l
	; seven dots -> fourteen
	sta sg_g
	asl sg_g
	lda #0
	sta sg_ab
	sta sg_ab+1
	ldx #7
.dot
	asl sg_ab
	rol sg_ab+1
	asl sg_ab
	rol sg_ab+1
	asl sg_g
	bcc +
	lda sg_ab
	ora #3
	sta sg_ab
+	dex
	bne .dot
	lda sg_ab			; dots 0-6, then 7-13
	asl
	lda sg_ab+1
	rol
	sta sg_ab+1
	lda sg_ab
	and #$7f
	sta sg_ab
	lda sgl_c			; 3 (the BBC's red): orange, the odd dot of each pair
	cmp #3
	bne +
	lda sg_ab
	and #$2a
	ora #$80
	sta sg_ab
	lda sg_ab+1
	and #$55
	ora #$80
	sta sg_ab+1
+
	lda sg_l			; two screen lines at this glyph line
	lsr
	lsr
	clc
	adc sg_row
	asl
	tax
	lda card_rows,x
	clc
	adc sg_col2
	sta .w1+1
	sta .w2+1
	lda sg_l
	and #3
	asl
	asl
	asl
	clc
	adc card_rows+1,x
	adc sg_page			; $20 on page 2 (the map card builds there)
	sta .w1+2
	adc #4
	sta .w2+2
	ldx #1
.wr	lda sg_ab,x
.w1	sta $ffff,x
.w2	sta $ffff,x
	dex
	bpl .wr
	ldy sg_l
	iny
	cpy #8
	beq +
	jmp .line
+	rts
