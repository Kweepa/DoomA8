; MODE 5 stroke (BBC). Same entry contract as a8line.asm: draw_line takes hires
; x 0..255 (halved here), y 0..191, caller-clipped; plot_pixel takes x 0..127 and
; clips. Lives in LO: every entry sets ACCCON X (CPU $3000-$7FFF = shadow, where
; both buffers live) and clears it on exit, so nothing here may read main RAM in
; $3000-$7FFF. Bodies keep colptr = character cell base, Y = row in cell.
!zone bbcline

line_tab_init
	rts

; x0,y0 (colour-clock x). Clips.
plot_pixel
	lda #ACC_DRAW
	sta ACCCON
	jsr .pp
	lda #ACC_PLAY
	sta ACCCON
	rts
.pp
	lda y0
	cmp #SCREEN_YMAX
	bcs .pp_rts
	lda x0
	cmp #SCREEN_XMAX/2
	bcs .pp_rts
	jsr bbc_addr
	lda x0
	and #3
	tax
	lda (colptr),y
	ora bbc_pair,x
	sta (colptr),y
.pp_rts
	rts

; Red (blood %10) pixel, forced (not EOR, so mirrored circle points can coincide).
; Same contract as plot_pixel: x0 0..127, y0 0..191 (caller clips).
plot_red
	lda #ACC_DRAW
	sta ACCCON
	jsr bbc_addr
	lda x0
	and #3
	tax
	lda (colptr),y
	and bbc_red_keep,x
	ora bbc_red,x
	sta (colptr),y
	lda #ACC_PLAY
	sta ACCCON
	rts
bbc_red
	!byte $80,$40,$20,$10
bbc_red_keep
	!byte $f7,$fb,$fd,$fe

; Ink (%11) for pixel 0..3 of a MODE 5 byte.
bbc_pair
	!byte $88,$44,$22,$11

; colptr = cell base of (x0>>2, y0>>3) in the draw buffer, Y = y0 & 7. Clobbers A, X.
; vp_row_* (set_draw_ptrs) already include the buffer and the 4-column left
; gutter. (x0 & $fc) * 2 = (x0 >> 2) * 8 <= 248: no carry into hi.
bbc_addr
	lda y0
	lsr
	lsr
	lsr
	tax
	lda x0
	and #$fc
	asl
	clc
	adc vp_row_lo,x
	sta colptr
	lda vp_row_hi,x
	adc #0
	sta colptr+1
	lda y0
	and #7
	tay
	rts

draw_line
	lda #ACC_DRAW
	sta ACCCON
	jsr .dl
	lda #ACC_PLAY
	sta ACCCON
	rts

.dl
	lsr x0
	lsr x1
	lda x0
	cmp x1
	bcc .ord
	beq .ord
	ldx x1
	sta x1
	stx x0
	lda y0
	ldx y1
	sta y1
	stx y0
.ord
	lda x1
	sec
	sbc x0
	sta dx
	lda y1
	sec
	sbc y0
	bcs .ydn
	eor #$ff
	clc
	adc #1
	ldx #$ff
	bne .yst
.ydn
	ldx #1
.yst
	sta dy
	stx sy
	lda dx
	bne .draw
	lda dy
	bne .vline
	jmp .pp
.vline
	jsr bbc_addr
	lda x0
	and #3
	tax
	lda bbc_pair,x
	sta err_l
	ldx dy
	inx
	lda sy
	bmi .vup
.vdn
	lda (colptr),y
	ora err_l
	sta (colptr),y
	dex
	beq .vdone
	sec
	jsr ey_dn
	jmp .vdn
.vup
	lda (colptr),y
	ora err_l
	sta (colptr),y
	dex
	beq .vdone
	sec
	jsr ey_up
	jmp .vup
.vdone
	rts
.draw
	jsr bbc_addr
	lda x0
	and #3
	tax
	lda dx
	cmp dy
	bcc .steep

	lda dx
	lsr
	sta err_l
	lda sy
	bmi .xu
	lda esdn_l,x
	sta .jd+1
	lda esdn_h,x
	sta .jd+2
	ldx dx
	inx
	sec
.jd	jmp esd0
.xu
	lda esup_l,x
	sta .ju+1
	lda esup_h,x
	sta .ju+2
	ldx dx
	inx
	sec
.ju	jmp esu0

.steep
	lda dy
	lsr
	sta err_l
	lda sy
	bmi .yu
	lda etdn_l,x
	sta .js+1
	lda etdn_h,x
	sta .js+2
	ldx dy
	inx
	sec
.js	jmp etd0
.yu
	lda etup_l,x
	sta .jt+1
	lda etup_h,x
	sta .jt+2
	ldx dy
	inx
	sec
.jt	jmp etu0

!source "bbc/_bbcline_bodies.asm"
