; The HUD face's eyes, A8 / C64 (hud.asm face_init). Once per game frame: after a random wait look left,
; centre or right, odds 1:2:1. Counted in video frames, so frame rate does not change it.
face_tick
	lda frame_flag
	sec
	sbc face_due
	bmi +
	jsr rnd8
	asl
	rol
	rol
	and #3				; rnd8 >> 6: 3 -> centre
	tay
	cpy #3
	bne .look
	ldy #1
.look					; Y = 0 left, 1 centre, 2 right: that eye row
	tya
	asl
	asl
	clc
	adc #FACE_CH + 7
	ldx #3
-	sta FACE_SCR + 40,x
	sec
	sbc #1
	dex
	bpl -
	jsr rnd8			; wait 13 + rnd8 * 3 / 16 frames
	lsr
	lsr
	lsr
	sta face_due
	lsr
	adc face_due
	adc #13
	adc frame_flag
	sta face_due
+	rts

face_due	!byte 0
