; Frame clear: paper over the 28 x 128 byte view of the draw page. One pass per byte
; column, 128 absolute stores each; the paper byte alternates with column parity.
; The paper is one of five colours by the room's hue (apply_room_palette, a2stubs.asm); the odd column's
; byte and the XOR to the even one are in pap_odd / pap_xor. While the hurt flash runs the paper is
; orange (blue in an orange room).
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
	eor clear_xor
	dex
	bmi .done
	jmp .col
.done
	rts
}

clear_paper	!byte 0
clear_xor	!byte 0
pap_odd		!byte PAPER_ODD		; the room's paper, as the table below
pap_xor		!byte $7f
fl_odd		!byte $d5
fl_xor		!byte $7f
red_ok		!byte $ff		; 0 in an orange room: orange things are drawn white there

; Paper by kind. Bit 7 set: dots on even screen columns are blue, odd orange; clear: violet, green.
; The odd column's byte, and its XOR to the even column's.
PK_BLUE		= 0
PK_ORANGE	= 1
PK_VIOLET	= 2
PK_GREEN	= 3
PK_BLACK	= 4
paper_odd	!byte $aa, $d5, $2a, $55, $80
paper_xor	!byte $7f, $7f, $7f, $7f, $00
; A8 hue nibble of room_bg (the editor's colour) -> kind: grey black, yellow to red orange,
; magenta and purple violet, greens green, the rest blue.
hue_paper	!byte PK_BLACK, PK_ORANGE, PK_ORANGE, PK_ORANGE, PK_ORANGE, PK_VIOLET, PK_VIOLET, PK_VIOLET
		!byte PK_BLUE, PK_BLUE, PK_BLUE, PK_BLUE, PK_GREEN, PK_GREEN, PK_GREEN, PK_GREEN

clear_draw
	lda pap_odd
	ldx pap_xor
	ldy hurt_flash_l
	bne +
	ldy hurt_flash_h
	beq ++
+	lda fl_odd
	ldx fl_xor
++	sta clear_paper
	stx clear_xor
	lda a2_page
	beq .c1
	jmp .c2
.c1
	+a2_clear_page HGR1
.c2
	+a2_clear_page HGR2
