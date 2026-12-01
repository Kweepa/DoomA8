; Menu music (BBC). Decodes the stream tools/bbc_genmusic.py writes (same LZ / column format as the A8 data,
; tools/genpokey.py) and drives the SN76489 from the menu vsync IRQ (a8_music_tick). Adapted from a8music.asm:
; only the column meaning and the output stage differ.
;   cols 0-2 = tone period low byte (noise rate code NF for a noise voice), col 3 = period bits 9-8 for the
;   three tones (2 bits each), cols 4-6 = E per voice (retrig<<7 | gate<<6 | class<<4 | inst).
; Runs inside the IRQ: no ZP, no X/Y survive (bm_irq saves them). All state is address-only BSS below the ring.
!zone bbcmusic

MUS_BSS		= $6c00			; one page of state (not in the PRG); the menu must end below it
MUS_RING	= $6d00			; 2 KB LZ ring ($6D00-$74FF; the boot stub is at $7500)
MUS_RING_PAGES	= 8

mus_col		= MUS_BSS		; 7
mus_ph		= MUS_BSS + 7		; 3: 0 attack, 1 decay / sustain, 2 release
mus_lvl		= MUS_BSS + 10		; 3: envelope 0..255
mus_frac	= MUS_BSS + 13		; 3: step fraction
mus_audc	= MUS_BSS + 16		; 3: level 0..15 for this frame (0 when the class is silent)
mus_en		= MUS_BSS + 19
mus_ac_l	= MUS_BSS + 21		; tick phase accumulator
mus_ac_h	= MUS_BSS + 37
mus_rl		= MUS_BSS + 38		; ticks per vsync, 0.16
mus_rh		= MUS_BSS + 39
mus_spfb	= MUS_BSS + 40		; offset into the SPF table (PAL only: 0)
mus_mask	= MUS_BSS + 22
mus_flags	= MUS_BSS + 23
mus_mlen	= MUS_BSS + 24
mus_b0		= MUS_BSS + 25
mus_b1		= MUS_BSS + 26
mus_tmp		= MUS_BSS + 27
mus_a0		= MUS_BSS + 28
mus_a1		= MUS_BSS + 29
mus_tgt		= MUS_BSS + 30
mus_m		= MUS_BSS + 31
mus_v		= MUS_BSS + 32
mus_loop_l	= MUS_BSS + 33
mus_loop_h	= MUS_BSS + 34
mus_ad		= MUS_BSS + 35
mus_sr		= MUS_BSS + 36
mus_att		= MUS_BSS + 41		; SN attenuation of the channel being written
mus_natt	= MUS_BSS + 42		; noise attenuation this frame
mus_nf		= MUS_BSS + 43		; noise rate code this frame
mus_nfw		= MUS_BSS + 44		; noise register as last written ($ff = none)
mus_t1		= MUS_BSS + 45
mus_t2		= MUS_BSS + 46
mus_bass	= MUS_BSS + 47		; 1: voice 1 is a periodic-noise bass this frame
mus_batt	= MUS_BSS + 48
mus_cl		= MUS_BSS + 49		; 3: tone low byte as last written to the chip
mus_ch		= MUS_BSS + 52		; 3: tone high bits as last written ($ff = none)
mus_ca		= MUS_BSS + 55		; 3: attenuation byte as last written ($ff = none)

; Menu hooks (menu.asm): music starts with the menu and stops before the game loads.
menu_sfx_init
a8_music_start
	lda #0
	sta mus_en
	lda #<mus_tokens
	sta mus_fetch + 1
	lda #>mus_tokens
	sta mus_fetch + 2
	jsr mus_state
	jsr mus_reset
	lda mus_rate_lo
	sta mus_rl
	lda mus_rate_hi
	sta mus_rh
	lda #0
	sta mus_ac_l
	sta mus_spfb
	lda #$80				; half a frame of slack either way
	sta mus_ac_h
	lda #$ff
	sta mus_nfw
	ldx #2
.ci
	sta mus_ch,x
	sta mus_ca,x
	dex
	bpl .ci
	jsr mus_sn_silence
	lda #1
	sta mus_en
	rts

menu_sfx_done
a8_music_stop
	lda #0
	sta mus_en
mus_sn_silence
	lda #$9f
	jsr sn_write
	lda #$bf
	jsr sn_write
	lda #$df
	jsr sn_write
	lda #$ff
	jmp sn_write

; Column state and envelopes, once at start. LOOPMARK / END keep them: the first frame of the body rewrites every
; column, so held notes carry on across the wrap instead of dropping out.
mus_state
	lda #0
	ldx #6
.c
	sta mus_col,x
	dex
	bpl .c
	ldx #2
