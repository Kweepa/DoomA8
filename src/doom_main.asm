; Game entry (start) and main loop. Shared by doom64.asm and the BBC top level.

start
	sei
	cld
	ldx #$ff
	txs

!if PLATFORM = PLAT_A8 {
	lda #$fe				; bit 0 clear: RAM under the OS
	sta $d301
	jsr a8_low_init				; before anything can use the heap
	jsr a8_bind_tabs
	jsr a8_os_capture			; before the first LoadPrg
} else {
!if PLATFORM = PLAT_C64 {
	lda #BANK_IO				; I/O + KERNAL, BASIC out (SEI)
	sta $01
	!if USE_KRILL = 0 {
		jsr c64_hide			; before the heap takes the source back
	}
	; Zero $C800-$CFFF (sprite RAM + play BSS) against C64 power-on $ff stripes
	lda #0
	tax
-
	sta $c800,x
	sta $c900,x
	sta $ca00,x
	sta $cb00,x
	sta $cc00,x
	sta $cd00,x
	sta $ce00,x
	sta $cf00,x
	inx
	bne -
} else {
	jsr a8_bind_tabs
}
}


	lda #0
	sta load_in_play
	jsr cheat_init
!if PLATFORM <= PLAT_A8 {
	lda $ba
	bne +
	lda #8
+
	sta load_device
} else {
	jsr bbc_boot_device			; BBC stub: A = load device
	sta load_device
}
	jsr install_reboot_stub
!if VIDEO {
	jsr video_init				; A = scenario 0's level
} else {
	lda #START_LEVEL
}
	sta level_num
	jsr LoadLevel
	bcc .start_ok
	jmp load_fail_hang
.start_ok
	jsr play_up1
	jsr init_weapon
	jsr play_up2
!if PLATFORM >= PLAT_A8 {
	lda vbi_count_l				; no entering card before the first level
	sta vbi_last_l
	lda vbi_count_h
	sta vbi_last_h
}

main
	jsr poll_quick_keys			; Shift-S save / Shift-L load; view stays blank until the next frame
	cld
!if  PROFILE = 1 {
	jsr prof_reset_frame
} else {
	lda #$ff
	sta mesh_vmask
}
	jsr wait_draw_free
	jsr clear_draw
!if  PROFILE = 1 {
	ldy #PROF_CLEAR
	jsr prof_add_bucket
}
	jsr draw_world
	jsr draw_enemies
	jsr draw_rockets
	jsr draw_explosion

	lda player_hp
	beq +				; dead: no weapon
	jsr stamp_view
+


	lda draw_buf
	sta show_buf
	jsr apply_show
	lda den_arm
	cmp #1				; hold until this frame is published
	bne .den_pub
	lda #2
	sta den_arm
.den_pub
!if PLATFORM = PLAT_C64 {
	jsr prof_frame_sample
}
	jsr calc_frame_dt
	jsr st_time_tick
	jsr update_hurt_flash
	jsr tick_crack
	jsr update_powerup
	jsr update_item_spin

	lda draw_buf
	eor #1
	sta draw_buf
	jsr set_draw_ptrs
	lda player_hp
	bne .alive
	jsr update_fall			; dead: the world is frozen while the eye drops and bounces
	lda pl_falling
	bne .dead_tail
	jmp death_restart		; settled: scream, hold, reload
.alive
	jsr read_input
	jsr apply_cheats
	jsr update_weapon
	lda player_hp			; shot a barrel too close: update_floor must not
	beq .dead_tail			; undo the death camera's floor_y
	jsr apply_move_world
	jsr maybe_room_palette
	jsr maybe_stream_room			; after movement, before the next draw
	jsr try_proximity
	jsr proc_update
	jsr update_floor
	jsr update_fall
	jsr update_rockets
	jsr update_barrel_chain
	jsr update_status
	jsr update_triggers
!if VIDEO {
	jsr video_enemies
} else {
	jsr enemies_update
}
!if  PROFILE = 1 {
	ldy #PROF_UPDATE
	jsr prof_add_bucket
}
.dead_tail
!set face_hidden = 0
!if PLATFORM = PLAT_C64 {
	!if USE_KRILL = 0 {
		!set face_hidden = 1
	}
}
!if face_hidden = 1 {
	lda $01				; face_tick is under the KERNAL ROM
	and #2
	bne +
	jsr face_tick
+
} else {
	jsr face_tick
}
	jsr hud_print
!if VIDEO {
	jmp video_main
} else {
	jmp main
}
