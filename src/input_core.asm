; Platform-neutral input: hold-ms accumulators -> turn / wish. The IRQ feeds
; in_* via irq_add_ms. Shared by the A8 and BBC builds.

; Y = 0,2,4,… offset from in_fwd; add sample_ms, saturate at 65535.
irq_add_ms
	clc
	lda in_fwd,y
	adc sample_ms
	sta in_fwd,y
	lda in_fwd+1,y
	adc #0
	sta in_fwd+1,y
	bcc .iam_ok
	lda #$ff
	sta in_fwd,y
	sta in_fwd+1,y
.iam_ok
	rts

; Snapshot then build turn + wish from hold_*.
read_input
!if VIDEO {
	jsr video_snapshot			; scripted holds (video.asm); 0 bytes on the BBC LO segment
} else {
	jsr snapshot_input
}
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
	; ticks = sum / 2 (remainder carried), clamped to dt/8 (2x stick).
	lda dt_msh				; dt >= 2048 ms wraps: one tiny-limit frame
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
	lda #1					; never a zero limit
.m_lset
	sta mouse_lim
	; mouse_turn is free-running and only the DLI writes it. Read a consistent
	; pair (hi, lo, hi again) and keep our own base: masking NMIEN here could
	; swallow a DLI and slip dli_phase off the seam.
.m_rd
	lda mouse_turn_h
	sta m_snap_h
	lda mouse_turn
	sta m_snap
	lda mouse_turn_h
	cmp m_snap_h
	bne .m_rd
	sta m_end_h
	lda m_snap
	sta m_end
	sec					; delta = sum - base
	sbc m_base
	sta m_snap
	lda m_snap_h
	sbc m_base_h
	sta m_snap_h
	lda m_snap
	and #1
	sta mouse_rem
	lda m_snap_h				; arithmetic >> 1
	cmp #$80
	ror m_snap_h
	ror m_snap
	lda m_snap_h
	bmi .m_neg
	bne .m_pclamp
	lda m_snap
	cmp mouse_lim
	bcc .m_apply				; below the limit: A = ticks
.m_pclamp
	lda #0
	sta mouse_rem				; clamped: drop the excess, no wind-up
	lda mouse_lim
	bne .m_apply
.m_neg
	lda mouse_lim				; mouse_lim = -limit from here on
	eor #$ff
	clc
	adc #1
	sta mouse_lim
	lda m_snap_h
	cmp #$ff
	bne .m_nclamp
	lda m_snap
	cmp mouse_lim
	bcs .m_apply				; ticks >= -limit: A = ticks
.m_nclamp
	lda #0
	sta mouse_rem
	lda mouse_lim
.m_apply
	clc
	adc yaw
	sta yaw
	sec					; base = sum - remainder (clamped: remainder is 0)
	lda m_end
	sbc mouse_rem
	sta m_base
	lda m_end_h
	sbc #0
	sta m_base_h
	rts

snapshot_input
	ldx #0
.si_ms
	lda in_fwd,x
	sta hold_fwd,x
	lda in_fwd+1,x
	sta hold_fwd+1,x
	lda #0
	sta in_fwd,x
	sta in_fwd+1,x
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
