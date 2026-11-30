; HUD flush (BBC): hud.asm keeps writing the A8 40x7 text matrix at HUD_SCR; this
; renders changed cells as MODE 4 glyphs into BOTH buffers (the HUD is single-
; buffered on the A8 too). Matrix rows 0-5 map to buffer rows 0,1,3,4,5,7; row 6
; (seam) is never drawn, so the split rows stay blank. Leaf: lives in LO.
!zone bbchud

HUD_FLUSH_N	= 6*40
hud_buf_row	!byte 0, 1, 3, 4, 5, 7
hud_last	!fill HUD_FLUSH_N, 0
hf_row		!byte 0
hf_col		!byte 0
hf_x		!byte 0
hf_gl		!word 0
hf_dst		!word 0
glyph_blank	!fill 8, 0
bbc_font	!binary "bbcfont.bin"		; ASCII 32..127, 8 bytes each (build_bbc.py)

; Force a full redraw (buffers were cleared).
hud_invalidate
	lda #$ff
	ldx #HUD_FLUSH_N-1
-	sta hud_last,x
	dex
	cpx #$ff
	bne -
	rts

hud_flush
	ldx #0
	stx hf_row
	stx hf_col
.l	lda HUD_SCR,x
	cmp hud_last,x
	beq .n
	sta hud_last,x
	jsr hud_glyph
.n	inc hf_col
	lda hf_col
	cmp #40
	bne +
	lda #0
	sta hf_col
	inc hf_row
+	inx
	cpx #HUD_FLUSH_N
	bne .l
	rts

; A = character at (hf_row, hf_col). Preserves X.
hud_glyph
	stx hf_x
	sec
	sbc #32
	bcc .blank
	cmp #96
	bcs .blank
	ldy #0
	sty hf_gl+1
	asl
	rol hf_gl+1
	asl
	rol hf_gl+1
	asl
	rol hf_gl+1
	clc
	adc #<bbc_font
	sta .gs+1
	lda hf_gl+1
	adc #>bbc_font
	sta .gs+2
	jmp .dst
.blank
	lda #<glyph_blank
	sta .gs+1
	lda #>glyph_blank
	sta .gs+2
.dst
	; hf_dst = BUF_A + row*320 + col*8
	ldx hf_row
	ldy hud_buf_row,x
	lda #0
	sta hf_dst+1
	lda hf_col
	asl
	asl
	rol hf_dst+1
	asl
	rol hf_dst+1
	clc
	adc row320_lo,y
	sta .da+1
	lda hf_dst+1
	adc row320_hi,y
	sta .da+2
	clc
	lda .da+1
	adc #<(BUF_B-BUF_A)
	sta .db+1
	lda .da+2
	adc #>(BUF_B-BUF_A)
	sta .db+2
	lda #ACC_DRAW
	sta ACCCON
	ldy #7
.gl
.gs	lda $ffff,y
.da	sta $ffff,y
.db	sta $ffff,y
	dey
	bpl .gl
	lda #ACC_PLAY
	sta ACCCON
	ldx hf_x
	rts

row320_lo	!for r, 0, HUD_ROWS-1 { !byte <(BUF_A + r*ROWB) }
row320_hi	!for r, 0, HUD_ROWS-1 { !byte >(BUF_A + r*ROWB) }
