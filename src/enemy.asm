; Enemy AI — room-scoped state machine (idle/alert/approach/attack/pain/death)
!zone enemy

; Dir deltas — octants match yaw/32 (0=+Z, 2=+X, 4=-Z, 6=-X)
en_dx
	!byte 0, 1, 1, 1, 0, $ff, $ff, $ff
en_dz
	!byte 1, 1, 0, $ff, $ff, $ff, 0, 1
en_opp
	!byte 4, 5, 6, 7, 0, 1, 2, 3

; This type's CUE_SHOOT id, copied from the cue block while scanning clip events.
cue_shoot_id	!byte $ff

; Facing half-plane for sight. 0=any, 1=need+, $ff=need-
cs_need_dx = en_dx
cs_need_dz = en_dz

enemies_update
!if PLATFORM = PLAT_A2 {
	jsr tick_poll
}
	; tick anim accumulator → advance frames / one-shot transitions
	clc
	lda anim_acc_l
	adc dt_ms
	sta anim_acc_l
	lda anim_acc_h
	adc dt_msh
	sta anim_acc_h
.eu_anim
	lda anim_acc_h
	cmp #>ANIM_MS
	bcc .eu_think
	bne .eu_astep
	lda anim_acc_l
	cmp #<ANIM_MS
	bcc .eu_think
.eu_astep
	sec
	lda anim_acc_l
	sbc #<ANIM_MS
	sta anim_acc_l
	lda anim_acc_h
	sbc #>ANIM_MS
	sta anim_acc_h
	jsr enemy_anim_step
	jmp .eu_anim

.eu_think
	ldx #0
.eu_lp
	cpx	map_nenemies
	bcc .eu_cont
	jmp .eu_done
.eu_cont
	stx enemy_idx
	lda en_state,x
	cmp #EN_GONE
	beq .eu_skip
	+lda_mx en_room
	cmp room_idx
	bne .eu_skip
!if VIDEO {
	lda vid_hold_l,x			; video.asm: placed enemy stands still (still takes damage)
	ora vid_hold_h,x
	bne .eu_skip
}
.eu_do
	lda en_state,x
	tay
	lda eu_state_lo,y
	sta rot0
	lda eu_state_hi,y
	sta rot1
	jmp (rot0)
.eu_skip
	jmp eu_next

eu_state_lo
	!byte <eu_idle, <eu_idle, <eu_next, <eu_approach, <eu_next
	!byte <eu_next, <eu_next, <eu_next, <eu_next
eu_state_hi
	!byte >eu_idle, >eu_idle, >eu_next, >eu_approach, >eu_next
	!byte >eu_next, >eu_next, >eu_next, >eu_next
; alert / attack / pain / dying / dead / gone do nothing per think.

; ------------------------------------------------------------------
eu_idle
	ldx enemy_idx
	+ldy_mx en_type
	lda AI_ENTRY_HI,y
	beq .eu_id_own
	lda #AI_CMD_IDLE
	jsr ai_invoke
	cmp #AI_CMD_IDLE		; entry left A alone → not its idle
	beq .eu_id_own
	jmp eu_next
.eu_id_own
	ldx enemy_idx
	lda en_timer,x
	ora en_timer_h,x
	beq .eu_id_sight
	jsr en_timer_sub
	bcc .eu_id_retry
.eu_id_held
	lda gunshot_wake
	bne .eu_id_retry
	jmp eu_next
.eu_id_retry
	ldx enemy_idx
	lda #0
	sta en_timer,x
	sta en_timer_h,x
	jsr enemy_in_wake
	bcc .eu_id_goap
	jmp eu_next
.eu_id_goap
	jsr enemy_enter_approach
	jmp eu_next
.eu_id_sight
	lda gunshot_wake
	bne .eu_wake
	jsr enemy_in_wake
	bcc .eu_id_see
	jmp eu_next
.eu_id_see
	jsr enemy_facing_ok
	bcs .eu_wake
	jmp eu_next
.eu_wake
	jsr enemy_enter_alert
	jmp eu_next

; ------------------------------------------------------------------
eu_approach
	ldx enemy_idx
	lda en_timer,x
	ora en_timer_h,x
	beq .eu_ap_step
	jsr en_timer_sub
.eu_ap_step
	+ldy_mx en_type
	lda #AI_CMD_APPROACH_MOVE
	jsr ai_invoke
	cmp #AI_AP_STAND
	beq .eu_ap_rng
	cmp #AI_AP_NEXT
	bne .eu_ap_acc
	jmp eu_next
.eu_ap_acc
	clc
	lda en_step,x
	adc dt_ms
	sta en_step,x
	lda en_step_h,x
	adc dt_msh
	sta en_step_h,x
.eu_ap_slp
	lda en_step_h,x
	bne .eu_ap_go
	lda en_step,x
	cmp #ENEMY_STEP_MS
	bcc .eu_ap_rng
.eu_ap_go
	sec
	lda en_step,x
	sbc #ENEMY_STEP_MS
	sta en_step,x
	lda en_step_h,x
	sbc #0
	sta en_step_h,x
	jsr enemy_try_step
	ldx enemy_idx
	jmp .eu_ap_slp
.eu_ap_rng
	jsr enemy_chebyshev
	jsr enemy_cmp_range
	beq .eu_ap_atk
	bcc .eu_ap_atk
	jmp eu_next
.eu_ap_atk
	lda en_timer,x
	ora en_timer_h,x
	beq .eu_ap_ready
	jmp eu_next
.eu_ap_ready
	+ldy_mx en_type
	lda #AI_CMD_APPROACH_ATTACK
	jsr ai_invoke
	jmp eu_next

; ------------------------------------------------------------------
; X = enemy. en_timer -= dt. C=1 still running; C=0 elapsed (timer zeroed).
en_timer_sub
	sec
	lda en_timer,x
	sbc dt_ms
	sta en_timer,x
	lda en_timer_h,x
	sbc dt_msh
	sta en_timer_h,x
	bcs .ent_rts
	lda #0
	sta en_timer,x
	sta en_timer_h,x
	clc
.ent_rts
	rts

eu_next
	ldx enemy_idx
	inx
	cpx	map_nenemies
	bcs .eu_done
	jmp .eu_lp
.eu_done
	lda #0
	sta gunshot_wake
	jmp enemy_push_tick

; ------------------------------------------------------------------
; Advance one anim frame for all non-gone enemies; handle one-shot ends.
enemy_anim_step
!if PLATFORM = PLAT_A2 {
	jsr tick_poll
}
	lda doom_anim_ph
	eor #1
	sta doom_anim_ph
	ldx #0
.eas_lp
	cpx	map_nenemies
	bcc .eas_go
	rts
.eas_go
	stx enemy_idx
	lda #0
	sta en_sfx_armed
	lda en_state,x
	cmp #EN_GONE
	bne +
	jmp .eas_nx
+
	cmp #EN_DEAD
	bne +
	jmp .eas_nx
+
	+lda_mx en_room
	cmp room_idx
	beq +
	jmp .eas_nx
+
.eas_step
	+lda_mx en_type
	cmp #ENT_POSS
	beq .eas_slow
	cmp #ENT_BARON
	beq .eas_slow
	cmp #ENT_PINKY
	beq .eas_slow
	cmp #ENT_IMP
	bne .eas_frame
.eas_slow
	lda doom_anim_ph
	beq .eas_nx			; Doom types advance every other ANIM_MS
.eas_frame
	lda en_frame,x
	sta en_sfx_old
	lda #1
	sta en_sfx_armed
	lda en_state,x
	cmp #EN_IDLE
	bne +
	jmp .eas_loop
+
	cmp #EN_APPROACH
	bne +
	jmp .eas_run
+
	cmp #EN_ALERT
	beq .eas_oneshot
	cmp #EN_ATTACK
	beq .eas_oneshot
	cmp #EN_PAIN
	beq .eas_oneshot
	cmp #EN_DYING
	bne .eas_n
	jmp .eas_die
.eas_n
	lda en_sfx_armed
	beq .eas_nx
	jsr enemy_play_clip_sfx
