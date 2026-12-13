; Mid-split delay: one body, assembled into GAME (c64irq.asm) and MENU (rbcal.asm),
; so the calibrator times the exact bytes and cycle counts the handler runs.
RB_DELAY_LEN	= 13

!macro rb_delay_body {
	!if (* & $ff) > ($100 - RB_DELAY_LEN) {
		!align $ff, 0, $ea
	}
rb_delay
	ldx rb_n_lo
	ldy rb_n_hi
-	dex
	bne -
	dey
	bne -
	rts
rb_delay_end
	!if rb_delay_end - rb_delay != RB_DELAY_LEN {
		!error "rb_delay length changed; update RB_DELAY_LEN"
	}
	!if (rb_delay >> 8) != ((rb_delay_end - 1) >> 8) {
		!error "rb_delay straddles a page"
	}
}
