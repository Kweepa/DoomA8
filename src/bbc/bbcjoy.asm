; Analogue joystick (port: ch 0 X, ch 1 Y, PB4 fire, PB5 second fire = strafe)
; and AMX mouse (user port; X turns, left button fires). Main segment; called
; from the LO IRQ (ACC_PLAY, main visible). Feeds the same accumulators as the
; keyboard: in_fwd + Y (irq_add_ms), in_fire, mouse_turn (read_input).
!zone bbcjoy

joy_ax		!byte $80, $80			; ADC high byte, ch 0 (X) / ch 1 (Y)
amx_f		!byte 0				; UV_IFR at the last AMX read
amx_pb		!byte $ff			; UV_ORB at the last AMX read

; a8_nmi_on (after init_irq and mos_leave): start the ADC, and with the mouse
; on take CB1 / CB2 edges. PCR CB = 0: both falling edge, cleared by an ORB read.
bbc_input_on
	lda #0
	sta ADC_ST				; ch 0, 8-bit
	lda mouse_en
	beq .rts
	lda #0
	sta UV_DDRB				; port B all inputs
	lda UV_PCR
	and #$0f
	sta UV_PCR
	lda #$18
	sta UV_IFR
	lda #$98
	sta UV_IER
.rts	rts

; AMX: one X step per CB1 edge, direction PB0 (1 = right: yaw +). Y (CB2) is
; only acknowledged. From the IRQ (CB1 / CB2) and from bbc_joy (buttons).
bbc_amx
	lda UV_IFR
	sta amx_f
	lda UV_ORB				; clears CB1 / CB2
	sta amx_pb
	lda #$18
	sta UV_IFR
	lda amx_f
	and #$10
	beq .ar
	lda amx_pb
	lsr
	bcc .al
	inc mouse_turn
	bne .ar
	inc mouse_turn_h
.ar	rts
.al	lda mouse_turn
	bne +
	dec mouse_turn_h
+	dec mouse_turn
	rts

; Vsync. One 8-bit conversion per frame, X and Y alternating (25 Hz each).
; Stick read only with joy_en (menu Options). Left/right turn, or strafe with
; fire 2 held or the mouse on (a8_stick).
bbc_joy
	lda ADC_ST
	bmi .busy
	and #3
	tax
	lda ADC_HI
	cpx #2
	bcs +					; a MOS channel left running: drop it
	sta joy_ax,x
+	txa
	and #1
	eor #1
	sta ADC_ST
.busy
	lda mouse_en
	beq .stick
	jsr bbc_amx
	lda amx_pb
	and #$20				; left button
	bne .stick
	lda #1
	sta in_fire
.stick
	lda joy_en
	beq .jr
	lda SV_ORB
	and #$10
	bne .nf
	lda #1
	sta in_fire
.nf
	lda joy_ax+1
	cmp #JOY_HI
	bcc .nu
	ldy #0
	jsr irq_add_ms
.nu	lda joy_ax+1
	cmp #JOY_LO
	bcs .nd
	ldy #2
	jsr irq_add_ms
.nd	ldy #4					; strafe L
	lda SV_ORB
	and #$20
	beq +
	lda mouse_en
	bne +
	ldy #8					; turn L
+	lda joy_ax
	cmp #JOY_HI
	bcc +
	jsr irq_add_ms				; keeps Y
+	lda joy_ax
	cmp #JOY_LO
	bcs .jr
	iny
	iny
	jmp irq_add_ms
.jr	rts