.eas_nx
	ldx enemy_idx
	inx
	jmp .eas_lp

.eas_loop
	jsr ldy_slot
	inc en_frame,x
	lda en_frame,x
	cmp enemy_stand_len,y
	bcs +
	jmp .eas_n
+
	lda #0
	sta en_frame,x
	jmp .eas_n
.eas_run
	jsr ldy_slot
	inc en_frame,x
	lda en_frame,x
	cmp enemy_run_len,y
	bcc +
	lda #0
	sta en_frame,x
+
	jmp .eas_n
.eas_oneshot
	+ldy_mx en_type
	inc en_frame,x
	lda en_frame,x
	pha
	lda en_state,x
	cmp #EN_ALERT
	beq .eas_alen
	cmp #EN_ATTACK
	beq .eas_atlen
	pla
	jsr pain_var_off
	cmp enemy_pain_len,y
	bcs +
	jmp .eas_n
+
	jsr enemy_enter_approach
	jmp .eas_n
.eas_alen
	pla
	ldx enemy_idx
	jsr ldy_slot
	cmp enemy_alert_len,y
	bcs +
	jmp .eas_n
+
	jsr enemy_enter_approach
	jmp .eas_n
.eas_atlen
	jsr ldy_slot
	lda enemy_fire_frame,y
	bmi .eas_atlen_go			; $ff = none
	cmp en_sfx_old
	beq .eas_atlen_go			; already were on fire frame
	bcc .eas_atlen_go			; fire < old → already past
	sta rot1
	pla
	pha
	cmp rot1
	bcc .eas_atlen_go			; new < fire → not yet
	+ldy_mx en_type
	lda #AI_CMD_FIRE
	jsr ai_invoke
.eas_atlen_go
	pla
	ldx enemy_idx
	jsr ldy_slot
	cmp enemy_attack_len,y
	bcs +
	jmp .eas_n
+
	ldx enemy_idx
	+ldy_mx en_type
	lda #AI_CMD_ATTACK_END
	jsr ai_invoke
	jmp .eas_n
.eas_die
	inc en_frame,x
	+ldy_mx en_type
	lda AI_ENTRY_HI,y
	beq .eas_die_nsc
	lda #AI_CMD_DYING_STEP
	jsr ai_invoke
	ldx enemy_idx
	+ldy_mx en_type
.eas_die_nsc
	lda en_frame,x
	jsr pain_var_off
	cmp enemy_death_len,y
	bcs +
	jmp .eas_n
+
	; past end → last frame stays in EN_DEAD
	lda enemy_death_len,y
	sec
	sbc #1
	sta en_frame,x
	lda #EN_DEAD
	sta en_state,x
	jmp .eas_n

; ------------------------------------------------------------------
; C=0 if Chebyshev is inside this enemy's wake distance.
enemy_in_wake
	jsr enemy_chebyshev
	cmp #ENEMY_DETECT + 1
	rts

; A = Chebyshev |dx|,|dz| max vs player (cam_xh/zh). X = enemy_idx
enemy_chebyshev
	ldx enemy_idx
	+lda_mx en_x
	sec
	sbc cam_xh
	bcs +
	eor #$ff
	clc
	adc #1
+
	sta rot0
	+lda_mx en_z
	sec
	sbc cam_zh
	bcs +
	eor #$ff
	clc
	adc #1
+
	cmp rot0
	bcs +
	lda rot0
+
	rts

; A = distance, X = enemy. Flags as cmp distance, enemy_range[slot].
; A is the distance again. X preserved. Clobbers meta_scratch, not rot*.
enemy_cmp_range
	sta meta_scratch
	jsr ldy_slot
	lda meta_scratch
	cmp enemy_range,y
	rts

; C=1 player in facing half-plane (or very close)
enemy_facing_ok
	ldx enemy_idx
	jsr enemy_chebyshev
	cmp #2
	bcc .efo_yes			; adjacent — skip facing
	lda cam_xh
	sec
	+sbc_mx en_x
	sta rot0				; dx toward player
	lda cam_zh
	sec
	+sbc_mx en_z
	sta rot1				; dz
	ldy en_dir,x
	lda cs_need_dx,y
	beq .efo_z
	bmi .efo_ndx
	lda rot0
	beq .efo_z
	bpl .efo_z
	clc
	rts
.efo_ndx
	lda rot0
	beq .efo_z
	bmi .efo_z
	clc
	rts
.efo_z
	lda cs_need_dz,y
	beq .efo_yes
	bmi .efo_ndz
	lda rot1
	beq .efo_yes
	bpl .efo_yes
	clc
	rts
.efo_ndz
	lda rot1
	beq .efo_yes
	bmi .efo_yes
	clc
	rts
.efo_yes
	sec
	rts

; ------------------------------------------------------------------
; Wolf-style dodge: pick en_dir toward player (diagonal first)
select_dodge_dir
	ldx enemy_idx
	lda en_dir,x
	tay
	lda en_opp,y
	sta ai_turn
	lda cam_xh
	sec
	+sbc_mx en_x
	sta dodge_dx
	lda cam_zh
	sec
	+sbc_mx en_z
	sta dodge_dz
	lda dodge_dx
	bmi .sdd_wx
	bne .sdd_ex
.sdd_wx
	lda #6
	sta ai_dirtry
	lda #2
	sta ai_dirtry+2
	bne .sdd_y
.sdd_ex
	lda #2
	sta ai_dirtry
	lda #6
	sta ai_dirtry+2
.sdd_y
	lda dodge_dz
	bmi .sdd_nz
	bne .sdd_sz
.sdd_nz
	; dz < 0 → toward -Z (4); A must stay nonzero for bne
	lda #0
	sta ai_dirtry+3
	lda #4
	sta ai_dirtry+1
	bne .sdd_diag
.sdd_sz
	; dz > 0 → toward +Z (0)
	lda #0
	sta ai_dirtry+1
	lda #4
	sta ai_dirtry+3
.sdd_diag
	jsr .sdd_setdiag
	; abs compare for axis swap. Signs are already in ai_dirtry.
	lda dodge_dx
	bpl +
	eor #$ff
	clc
	adc #1
+
	sta dodge_dx
	lda dodge_dz
	bpl +
	eor #$ff
	clc
	adc #1
+
	sta dodge_dz
	cmp dodge_dx
	bcc .sdd_ord			; |dz| < |dx| — X already major
	lda ai_dirtry
	pha
	lda ai_dirtry+1
	sta ai_dirtry
	pla
	sta ai_dirtry+1
	lda ai_dirtry+2
	pha
	lda ai_dirtry+3
	sta ai_dirtry+2
	pla
	sta ai_dirtry+3
.sdd_ord
	; Grunt too close: prefer away (swap toward↔away, rebuild diag)
	ldx enemy_idx
	+ldy_mx en_type
	cpy #ENT_BARON
	beq .sdd_zig			; baron closes, doesn't back off
	jsr enemy_chebyshev
	cmp #GRUNT_BACKOFF + 1
	bcs .sdd_zig
	lda ai_dirtry
	pha
	lda ai_dirtry+2
	sta ai_dirtry
	pla
	sta ai_dirtry+2
	lda ai_dirtry+1
	pha
	lda ai_dirtry+3
	sta ai_dirtry+1
	pla
	sta ai_dirtry+3
	jsr .sdd_setdiag
.sdd_zig
	; diagonal-first + random toward/away shuffle (zigzag)
	jsr rnd8
	bmi .sdd_try
	lda ai_dirtry
	pha
	lda ai_dirtry+1
	sta ai_dirtry
	pla
	sta ai_dirtry+1
	lda ai_dirtry+2
	pha
	lda ai_dirtry+3
	sta ai_dirtry+2
	pla
	sta ai_dirtry+3
.sdd_try
	lda #4				; diagonal first
	sta dodge_i
.sdd_lp
	ldx dodge_i
	lda ai_dirtry,x
	cmp ai_turn
	beq .sdd_n
	jsr enemy_probe_dir
	bcc .sdd_n
	ldx enemy_idx
	lda ai_probe
	jmp enemy_set_geom
