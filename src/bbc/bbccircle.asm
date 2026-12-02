; Red circle for fireballs / rockets and the map splats (BBC). Lives in HAZEL: only called from
; game code, never while the MOS owns the machine.
!zone bbccircle
; Midpoint circle of radius gdo_r (>=1) round (gdo_cx, gdo_cy) in centred space, plotted red
; (plot_red). Hires coordinates: screen x = cx + SCREEN_CX (0..255), y = SCREEN_CY - cy (0..191);
; plot_red takes x >> 1. Off-screen points are skipped. Mirror points may coincide (forced
; pixel, not EOR).
rkt_circle_sc
	lda gdo_r
	bne +
	lda #1
+	sta gc_ix
	lda #0
	sta gc_iy
	sec
	lda #1
	sbc gc_ix
	sta gc_dl
	lda #0
	sbc #0
	sta gc_dh
.gc_loop
	lda gc_ix
	cmp gc_iy
	bcc .gc_done
	lda gc_ix
	ldx gc_iy
	jsr .gc_pt4
	lda gc_iy
	ldx gc_ix
	jsr .gc_pt4
	inc gc_iy
	lda gc_dh
	bmi .gc_in
	dec gc_ix
	sec				; t = iy - ix (16-bit signed); d += 2t + 1
	lda gc_iy
	sbc gc_ix
	sta gc_tl
	lda #0
	sbc #0
	sta gc_th
	jmp .gc_add
.gc_in
	lda gc_iy			; d += 2y + 1
	sta gc_tl
	lda #0
	sta gc_th
.gc_add
	asl gc_tl
	rol gc_th
	sec
	lda gc_dl
	adc gc_tl
	sta gc_dl
	lda gc_dh
	adc gc_th
	sta gc_dh
	jmp .gc_loop
.gc_done
	rts

; A = dx, X = dy (0..255). Plots (cx+-dx, cy+-dy).
.gc_pt4
	sta gc_dx
	stx gc_dy
	clc
	lda gc_cx
	adc gc_dx
	sta gc_xal
	lda gc_cxh
	adc #0
	sta gc_xah
	sec
	lda gc_cx
	sbc gc_dx
	sta gc_xbl
	lda gc_cxh
	sbc #0
	sta gc_xbh
	clc
	lda gc_cy
	adc gc_dy
	sta gc_yal
	lda gc_cyh
	adc #0
	sta gc_yah
	sec
	lda gc_cy
	sbc gc_dy
	sta gc_ybl
	lda gc_cyh
	sbc #0
	sta gc_ybh
	lda gc_yal
	ldx gc_yah
	jsr .gc_row
	bcs +
	lda gc_xal
	ldx gc_xah
	jsr .gc_col
	lda gc_xbl
	ldx gc_xbh
	jsr .gc_col
+	lda gc_ybl
	ldx gc_ybh
	jsr .gc_row
	bcs .gc_rts
	lda gc_xal
	ldx gc_xah
	jsr .gc_col
	lda gc_xbl
	ldx gc_xbh
.gc_col
	cpx #0
	bne .gc_rts			; hi 0 is inside the 256-wide window
	lsr
	sta x0
	jmp plot_red
; C=1 if y (A lo, X hi) is off-screen; else y0 set.
.gc_row
	cpx #0
	bne .gc_off
	cmp #SCREEN_YMAX
	bcs .gc_off
	sta y0
	clc
	rts
.gc_off
	sec
.gc_rts
	rts

