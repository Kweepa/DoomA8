; Test: two real notes from the Doom menu tune, alternating every 2 s, through the real music envelope and SN output code
; (src/bbc/bbcmusic.asm). Voice 1 bass note (46.2 Hz folded to N=676, AD 00 SR 00, gate 1 tick) at t = 0 s and the
; voice 3 note (103.8 Hz folded to N=602, AD 00 SR F5, gate 2 ticks) at t = 2 s. Interrupts off, vsync polled.
; Build: python tools/build_sn_test.py 2  ->  build/bbc/sn_test2.ssd
!cpu 6502
!source "bbc/bbchw.asm"
!source "sn_test2_params.asm"		; generated: INST_A, INST_B (indices into mus_inst), N_A, N_B, GATE_A, GATE_B

effects_vol	= $08fd
OSWRCH		= $ffee

*= $1100
start
	ldx #0
-	lda msg,x
	beq +
	jsr OSWRCH
	inx
	bne -
+
	sei
	lda #$7f
	sta SV_IER
	sta SV_IFR
	sta SV_DDRA
	lda #$03
	sta SV_ORB
	lda #15
	sta effects_vol
	jsr mus_sn_silence
	jsr mus_state
	lda #$ff
	sta mus_nfw
	lda #0
	sta frame
.frame
	jsr vsync
	lda frame
	cmp #0
	bne +
	jsr note_a_on
+	cmp #GATE_A
	bne +
	jsr gate_off
+	lda frame
	cmp #100
	bne +
	jsr note_b_on
+	lda frame
	cmp #100 + GATE_B
	bne +
	jsr gate_off
+	; voices 2 and 3 silent (class 3), voice 1 is the note
	lda #$30
	sta mus_col + 5
	sta mus_col + 6
	ldx #0
.env
	jsr mus_env
	inx
	cpx #3
	bne .env
	jsr mus_sn_out
	inc frame
	lda frame
	cmp #200
	bcc .frame
	lda #0
	sta frame
	jmp .frame

note_a_on
	lda #<N_A
	and #$ff
	sta mus_col
	lda #>N_A
	sta mus_col + 3
	lda #INST_A				; class 0 (tone), instrument
	sta mus_col + 4
	jmp attack
note_b_on
	lda #<N_B
	sta mus_col
	lda #>N_B
	sta mus_col + 3
	lda #INST_B
	sta mus_col + 4
attack
	lda #0
	sta mus_ph				; attack
	rts
gate_off
	lda #2
	sta mus_ph				; release
	rts

vsync
	lda SV_IFR
	and #$02
	beq vsync
	sta SV_IFR
	rts

frame	!byte 0
msg	!text 22, 7, "Doom tune notes: bass then lead, 2 s apart", 13, 10, 0

!source "bbc/bbcmusic.asm"
