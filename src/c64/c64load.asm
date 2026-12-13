; C64 disk loader, quicksave/load, room streaming, death/reboot helpers.
; Sourced inside src/loader.asm when PLATFORM = PLAT_C64.

!if USE_KRILL = 0 {
qsave_dos
	!text "QSAVE"
	!byte 0
}

!if USE_KRILL {

; LoadPrg — Krill loadraw. X/Y = 0-terminated name. Dest in load_dest.
LoadPrg
	stx load_name_l
	sty load_name_h
	lda load_dest
	sta loadaddrlo
	lda load_dest+1
	sta loadaddrhi
	jsr load_irq_off
	lda #BANK_LOADER
	sta $01
	ldx load_name_l
	ldy load_name_h
	sec
	jsr loadraw
	php
	lda #BANK_IO
	sta $01
	pla
	lsr
	pha
	jsr load_irq_off
	pla
	lsr
	rts

} else {

; LoadPrg — Standard KERNAL LOAD (SA=0). X/Y = 0-terminated name. Dest in load_dest.
LoadPrg
	stx .lp_lda+1
	sty .lp_lda+2
	jsr load_irq_off
	ldy #0
.lp_lda
	lda $ffff,y
	beq .lp_got
	iny
	bne .lp_lda
.lp_got
	tya
	ldx .lp_lda+1
	ldy .lp_lda+2
	jsr $ffbd
	lda #1
	ldx load_device
	ldy #0
	jsr $ffba
	lda $0314
	pha
	lda $0315
	pha
	lda #<$ea31
	sta $0314
	lda #>$ea31
	sta $0315
	lda #0
	ldx load_dest
	ldy load_dest+1
	cli
	jsr $ffd5
	sei
	lda #0
	rol
	pha
	jsr load_irq_off
	lda #1
	jsr $ffc3
	pla
	tay
	pla
	sta $0315
	pla
	sta $0314
	jsr mulset_init
	tya
	lsr
	rts

}

!if USE_KRILL {

c64_poll_quick_keys
	rts

} else {

c64_poll_quick_keys
	sei
	lda in_qsave
	beq .pq_load
	lda #0
	sta qs_cmd
	beq .pq_take
.pq_load
	lda in_qload
	beq .pq_none
	lda #1
	sta qs_cmd
.pq_take
	lda #0
	sta in_qsave
	sta in_qload
	jsr load_irq_off
	jsr blank_screen
	lda $d011
	and #%11101111
	sta $d011
	lda #<SCR_A
	sta load_dest
	lda #>SCR_A
	sta load_dest+1
	ldx #<qsave_dos
	ldy #>qsave_dos
	jsr LoadPrg
	bcs .pq_noload
	jsr SCR_A
	bcc .pq_unlatch
	cmp #QS_FAIL_SALVAGE
	beq .pq_salvage
	jsr qs_red
.pq_unlatch
	jmp qs_unlatch
.pq_none
	lda #0
	sta in_qsave
	cli
	rts
.pq_noload
	jsr qs_restore_view
	lda #BANK_IO
	sta $01
	jsr init_hud
	jsr hud_ammo
	jsr hud_keys
	lda #1
	sta den_arm
	jsr init_irq
	jsr qs_red
	jmp qs_unlatch
.pq_salvage
	jsr restart_level
	bcs .pq_hang
	jsr qs_red
	jmp qs_unlatch
.pq_hang
	jmp load_fail_hang

qs_restore_view
	ldx #0
.qrv
	lda SCR_B + VIEW_ROW * 40,x
	sta SCR_A + VIEW_ROW * 40,x
	lda SCR_B + VIEW_ROW * 40 + $100,x
	sta SCR_A + VIEW_ROW * 40 + $100,x
	inx
	bne .qrv
	ldx #0
.qrv2
	lda SCR_B + VIEW_ROW * 40 + $200,x
	sta SCR_A + VIEW_ROW * 40 + $200,x
	inx
	cpx #VIEW_H * 40 - $200
	bne .qrv2
	rts

qs_red
	lda #BANK_IO
	sta $01
	lda #COL_HURT
	sta vic_border
	sta $d020
	rts

qs_unlatch
	lda #BANK_IO
	sta $01
.qu
	lda #$fe
	sta $dc00
	lda $dc01
	and #$48
	cmp #$48
	bne .qu
	lda #0
	sta in_qsave
	sta in_qload
	lda #BANK_RAM
	sta $01
	cld
	cli
	rts

}

