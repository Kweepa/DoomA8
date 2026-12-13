; Sound effects — PC-speaker envelopes on SID voices 1–3 (pulse 50%).
; Data: pcsounds.asm (tools/gensounds.py). Mixer: ch0=player V1, ch1=enemy V2,
; ch2=world V3. Continuous fillers share V3 and only run while that channel
; is idle: chainsaw (equipped) beats the elevator. Atari parks the saw on
; POKEY channel 4 (a8_saw); a 3-voice port folds it into this V3 filler.
; Enemy envelopes ride pose PRGs; sound_table (BSS, SOUND_TABLE)
; hi=0 until rebind_streamed_sfx.
; Layout: N, AD|voice, priority, fnhi[0..N-1]. AD (low nibble masked) written on
; commit. Sustain is full. Stepped once per mid-split raster (~50/60 Hz).
; SID Fn lo fixed at $80; the data bytes are Fn hi already (gensounds bakes them).

!zone playsound

SFX_VOL		= $0f
SFX_NCH		= 3
SFX_QMAX	= 4
SND_HDR		= 3			; N, AD|voice, priority before the tick bytes
sound_table	= SOUND_TABLE

; Per-channel queue (abs — RAM). Index $ff = idle.
!if PLATFORM = PLAT_A2 {
sfx_index	= $0b80 + LOW_OFF		; 3: loader.asm (aux side) reads it too
} else {
sfx_index
	!byte $ff, $ff, $ff
}
sfx_priority
	!byte 0, 0, 0
sfx_count
	!byte 0, 0, 0
sfx_max
	!byte 0, 0, 0
sfx_ptr_l
	!byte 0, 0, 0
sfx_ptr_h
	!byte 0, 0, 0
sfx_sr
	!byte 0				; AD / SR nibble scratch (IRQ)

; Main stages here; mid-split IRQ flushes via play_sound_commit.
sfx_q
	!byte 0, 0, 0, 0
fs_save_x
	!byte 0				; flush_sfx loop index (IRQ-private; not ZP)

; SID Fn-lo offset from $d400 per channel (V1/V2/V3).
; Atari: AUDF offset from $D200 (channels 1-3).
sfx_sid_base
!if PLATFORM = PLAT_C64 {
	!byte $00, $07, $0e
} else {
	!byte $00, $02, $04
}


; ------------------------------------------------------------------
; play_sound_init — clear SID; PW+ADSR defaults; volume full
; ------------------------------------------------------------------
play_sound_init
	ldx #SOUND_RESIDENT_N * 2 - 1
.psi_tab
	lda sound_res_words,x
	sta sound_table,x
	dex
	bpl .psi_tab
	lda #0
	sta sfx_q_len
	ldx #SFX_NCH-1
.psi_ch
	lda #$ff
	sta sfx_index,x
	lda #0
	sta sfx_priority,x
	sta sfx_count,x
	sta sfx_max,x
	dex
	bpl .psi_ch

!if PLATFORM = PLAT_C64 {
	ldx #$18
	lda #0
.psi_clr
	sta $d400,x
	dex
	bpl .psi_clr
	jsr sfx_voice_adsr_all
	lda effects_vol
	and #SFX_VOL
	sta $d418
} else {
!if PLATFORM = PLAT_A8 {
	jsr a8_pokey_play
	lda #0
	sta $d201
	sta $d203
	sta $d205
	sta $d207
} else {
	jsr a8_pokey_play
	jsr bbc_sfx_silence
}
}
	rts

!if PLATFORM = PLAT_C64 {
sfx_voice_adsr_all
	lda #$00
	sta $d402
	sta $d409
	sta $d410
	lda #$08
	sta $d403
	sta $d40a
	sta $d411
	lda #$00
	sta $d405
	sta $d40c
	sta $d413
	lda #$f0
	sta $d406
	sta $d40d
	sta $d414
	rts
}


