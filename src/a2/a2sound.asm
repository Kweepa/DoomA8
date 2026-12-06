; Speaker output for playsound.asm, in place of bbcsound.asm. Main memory.
; The speaker needs the CPU, and a burst per tick only sounds like the 60 Hz tick, so an
; effect is not stepped over time: a2_play plays the whole of it in one run, SPK_STEP units
; a data byte, and the game stands still meanwhile (about 5 ms a byte, 15 to 250 ms an
; effect). It does not poll the time base: the stop is not game time (at most one tick is
; counted for it), and no held input builds up. apply_show calls it once a frame. Only the highest-priority effect queued since
; the last call is played. No volume; effects_vol = 0 (menu: Sound Off) mutes. The explosion, switch, door-open and pickup sounds
; are worth a longer stop: each byte is played SPK_LONG times, about the other ports' 17 ms tick.
; A data byte is a POKEY AUDF: f = 63921 / (2 * (AUDF + 1)), so on this machine half a
; period is 16 * (AUDF + 1) cycles. 0 = a silent step.
!zone a2sound

SPEAKER		= $c030
SPK_STEP	= 255				; one data byte, units of 16 cycles (at least 4 ms)
SPK_LONG	= 3
DEATH_TICKS	= 60				; PL_DEATH_WAIT_MS

spk_on		!byte 0				; 1 once the mixer is initialised
spk_per		!byte 0				; half period, units
spk_left	!byte 0
spk_i		!byte 0
spk_n		!byte 0
spk_t0		!byte 0
spk_rep		!byte 0				; times each byte of this effect is played
spk_k		!byte 0

; play_sound_init calls these two, in this order. playsound's per-tick tone writes are
; not used (update_sfx is never called).
a8_pokey_play
	lda #1
	sta spk_on
bbc_sfx_silence
bbc_sfx_write_tone
bbc_sfx_gate_off
.none	rts

; Play what play_sound queued. Clobbers A, X, Y.
a2_play
	lda spk_on
	beq .none
	lda sfx_q_len
	beq .none
	jsr flush_sfx			; commits into the three channels by priority
	ldx #2
	ldy #$ff
-	lda sfx_index,x
	bmi ++
	cpy #$ff
	beq +
	lda sfx_priority,x
	cmp sfx_priority,y
	bcc ++
+	txa
	tay
++	dex
	bpl -
	cpy #$ff
	beq .rts			; nothing bound
	lda sfx_ptr_l,y
	sta sfx_zp_l
	lda sfx_ptr_h,y
	sta sfx_zp_h
	lda sfx_max,y
	sta spk_n
	lda sfx_index,y			; sound id
	ldx #SPK_LONG
	cmp #SOUND_RXPLOD
	beq +
	cmp #SOUND_SWTCHN
	beq +
	cmp #SOUND_DOROPN
	beq +
	cmp #SOUND_ITEMUP
	beq +
	cmp #SOUND_WPNUP
	beq +
	ldx #1
+	stx spk_rep
	ldx #2				; all channels idle again
-	lda #$ff
	sta sfx_index,x
	lda #0
	sta sfx_priority,x
	dex
	bpl -
	sta spk_i
	lda effects_vol
	beq .rts
.step
	ldy spk_i
	cpy spk_n
	bcs .done
	lda spk_rep
	sta spk_k
.again
	ldy spk_i
	lda (sfx_zp_l),y
	jsr spk_step
	dec spk_k
	bne .again
	inc spk_i
	bne .step
.done
.rts	rts

; A = AUDF: toggle at its pitch for SPK_STEP units (at least once).
spk_step
	cmp #0
	beq .quiet
	clc
	adc #1
	sta spk_per
	lda #SPK_STEP
	sta spk_left
-	bit SPEAKER
	ldy spk_per
	jsr spk_delay
	lda spk_left
	sec
	sbc spk_per
	sta spk_left
	bcs -
	rts
.quiet
	ldy #SPK_STEP
; Y units of 16 cycles.
spk_delay
	nop
	nop
	nop
	nop
	jmp +
+	dey
	bne spk_delay
	rts

; Player died (loader.asm death_restart): play the scream, then hold for a second.
a2_death_wait
	ldx #1				; orange strips: no frame is drawn to flash
	jsr a2_strips
	jsr a2_play
	lda vbi_count_l
	sta spk_t0
-	jsr tick_poll
	lda vbi_count_l
	sec
	sbc spk_t0
	cmp #DEATH_TICKS
	bcc -
	rts

; Once per tick: the rumbles, which have no data to play through.
a2_sound
	lda spk_on
	beq .quiet_rts
	lda effects_vol
	beq .quiet_rts
	; fall through

; Chainsaw while equipped, else the elevator while it moves: a few clicks at random spacing.
	lda cur_weapon
	cmp #WPN_SAW
	bne .elev
	lda key_fire
	bne .revving
	lda vbi_count_l
	and #2				; idle: two ticks on, two off
	bne .quiet_rts
	ldx #2
	bne spk_clicks			; always
.revving
	ldx #6
	bne spk_clicks			; always
.elev
	lda elev_noise_n
	beq .quiet_rts
	ldx #3
	; fall through

; X = clicks. Spacing from the saw's LFSR (saw_rng: used by sound only).
spk_clicks
	lda saw_rng
	bne +
	lda #$7b
+	asl
	bcc +
	eor #$1d
+	sta saw_rng
	and #$3f
	tay
	iny
	jsr spk_delay
	bit SPEAKER
	dex
	bne spk_clicks
.quiet_rts
	rts