.p
	lda #0
	sta mus_lvl,x
	sta mus_frac,x
	lda #2
	sta mus_ph,x
	dex
	bpl .p
	rts

; Ring write position and token state back to a stream (re)start.
mus_reset
	lda #0
	sta mus_flags				; next token starts a flag byte
	sta mus_mlen
	sta mus_wr + 1
	lda #>MUS_RING
	sta mus_wr + 2
	rts

; Every vsync. The stream advances one SID tick whenever the 16-bit phase accumulator carries; envelopes and
; the SN76489 update on every vsync.
a8_music_tick
	lda mus_en
	beq .rts
	clc
	lda mus_ac_l
	adc mus_rl
	sta mus_ac_l
	lda mus_ac_h
	adc mus_rh
	sta mus_ac_h
	bcc .nt
	jsr mus_tick
.nt
	ldx #0
.env
	jsr mus_env
	inx
	cpx #3
	bne .env
	jmp mus_sn_out
.rts
	rts

; One stream tick: mask + changed columns.
mus_tick
	jsr mus_next				; mask (may run a LOOPMARK / END reset)
	sta mus_mask
	ldx #0
.col
	lsr mus_mask
	bcc .skip
	jsr mus_next
	cpx #4
	bcs .ev
	sta mus_col,x
	jmp .skip
.ev
	sta mus_tmp
	and #$7f
	sta mus_col,x
	lda mus_tmp
	bmi .satt
	and #$40
	bne .skip				; gate held, no retrigger
	lda #2
	sta mus_ph - 4,x			; gate off: release
	bne .skip
.satt
	lda #0
	sta mus_ph - 4,x
.skip
	inx
	cpx #7
	bne .col
	rts

; X = channel. Steps the envelope one frame, leaves the level (0..15) in mus_audc,x.
mus_env
	lda mus_col + 4,x
	and #$0f
	asl
	tay
	lda mus_inst,y
	sta mus_ad
	lda mus_inst + 1,y
	sta mus_sr
	lda mus_ph,x
	beq .atk
	cmp #1
	beq .dec
	lda #0					; release to 0
	sta mus_tgt
!ifndef MUS_NOTAIL { MUS_NOTAIL = 0 }
!if MUS_NOTAIL = 1 {				; listening test: release cuts straight to silence
	sta mus_lvl,x
	jmp .out
}
!if MUS_NOTAIL = 2 {				; listening test: release halves the level every frame
	lsr mus_lvl,x
	jmp .out
}
	lda mus_sr
	and #$0f
	jsr mus_down
	jmp .out
.dec
	lda mus_sr				; sustain = (sr >> 4) * 17
	and #$f0
	sta mus_tgt
	lsr
	lsr
	lsr
	lsr
	ora mus_tgt
	sta mus_tgt
	lda mus_ad
	and #$0f
	jsr mus_down
	jmp .out
.atk
	lda mus_ad
	lsr
	lsr
	lsr
	lsr
	tay
	jsr mus_spf
	jsr mus_acc
	clc
	adc mus_lvl,x
	bcs .top
	sta mus_lvl,x
	cmp #255
	bne .out
.top
	lda #255
	sta mus_lvl,x
	lda #1
	sta mus_ph,x
.out
	lda mus_lvl,x
	lsr
	lsr
	lsr
	lsr
	sta mus_v
	lda effects_vol
	and #$0f
	cmp #$0f
	beq .vfull
	clc
	adc #1
	sta mus_m
	lda #0
	ldy #4
.ml
	lsr mus_m
	bcc .mn
	clc
	adc mus_v
.mn
	asl mus_v
	dey
	bne .ml
	lsr
	lsr
	lsr
	lsr
	sta mus_v
.vfull
	lda mus_col + 4,x
	lsr
	lsr
	lsr
	lsr
	and #3
	tay
	lda mus_v
	and mus_vmask,y
	sta mus_audc,x
	rts

; A = rate 0..15, X = channel, mus_tgt = floor. Decay / release step.
mus_down
	tay
	lda mus_lvl,x
	cmp mus_tgt
	beq .nd
	bcc .nd
	jsr mus_spf
	lda mus_lvl,x
	ldy #0
	cmp #$5e				; exponential segments, as the SID counter
	bcs .sh
	iny
	cmp #$37
	bcs .sh
	iny
	cmp #$1b
	bcs .sh
	iny
	cmp #$0f
	bcs .sh
	iny
	cmp #$07
	bcs .sh
	iny
.sh
	tya
	beq .ns
.sl
	lsr mus_a1
	ror mus_a0
	dey
	bne .sl