; ------------------------------------------------------------------
; play_sound — A = sound index; stage for mid-split IRQ.
; Queue length update is sei-atomic vs flush_sfx. Preserves X,Y; A clobbered.
; ------------------------------------------------------------------
play_sound
	stx ps_save_x
	php
	sei
	ldx sfx_q_len
	cpx #SFX_QMAX
	bcs .ps_full
	sta sfx_q,x
	inx
	stx sfx_q_len
.ps_full
	plp
	ldx ps_save_x
	rts

; Mid-split IRQ: commit staged IDs into channel queues.
flush_sfx
	ldx #0
.fs_loop
	cpx sfx_q_len
	bcs .fs_done
	lda sfx_q,x
	stx fs_save_x
	jsr play_sound_commit
	ldx fs_save_x
	inx
	bne .fs_loop
.fs_done
	lda #0
	sta sfx_q_len
	rts

; A = sound index; higher-or-equal priority preempts (IRQ / flush only).
; Streamed IDs have sound_table hi=0 until the pose bank is bound.
play_sound_commit
	sta sfx_id
	asl
	tax
	lda sound_table+1,x
	beq .psc_skip
	sta sfx_zp_h
	lda sound_table,x
	sta sfx_zp_l
	ldy #1
	lda (sfx_zp_l),y			; AD | voice
	pha
	and #3
	sta sfx_ch
	tax
	iny
	lda (sfx_zp_l),y			; priority
	cmp sfx_priority,x
	bcc .psc_pop
	sta sfx_priority,x
	ldy #0
	lda (sfx_zp_l),y			; N
	sta sfx_max,x
	pla
	and #$f0				; attack<<4, decay 0
	sta sfx_sr
!if PLATFORM = PLAT_C64 {
	lda sfx_sid_base,x
	tay
	lda #0
	sta $d404,y				; gate off so attack sees 0 to 1
	lda sfx_sr
	sta $d405,y
}


	clc
	lda sfx_zp_l
	adc #SND_HDR
	sta sfx_ptr_l,x
	lda sfx_zp_h
	adc #0
	sta sfx_ptr_h,x

	lda #$ff
	sta sfx_count,x
	lda sfx_id
	sta sfx_index,x
	rts
.psc_pop
	pla
.psc_skip
	rts

; Gate off any channel whose current id is a streamed (heap) effect.
stop_streamed_sfx
	ldx #SFX_NCH-1
.sss_lp
	lda sfx_index,x
	bmi .sss_n
	cmp #SOUND_RESIDENT_N
	bcc .sss_n
	stx sfx_ch
	jsr sfx_gate_off
	ldx sfx_ch
	lda #$ff
	sta sfx_index,x
	lda #0
	sta sfx_priority,x
!if PLATFORM = PLAT_C64 {
	cpx #2
	bne .sss_n
	jsr c64_v3_filler_restore
}
.sss_n
	dex
	bpl .sss_lp
	rts

; Zero sound_table slots for streamed ids (resident pc_* words stay).
unbind_streamed_sfx
	lda #0
	ldx #SOUND_COUNT * 2 - 1
.uss_lp
	cpx #SOUND_RESIDENT_N * 2
	bcc .uss_rts				; nothing streamed: count == resident
	sta sound_table,x
	dex
	bpl .uss_lp
.uss_rts
	rts

; ------------------------------------------------------------------
; update_sfx — one PC speaker sample per channel (once per mid-split)
; Scratch ZP: sfx_zp_l/h, sfx_ch, sfx_id.
; ------------------------------------------------------------------
update_sfx
	ldx #0
.us_loop
	stx sfx_ch
	lda sfx_index,x
	bpl .us_active
.us_next
	ldx sfx_ch
	inx
	cpx #SFX_NCH
	bcc .us_loop
	rts

