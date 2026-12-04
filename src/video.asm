; Video scenario runner. Assembled only with VIDEO = 1 (tools/video_build.py builds that
; in build/video/tree; the normal builds never see this file's code).
;
; Each scenario: level + room, player position / yaw / loadout, the kept enemy slots of the
; level (all others EN_GONE), barrels placed in the room's own thing slots, hidden things,
; then a timed list of hold bits. Tables: video_data.asm (tools/video_gen.py, SoA).
;
; Hooks (all !if VIDEO):
;   doom_main start      level_num = scenario 0's level (video_init)
;   loader play_up2      video_apply after world_init, before maybe_stream_room
;   input_core read_input video_snapshot replaces snapshot_input
;   doom_main main       video_enemies (frozen while waiting / done), loop ends in video_main
;   enemy attack entries video_atk_ok gates EN_ATTACK while vid_atk_* runs
;   enemies_update      skips the think of an enemy while vid_hold_* runs
!zone video

; A = level_num for the first load. X, Y kept.
video_init
	lda #0
	sta vid_idx
	sta vid_wpend
	sta mouse_en				; scripted turns only
	lda vs_level
	rts

; play_up2, after world_init: place everything for vid_idx. Before maybe_stream_room, so the
; room's pose banks are the kept enemies' types.
video_apply
	ldx vid_idx
	lda vs_room,x
	sta vid_room
	jsr set_room_idx
	ldx vid_idx
	lda vs_xh,x
	sta cam_xh
	lda vs_xl,x
	sta cam_xl
	lda vs_zh,x
	sta cam_zh
	lda vs_zl,x
	sta cam_zl
	lda vs_yaw,x
	sta yaw
	lda #0
	sta pitch
	sta cam_yl
	lda vs_floor,x
	sta floor_y
	clc
	adc #EYE_HEIGHT
	sta cam_yh

	lda vs_hp,x
	sta player_hp
	lda vs_arm,x
	sta player_armour
	lda vs_armk,x
	sta combat_armor
	lda vs_keys,x
	sta have_keys
	lda vs_have,x
	sta have_wpn
	lda vs_bul,x
	sta ammo_bullets
	lda vs_shl,x
	sta ammo_shells
	lda vs_rkt,x
	sta ammo_rockets
	lda vs_pack,x
	sta have_pack
	lda vs_god,x
	sta god_mode
	lda vs_wait,x
	sta vid_mode
	lda #0
	sta pu_kind
	sta pu_ms_l
	sta pu_ms_h
	sta mouse_en
	lda #1
	sta vid_wpend
	lda #$ff
	sta cur_weapon				; force the switch (reset_loadout)
	lda vs_cur,x
	tax
	jsr switch_weapon			; video_gen.py checked it is owned

	; Every enemy slot gone, then the kept ones.
	ldx #0
.va_gone
	cpx map_nenemies
	bcs .va_en
	lda #EN_GONE
	sta en_state,x
	lda #0
	sta vid_atk_l,x
	sta vid_atk_h,x
	sta vid_hold_l,x
	sta vid_hold_h,x
	sta vid_wake,x
	inx
	bne .va_gone
.va_en
	ldx vid_idx
	lda vs_en_o,x
	sta vid_rec
	lda vs_en_o+1,x
	sta vid_end
.va_enl
	ldy vid_rec
	cpy vid_end
	bcc +
	jmp .va_th
+
	ldx ve_slot,y
	lda ve_x,y
	+sta_mx en_x
	lda ve_y,y
	+sta_mx en_y
	lda ve_z,y
	+sta_mx en_z
	lda ve_rot,y				; init_enemies already made en_rot 0..255
	+sta_mx en_rot
	lda vid_room
	+sta_mx en_room
	lda ve_dir,y
	sta en_dir,x
	lda ve_atk_l,y
	sta vid_atk_l,x
	lda ve_atk_h,y
	sta vid_atk_h,x
	lda ve_hold_l,y
	sta vid_hold_l,x
	lda ve_hold_h,y
	sta vid_hold_h,x
	lda ve_wake,y
	sta vid_wake,x
	lda #EN_IDLE
	sta en_state,x
	lda #0
	sta en_frame,x
	sta en_timer,x
	sta en_timer_h,x
	sta en_step,x
	sta en_step_h,x
	sta en_pain_i,x
	+ldy_mx en_type
	lda enemy_hp_init,y
	sta en_hp,x
	inc vid_rec
	jmp .va_enl

	; Barrels: thing slots of this room, re-typed and moved.
.va_th
	ldx vid_idx
	lda vs_th_o,x
	sta vid_rec
	lda vs_th_o+1,x
	sta vid_end
.va_thl
	ldy vid_rec
	cpy vid_end
	bcs .va_hd
	ldx vt_slot,y
	lda vt_type,y
	+sta_mx th_type
	lda vt_x,y
	+sta_mx th_x
	lda vt_y,y
	+sta_mx th_y
	lda vt_z,y
	+sta_mx th_z
	lda #0
	sta th_taken,x
	inc vid_rec
	jmp .va_thl

.va_hd
	ldx vid_idx
	lda vs_hd_o,x
	sta vid_rec
	lda vs_hd_o+1,x
	sta vid_end
.va_hdl
	ldy vid_rec
	cpy vid_end
	bcs .va_st
	ldx vh_slot,y
	lda #1
	sta th_taken,x
	inc vid_rec
	jmp .va_hdl

.va_st
	lda #VID_SEED				; after init_enemies' own reseed
	sta random8
	ldx vid_idx
	lda vs_st_o,x
	sta vid_step
	jsr video_load_step
	jsr update_floor
	jmp sync_eye

; vid_step -> vid_ms / vid_bits; a step that names a weapon switches to it now.
video_load_step
	ldy vid_step
	lda vp_ms_l,y
	sta vid_ms_l
	lda vp_ms_h,y
	sta vid_ms_h
	lda vp_bits,y
	sta vid_bits
	lda vp_wpn,y
	bmi .vls_rts				; $ff: none
	tax
	jmp switch_weapon
.vls_rts
	rts

; snapshot_input in VIDEO builds: the player's input is dropped (fire is kept in vid_fire for
; the wait), hold_* = dt for each held bit of the step, key_fire from bit 6.
video_snapshot
	lda in_fire
	sta vid_fire
	lda #0
	ldx #11
