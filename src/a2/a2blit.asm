; Apple IIe body of a8stamp.asm blit_scan (sourced in place; main memory).
; One rect row: stamp_w bytes from src_ptr to A8 byte column stamp_xb (4 fat pixels),
; line stamp_y of the draw page. The rects are converted by tools/build_a2.py to one
; ink mask per source byte (bit p = fat pixel p). Four fat pixels are 8 dots, so each
; source byte moves on one hi-res byte and one dot.
; stamp_red 0: ink lights both dots of the pixel (gun outlines and flashes alike, as the
; BBC draws the gun in the room ink). 1: only the dot on the odd screen column (orange).
	jsr tick_poll
	ldy stamp_y
	lda a2_row_lo,y
	sta dst_ptr
	lda a2_row_hi,y
	eor a2_page
	sta dst_ptr+1
	lda stamp_xb
	ldx #0
-	cmp #7
	bcc +
	sbc #7
	inx
	bne -
+	asl				; shift (dots) * 16
	asl
	asl
	asl
	sta .shift
	txa
	clc
	adc stamp_xb
	sta .col			; hi-res byte within the view
	ldy #0
	sty .i
.loop
	ldy .i
	lda (src_ptr),y
	beq .next
	ora .shift
	tax
	ldy .col
	lda stamp_red
	and red_ok			; 0 in an orange room: white
	bne .red
	lda (dst_ptr),y
	ora a2_blit_lo,x
	sta (dst_ptr),y
	iny
	lda (dst_ptr),y
	ora a2_blit_hi,x
	sta (dst_ptr),y
	jmp .next
.red
	tya				; the view starts on an even column
	and #1
	beq +
	lda #$55 XOR $2a
+	eor #$2a			; dots on odd screen columns in this byte
	sta .odd
	lda a2_blit_lo,x
	jsr .redbyte
	iny
	lda .odd
	eor #$7f
	sta .odd
	lda a2_blit_hi,x
	jsr .redbyte
.next
	inc .col
	lda .shift
	clc
	adc #16
	cmp #7*16
	bcc +
	lda #0
	inc .col
+	sta .shift
	inc .i
	lda .i
	cmp stamp_w
	bne .loop
	rts

; A = pixel dots in byte Y.
.redbyte
	sta .mask
	beq .rb_rts
	and .odd
	sta .set
	lda .mask
	eor #$ff
	and (dst_ptr),y
	ora .set
	ora #$80			; the palette bit, for orange (see plot_red)
	sta (dst_ptr),y
.rb_rts	rts

.shift		!byte 0
.col		!byte 0
.i		!byte 0
.odd		!byte 0
.mask		!byte 0
.set		!byte 0

; Dots of ink mask n at shift s, index s*16+n: two dots a pixel, 7 dots a byte.
a2_blit_lo
	!for s, 0, 6 {
		!for n, 0, 15 {
			!byte ((((n AND 1)*3 + (n AND 2)*6 + (n AND 4)*12 + (n AND 8)*24) << s) AND $7f)
		}
	}
a2_blit_hi
	!for s, 0, 6 {
		!for n, 0, 15 {
			!byte (((((n AND 1)*3 + (n AND 2)*6 + (n AND 4)*12 + (n AND 8)*24) << s) >> 7) AND $7f)
		}
	}