.us_active
	inc sfx_count,x
	lda sfx_count,x
	cmp sfx_max,x
	beq .us_stop
	lda sfx_ptr_l,x
	sta sfx_zp_l
	lda sfx_ptr_h,x
	sta sfx_zp_h
	ldy sfx_count,x
	lda (sfx_zp_l),y
	beq .us_silent
	sta sfx_id
	jsr sfx_write_tone
	jmp .us_next

.us_silent
	jsr sfx_gate_off
	jmp .us_next

.us_stop
	jsr sfx_gate_off
	ldx sfx_ch
	lda #$ff
	sta sfx_index,x
	lda #0
	sta sfx_priority,x
!if PLATFORM = PLAT_C64 {
	cpx #2
	bne .us_stop_vol
	jsr c64_v3_filler_restore
.us_stop_vol
	lda effects_vol
	and #SFX_VOL
	sta $d418
}
	jmp .us_next

; sfx_id = POKEY AUDF / SID Fn hi (0 = silence); sfx_ch = channel.
sfx_write_tone
!if PLATFORM = PLAT_C64 {
	ldx sfx_ch
	lda sfx_sid_base,x
	tay
	lda #$80
	sta $d400,y
	lda sfx_id
	sta $d401,y
	lda #$f0
	sta $d406,y
	lda #$41
	sta $d404,y
} else {
!if PLATFORM = PLAT_A8 {
	ldx sfx_ch
	lda sfx_sid_base,x
	tay
	lda sfx_id
	sta $d200,y
	lda effects_vol
	and #$0f
	ora #$a0				; pure tone
	sta $d201,y
} else {
	jsr bbc_sfx_write_tone
}
}
	rts


; sfx_ch = channel → gate off that voice
sfx_gate_off
!if PLATFORM = PLAT_C64 {
	ldx sfx_ch
	lda sfx_sid_base,x
	tay
	lda #0
	sta $d404,y
} else {
!if PLATFORM = PLAT_A8 {
	ldx sfx_ch
	lda sfx_sid_base,x
	tay
	lda #0

	sta $d201,y
} else {
	jsr bbc_sfx_gate_off
}
}
	rts

!if PLATFORM = PLAT_C64 {
; V3 idle filler: chainsaw motor (if WPN_SAW equipped) beats elevator rumble.
; Called once per mid-split after update_sfx, and when V3 finishes a one-shot.
c64_v3_filler_restore
sfx_v3_filler
	lda sfx_index+2
	bpl .v3_rts				; world SFX still owns V3
	lda effects_vol
	and #SFX_VOL
	beq .v3_off
	lda cur_weapon
	cmp #WPN_SAW
	beq .v3_saw
	lda elev_noise_n
	bne .v3_elev
.v3_off
	lda #0
	sta $d412
.v3_rts
	rts
.v3_elev
	lda #$02
	sta $d40f
	lda #$00
	sta $d40e
	sta $d413
	lda #$f8
	sta $d414
	lda #$81
	sta $d412
	rts
.v3_saw
	lda key_fire
	beq .v3_saw_idle
	lda saw_bite
	bne .v3_saw_bite
	lda frame_flag
	and #1
	beq .v3_off
	lda #$08
	sta $d40f
	lda #$80
	bne .v3_saw_play
.v3_saw_idle
	lda frame_flag
	and #2
	beq .v3_off
	lda #$02
	sta $d40f
	lda #$40
	bne .v3_saw_play
.v3_saw_bite
	lda saw_rng
	bne +
	lda #$7b
+	asl
	bcc +
	eor #$1d
+	sta saw_rng
	and #$0f
	clc
	adc #$06
	sta $d40f
	lda #$f0
.v3_saw_play
	sta $d414
	lda #$00
	sta $d40e
	sta $d413
	lda #$81
	sta $d412
	rts
}

; V3 elevator rumble is a8_noise. Chainsaw rumble is POKEY channel 4
; (a8_saw). On SID both are this V3 filler; the saw wins while equipped.

