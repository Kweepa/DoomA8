; Raster chain (C64). No CIA Timer A — keys/SFX once per mid-split (PAL/NTSC sample_ms).
; Phases: 0=HUD->view ($d018+$d021), 1=mid-split ($d018), 2=flyback UI ($d018+$d021).
!zone irq
!source "rbdelay.asm"

IRQ_DEBUG_SPLIT = 0

nmi_rti
	rti

install_irq_vectors
	lda #<nmi_rti
	sta $fffa
	sta $0318
	lda #>nmi_rti
	sta $fffb
	sta $0319
	lda #<reboot_game
	sta $fffc
	lda #>reboot_game
	sta $fffd
	lda #<irq_entry
	sta $fffe
	sta $0314
	lda #>irq_entry
	sta $ffff
	sta $0315
	rts

init_irq
	lda #$7f
	sta $dc0d
	sta $dd0d
	lda $dc0d
	lda $dd0d

	jsr install_irq_vectors

	lda #0
	sta irq_phase
	sta frame_flag
	sta turn_acc_l
	sta turn_acc_h
	sta wish_dx
	sta wish_dxh
	sta wish_dz
	sta wish_dzh
	sta sfx_q_len
	sta in_qsave
	sta in_qload
	ldx #11
-
	sta in_fwd,x
	dex
	bpl -

	; PAL/NTSC -> sample_ms (KERNAL $02a6: 0=NTSC, 1=PAL)
	lda $01
	pha
	lda #$37
	sta $01
	ldx #SAMPLE_MS_NTSC
	lda $02a6
	beq +
	ldx #SAMPLE_MS_PAL
+
	stx sample_ms
	stx sample_ms_chk
	lda #0
	sta spd_trip
	pla
	sta $01

	lda #RASTER_VIEW
	sta $d012
	lda $d011
	and #$7f
	sta $d011
	lda #1
	sta $d01a

	lda rb_n_hi
	beq .rbi_dflt
	cmp #RB_HI_LIM + 1
	bcc .rbi_ok
.rbi_dflt
	lda #1
	sta rb_n_hi
	lda #RB_K_SPLIT
	sta rb_n_lo
.rbi_ok
	jsr park_pots
	lda #0
	sta mouse_ok
	sta mouse_turn
	sta mouse_turn_h
	sta mouse_rem
	sta mouse_v
	rts

+rb_delay_body

; A/$01 saved first; VIC stores before any mid-split work.
irq_entry
	pha
	lda $01
	pha
	lda #BANK_IO
	sta $01

	lda $d019
	and #1
	bne .do
	pla
	sta $01
	pla
	rti
.do
	sta $d019

	lda irq_phase
	beq .view
	cmp #1
	beq .split
	jmp .top

.split
	txa
	pha
	tya
	pha
	lda show_d018_bot
	pha
!if IRQ_DEBUG_SPLIT = 1 {
	lda #COL_WHITE
	sta $d020
}
	lda $d012
	cmp #RASTER_SPLIT_LINE
	bcs .split_w
	lda #RASTER_SPLIT_LINE
-
	cmp $d012
	bne -
	jsr rb_delay
.split_w
	pla
	sta $d018
!if IRQ_DEBUG_SPLIT = 1 {
	lda #COL_HURT
	sta $d020
}
	lda #RASTER_TOP
	sta $d012
	lda $d011
	and #$7f
	sta $d011
	lda #2
	sta irq_phase
	jsr accum_keys
	jsr flush_sfx
	jsr update_sfx
	jsr sfx_v3_filler
	pla
	tay
	pla
	tax
	pla
	sta $01
	pla
	rti

.view
	txa
	pha
	tya
	pha
	ldx show_buf
	lda show_top_tab,x
	sta $d018
	lda col_bg
	sta $d021
	lda show_bot_tab,x
	sta show_d018_bot
	lda #RASTER_SPLIT
	sta $d012
	lda #1
	sta irq_phase
	lda den_arm
	cmp #2
	bne .view_pop
	lda #0
	sta den_arm
	lda $d011
	ora #%00010000
	sta $d011