.ns
	jsr mus_acc
	sta mus_a1
	lda mus_lvl,x
	sec
	sbc mus_a1
	bcc .tg
	cmp mus_tgt
	bcs .st
.tg
	lda mus_tgt
.st
	sta mus_lvl,x
.nd
	rts

; Y = rate -> mus_a1:mus_a0 = steps per frame (8.8). X kept.
mus_spf
	tya
	clc
	adc mus_spfb
	tay
	lda mus_spf_lo,y
	sta mus_a0
	lda mus_spf_hi,y
	sta mus_a1
	rts

; frac[x] += a (16-bit). Returns steps in A (255 on overflow), frac updated.
mus_acc
	clc
	lda mus_a0
	adc mus_frac,x
	sta mus_frac,x
	lda mus_a1
	adc #0
	bcc .a
	lda #$ff
.a
	rts

; Next decoded stream byte in A. Uses no X or Y.
mus_next
	lda mus_mlen
	beq .tok
	dec mus_mlen
.rd
	lda MUS_RING
	inc .rd + 1
	beq .rwrap
	jmp mus_put
.rwrap
	pha
	inc .rd + 2
	lda .rd + 2
	cmp #(>MUS_RING) + MUS_RING_PAGES
	bne .rw
	lda #>MUS_RING
	sta .rd + 2
.rw
	pla
	jmp mus_put
.tok
	lsr mus_flags
	bne .bit
	jsr mus_fetch				; flag byte, sentinel in bit 7
	sec
	ror
	sta mus_flags
.bit
	bcc .match
	jsr mus_fetch				; literal
	jmp mus_put
.match
	jsr mus_fetch
	sta mus_b0
	jsr mus_fetch
	sta mus_b1
	and #$0f
	beq .ctl
	cmp #15
	beq .long
	clc
	adc #2
	jmp .len
.long
	jsr mus_fetch
	clc
	adc #17
.len
	sta mus_mlen
	lda mus_b1				; read pointer = write pointer - distance
	lsr
	lsr
	lsr
	lsr
	sta mus_tmp
	sec
	lda mus_wr + 1
	sbc mus_b0
	sta .rd + 1
	lda mus_wr + 2
	sbc mus_tmp
	cmp #>MUS_RING
	bcs .rp
	adc #MUS_RING_PAGES
.rp
	sta .rd + 2
	jmp mus_next
.ctl
	lda mus_b0
	bne .end
	lda mus_fetch + 1			; LOOPMARK: remember where the body starts
	sta mus_loop_l
	lda mus_fetch + 2
	sta mus_loop_h
	jsr mus_reset
	jmp mus_next
.end
	lda mus_loop_l				; END: back to the body
	sta mus_fetch + 1
	lda mus_loop_h
	sta mus_fetch + 2
	jsr mus_reset
	jmp mus_next

; A = byte -> ring at the write pointer; A kept.
mus_put
mus_wr
	sta MUS_RING
	inc mus_wr + 1
	bne .pd
	pha
	inc mus_wr + 2
	lda mus_wr + 2
	cmp #(>MUS_RING) + MUS_RING_PAGES
	bne .pw
	lda #>MUS_RING
	sta mus_wr + 2
.pw
	pla
.pd
	rts

; Next byte of the packed stream.
mus_fetch
	lda $ffff
	inc mus_fetch + 1
	bne .f
	inc mus_fetch + 2
.f
	rts

mus_vmask	!byte $0f, $0f, $0f, $00	; tone, (unused), noise, silent

; --- SN76489 output ----------------------------------------------------------------------
; Tones: latch $80|ch<<5|low 4 bits, then the high 6 bits. A noise voice drives the noise channel (white, rate
; NF 0..2) and silences its own tone channel; the lowest channel number wins if two are noise at once.
; Level 0..15 is linear amplitude (SID); the chip attenuates in 2 dB steps: att = round(-10 log10(level / 15)).
; MUS_TAIL cuts the quiet end of the decay / release tails harder (they smear notes into each other):
;   0 plain dB table, 1 levels 1-2 silent, 2 levels 1-4 silent and a steeper low end.
!ifndef MUS_TAIL { MUS_TAIL = 0 }
mus_atttab
!if MUS_TAIL = 0 {
	!byte 15, 12, 9, 7, 6, 5, 4, 3, 3, 2, 2, 1, 1, 1, 0, 0
}
!if MUS_TAIL = 1 {
	!byte 15, 15, 15, 9, 7, 6, 5, 4, 3, 3, 2, 2, 1, 1, 0, 0
}
!if MUS_TAIL = 2 {
	!byte 15, 15, 15, 15, 15, 10, 8, 7, 6, 5, 4, 3, 2, 1, 1, 0
}
; Listening-test switch: bit n = voice n+1 silent, bit 3 = noise voices silent. Normally 0.
!ifndef MUS_MUTE { MUS_MUTE = 0 }
mus_mutetab	!byte 1, 2, 4
mus_latch	!byte $80, $a0, $c0
mus_attlatch	!byte $90, $b0, $d0
mus_sn_out
	lda #$0f
	sta mus_natt
	lda #0
	sta mus_bass
	ldx #2
