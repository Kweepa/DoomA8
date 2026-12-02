; Screen-writing leaves besides the line drawer (LO; ACCCON X set only in here).
!zone bbcleaves

; Paper over the 24x32 viewport cells of the draw buffer. One viewport character
; row is 256 contiguous bytes (X starts at 0 and wraps); 24 absolute stores per X step.
clear_draw
	lda #ACC_DRAW
	sta ACCCON
	lda #PAPER_FILL
	ldx draw_buf
	bne .cb
	ldx #<VP_BYTES
.ca	dex
	!for r, 0, VP_ROWS-1 { sta VP_A + r*ROWB, x }
	cpx #0
	bne .ca
	beq .cdone
.cb	ldx #<VP_BYTES
.cbl	dex
	!for r, 0, VP_ROWS-1 { sta VP_B + r*ROWB, x }
	cpx #0
	bne .cbl
.cdone
	lda #ACC_PLAY
	sta ACCCON
	rts

; Zero both buffers (HUD, gutters, viewport). init_vic, IRQs off.
clear_buffers
	lda #ACC_DRAW
	sta ACCCON
	lda #<BUF_A
	sta dst_ptr
	lda #>BUF_A
	sta dst_ptr+1
	ldx #>(BUF_END-BUF_A+255)
	lda #0
	tay
-	sta (dst_ptr),y
	iny
	bne -
	inc dst_ptr+1
	dex
	bne -
	lda #ACC_PLAY
	sta ACCCON
	rts