.sdd_n
	inc dodge_i
	lda dodge_i
	cmp #5
	bne +
	lda #0
	sta dodge_i
+
	cmp #4
	bne .sdd_lp
	lda ai_turn
	cmp #$ff
	beq .sdd_rts
	jsr enemy_probe_dir
	bcc .sdd_rts
	ldx enemy_idx
	lda ai_probe
	jsr enemy_set_geom
.sdd_rts
	rts

; ai_dirtry+4 from the toward X/Z pair. Clobbers X.
.sdd_setdiag
	lda ai_dirtry
	and #4
	lsr
	pha
	lda ai_dirtry+1
	lsr
	lsr
	tsx
	ora $0101,x
	tay
	pla
	lda .sdd_diag4,y
	sta ai_dirtry+4
	rts
.sdd_diag4
	!byte 1, 3, 7, 5

; A = geometric octant (0=+Z N .. 2=+X E). Mesh yaw = octant*32.
enemy_set_geom
	sta en_dir,x
	asl
	asl
	asl
	asl
	asl
	+sta_mx en_rot
	rts

; Face player: analog yaw → en_rot only (leave en_dir for dodge).
enemy_face_player
	ldx enemy_idx
	lda cam_xh
	sec
	+sbc_mx en_x
	sta rot0
	lda cam_zh
	sec
	+sbc_mx en_z
	sta rot1
	jsr atan2_yaw
	ldx enemy_idx
	+sta_mx en_rot
	rts

; Sight bark, then chase. The alert clip is the stand pose, so EN_ALERT
; looks like idle for the whole clip (possessed ~2 s).
enemy_enter_alert
	ldx enemy_idx
	lda #CUE_SIGHT
	jsr enemy_play_cue
	jmp enemy_enter_approach

; A = CUE_* of enemy_idx's type. Plays it unless the type has none ($FF).
; The cue block heads the type's event table on the pose heap.
; Returns X = enemy_idx. Clobbers A, Y, src_ptr.
enemy_play_cue
	pha
	ldx enemy_idx
	+ldy_mx en_type
	lda enemy_sfx_evt_hi,y
	beq .epq_unbound
	sta src_ptr+1
	lda enemy_sfx_evt_lo,y
	sta src_ptr
	pla
	tay
	lda (src_ptr),y
	cmp #CUE_NONE
	beq .epq_rts
	jsr play_sound
.epq_rts
	ldx enemy_idx
	rts
.epq_unbound
	pla
	rts

; Fire clip events at this logical frame (enter).
enemy_play_clip_sfx_enter
	ldx enemy_idx
	lda #$ff
	sta en_sfx_old
	; fall through

; Events are {logical_frame, id} on the pose heap. Latch old_g < ev <= new_g
; on a forward step; enter (old=$FF) fires ev == new_g. Wrap does not fire.
enemy_play_clip_sfx
	ldx enemy_idx
	+ldy_mx en_type
	lda enemy_sfx_evt_hi,y
	bne +
	rts
+
	sta src_ptr+1
	lda enemy_sfx_evt_lo,y
	sta src_ptr
	ldy #CUE_SHOOT
	lda (src_ptr),y
	sta cue_shoot_id
	jsr enemy_logical_frame
	sty en_sfx_new
	lda en_sfx_old
	cmp #$ff
	beq .epc_scan
	ldx enemy_idx
	cmp en_frame,x
	beq .epc_hold
	bcs .epc_hold
	lda en_frame,x
	sec
	sbc en_sfx_old
	sta en_sfx_old
	lda en_sfx_new
	sec
	sbc en_sfx_old
	sta en_sfx_old
	jmp .epc_scan
.epc_hold
	lda en_sfx_new
	sta en_sfx_old
.epc_scan
	ldy #CUE_N			; event count follows the cue block
	lda (src_ptr),y
	beq .epc_rts
	sta en_sfx_n
	clc
	lda src_ptr
	adc #CUE_N + 1
	sta src_ptr
	bcc .epc_lp
	inc src_ptr+1
.epc_lp
	ldy #0
	lda (src_ptr),y
	ldx en_sfx_old
	cpx #$ff
	bne .epc_step
	cmp en_sfx_new
	bne .epc_skip
	beq .epc_play
.epc_step
	cmp en_sfx_old
	beq .epc_skip
	bcc .epc_skip
	cmp en_sfx_new
	beq .epc_play
	bcs .epc_skip
.epc_play
	iny
	lda (src_ptr),y
	pha
	cmp cue_shoot_id
	bne .epc_noshoot
	cmp #CUE_NONE
	beq .epc_noshoot
	jsr enemy_shoot_cue
.epc_noshoot
	pla
	jsr play_sound
.epc_skip
	clc
	lda src_ptr
	adc #2
	sta src_ptr
	bcc +
	inc src_ptr+1
+
	dec en_sfx_n
	bne .epc_lp
.epc_rts
	ldx enemy_idx
	rts

; A shoot cue just matched. Fire frame $ff means this cue is the shot
; (grunt): AI_CMD_FIRE. A real fire frame stays on the latch. Preserves
; src_ptr for the event scan. Zombie is $ff but has no shoot cue.
enemy_shoot_cue
	ldx enemy_idx
	lda en_state,x
	cmp #EN_ATTACK
	bne .esc_rts
	jsr ldy_slot
	lda enemy_fire_frame,y
	cmp #$ff
	bne .esc_rts
	+ldy_mx en_type
	lda AI_ENTRY_HI,y
	beq .esc_rts
	lda src_ptr
	pha
	lda src_ptr+1
	pha
	lda #AI_CMD_FIRE
	jsr ai_invoke
	pla
	sta src_ptr+1
	pla
	sta src_ptr
	ldx enemy_idx
.esc_rts
	rts

; Zero step so a leap doesn't inherit chase cadence.
enemy_enter_demon_attack
	ldx enemy_idx
!if VIDEO {
	jsr video_atk_ok
	bcs +
	rts
+
}
	lda #EN_ATTACK
	sta en_state,x
	lda #0
	sta en_frame,x
	sta en_step,x
	sta en_step_h,x
	jsr enemy_play_clip_sfx_enter
	ldx enemy_idx
	jmp enemy_face_player

; Generic Grunt-class attack entry. Streamed types call this after policy checks.
enemy_enter_attack
	ldx enemy_idx
!if VIDEO {
	jsr video_atk_ok
	bcs +
	rts
+
}
	lda #EN_ATTACK
	sta en_state,x
	lda #0
	sta en_frame,x
	jmp enemy_face_player

; Enter approach. The type's AI owns the timer and dodge.
; Step phase, run frame and cooldown are jittered so same-room enemies drift apart.
enemy_enter_approach
	stx enemy_idx
	lda #EN_APPROACH
	sta en_state,x
	lda #0
	sta en_step_h,x
	jsr rnd8
	and #ENEMY_STEP_JIT
	sta en_step,x
	jsr ldy_slot
	lda enemy_run_len,y
	beq .eea_fr
	jsr rnd8
-	cmp enemy_run_len,y
	bcc .eea_fr
	sbc enemy_run_len,y
	bcs -
.eea_fr
	sta en_frame,x
	+ldy_mx en_type
	lda #AI_CMD_APPROACH_ENTER
	jsr ai_invoke
	ldx enemy_idx
	lda en_timer,x
	ora en_timer_h,x
	beq .eea_rts			; no cooldown
	jsr rnd8
	clc
	adc en_timer,x
	sta en_timer,x
	bcc .eea_rts
	inc en_timer_h,x
.eea_rts
	rts

; C=1 |floor_y − en_y| ≤ FALL_LEDGE (same floor piece)
enemy_same_floor
	ldx enemy_idx
	lda floor_y
	+cmp_mx en_y
	bcs .esf_pl
	+lda_mx en_y
	sec
	sbc floor_y
	jmp .esf_cmp
.esf_pl
	sec
	+sbc_mx en_y
.esf_cmp
	cmp #FALL_LEDGE + 1
	bcc .esf_yes
	clc
	rts