.view_pop
	jsr mouse_sample
	pla
	tay
	pla
	tax
	pla
	sta $01
	pla
	rti

.top
	txa
	pha
	tya
	pha
	lda #D018_A_UI
	sta $d018
	lda #COL_HUD_BG
	sta $d021
	lda #RASTER_VIEW
	sta $d012
	lda #0
	sta irq_phase
	inc frame_flag
	jsr prof_read_casc
	lda sample_ms
	cmp sample_ms_chk
	beq .top_ok
	lda sample_ms_chk
	sta sample_ms
	inc spd_trip
	lda #COL_WHITE
	sta vic_border
.top_ok
	jsr irq_publish_vic
	jsr mouse_sample
	pla
	tay
	pla
	tax
	pla
	sta $01
	pla
	rti

irq_add_ms
	clc
	lda in_fwd,y
	adc sample_ms
	sta in_fwd,y
	lda in_fwd+1,y
	adc #0
	sta in_fwd+1,y
	bcc +
	lda #$ff
	sta in_fwd,y
	sta in_fwd+1,y
+
	rts

mouse_sample
	lda mouse_en
	beq .ms_rts
	lda $d419
	lsr
	lsr
	ldx mouse_ok
	bne .ms_delta
	sta mouse_x
	lda #1
	sta mouse_ok
.ms_rts
	rts
.ms_delta
	tax
	sec
	sbc mouse_x
	stx mouse_x
	and #$1f
	cmp #$11
	bcc .ms_dpos
	ora #$e0
.ms_dpos
	tay
	sec
	sbc mouse_v
	bmi .ms_lo
	cmp #17
	bcc .ms_keep
	tya
	sec
	sbc #32
	jmp .ms_have
.ms_lo
	cmp #$f0
	bcs .ms_keep
	tya
	clc
	adc #32
	jmp .ms_have
.ms_keep
	tya
.ms_have
	tay
	bne .ms_vset
	lda mouse_v
	cmp #$80
	ror
	sta mouse_v
	rts
.ms_vset
	tya
	bmi .ms_vneg
	cmp #48
	bcc .ms_vstore
	lda #47
	bne .ms_vstore
.ms_vneg
	cmp #$d1
	bcs .ms_vstore
	lda #$d1
.ms_vstore
	sta mouse_v
	ldx #0
	cpy #$80
	bcc .ms_ext
	dex
.ms_ext
	tya
	clc
	adc mouse_turn
	sta mouse_turn
	txa
	adc mouse_turn_h
	sta mouse_turn_h
	rts

accum_keys
	jsr mouse_sample
	jsr joy_sample
	lda #0
	sta mouse_pb0
	; W/A/S/3/4 PA1 $FD
	lda #$fd
	sta $dc00
	lda $dc01
	sta kb_rows1
	tax
	and #$02				; W
	bne .now
	lda keys
	ora #KEY_W
	sta keys
.now
	txa
	and #$04				; A
	bne .noa
	lda keys
	ora #KEY_A
	sta keys
.noa
	txa
	and #$20				; S
	bne .nos
	lda keys
	ora #KEY_S
	sta keys
.nos
	txa
	and #$01				; 3 = shotgun (PB0; defer — may be RMB)
	bne .no3
	lda mouse_pb0
	ora #$01
	sta mouse_pb0
.no3
	txa
	and #$08				; 4 = chaingun
	bne .no4
	lda #1
	sta in_wpn_chain
.no4
	; D / 5 PA2 $FB
	lda #$fb
	sta $dc00
	lda $dc01
	tax
	and #$04				; D
	bne .nod
	lda keys
	ora #KEY_D
	sta keys
.nod
	txa
	and #$01				; 5 = rocket (PB0)
	bne .no5
	lda mouse_pb0
	ora #$02
	sta mouse_pb0