c64_maybe_stream_room
	lda room_idx
	cmp stream_room
	bne .msr_need
	rts
.msr_need
	jsr init_rockets
	jsr collect_room_need
	jsr room_need_resident
	bcc .msr_mark
	php
	lda $01
	pha
	jsr load_irq_off
	lda #1
	sta $d019
	sta den_arm
	lda #COL_BORDER
	sta $d020
	lda $d011
	and #%11101111
	sta $d011
	lda #0
	sta col_bg
	sta col_line
	jsr fill_viewport_colour
	lda #0
	sta $d021
	jsr stream_room_enemies
	bcs .msr_fail
	jsr apply_room_palette
	jsr setup_weapon
	jsr fill_viewport_colour
	lda col_bg
	sta $d021
	jsr install_irq_vectors
	lda #0
	sta irq_phase
	lda #RASTER_VIEW
	sta $d012
	lda $d011
	and #$7f
	sta $d011
	jsr load_irq_off
	lda #1
	sta $d019
	sta $d01a
	pla
	sta $01
	plp
.msr_mark
	lda room_idx
	sta stream_room
	rts
.msr_fail
	jmp load_fail_hang

c64_death_restart
	ldx #$ff
	txs
.dw_q
	lda sfx_q_len
	bne .dw_q
.dw_sfx
	lda sfx_index
	bpl .dw_sfx
	lda #0
	sta death_wait_l
	sta death_wait_h
.dw_hold
	lda frame_flag
.dw_hold_f
	cmp frame_flag
	beq .dw_hold_f
	clc
	lda death_wait_l
	adc sample_ms
	sta death_wait_l
	lda death_wait_h
	adc #0
	sta death_wait_h
	cmp #>PL_DEATH_WAIT_MS
	bcc .dw_hold
	bne .dw_go
	lda death_wait_l
	cmp #<PL_DEATH_WAIT_MS
	bcc .dw_hold
.dw_go
	sei
	jsr reset_loadout
	jsr restart_level
	bcc .dw_ok
	jmp load_fail_hang
.dw_ok
	jmp main

c64_reboot_game
	ldx #$ff
	txs
	jsr load_irq_off
	lda $d011
	and #%11101111
	sta $d011
	lda #0
	sta $d015
	sta $d020
	sta $d021
