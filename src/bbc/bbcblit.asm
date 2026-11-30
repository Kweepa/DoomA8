; BBC body of a8stamp.asm blit_scan (sourced in place; a8stamp.asm sits in LO).
; One rect row: stamp_w bytes from src_ptr to byte column stamp_xb, row stamp_y of
; the draw buffer. MODE 5 cells: next byte column is +8, row in cell is +y&7.
; Ops: ORA (ink), red = (dst|src) ^ (src & lo bits) as A8 (MODE 5 lo bits $0F,
; A8 mode E $55). Gun body (stamp_and): A8 ANDs the inverted body so the gun is
; %00 (COLBK black). BBC draws it in the room ink instead (Steve, 2026-11-30):
; dst | ~src sets the gun pixels to %11 and leaves the rest.
	lda stamp_y
	lsr
	lsr
	lsr
	tax
	lda stamp_xb
	asl
	asl
	asl
	clc
	adc vp_row_lo,x
	sta dst_ptr
	lda vp_row_hi,x
	adc #0
	sta dst_ptr+1
	lda stamp_y
	and #7
	clc
	adc dst_ptr
	sta dst_ptr
	bcc +
	inc dst_ptr+1
+	lda src_ptr
	sta .bo+1
	sta .ba+1
	sta .br+1
	lda src_ptr+1
	sta .bo+2
	sta .ba+2
	sta .br+2
	lda #ACC_DRAW
	sta ACCCON
	ldx #0
	ldy #0
	lda stamp_and
	bne .band
	lda stamp_red
	bne .bred
.bora
	lda (dst_ptr),y
.bo	ora $ffff,x
	sta (dst_ptr),y
	tya
	clc
	adc #8
	tay
	inx
	cpx stamp_w
	bne .bora
	beq .bdone
.band
.ba	lda $ffff,x
	eor #$ff
	ora (dst_ptr),y
	sta (dst_ptr),y
	tya
	clc
	adc #8
	tay
	inx
	cpx stamp_w
	bne .band
	beq .bdone
.bred
.br	lda $ffff,x
	sta stamp_tmp
	and #$0f
	sta .blo
	lda (dst_ptr),y
	ora stamp_tmp
	eor .blo
	sta (dst_ptr),y
	tya
	clc
	adc #8
	tay
	inx
	cpx stamp_w
	bne .bred
.bdone
	lda #ACC_PLAY
	sta ACCCON
	rts
.blo	!byte 0