.no5
	; J PA4 $EF — turn left
	lda #$ef
	sta $dc00
	lda $dc01
	and #$04
	bne .noj
	lda keys
	ora #KEY_J
	sta keys
.noj
	; L PA5 $DF — turn right
	lda #$df
	sta $dc00
	lda $dc01
	and #$04
	bne .nol
	lda keys
	ora #KEY_L
	sta keys
.nol
	ldx #5
.mv
	lda move_key,x
	and keys
	beq .mvn
	txa
	asl
	tay
	jsr irq_add_ms
.mvn
	dex
	bpl .mv
	; 1 / 2 / SPACE on PA7 = $7F
	lda #$7f
	sta $dc00
	lda $dc01
	tax
	lda joy_pins
	and #$02
	beq .rows_ok
	lda kb_rows1
	eor #$ff
	and #$09
	sta kb_rows1
	txa
	ora kb_rows1
	tax
.rows_ok
	txa
	and #$01				; 1 = fist/chainsaw (PB0)
	bne .no1
	lda mouse_pb0
	ora #$04
	sta mouse_pb0
.no1
	lda mouse_pb0
	cmp #$07
	bne .pb0_keys
	lda mouse_en
	bne .pb0_done
.pb0_keys
	lda mouse_pb0
	and #$01
	beq .no_shot
	lda #1
	sta in_wpn_shot
.no_shot
	lda mouse_pb0
	and #$02
	beq .no_rkt
	lda #1
	sta in_wpn_rkt
.no_rkt
	lda mouse_pb0
	and #$04
	beq .k1_up
	lda wpn1_held
	bne .pb0_done
	lda #1
	sta wpn1_held
	sta in_wpn_1
	bne .pb0_done
.k1_up
	lda #0
	sta wpn1_held
.pb0_done
	txa
	and #$08				; 2 = pistol
	bne .no2
	lda #1
	sta in_wpn_pist
.no2
	txa
	and #$10				; SPACE / LMB
	bne .nospc
	lda #1
	sta in_fire
.nospc
	; F5/F7 on PA0 = $FE (not while port 2 stick is held)
	lda joy_pins
	bne .nof7
	lda #$fe
	sta $dc00
	lda $dc01
	tax
	and #$40				; F5 quick save
	bne .nof5
	lda #1
	sta in_qsave
.nof5
	txa
	and #$08				; F7 quick load
	bne .nof7
	lda #1
	sta in_qload
.nof7
	jsr check_cheats

park_pots
	lda mouse_en
	beq .pp_joy
	lda #$7f
	bne .pp_set
.pp_joy
	lda #$bf
.pp_set
	sta $dc00
	rts

joy_sample
	ldy #4					; joy_lr strafe half
	lda mouse_en
	bne .js_read
	lda $d419
	cmp #$20
	bcc .js_read
	ldy #0					; turn half
.js_read
	lda #$ff
	sta $dc00
	lda $dc00
	eor #$ff
	and #$1f
	sta joy_pins
	and #$03
	tax
	lda joy_ud,x
	sta keys
	sty kb_rows1
	lda joy_pins
	lsr
	lsr
	and #$03
	ora kb_rows1
	tax
	lda joy_lr,x
	ora keys
	sta keys
	lda joy_pins
	and #$10
	beq .js_rts
	lda #1
	sta in_fire
.js_rts
	rts

joy_ud		!byte 0, KEY_W, KEY_S, KEY_W | KEY_S
joy_lr		!byte 0, KEY_J, KEY_L, KEY_J | KEY_L
		!byte 0, KEY_A, KEY_D, KEY_A | KEY_D
move_key	!byte KEY_W, KEY_S, KEY_A, KEY_D, KEY_J, KEY_L

snapshot_input
	ldx #0
