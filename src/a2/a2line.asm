; Apple II hi-res stroke. Same entry contract as bbcline.asm: draw_line takes hires
; x 0..191 (halved here), y 0..127, caller-clipped; plot_pixel takes x 0..95 and clips.
; plot_red is a forced orange pixel (x0 0..95, y0 0..127, caller clips).
; Needs a2layout.asm, ZP x0 y0 x1 y1 dx dy sy err_l colptr(2), and a2_page
; (0 = draw page 1, HGR_FLIP = draw page 2).
!zone a2line

line_tab_init
	rts

plot_pixel
	lda y0
	cmp #VP_LINES
	bcs .pp_rts
	lda x0
	cmp #VP_W
	bcs .pp_rts
.pp
	jsr a2_addr
	lda (colptr),y
	ora a2_ink0,x
	sta (colptr),y
	lda a2_ink1,x
	beq .pp_rts
	iny
	ora (colptr),y
	sta (colptr),y
.pp_rts
	rts

plot_red
	lda red_ok			; an orange room draws it white
	bne +
	jmp .pp
+	jsr a2_addr
	lda (colptr),y
	and a2_keep0,x
	ora a2_red0,x
	ora #$80			; orange needs the palette bit: in a green or violet room the byte turns
	sta (colptr),y
	cpx #3
	bne .pp_rts
	iny
	lda (colptr),y
	ora #$81
	sta (colptr),y
	rts

; Dot masks by phase (fat x mod 7). Red keeps only the dot on the odd screen column.
a2_ink0		!byte $03,$0c,$30,$40,$06,$18,$60
a2_ink1		!byte 0,0,0,$01,0,0,0
a2_red0		!byte $02,$08,$20,$00,$04,$10,$40
a2_keep0	!byte $fc,$f3,$cf,$bf,$f9,$e7,$9f

; colptr = first view byte of line y0 in the draw page, Y = byte column of fat x0,
; X = its phase. Clobbers A.
a2_addr
	ldx y0
	lda a2_row_lo,x
	sta colptr
	lda a2_row_hi,x
	eor a2_page
	sta colptr+1
	ldx x0
	ldy a2_xcol,x
	lda a2_xphase,x
	tax
	rts

draw_line
!ifdef A2_TICK {
	jsr tick_poll
}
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
	jsr a2_addr
	lda a2_ink1,x			; the straddling phase writes two bytes
	bne .vstr
	lda a2_ink0,x
	sta .vm0+1
	sta .vu0+1
	ldx dy
	inx
	lda sy
	bmi .vup
	sec
.vdn
	lda (colptr),y
.vm0	ora #0
	sta (colptr),y
	dex
	beq .vdone
	jsr ey_dn
	jmp .vdn
.vup
	sec
.vul
	lda (colptr),y
.vu0	ora #0
	sta (colptr),y
	dex
	beq .vdone
	jsr ey_up
	jmp .vul
.vdone
	rts
; Straddling column: the shallow/steep bodies already handle it.
.vstr
	ldx dy
	inx
	lda #0
	sta dx
	lda dy
	lsr
	sta err_l
	lda sy
	bmi .vsu
	sec
	jmp etd3
.vsu
	sec
	jmp etu3
.draw
	jsr a2_addr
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

!source "a2/_a2line_bodies.asm"

; Line start tables (page 1 addresses of view byte 0).
!set .l = 0
a2_row_lo
!for .l, 0, VP_LINES-1 {
	!byte <(HGR1 + (.l AND 7)*$400 + ((.l >> 3) AND 7)*$80 + (.l >> 6)*$28 + VP_COL)
}
a2_row_hi
!for .l, 0, VP_LINES-1 {
	!byte >(HGR1 + (.l AND 7)*$400 + ((.l >> 3) AND 7)*$80 + (.l >> 6)*$28 + VP_COL)
}
; Fat x -> byte column in the view and phase.
a2_xcol
!for .l, 0, VP_W-1 { !byte (.l*2) DIV 7 }
a2_xphase
!for .l, 0, VP_W-1 { !byte .l % 7 }
