; SN76489 output for playsound.asm (BBC). playsound keeps the A8 queue / priority /
; per-tick step; these replace the POKEY writes. All callers run in the vsync IRQ
; or with IRQs off (play_sound_init), so port A is never shared with a key scan
; in progress. Lives in LO.
;   tone 0 = player, tone 1 = enemy, tone 2 = world (A8 POKEY 1-3)
;   noise  = chainsaw while equipped, else elevator rumble when the world channel
;            is idle (a8irq.asm a8_saw / a8_noise fold order)
!zone bbcsound

!source "sn_tab.asm"			; sn_lo / sn_hi: N for each A8 AUDF (build_bbc.py)

SN_NOISE_WHITE	= $04
SAW_RNG_TAP_BBC	= $1d			; a8irq.asm SAW_RNG_TAP

sn_noise_ctl	!byte $ff		; last noise control written ($ff = none)

; A = byte. Clobbers A. ~8 us write strobe on the addressable latch.
sn_write
	pha
	lda #$ff
	sta SV_DDRA
	pla
	sta SV_ORA_NH
	lda #$00			; latch 0 (sound write enable) low
	sta SV_ORB
	nop
	nop
	nop
	nop
	nop
	nop
	lda #$08			; latch 0 high
	sta SV_ORB
	lda #$7f			; back to the keyboard scan direction
	sta SV_DDRA
	rts

; sfx_ch * $20
ch_bits	!byte $00, $20, $40

; A = channel 0..2 -> volume register silent.
sn_mute_ch
	tax
	lda ch_bits,x
	ora #$9f
	jmp sn_write

bbc_sfx_write_tone
	ldx sfx_id
	beq bbc_sfx_gate_off
	ldy sfx_ch
	lda sn_lo,x
	ora ch_bits,y
	ora #$80
	jsr sn_write
	ldx sfx_id
	lda sn_hi,x
	jsr sn_write
	ldy sfx_ch
	lda effects_vol
	and #$0f
	eor #$0f			; attenuation
	ora ch_bits,y
	ora #$90
	jmp sn_write

bbc_sfx_gate_off
	lda sfx_ch
	jmp sn_mute_ch

bbc_sfx_silence
	lda #$9f
	jsr sn_write
	lda #$bf
	jsr sn_write
	lda #$df
	jsr sn_write
	lda #$ff
	jsr sn_write
	lda #$ff
	sta sn_noise_ctl
	rts

; A = control (rate | white), X = attenuation 0..15.
sn_noise
	cmp sn_noise_ctl
	beq +
	sta sn_noise_ctl
	ora #$e0
	jsr sn_write
+	txa
	ora #$f0
	jmp sn_write

sn_noise_off
	ldx #$0f
	lda sn_noise_ctl
	cmp #$ff
	bne +
	lda #SN_NOISE_WHITE+2
+	jmp sn_noise

; Once per vsync, after update_sfx. Saw first (owns the noise channel while
; equipped), then elevator when the world one-shot channel is idle.
bbc_noise
	lda cur_weapon
	cmp #WPN_SAW
	bne .elev
	lda effects_vol
	and #$0f
	beq sn_noise_off
	lda key_fire
	beq .idle
	lda saw_bite
	bne .bite
	lda vbi_count_l			; already incremented this vsync
	sec
	sbc #1
	and #1				; 01010101
	beq sn_noise_off
	lda effects_vol
	and #$0f
	lsr
	lsr				; vol >> 2
	eor #$0f
	tax
	lda #SN_NOISE_WHITE+1
	jmp sn_noise
.idle
	lda vbi_count_l
	sec
	sbc #1
	and #2				; 00110011
	beq sn_noise_off
	lda effects_vol
	and #$0f
	lsr
	lsr
	lsr				; vol >> 3
	eor #$0f
	tax
	lda #SN_NOISE_WHITE+2
	jmp sn_noise
.bite
	lda saw_rng
	bne +
	lda #$7b
+	asl
	bcc +
	eor #SAW_RNG_TAP_BBC
+	sta saw_rng
	and #1				; A8 re-rolls the pitch; SN has two fast rates
	ora #SN_NOISE_WHITE
	pha
	lda effects_vol
	and #$0f
	eor #$0f
	tax
	pla
	jmp sn_noise
.elev
	lda sfx_index+2
	bpl .eoff			; world one-shot owns the voice
	lda elev_noise_n
	beq .eoff
	lda effects_vol
	and #$0f
	eor #$0f
	tax
	lda #SN_NOISE_WHITE+2
	jmp sn_noise
.eoff	jmp sn_noise_off
