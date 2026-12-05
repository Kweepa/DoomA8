; Frame clear: paper over the 28 x 128 byte view of the draw page. One pass per byte
; column, 128 absolute stores each; the paper byte alternates with column parity.
; While the hurt flash runs the two bytes swap places, which turns the paper orange.
!zone a2leaves

!macro a2_clear_page .base {
	ldx #VP_BYTES-1
	lda clear_paper			; column 27 is odd
.col
	!for .l, 0, VP_LINES-1 {
		sta .base + (.l AND 7)*$400 + ((.l >> 3) AND 7)*$80 + (.l >> 6)*$28 + VP_COL, x
	}
!ifdef A2_TICK {
	jsr tick_poll
}
	eor #PAPER_ODD XOR PAPER_EVEN
	dex
	bmi .done
	jmp .col
.done
	rts
}

clear_paper	!byte 0

clear_draw
	lda #PAPER_ODD
	ldx hurt_flash_l
	bne +
	ldx hurt_flash_h
	beq ++
+	lda #PAPER_EVEN
++	sta clear_paper
	lda a2_page
	beq .c1
	jmp .c2
.c1
	+a2_clear_page HGR1
.c2
	+a2_clear_page HGR2