.esf_yes
	sec
	rts

; A = damage — skill scale, then subtract from player_hp (and armour if any);
; hurt/death SFX; red border flash. god_mode returns before any of that.
; difficulty 0 = x1/2 (min 1), 1 = x1, 2 = x3/2 (cap 255). Before armour.
take_damage
	sta rot0
	lda god_mode
	beq +
	rts
+
	lda player_hp
	bne +
	rts
+
	lda difficulty
	beq .td_half
	cmp #2
	bne .td_live
	lda rot0
	lsr
	clc
	adc rot0
	bcc +
	lda #$ff
+
	sta rot0
	jmp .td_live
.td_half
	lda rot0
	lsr
	bne +
	lda #1
+
	sta rot0
.td_live
	lda player_armour
	beq .td_hp
	lda combat_armor
	bne .td_blue
	lda rot0
	lsr
	lsr				; /4
	sta td_saved
	lda rot0
	lsr
	lsr
	lsr
	lsr				; /16
	clc
	adc td_saved
	jmp .td_saved
.td_blue
	lda rot0
	lsr				; /2
.td_saved
	beq .td_hp			; tiny hit, nothing absorbed
	sta td_saved
	lda rot0
	sec
	sbc td_saved
	sta rot0
	lda player_armour
	sec
	sbc td_saved
	sta player_armour
	cmp #201			; underflow past the 200 cap
	bcc .td_hp
	lda #0
	sta player_armour
	sta combat_armor
.td_hp
	lda player_hp
	sec
	sbc rot0
	bcs +
	lda #0
+
	sta player_hp
.td_flash
	lda #COL_HURT
	sta vic_border
	lda #<HURT_FLASH_MS
	sta hurt_flash_l
	lda #>HURT_FLASH_MS
	sta hurt_flash_h
	jsr hud_ammo
	lda player_hp
	beq .td_death
	lda #SOUND_PLPAIN
	jmp play_sound
.td_death
	dec floor_y			; the eye drops to floor + 1 and bounces (update_fall, doom_main);
	dec floor_y			; update_floor no longer runs, and landing is at floor_y + EYE_HEIGHT
	lda pl_falling			; an airborne eye keeps its speed
	bne +
	lda #1
	sta pl_falling
	lda #0
	sta fall_vl
	sta fall_vh
	sta fall_acc
+	lda #SOUND_PLDETH
	jmp play_sound
td_saved	!byte 0
sg_hit		!byte 0

; Tick red border; IRQ publishes vic_border.
update_hurt_flash
	lda player_hp
	beq .uhf_rts			; dead: the flash holds through the fall
	lda hurt_flash_l
	ora hurt_flash_h
	beq .uhf_rts
	sec
	lda hurt_flash_l
	sbc dt_ms
	sta hurt_flash_l
	lda hurt_flash_h
	sbc dt_msh
	sta hurt_flash_h
	bcs .uhf_rts
	lda #0
	sta hurt_flash_l
	sta hurt_flash_h
	lda #COL_BORDER
	sta vic_border
.uhf_rts
	rts

; Exclusive powerup: one kind, one 30s timer.
update_powerup
	lda pu_kind
	beq .up_rts
	sec
	lda pu_ms_l
	sbc dt_ms
	sta pu_ms_l
	lda pu_ms_h
	sbc dt_msh
	sta pu_ms_h
	bcs .up_rts
	lda #0
	sta pu_kind
	sta pu_ms_l
	sta pu_ms_h
	jmp .up_rts
.up_rts
	rts

; A = dir to probe. C=1 walkable; ai_probe = dir
enemy_probe_dir
	sta ai_probe
	tay
	ldx enemy_idx
	clc
	+lda_mx en_x
	adc en_dx,y
	sta col_x
	clc
	+lda_mx en_z
	adc en_dz,y
	sta col_z
	jmp enemy_pos_ok

; Try step in en_dir; repath if blocked. Also clamp.
enemy_try_step
	ldx enemy_idx
	lda en_dir,x
	jsr enemy_probe_dir
	bcs .ets_ok
	jsr select_dodge_dir
	ldx enemy_idx
	lda en_dir,x
	jsr enemy_probe_dir
	bcc .ets_rts
.ets_ok
	ldx enemy_idx
	lda col_x
	+sta_mx en_x
	lda col_z
	+sta_mx en_z
	lda proc_tmp2
	+sta_mx en_y
	lda en_dir,x
	jsr enemy_set_geom
	jsr enemy_clamp_room
.ets_rts
	rts

; Clamp en_x/z: matching-top rb if standing in one, else room collider.
enemy_clamp_room
	ldx enemy_idx
	+lda_mx en_x
	sta col_x
	+lda_mx en_z
	sta col_z
	jsr enemy_cutout_idx
	bcc .ecr_ncut
	jsr load_box_rb
	jmp clamp_to_box_inset1
.ecr_ncut
	ldx enemy_idx
	+ldy_mx en_room
	jsr room_cols_inset1
	bcs .ecr_rts
	jsr enemy_match_rc
	bcc .ecr_rts
	jsr load_box_rc
	jmp clamp_to_box_inset1
.ecr_rts
	rts

; X = matching-Y collider of en_room. C=1 found.
enemy_match_rc
	ldx enemy_idx
	+lda_mx en_room
	jsr room_mul3
	tax
	jsr .emr_one
	bcs .emr_yes
	inx
	jsr .emr_one
	bcs .emr_yes
	inx
	jsr .emr_one
.emr_yes
	rts
.emr_one
	+lda_mx rc_sx
	beq .emr_no
	ldy enemy_idx
	+lda_mx rc_y
	+cmp_my en_y
	beq .emr_ok
	bcs .emr_hi
	+lda_my en_y
	sec
	+sbc_mx rc_y
	jmp .emr_d
.emr_hi
	sec
	+sbc_my en_y
.emr_d
	cmp #FALL_LEDGE + 1
	bcs .emr_no
.emr_ok
	sec
	rts
.emr_no
	clc
	rts

; Clamp enemy_idx pos to box_* inset 1.
clamp_to_box_inset1
	ldx enemy_idx
	clc
	lda box_x
	adc #1
	sta rot0
	+lda_mx en_x
	cmp rot0
	bcs +
	lda rot0
	+sta_mx en_x
+
	clc
	lda box_x
	adc box_sx
	sec
	sbc #1
	sta rot1
	+lda_mx en_x
	cmp rot1
	bcc +
	lda rot1
	sec
	sbc #1
	+sta_mx en_x
+
	clc
	lda box_z
	adc #1
	sta rot0
	+lda_mx en_z
	cmp rot0
	bcs +
	lda rot0
	+sta_mx en_z
+
	clc
	lda box_z
	adc box_sz
	sec
	sbc #1
	sta rot1
	+lda_mx en_z
	cmp rot1
	bcc .cbi_rts
	lda rot1
	sec
	sbc #1
	+sta_mx en_z
.cbi_rts
	rts

; col_x/col_z vs player. C=1 ok, C=0 newly overlapping.
; Enter-only: start en_x/en_z already overlapping → allow. No rot*.
player_blocks_enemy
	ldx enemy_idx
	lda en_state,x
	cmp #EN_DYING
	bcs .pbe_ok
	+lda_mx en_y
	sta box_y
	lda #ENEMY_CULL_H
	sta box_sy
	jsr player_overlaps_y
	bcc .pbe_ok
	ldx enemy_idx
	jsr set_blk_lim
	lda col_x
	sta box_x
	lda col_z
	sta box_z
	jsr body_vs_cam
	bcc .pbe_ok
	ldx enemy_idx
	+lda_mx en_x
	sta box_x
	+lda_mx en_z
	sta box_z
	jsr body_vs_cam
	bcs .pbe_ok
	clc
	rts
.pbe_ok
	sec
	rts