.si_ms
	php
	sei
	lda in_fwd,x
	sta hold_fwd,x
	lda in_fwd+1,x
	sta hold_fwd+1,x
	lda #0
	sta in_fwd,x
	sta in_fwd+1,x
	plp
	inx
	inx
	cpx #12
	bcc .si_ms
	ldx #3
-
	lda in_wpn_1,x
	sta key_wpn_1,x
	lda #0
	sta in_wpn_1,x
	dex
	bpl -
	lda in_wpn_pist
	sta key_wpn_pist
	lda #0
	sta in_wpn_pist
	lda in_fire
	sta key_fire
	lda #0
	sta in_fire
	lda #0
	rts

read_input
	jsr snapshot_input
	lda #0
	sta wish_dx
	sta wish_dxh
	sta wish_dz
	sta wish_dzh

	lda hold_turn_r + 1
	cmp hold_turn_l + 1
	bne .tcmp
	lda hold_turn_r
	cmp hold_turn_l
.tcmp
	beq .tnone
	bcs .tright
	sec
	lda hold_turn_l
	sbc hold_turn_r
	sta vel_ms
	lda hold_turn_l + 1
	sbc hold_turn_r + 1
	sta vel_msh
	jsr turn_deliver
	eor #$ff
	clc
	adc #1
	clc
	adc yaw
	sta yaw
	jmp .tnone
.tright
	sec
	lda hold_turn_r
	sbc hold_turn_l
	sta vel_ms
	lda hold_turn_r + 1
	sbc hold_turn_l + 1
	sta vel_msh
	jsr turn_deliver
	clc
	adc yaw
	sta yaw
.tnone
	lda mouse_en
	bne .m_go
	rts
.m_go
	php
	sei
	lda dt_msh
	cmp #8
	bcs .m_lsat
	asl
	asl
	asl
	asl
	asl
	sta mouse_lim
	lda dt_ms
	lsr
	lsr
	lsr
	ora mouse_lim
	bne .m_lset
	lda #1
	bne .m_lset
.m_lsat
	lda #255
.m_lset
	sta mouse_lim
	lda mouse_turn
	and #3
	sta mouse_rem
	lda mouse_turn_h
	cmp #$80
	ror mouse_turn_h
	ror mouse_turn
	lda mouse_turn_h
	cmp #$80
	ror mouse_turn_h
	ror mouse_turn
	lda mouse_turn_h
	bmi .m_neg
	bne .m_pclamp
	lda mouse_turn
	cmp mouse_lim
	bcc .m_apply
.m_pclamp
	lda #0
	sta mouse_rem
	lda mouse_lim
	bne .m_apply
.m_neg
	lda mouse_lim
	eor #$ff
	clc
	adc #1
	sta mouse_lim
	lda mouse_turn_h
	cmp #$ff
	bne .m_nclamp
	lda mouse_turn
	cmp mouse_lim
	bcs .m_apply
.m_nclamp
	lda #0
	sta mouse_rem
	lda mouse_lim
.m_apply
	clc
	adc yaw
	sta yaw
	lda mouse_rem
	sta mouse_turn
	lda #0
	sta mouse_turn_h
	plp
	rts

turn_deliver
	lda vel_ms
	sta pp_tmp_l
	lda vel_msh
	sta pp_tmp_h
	lda #0
	sta hud_n
	ldx #6
.tdsh
	asl pp_tmp_l
	rol pp_tmp_h
	rol hud_n
	dex
	bne .tdsh
	clc
	lda turn_acc_l
	adc pp_tmp_l
	sta turn_acc_l
	lda turn_acc_h
	adc pp_tmp_h
	sta pp_tmp_h
	lda hud_n
	adc #0
	sta hud_n
	lda pp_tmp_h
	and #3
	sta turn_acc_h
	lda pp_tmp_h
	lsr
	lsr
	sta pp_tmp_l
	lda hud_n
	asl
	asl
	asl
	asl
	asl
	asl
	ora pp_tmp_l
	ldx hud_n
	cpx #4
	bcc +
	lda #255
+
	rts