!if USE_KRILL {
	; Krill resident is active in drive & $EE08: copy a small reload stub to $0400
	; (outside $0900..$BFFF where MENU/GAME load) to reload MENU -> game.
	ldx #.kr_end - .kr_src - 1
.kr_cp
	lda .kr_src,x
	sta $0400,x
	dex
	bpl .kr_cp
	jmp $0400

.kr_src
!pseudopc $0400 {
.kr_entry
	lda #BANK_IO
	sta $01
	jsr $ff84
	lda $d011
	and #%11101111
	sta $d011
	lda #0
	sta $d015
	sta $d020
	sta $d021
	cli

	ldx #<.kr_n_menu
	ldy #>.kr_n_menu
	jsr .kr_load
	bcs .kr_fail
	lda #%00000010			; VIC Bank 1 for menu
	sta $dd00
	jsr LOCODE_BASE			; returns when New Game is started

	ldx #<.kr_n_tab
	ldy #>.kr_n_tab
	jsr .kr_load
	bcs .kr_fail
	jsr MENU_COPY_TAB

	ldx #0
.kr_nxt
	lda .kr_ftab,x
	beq .kr_go
	stx .kr_xi
	txa
	clc
	adc #<.kr_ftab
	pha
	lda #>.kr_ftab
	adc #0
	tay
	pla
	tax
	jsr .kr_load
	bcs .kr_fail
	ldx .kr_xi
.kr_sk
	inx
	lda .kr_ftab,x
	bne .kr_sk
	inx
	bne .kr_nxt
.kr_go
	ldx #$ff
	txs
	jmp LOCODE_BASE
.kr_fail
	lda #BANK_LOADER
	sta $01
.kr_hang
	jmp .kr_hang

.kr_load
	sei
	lda #BANK_LOADER
	sta $01
	clc
	jsr loadraw
	php
	lda #BANK_IO
	sta $01
	plp
	cli
	rts

.kr_xi		!byte 0
.kr_n_menu	!text "MENU", 0
.kr_n_tab	!text "TAB", 0
.kr_ftab
	!text "FNT", 0
	!text "SCR", 0
	!text "SQT", 0
	!text "GAME", 0
	!text "EDATA", 0
	!byte 0
}
.kr_end
} else {
	lda #<$ea31
	sta $0314
	lda #>$ea31
	sta $0315
	jsr $ff84
	lda #7
	ldx #<.rg_name
	ldy #>.rg_name
	jsr $ffbd
	lda #1
	ldx load_device
	ldy #1
	jsr $ffba
	lda #0
	cli
	jsr $ffd5
	bcs .rg_hang
	jmp $080d
.rg_hang
	jmp .rg_hang
.rg_name
	!text "DOOMC64"
}

; ---------------------------------------------------------------------------
; Level-end Stats & Intermission overlay loader ($A700 INTER.PRG)
; ---------------------------------------------------------------------------
inter_dos
	!text "INTER", 0

st_time_tick
	clc
	lda st_ms_l
	adc dt_ms
	sta st_ms_l
	lda st_ms_h
	adc dt_msh
	sta st_ms_h
	cmp #>1000
	bcc .tt_rts
	bne .tt_sub
	lda st_ms_l
	cmp #<1000
	bcc .tt_rts
.tt_sub
	sec
	lda st_ms_l
	sbc #<1000
	sta st_ms_l
	lda st_ms_h
	sbc #>1000
	sta st_ms_h
	inc st_tl
	bne .tt_rts
	inc st_th
.tt_rts
	rts

bbc_trig_enter
	+lda_mx tr_purpose
	cmp #TRIG_SECRET
	bne .bte_go
	ora #$f0
	+sta_mx tr_purpose
	inc st_secrets
	rts
.bte_go
	jmp trig_enter

c64_st_count
	lda #0
	ldx #4
-	sta st_k,x
	dex
	bpl -
	lda map_nenemies
	sta st_kt
	ldx #0
.sc_k
	cpx map_nenemies
	bcs .sc_ki
	lda en_state,x
	cmp #EN_DYING
	bcc +
	inc st_k
+	inx
	bne .sc_k
.sc_ki
	ldx #0
.sc_i
	cpx map_nthings
	bcs .sc_s
	+lda_mx th_type
	cmp #TH_LIGHTPOST
	bcs +
	inc st_it
	lda th_taken,x
	beq +
	inc st_i
+	inx
	bne .sc_i
.sc_s
	ldx #0
.sc_t
	cpx map_ntrigs
	bcs .sc_rts
	+lda_mx tr_purpose
	and #TRIG_PURPOSE_MASK
	cmp #TRIG_SECRET
	bne +
	inc st_st
+	inx
	bne .sc_t
.sc_rts
	rts

c64_intermission
	jsr c64_st_count
	lda #BANK_IO
	sta $01
	jsr load_irq_off
	lda #$0b
	sta $d011
	lda #0
	sta $d015
	sta $d020
	sta $d021
	lda #<INTER_BASE
	sta load_dest
	lda #>INTER_BASE
	sta load_dest+1
	ldx #<inter_dos
	ldy #>inter_dos
	jsr LoadPrg
	bcs .ci_done
	jsr INTER_BASE
.ci_done
	lda #BANK_RAM
	sta $01
	rts
