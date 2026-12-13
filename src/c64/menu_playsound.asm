; Menu PC-speaker style SFX driver on SID Voice 3 ($d40e..$d414).
; Music plays on Voices 1-2 (and 3 when silent) or Voice 3 takes SFX priority
; and restores cleanly when finished. Uses menu_pcsounds.asm + menu_pcsfreq.asm.

!zone menu_playsound

!source "c64/menu_pcsounds.asm"
!source "c64/menu_pcsfreq.asm"

; Zero-page SFX state (safe during menu: KERNAL inactive under $01=$35/$36,
; Krill loadraw only uses $60-$64, music uses $f0-$ff).
sfx_ptr_l	= $b2
sfx_ptr_h	= $b3
sfx_rem		= $b4
sfx_prio	= $c1
sfx_active	= $c2
sfx_tmp		= $c3

sfx_init
	lda #0
	sta sfx_active
	sta sfx_rem
	sta sfx_prio
	sta $d412			; voice 3 gate off
	sta $d40e
	sta $d40f
	lda #$08			; 50% duty pulse ($0800)
	sta $d411
	lda #$00
	sta $d410
	lda #$0f			; instant attack, sustain max
	sta $d413
	lda #$f0
	sta $d414
	rts

sfx_movegun2
	ldx #SOUND_MOVEGUN2
	jmp play_sound

sfx_movegun1
	ldx #SOUND_MOVEGUN1
	jmp play_sound

sfx_shoot
	ldx #SOUND_SHOOT
	jmp play_sound

sfx_escpressed
	ldx #SOUND_ESCPRESSED
	; fall through

; X = sound id (0..3). Respects effects_vol and sfx_prio.
play_sound
	lda effects_vol
	beq .ps_done
	lda sfx_active
	beq .ps_go
	lda sound_priorities,x
	cmp sfx_prio
	bcc .ps_done
.ps_go
	lda sound_priorities,x
	sta sfx_prio
	txa
	asl
	tay
	lda sound_table,y
	sta sfx_ptr_l
	lda sound_table+1,y
	sta sfx_ptr_h
	ldy #0
	lda (sfx_ptr_l),y
	beq .ps_stop
	sta sfx_rem
	inc sfx_ptr_l
	bne +
	inc sfx_ptr_h
+
	lda #1
	sta sfx_active
	lda #$00
	sta $d410
	lda #$08
	sta $d411
	lda #$0f
	sta $d413
	lda #$f0
	sta $d414
	jmp .ps_step
.ps_done
	rts
.ps_stop
	lda #0
	sta sfx_active
	sta sfx_prio
	sta $d412
	rts

; Called at ~50Hz from CIA Timer A ISR.
sfx_tick
	lda sfx_active
	beq .st_done
	lda sfx_rem
	beq .st_off
.ps_step
	ldy #0
	lda (sfx_ptr_l),y
	inc sfx_ptr_l
	bne +
	inc sfx_ptr_h
+
	dec sfx_rem
	tax
	beq .st_gate0
	lda pcsfreq_hi,x
	beq .st_gate0
	sta $d40f
	lda #$80
	sta $d40e
	lda #$41			; pulse waveform, gate on
	sta $d412
	rts
.st_gate0
	lda #$40			; pulse waveform, gate off
	sta $d412
	rts
.st_off
	lda #0
	sta sfx_active
	sta sfx_prio
	lda #$40
	sta $d412
.st_done
	rts