; col_x/col_z proposed. C=1 ok (inset + solid + dest floor within STEP_UP + cutout).
; Uses enemy Y via cam hack for solid_at.
enemy_pos_ok
	jsr player_blocks_enemy
	bcc .epo_no
	ldx enemy_idx
	+ldy_mx en_room
	jsr room_cols_inset1
	bcc .epo_no
	lda cam_yh
	pha
	+lda_mx en_y
	clc
	adc #EYE_HEIGHT
	sta cam_yh
	ldy #1
	jsr solid_at
	pla
	sta cam_yh
	bcs .epo_no
	jsr enemy_floor_ok
	bcc .epo_no
	jmp enemy_cutout_ok
.epo_no
	clc
	rts

; Dest walkable ≤ en_y+STEP_UP (rc floor, crate top, solid plat).
; C=1 if |proc_tmp2 − en_y| ≤ STEP_UP. Leaves dest Y in proc_tmp2.
enemy_floor_ok
	ldx enemy_idx
	clc
	+lda_mx en_y
	adc #STEP_UP
	sta fb_probe_y
	jsr floor_below
	bcc .efl_no
	ldx enemy_idx
	lda proc_tmp2
	+cmp_mx en_y
	bcs .efl_pl
	+lda_mx en_y
	sec
	sbc proc_tmp2
	jmp .efl_cmp
.efl_pl
	sec
	+sbc_mx en_y
.efl_cmp
	cmp #STEP_UP + 1
	bcc .efl_yes
.efl_no
	clc
	rts
.efl_yes
	sec
	rts

; If standing in a matching-top rb, dest must lie in one (inset 1).
; col_x/z is the dest; the standing test uses en_x/en_z.
enemy_cutout_ok
	lda col_x
	sta proc_tmp4
	lda col_z
	sta proc_tmp5
	ldx enemy_idx
	+lda_mx en_x
	sta col_x
	+lda_mx en_z
	sta col_z
	jsr enemy_cutout_idx
	php
	lda proc_tmp4
	sta col_x
	lda proc_tmp5
	sta col_z
	plp
	bcc .eco_free
	ldx enemy_idx
	+lda_mx en_room
	asl
	tax
	jsr .eco_try
	bcs .eco_yes
	inx
	jsr .eco_try
.eco_yes
	rts
.eco_try
	jsr enemy_rb_top_ok
	bcc .eco_no
	lda proc_tmp4
	sta col_x
	lda proc_tmp5
	sta col_z
	jmp rb_inset1
.eco_no
	rts
.eco_free
	lda proc_tmp4
	sta col_x
	lda proc_tmp5
	sta col_z
	sec
	rts

; X = rb_*. C=1 if occupied and |top − en_y| ≤ FALL_LEDGE.
enemy_rb_top_ok
	+lda_mx rb_sx
	beq .erto_no
	clc
	+lda_mx rb_y
	+adc_mx rb_sy
	ldy enemy_idx
	+cmp_my en_y
	beq .erto_yes
	bcs .erto_hi
	sta proc_tmp3
	+lda_my en_y
	sec
	sbc proc_tmp3
	jmp .erto_d
.erto_hi
	sec
	+sbc_my en_y
.erto_d
	cmp #FALL_LEDGE + 1
	bcs .erto_no
.erto_yes
	sec
	rts
.erto_no
	clc
	rts

; Current col_x/z vs en_room rb_*. C=1 and X = rb index if top matches en_y.
enemy_cutout_idx
	ldx enemy_idx
	+lda_mx en_room
	asl
	tax
	jsr .eci_one
	bcs .eci_yes
	inx
	jsr .eci_one
.eci_yes
	rts
.eci_one
	jsr enemy_rb_top_ok
	bcc .eci_no
	jsr load_box_rb
	jmp point_in_box_xz
.eci_no
	rts

; X = rb index. C=1 if col_x/z inside inset 1.
rb_inset1
	+lda_mx rb_sx
	beq .rbi_no
	lda col_x
	+cmp_mx rb_x
	bcc .rbi_no
	beq .rbi_no
	clc
	+lda_mx rb_x
	+adc_mx rb_sx
	sec
	sbc #1
	cmp col_x
	bcc .rbi_no
	beq .rbi_no
	lda col_z
	+cmp_mx rb_z
	bcc .rbi_no
	beq .rbi_no
	clc
	+lda_mx rb_z
	+adc_mx rb_sz
	sec
	sbc #1
	cmp col_z
	bcc .rbi_no
	beq .rbi_no
	sec
	rts
.rbi_no
	clc
	rts

; C=1 clear LOS (no solid on the segment to the player).
enemy_shot_clear
	ldx enemy_idx
	+lda_mx en_x
	sta ln_ax
	+lda_mx en_y
	clc
	adc #SHOT_MID_H
	sta ln_ay
	+lda_mx en_z
	sta ln_az
	lda cam_xh
	sta ln_bx
	lda cam_yh
	sta ln_by
	lda cam_zh
	sta ln_bz
	+ldy_mx en_room
	jsr line_solids_blocked
	bcs .esc_block
	sec
	rts
.esc_block
	clc
	rts

; X = enemy. Pick en_pain_i = rnd8 % n. A = n.
pick_var_n
	beq .pvn_one
	cmp #1
	beq .pvn_one
	sta rot1
	; rnd8 bit 0 = previous bit 7. Pain chance < $80 leaves bit 7 clear,
	; so the next sample is even and % 2 sticks on variant 0. Copy bit 0 up.
	lda random8
	lsr
	lda random8
	bcc +
	ora #$80
	bne .pvn_st
+
	and #$7f
	bne .pvn_st
	lda #1
.pvn_st
	sta random8
	jsr rnd_mod_rot1
	sta en_pain_i,x
	rts
.pvn_one
	lda #0
	sta en_pain_i,x
	rts

; X = enemy. Pick en_pain_i = rnd8 % enemy_pain_n[type].
pick_pain_var
	jsr ldy_slot
	lda enemy_pain_n,y
	jmp pick_var_n

; X = enemy. Pick en_pain_i = rnd8 % enemy_death_n[slot].
pick_death_var
	jsr ldy_slot
	lda enemy_death_n,y
	jmp pick_var_n

; ------------------------------------------------------------------
; X = enemy. A = damage. Pain chance if survives.
; I'm too young to die (difficulty 0) then x3/2, cap 255.
damage_enemy
	stx enemy_idx
	sta hit_dmg
	lda difficulty
	bne .de_sub
	lda hit_dmg
	lsr
	clc
	adc hit_dmg
	bcc +
	lda #$ff
+
	sta hit_dmg
.de_sub
	lda en_state,x
	cmp #EN_DYING
	bcc .de_hp
	jmp .de_rts
.de_hp
	jsr kb_hit
	lda en_hp,x
	sec
	sbc hit_dmg
	sta en_hp,x
	beq .de_kill
	bcc .de_kill
	; wake idle/alert into combat after hit
	lda en_state,x
	cmp #EN_APPROACH
	bcs .de_roll
	jsr enemy_enter_approach
	ldx enemy_idx
.de_roll
	jsr rnd8
	jsr ldy_slot
	cmp enemy_pain_chance,y
	bcs .de_rts
	jmp .de_pain
.de_pain
	lda #EN_PAIN
	sta en_state,x
	lda #0
	sta en_frame,x
	+ldy_mx en_type
	lda #AI_CMD_PAIN
	jsr ai_invoke
	cmp #AI_CMD_PAIN
	bne .de_wince
	ldx enemy_idx
	jsr pick_pain_var
.de_wince
	lda #CUE_WINCE
	jmp enemy_play_cue
.de_kill
	jsr kb_face
	jmp kill_enemy
.de_rts
	rts

; Knockback: 7 push units = one cell, one cell per KB_TICK_MS, so a full push (31 -> 4
; cells) takes about 500 ms. Independent of animation and of approach steps.
KB_TICK_MS = 125
KB_COST = 7
!if ENEMY_MAX > 24 {
	!error "kb_dp holds 24 enemies"
}

; X = enemy_idx. Resolves the damage source and queues a push (dmg_mode bit0).
kb_hit
	lda dmg_mode
	bmi +
	lda cam_xh
	sta dmg_sx
	lda cam_zh
	sta dmg_sz
