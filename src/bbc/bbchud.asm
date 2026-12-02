; HUD flush (BBC): hud.asm keeps writing the A8 40x7 text matrix at HUD_SCR; this
; renders changed cells as MODE 4 glyphs into BOTH buffers (the HUD is single-
; buffered on the A8 too). GBC-style layout below the viewport (bbclayout.asm):
; matrix row 5 (message) -> HUD_MSG_ROW, rows 2-4 (ammo / health / armour / keys)
; -> the three stat rows. Title and map name (rows 0-1) are not shown, except the
; frame-ms digits (row 0, cols 0-3) on the last stat row, left of the ammo icon.
; Row 6 (seam) is never drawn, so the split rows stay blank. Leaf: lives in LO.
!zone bbchud

HUD_FLUSH_N	= 6*40
HUD_FMS_COLS	= 4			; row 0 cells drawn (frame ms)
hud_buf_row	!byte HUD_STAT_ROW+2, $ff, HUD_STAT_ROW, HUD_STAT_ROW+1, HUD_STAT_ROW+2, HUD_MSG_ROW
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
.l	ldy hf_row
	lda hud_buf_row,y
	cmp #$ff
	beq .n				; row not shown
	cpy #0
	bne +
	lda hf_col
	cmp #HUD_FMS_COLS
	bcs .n
+	lda HUD_SCR,x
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
	adc row320_lo-HUD_MSG_ROW,y
	sta .da+1
	lda hf_dst+1
	adc row320_hi-HUD_MSG_ROW,y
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

; Buffer A rows HUD_MSG_ROW..BUF_ROWS-1 (the only rows hud_buf_row names).
row320_lo	!for r, HUD_MSG_ROW, BUF_ROWS-1 { !byte <(BUF_A + r*ROWB) }
row320_hi	!for r, HUD_MSG_ROW, BUF_ROWS-1 { !byte >(BUF_A + r*ROWB) }

; Stats / map card text on the all-MODE 5 screen (20 columns x 25 rows), double height: a glyph fills
; character rows Y and Y+1. A = char (printable ASCII), X = column 0..19, Y = row 0..23, sgl_c = ink
; (1 white, 3 red, 2 hi plane only), sgl_bl/bh = buffer base. Uses ZP init_ptr / dst_ptr (modal screens).
bbc_stat_glyph
	stx sgl_x
	sty sgl_y
	sec
	sbc #32
	ldy #0
	sty sgl_h
	asl
	rol sgl_h
	asl
	rol sgl_h
	asl
	rol sgl_h
	clc
	adc #<bbc_font
	sta .sgl_s+1
	lda sgl_h
	adc #>bbc_font
	sta .sgl_s+2
	; init_ptr = base + row * 320 + col * 16, dst_ptr = init_ptr + 8
	lda sgl_y
	asl
	asl
	clc
	adc sgl_y			; row * 5 (<= 120)
	sta sgl_t
	lsr
	lsr
	sta init_ptr+1
	lda sgl_t
	asl
	asl
	asl
	asl
	asl
	asl
	sta init_ptr
	lda sgl_x
	lsr
	lsr
	lsr
	lsr
	sta sgl_h
	lda sgl_x
	asl
	asl
	asl
	asl
	clc
	adc init_ptr
	sta init_ptr
	lda init_ptr+1
	adc sgl_h
	sta init_ptr+1
	clc
	lda init_ptr
	adc sgl_bl
	sta init_ptr
	lda init_ptr+1
	adc sgl_bh
	sta init_ptr+1
	clc
	lda init_ptr
	adc #8
	sta dst_ptr
	lda init_ptr+1
	adc #0
	sta dst_ptr+1
	lda #ACC_DRAW
	sta ACCCON
	lda #0
	sta sgl_g
.sgl_l
	ldy sgl_g
.sgl_s	lda $ffff,y
	sta sgl_t
	lsr
	lsr
	lsr
	lsr
	jsr .sgl_ex
	pha				; left cell byte
	lda sgl_t
	and #15
	jsr .sgl_ex
	sta sgl_t			; right cell byte
	lda sgl_g
	and #3
	asl
	tay
	lda sgl_t
	sta (dst_ptr),y
	iny
	sta (dst_ptr),y
	pla
	sta (init_ptr),y
	dey
	sta (init_ptr),y
	lda sgl_g
	cmp #3
	bne .sgl_n3
	clc				; second character row
	lda init_ptr
	adc #<320
	sta init_ptr
	lda init_ptr+1
	adc #>320
	sta init_ptr+1
	clc
	lda dst_ptr
	adc #<320
	sta dst_ptr
	lda dst_ptr+1
	adc #>320
	sta dst_ptr+1
.sgl_n3
	inc sgl_g
	lda sgl_g
	cmp #8
	bcc .sgl_l
	lda #ACC_PLAY
	sta ACCCON
	rts
; A = 4-pixel mask -> MODE 5 byte for ink sgl_c (bit 0: low plane, bit 1: high plane).
.sgl_ex
	sta sgl_n
	ldx sgl_c
	and sgl_m1,x
	sta sgl_o
	lda sgl_n
	asl
	asl
	asl
	asl
	and sgl_m2,x
	ora sgl_o
	rts
sgl_m1	!byte 0, $0f, 0, $0f
sgl_m2	!byte 0, 0, $f0, $f0