.v
	lda mus_col + 4,x
	lsr
	lsr
	lsr
	lsr
	and #3
	sta mus_t2				; class
	lda mus_mutetab,x			; MUS_MUTE (bit n = voice n+1) is a listening-test switch
	and #MUS_MUTE
	beq .nm
	lda #3
	sta mus_t2
	lda #0
	sta mus_audc,x
.nm
!if MUS_MUTE & 8 {				; bit 3: noise (drum) voices silent
	lda mus_t2
	cmp #2
	bne .nz
	lda #3
	sta mus_t2
	lda #0
	sta mus_audc,x
.nz
}
	lda mus_audc,x
	tay
	lda mus_atttab,y			; linear level -> 2 dB attenuation steps
	sta mus_att
	ldy mus_t2
	cpy #1
	bne .nb
	lda mus_att				; periodic-noise bass: audible only while the level is above 0
	cmp #$0f
	beq .bsil
	sta mus_batt
	lda #1
	sta mus_bass
.bsil
	lda #$0f
	sta mus_att
	bne .sattn
.nb
	cpy #2
	bne .tone
	lda mus_att				; noise voice
	sta mus_natt
	lda mus_col,x
	and #3
	sta mus_nf
	lda #$0f
	sta mus_att				; its tone channel is silent
	bne .sattn
.tone
	cpy #3
	bne .freq
	lda #$0f
	sta mus_att
	bne .sattn
.freq
	lda mus_col + 3				; period bits 9-8 of channel x
	cpx #1
	bcc .h
	lsr
	lsr
	cpx #2
	bcc .h
	lsr
	lsr
.h
	and #3
	sta mus_t1
	lda mus_col,x				; rewrite the tone only when it changes
	cmp mus_cl,x
	bne .wr
	lda mus_t1
	cmp mus_ch,x
	beq .sattn
.wr
	lda mus_col,x
	sta mus_cl,x
	lda mus_t1
	sta mus_ch,x
	lda mus_col,x
	pha
	and #$0f
	ora mus_latch,x
	jsr sn_write
	pla
	lsr
	lsr
	lsr
	lsr
	sta mus_t2
	lda mus_t1
	asl
	asl
	asl
	asl
	ora mus_t2
	jsr sn_write
.sattn
	lda mus_att
	ora mus_attlatch,x
	cmp mus_ca,x
	beq .sk
	sta mus_ca,x
	jsr sn_write
.sk
	dex
	bmi .vd
	jmp .v
.vd
	lda mus_bass
	beq .white
	lda mus_col + 3				; bass: tone 2 sets the pitch (silent itself), noise = periodic, rate from tone 2
	and #3
	asl
	asl
	asl
	asl
	sta mus_t1
	lda mus_col
	pha
	and #$0f
	ora #$c0
	jsr sn_write
	pla
	lsr
	lsr
	lsr
	lsr
	ora mus_t1
	jsr sn_write
	lda #$df
	jsr sn_write
	lda #$ff
	sta mus_ch + 2
	sta mus_ca + 2
	lda #$e7
	cmp mus_nfw
	beq .bn
	sta mus_nfw
	jsr sn_write
.bn
	lda mus_batt
	ora #$f0
	jmp sn_write
.white
	lda mus_natt				; noise: reload the rate only when it changes (a write resets the LFSR)
	cmp #$0f
	beq .nn
	lda mus_nf
	ora #$e4
	cmp mus_nfw
	beq .nn
	sta mus_nfw
	jsr sn_write
.nn
	lda mus_natt
	ora #$f0
	jmp sn_write

; A = byte for the SN76489 (port A data bus, write enable = addressable latch 0). Keeps X, Y. The IRQ is the
; only caller (and menu_sfx_*, IRQs off), so the keyboard scan's port A use is not disturbed (bm_key runs with sei).
sn_write
	pha
	lda #$ff
	sta SV_DDRA
	pla
	sta SV_ORA_NH
	lda #$00
	sta SV_ORB
	nop
	nop
	nop
	nop
	nop
	nop
	lda #$08
	sta SV_ORB
	lda #$7f
	sta SV_DDRA
	rts

!source "music_bbc.asm"