+	lda dmg_mode
	and #1
	beq .kh_rts
	ldx enemy_idx
	sec
	+lda_mx en_x
	sbc dmg_sx
	sta rot0
	sec
	+lda_mx en_z
	sbc dmg_sz
	sta rot1
	ora rot0
	beq .kh_rts
	jsr atan2_yaw
	clc
	adc #16
	and #$e0
	pha
	ldx enemy_idx
	lda kb_dp,x
	and #$1f
	sta kb_tmp
	lda hit_dmg
	lsr
	clc
	adc kb_tmp
	cmp #32
	bcc +
	lda #31
+	sta kb_tmp
	pla
	ora kb_tmp
	sta kb_dp,x
	lda kb_any
	bne .kh_rts
	sta kb_acc_l
	sta kb_acc_h
	lda #1
	sta kb_any
.kh_rts
	ldx enemy_idx
	rts

; Killed: face the damage source (kb_hit resolved dmg_sx/dmg_sz).
kb_face
	ldx enemy_idx
	sec
	lda dmg_sx
	+sbc_mx en_x
	sta rot0
	sec
	lda dmg_sz
	+sbc_mx en_z
	sta rot1
	ora rot0
	beq +
	jsr atan2_yaw
	ldx enemy_idx
	+sta_mx en_rot
+	ldx enemy_idx
	rts

; A = damage, X = enemy. Shotgun pellet: source is the player, pushes.
damage_enemy_push
	pha
	lda #1
	bne kb_dmg
; A = damage, X = enemy. Blast at ent_wx/ent_wz (rocket splash, barrel): pushes.
damage_enemy_blast
	pha
	lda ent_wx
	sta dmg_sx
	lda ent_wz
	sta dmg_sz
	lda #$81
kb_dmg
	sta dmg_mode
	pla
	jsr damage_enemy
	lda #0
	sta dmg_mode
	rts

enemy_push_tick
	lda kb_any
	beq .pt_rts
	clc
	lda kb_acc_l
	adc dt_ms
	sta kb_acc_l
	lda kb_acc_h
	adc dt_msh
	sta kb_acc_h
.pt_lp
	lda kb_acc_h
	bne .pt_go
	lda kb_acc_l
	cmp #KB_TICK_MS
	bcc .pt_rts
.pt_go
	sec
	lda kb_acc_l
	sbc #KB_TICK_MS
	sta kb_acc_l
	lda kb_acc_h
	sbc #0
	sta kb_acc_h
	jsr enemy_push_pass
	lda kb_any
	bne .pt_lp
	sta kb_acc_l
	sta kb_acc_h
.pt_rts
	rts

; One cell for every enemy with a pending push. Clears kb_any when none are left.
enemy_push_pass
	lda #0
	sta kb_any
	tax
.pp_lp
	cpx map_nenemies
	bcc .pp_go
	rts
.pp_go
	lda kb_dp,x
	and #$1f
	beq .pp_n
	cmp #KB_COST
	bcs .pp_try
	lda kb_dp,x			; remainder under one cell: drop it
	and #$e0
	sta kb_dp,x
	jmp .pp_n
.pp_try
	lda en_state,x
	cmp #EN_GONE
	beq .pp_zero
	+lda_mx en_room
	cmp room_idx
	bne .pp_n			; not in play: keep it pending
	lda kb_dp,x
	sec
	sbc #KB_COST
	sta kb_dp,x
	stx enemy_idx
	lda kb_dp,x
	lsr
	lsr
	lsr
	lsr
	lsr
	tay
	clc
	+lda_mx en_x
	adc en_dx,y
	sta col_x
	clc
	+lda_mx en_z
	adc en_dz,y
	sta col_z
	jsr enemy_pos_ok
	ldx enemy_idx
	bcc .pp_zero			; blocked: stop pushing
	lda col_x
	+sta_mx en_x
	lda col_z
	+sta_mx en_z
	lda proc_tmp2
	+sta_mx en_y
	jsr enemy_clamp_room
	ldx enemy_idx
	lda kb_dp,x
	and #$1f
	cmp #KB_COST
	bcc .pp_n
	lda #1
	sta kb_any
	jmp .pp_n
.pp_zero
	lda #0
	sta kb_dp,x
.pp_n
	inx
	jmp .pp_lp

; Fist / chainsaw: first hittable enemy in room within PUNCH_HIT_R. C=1 hit.
punch_try_kill
	ldx #0
.atk_lp
	cpx	map_nenemies
	bcs .atk_no
	lda en_state,x
	cmp #EN_DYING
	bcs .atk_n
	+lda_mx en_room
	cmp room_idx
	bne .atk_n
	+lda_mx en_x
	sec
	sbc cam_xh
	bcs +
	eor #$ff
	clc
	adc #1
+
	cmp #PUNCH_HIT_R + 1
	bcs .atk_n
	+lda_mx en_z
	sec
	sbc cam_zh
	bcs +
	eor #$ff
	clc
	adc #1
+
	cmp #PUNCH_HIT_R + 1
	bcs .atk_n
	+lda_mx en_y
	sta box_y
	lda #ENEMY_CULL_H
	sta box_sy
	stx obj_i
	jsr player_overlaps_y
	ldx obj_i
	bcc .atk_n
	jsr rnd8
	lsr
	lsr
	lsr
	lsr
	clc
	adc #1
	jsr damage_enemy
	sec
	rts
.atk_n
	inx
	beq .atk_no
	jmp .atk_lp
.atk_no
	clc
	rts

; A = ceiling (>= 1). Returns A uniform in 1..ceiling. Uses rot1.
; Ceiling 1 stays 1. Remainder matches pick_var_n (0..n−1), then +1.
roll_upto
	cmp #1
	beq .ru_rts
	sta rot1
	jsr rnd_mod_rot1
	clc
	adc #1
.ru_rts
	rts

; A = rnd8 % rot1. X preserved.
rnd_mod_rot1
	jsr rnd8
-	cmp rot1
	bcc +
	sbc rot1
	bcs -
+	rts

; ------------------------------------------------------------------
; Hitscan: mid-body project → |sx−(CX+aim)|≤limit (no screen-Y gate;
; height auto-aims). Pellets replace that limit with the body half-width
; (enemy_block_r) projected at that depth; pistol/chaingun take the larger
; of their band and that half-width. Flat guns roll
; 1..scan_dmg_max on the closest body.
; Shotgun is SHOT_PELLETS pellets, each a uniform random column in
; −SHOT_SPREAD_HALF..+SHOT_SPREAD_HALF−1. Pistol and chaingun are one.
; z in 0..SHOT_Z_MAX-1. Blood splat on a hit; wall splat on a miss.
shotgun_hitscan
	lda #$ff
	sta sg_hit
	lda #0
	sta shot_abs
	ldy #SHOT_PELLETS
.sg_pel
	tya
	pha
	jsr rnd8
	and #SHOT_SPREAD_MASK
	sec
	sbc #SHOT_SPREAD_HALF		; uniform −32..+31
	sta scan_aim
	lda #$ff
	sta scan_hit_y
	lda #SHOT_DMG_ROLL
	sta scan_dmg_max
	lda #SCAN_PELLET
	sta scan_dmg_all
	jsr gun_hitscan
	lda shot_hit_i
	cmp #$ff
	beq .sg_pn
	sta sg_hit
.sg_pn
	pla
	tay
	dey
	bne .sg_pel
	lda #0
	sta scan_aim
	lda #15
	sta scan_jx_mask
	lda #8
	sta scan_jx_bias
	lda #7
	sta scan_jy_mask
	lda #4
	sta scan_jy_bias
	lda sg_hit
	cmp #$ff
	beq .sg_miss
	sta shot_hit_i
	jsr shotgun_hit_splat
	jmp .sg_sw
.sg_miss
	lda shot_abs
	bne .sg_sw
	jsr shotgun_miss_splat
.sg_sw
	lda #SHOT_FAN_X
	sta scan_hit_x
	jsr scan_shoot_switches
	cmp #$ff
	beq .sg_rts
	tax
	jsr fire_switch
.sg_rts
	rts