.vs_clr
	sta in_fwd,x
	dex
	bpl .vs_clr
	ldx #3
.vs_wpn
	sta in_wpn_1,x
	sta key_wpn_1,x
	dex
	bpl .vs_wpn
	sta in_wpn_pist
	sta key_wpn_pist
	sta in_fire
	lda vid_mode
	beq +
	lda #0					; waiting / done: nothing held
	beq .vs_bits
+
	lda vid_bits
.vs_bits
	sta vid_tmp
	ldx #0
.vs_hold
	lsr vid_tmp
	lda #0
	tay
	bcc .vs_set
	lda dt_ms
	ldy dt_msh
.vs_set
	sta hold_fwd,x
	tya
	sta hold_fwd+1,x
	inx
	inx
	cpx #12
	bcc .vs_hold
	lsr vid_tmp				; bit 6: fire
	lda #0
	rol
	sta key_fire
	rts

; main: enemies_update unless frozen (waiting for fire, or past the last scenario).
video_enemies
	lda vid_mode
	bne +
	jmp enemies_update
+
	rts

; C=1 enemy X may enter its attack now. Preserves X.
video_atk_ok
	lda vid_atk_l,x
	ora vid_atk_h,x
	beq +
	clc
	rts
+
	sec
	rts

; End of the main loop (in place of jmp main): wait for fire, or run the clock.
video_main
	lda vid_mode
	beq .vm_run
	cmp #1
	bne .vm_main				; done: hold the last frame
	lda vid_fire
	beq .vm_main
	lda #0
	sta vid_mode
.vm_main
	jmp main

.vm_run
	lda vid_wpend
	beq .vm_atk
	lda #0
	sta vid_wpend
	jsr video_wake

	; attack hold-offs and stand-still clocks (one loop: lo/hi tables are 2 * ENEMY_MAX);
	; $FFFF never runs down
.vm_atk
	ldx #0
.vm_al
	cpx #2 * ENEMY_MAX
	bcs .vm_step
	lda vid_atk_l,x
	and vid_atk_h,x
	cmp #$ff
	beq .vm_an
	lda vid_atk_l,x
	ora vid_atk_h,x
	beq .vm_an
	sec
	lda vid_atk_l,x
	sbc dt_ms
	sta vid_atk_l,x
	lda vid_atk_h,x
	sbc dt_msh
	sta vid_atk_h,x
	bcs .vm_an
	lda #0
	sta vid_atk_l,x
	sta vid_atk_h,x
.vm_an
	inx
	bne .vm_al

.vm_step
	sec
	lda vid_ms_l
	sbc dt_ms
	sta vid_ms_l
	lda vid_ms_h
	sbc dt_msh
	sta vid_ms_h
	bcc .vm_next				; ran past the end
	ora vid_ms_l
	bne .vm_main				; time left
.vm_next
	inc vid_step
	ldx vid_idx
	lda vid_step
	cmp vs_st_o+1,x
	bcs .vm_scen
	jsr video_load_step
	jmp main
.vm_scen
	inx
	cpx #VID_N
	bcs .vm_done
	stx vid_idx
	jmp video_next
.vm_done
	lda #2
	sta vid_mode
	jmp main

; Kept enemies marked awake go to alert (sight cue, then approach), as eu_idle does.
video_wake
	ldx #0
.vw_l
	cpx map_nenemies
	bcs .vw_rts
	lda vid_wake,x
	beq .vw_n
	lda en_state,x
	cmp #EN_IDLE
	bne .vw_n
	stx enemy_idx
	jsr enemy_enter_alert
	ldx enemy_idx
.vw_n
	inx
	bne .vw_l
.vw_rts
	rts

; Load vid_idx's level (again) and start it: restart_level -> play_up2 -> video_apply.
video_next
	sei
	ldx vid_idx
	lda vs_level,x
	sta level_num
	jsr restart_level
	bcc +
	jmp load_fail_hang
+
	jmp main

!source "video_data.asm"