; Chaingun and pistol differ only in the X band. $2c skips the other lda.
chaingun_hitscan
	lda #CHAIN_HIT_X
	!byte $2c
; One bullet, nearest body in the center band, flat 1..16.
pistol_hitscan
	lda #PISTOL_HIT_X
	sta scan_hit_x
	lda #0
	sta scan_aim
	lda #$ff
	sta scan_hit_y
	lda #PISTOL_DMG_MAX
	sta scan_dmg_max
	lda #SCAN_FLAT
	sta scan_dmg_all
	lda #3
	sta scan_jx_mask
	lda #2
	sta scan_jx_bias
	lda #3
	sta scan_jy_mask
	lda #2
	sta scan_jy_bias
gun_hitscan
	lda #$ff
	sta shot_hit_i
	sta shot_hit_z
	sta shot_th
	jsr load_view_trig
	ldx #0
.sh_lp
	cpx	map_nenemies
	bcc .sh_cont
	jmp .sh_done
.sh_cont
	stx enemy_idx
	lda en_state,x
	cmp #EN_DYING
	bcc .sh_alive
	jmp .sh_n
.sh_alive
	+lda_mx en_room
	cmp room_idx
	beq .sh_room
	jmp .sh_n
.sh_room
	jsr ln_a_from_cam
	ldx enemy_idx
	+lda_mx en_x
	sta ln_bx
	+lda_mx en_y
	clc
	adc #SHOT_MID_H
	sta ln_by
	+lda_mx en_z
	sta ln_bz
	+ldy_mx en_room
	jsr line_solids_blocked
	bcc .sh_vis
	jmp .sh_n				; room solid between camera and enemy
.sh_vis
	ldx enemy_idx
	+lda_mx en_x
	sta ent_wx
	+lda_mx en_y
	clc
	adc #SHOT_MID_H
	sta ent_wy
	+lda_mx en_z
	sta ent_wz
	jsr xform_ent_view
	ldx enemy_idx
	; z_high in [0, SHOT_Z_MAX)
	lda CAM_ZH
	bpl .sh_zpos
	jmp .sh_n
.sh_zpos
	cmp #SHOT_Z_MAX
	bcc .sh_zok
	jmp .sh_n
.sh_zok
	sta gidx				; CAM_ZH for dmg + closest
	bne .sh_proj
	lda CAM_Z
	bne .sh_proj
	jmp .sh_n				; exactly at camera
.sh_proj
	jsr project_cam0_screen
	bcs .sh_on
	jmp .sh_n
.sh_on
	sty rot1				; sy
	; |sx − (SCREEN_CX + scan_aim)| ≤ pellet_hit_lim
	sec
	sbc #SCREEN_CX
	sec
	sbc scan_aim
	bpl .sh_xabs
	eor #$ff
	clc
	adc #1
.sh_xabs
	sta rot0
	jsr pellet_hit_lim
	sta rot2
	lda rot0
	cmp rot2
	beq .sh_xok
	bcs .sh_n
.sh_xok
	lda scan_hit_y
	cmp #$ff
	beq .sh_cone
	lda rot1
	sec
	sbc #SCREEN_YMAX/2
	bpl .sh_yabs
	eor #$ff
	clc
	adc #1
.sh_yabs
	cmp scan_hit_y
	beq .sh_cone
	bcs .sh_n
.sh_cone
	; Cone only. Closest-only guns record the nearest and damage later.
	lda scan_dmg_all
	cmp #SCAN_CONE
	bne .sh_track
	lda gidx
	lsr
	eor #$ff
	sec
	adc scan_dmg_max
	beq .sh_one
	bcs .sh_roll
.sh_one
	lda #1
.sh_roll
	jsr roll_upto
	ldx enemy_idx
	jsr damage_enemy
	ldx enemy_idx
.sh_track
	lda shot_hit_i
	cmp #$ff
	beq .sh_set
	lda gidx
	cmp shot_hit_z
	bcs .sh_n
.sh_set
	ldx enemy_idx
	stx shot_hit_i
	lda gidx
	sta shot_hit_z
.sh_n
	ldx enemy_idx
	inx
	jmp .sh_lp
.sh_done
	lda scan_dmg_all
	cmp #SCAN_PELLET
	bne .sh_notpel
	jsr scan_shoot_barrels
	cmp #$ff
	beq .sh_pel_en
	ldx shot_hit_i
	cpx #$ff
	beq .sh_pel_bp
	cpy shot_hit_z
	bcs .sh_pel_en			; enemy closer or tie
.sh_pel_bp
	tax
	lda #$ff
	sta shot_hit_i
	lda #1
	sta shot_abs
	jsr barrel_explode
	rts
.sh_pel_en
	lda shot_hit_i
	cmp #$ff
	beq .sh_pel_rts
	lda scan_dmg_max
	jsr roll_upto
	clc
	adc #SHOT_DMG_BASE		; 3..10 per pellet
	ldx shot_hit_i
	stx enemy_idx
	jmp damage_enemy_push
.sh_pel_rts
	rts
.sh_notpel
	cmp #SCAN_FLAT
	bne .sh_sw
	jsr scan_shoot_barrels
	cmp #$ff
	beq .sh_sw
	ldx shot_hit_i
	cpx #$ff
	beq .sh_th_win
	tax				; X = barrel
	tya
	sec
	sbc #BARREL_PREF_Z
	bcc .sh_th_winx			; barrel within slack of the camera
	cmp shot_hit_z
	beq .sh_th_winx
	bcs .sh_sw			; enemy more than BARREL_PREF_Z nearer
.sh_th_winx
	txa
.sh_th_win
	sta shot_th
	sty shot_hit_z
	lda #$ff
	sta shot_hit_i
.sh_sw
	jsr scan_shoot_switches		; A = index ($ff none), Y = CAM_ZH
	pha
	cmp #$ff
	beq .sh_splats
	ldx scan_dmg_all
	cpx #SCAN_CONE
	beq .sh_splats			; shotgun: switch and enemies both count
	ldx shot_hit_i
	cpx #$ff
	bne .sh_sw_en
	ldx shot_th
	cpx #$ff
	beq .sh_splats			; miss: switch takes the shot
	cpy shot_hit_z
	bcc .sh_sw_dropbp		; switch strictly closer than the barrel
	pla
	lda #$ff
	pha				; barrel keeps the hit
	jmp .sh_splats
.sh_sw_dropbp
	lda #$ff
	sta shot_th
	jmp .sh_splats
.sh_sw_en
	cpy shot_hit_z
	bcc .sh_sup			; switch strictly closer
	pla
	lda #$ff
	pha				; closer enemy keeps the hit
	jmp .sh_splats
.sh_sup
	lda #$ff
	sta shot_hit_i
.sh_splats
	lda shot_hit_i
	cmp #$ff
	beq .sh_miss
	lda scan_dmg_all
	cmp #SCAN_CONE
	beq .sh_splat			; shotgun already damaged each cone hit
	cmp #SCAN_FLAT
	beq .sh_flat
	lda shot_hit_z
	lsr
	lsr
	eor #$ff
	sec
	adc scan_dmg_max
	beq .sh_none
	bcs .sh_nroll
.sh_none
	lda #1
.sh_nroll
	jsr roll_upto
	ldx shot_hit_i
	stx enemy_idx
	jsr damage_enemy
.sh_splat
	jsr shotgun_hit_splat
	jmp .sh_fired
.sh_flat
	lda scan_dmg_max
	jmp .sh_nroll
.sh_miss
	ldx shot_th
	cpx #$ff
	beq .sh_miss_wall
	jsr barrel_explode
	jmp .sh_fired
.sh_miss_wall
	jsr shotgun_miss_splat
.sh_fired
	pla
	cmp #$ff
	beq .sh_rts
	tax
	jsr fire_switch
.sh_rts
	rts

; A = |sx−CX| limit. Body half-width in px: enemy_block_r × shot_hw_tab[CAM_ZH],
; saturating at $ff. Pellets use it alone (no slop). Pistol and chaingun use
; max(scan_hit_x, body), so the band never shrinks inside a wide/near body.
; X, Y free (sy already in rot1). rot0 and gidx stay.
pellet_hit_lim
	ldx enemy_idx
	jsr ldy_slot			; Y = slot
	lda enemy_block_r,y
	tax				; count = blockR
	ldy CAM_ZH
	lda #0
	cpx #0
	beq .shl_body			; blockR 0: dex/bne would wrap
.shl_add
	clc
	adc shot_hw_tab,y
	bcs .shl_sat
	dex
	bne .shl_add
.shl_body
	ldy scan_dmg_all
	cpy #SCAN_PELLET
	beq .shl_rts
	cmp scan_hit_x
	bcs .shl_rts
	lda scan_hit_x
.shl_rts
	rts
.shl_sat
	lda #$ff
	rts

; Half-width px of a 1-unit radius at CAM_ZH = z: round(100 / (z + 0.5)).
; z = 0 saturates.
shot_hw_tab
!if PLATFORM = PLAT_BBC {			; FOCAL 127: the A8 row below x 127/100
	!byte 255, 85, 51, 37, 28, 23, 19, 17, 15, 14, 13, 11, 10, 9, 9, 8
	!byte 8, 8, 6, 6, 6, 6, 5, 5, 5, 5, 5, 5, 5, 4, 4, 4
} else {
	!byte 255, 67, 40, 29, 22, 18, 15, 13, 12, 11, 10, 9, 8, 7, 7, 6
	!byte 6, 6, 5, 5, 5, 5, 4, 4, 4, 4, 4, 4, 4, 3, 3, 3
}

; Mid-body blood splat on shot_hit_i (view trig loaded).
shotgun_hit_splat
	ldx shot_hit_i
	+lda_mx en_x
	sta ent_wx
	+lda_mx en_y
	clc
	adc #SHOT_MID_H
	sta ent_wy
	+lda_mx en_z
	sta ent_wz
	lda #COL_SPLAT_HIT
	sta splat_col
	lda #0					; jitter about the point's own projection
	jmp splat_spawn

; Camera high bytes → line A endpoint.
ln_a_from_cam
	lda cam_xh
	sta ln_ax
	lda cam_yh
	sta ln_ay
	lda cam_zh
	sta ln_az
	rts

; Miss splat at the nearest room solid (cutout, crate, platform, elevator,
; ramp, or the outer wall). View trig loaded.
shotgun_miss_splat
	jsr ln_a_from_cam
	ldy pitch
	lda COSTAB,y
	sta rot2				; cos pitch
	tay
	lda sn_b
	jsr smul7
	sta ln_bx				; dx
	lda rot2
	tay
	lda cs_b
	jsr smul7
	sta ln_bz				; dz
	ldy pitch
	lda SINTAB,y
	eor #$ff
	clc
	adc #1
	sta ln_by				; dy = −sin pitch
	ldy room_idx
	jsr line_fit_b
	ldy room_idx
	jsr line_solids_hit
	bcs .sms_proj
	rts
.sms_proj
	lda col_x
	sta ent_wx
	lda col_y
	sta ent_wy
	lda col_z
	sta ent_wz
	lda #COL_SPLAT_MISS
	sta splat_col
	lda #SCREEN_CX
	ldy #SCREEN_YMAX/2		; viewport centre = look
	jmp splat_spawn

; Closest barrel in the cone. A = index ($ff none), Y = its CAM_ZH.
; View trig already loaded. Screen X matches a body: scan_aim, scan_hit_x.
; Best index/depth sit in scan_best_i/z across the line and project calls.
scan_shoot_barrels
	lda scan_aim
	sta scan_off
	lda #0				; pellets test the barrel's body width
	ldx scan_dmg_all
	cpx #SCAN_PELLET
	bne +
	lda #1
+	sta sc_body
	lda #$ff
	sta scan_best_i
	sta scan_best_z
	ldx #0
.sb_lp
	cpx	map_nthings
	bcs scan_best_ret
	stx enemy_idx
	lda th_taken,x
	bne .sb_n
	+lda_mx th_type
	cmp #TH_BARREL
	bne .sb_n
	+lda_mx th_room
	cmp room_idx
	bne .sb_n
	jsr barrel_pv
	lda pv0
	sta ln_bx
	sta ent_wx
	lda pv1
	sta ln_by
	sta ent_wy
	lda pv2
	sta ln_bz
	sta ent_wz
	jsr scan_cand
.sb_n
	ldx enemy_idx
	inx
	jmp .sb_lp
scan_best_ret
	ldy scan_best_z
	lda scan_best_i
	rts

; Closest shootable switch in the cone. A = index ($ff none), Y = its CAM_ZH.
; Body must overlap the switch AABB (no pitching up or down onto it).
scan_shoot_switches
	lda #0
	sta scan_off
	sta sc_body
	lda #$ff
	sta scan_best_i
	sta scan_best_z
	ldx #0
.ss_lp
	cpx	map_nswitches
	bcs scan_best_ret
	stx enemy_idx
	+lda_mx sw_room
	cmp room_idx
	bne .ss_n
	+lda_mx sw_kind
	bpl .ss_n
	and #$7f
	cmp #SW_DEST_END + 1
	bcs .ss_n
	+lda_mx sw_y
	sta box_y
	+lda_mx sw_sy
	sta box_sy
	jsr player_overlaps_y
	bcc .ss_n
	+lda_mx sw_sx
	lsr
	clc
	+adc_mx sw_x
	sta ln_bx
	sta ent_wx
	+lda_mx sw_sy
	lsr
	clc
	+adc_mx sw_y
	sta ln_by
	sta ent_wy
	+lda_mx sw_sz
	lsr
	clc
	+adc_mx sw_z
	sta ln_bz
	sta ent_wz
	jsr scan_cand
.ss_n
	ldx enemy_idx
	inx
	jmp .ss_lp

sc_body	!byte 0			; 1 = scan_cand uses shot_hw_tab instead of scan_hit_x

; Candidate at ent_w* / ln_b*. Keeps the nearest in scan_best_i/z. Clobbers X.
scan_cand
	jsr ln_a_from_cam
	ldy room_idx
	jsr line_solids_blocked
	bcs .sc_rts
	jsr xform_ent_view
	lda CAM_ZH
	bmi .sc_rts
	cmp #SHOT_Z_MAX
	bcs .sc_rts
	sta gidx
	bne .sc_proj
	lda CAM_Z
	beq .sc_rts
.sc_proj
	jsr project_cam0_screen
	bcc .sc_rts
	sec
	sbc #SCREEN_CX
	sec
	sbc scan_off
	bpl .sc_xabs
	eor #$ff
	clc
	adc #1
.sc_xabs
	ldy sc_body
	beq .sc_fix
	ldy gidx
	cmp shot_hw_tab,y		; pellet vs barrel: 1-unit radius at this depth
	jmp .sc_cmp
.sc_fix
	cmp scan_hit_x
.sc_cmp
	beq .sc_xok
	bcs .sc_rts
.sc_xok
	lda scan_best_z
	cmp gidx
	bcc .sc_rts
	beq .sc_rts
	lda enemy_idx
	sta scan_best_i
	lda gidx
	sta scan_best_z
.sc_rts
	rts

; A/Y = base sx/sy → /2, then splat_aim_half.
splat_aim_jitter
	lsr
	sta rot2
	tya
	lsr
	tay
	lda rot2
; A/Y already half-pixel (0..95 / 0..63). Jitter, clamp, ×2.
splat_aim_half
	sta rot2
	tya
	pha
	jsr rnd8
	and #7
	sec
	sbc #4
	clc
	adc rot2
	bpl +
	lda #0
+
	cmp #SPLAT_HX
	bcc +
	lda #SPLAT_HX-1
+
	asl
	sta rot2
	pla
	sta rot1
	jsr rnd8
	and #3
	sec
	sbc #2
	clc
	adc rot1
	bpl +
	lda #0
+
	cmp #SPLAT_HY
	bcc +
	lda #SPLAT_HY-1
+
	asl
	tay
	lda rot2
	rts
