; Level-end stats card (BBC). Runs from next_level before the level counter moves, so the
; finished map is still bound. Text goes into the HUD matrix rows 0-5 (the viewport is
; blanked, as for the entering card); any fire key continues.
!zone bbcstats

!if VIDEO {
; VIDEO builds: no level-end card or stats (frees ~1.2 KB of main for the scenario runner;
; the BBC heap has almost no slack). Secret triggers still latch.
st_time_tick
bbc_level_stats
bbc_map_card
	rts
bbc_trig_enter
	+lda_mx tr_purpose
	cmp #TRIG_SECRET
	bne +
	ora #$f0
	+sta_mx tr_purpose
	rts
+
	jmp trig_enter
} else {

ST_W = 20				; the card is 20 columns wide (MODE 5), as on the GBC

; Called once per frame (doom_main.asm) after calc_frame_dt.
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

; update_triggers calls this in place of trig_enter. X = trigger. A secret latches (gated,
; like GBC) so it counts once.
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

; Kills (dying or later), items (pickups taken) and secret triggers in the bound map.
st_count
	lda #0
	sta st_k
	sta st_i
	sta st_it
	sta st_st
	tax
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

; A = row 0..5, X = column.
st_at
	sta st_crow
	stx st_col
	rts

st_ch
	sta st_lc
	ldx st_col
	ldy st_crow
	jsr bbc_stat_glyph
	inc st_col
	rts

; A/X = zero-terminated string.
st_text
	sta src_ptr
	stx src_ptr+1
	ldy #0
.stx
	lda (src_ptr),y
	beq .stx_d
	sty st_sy
	jsr st_ch
	ldy st_sy
	iny
	bne .stx
.stx_d
	rts

st_div10
	ldx #0
	sec
.d10
	cmp #10
	bcc .d10_d
	sbc #10
	inx
	bne .d10
.d10_d
	rts

; 0..100, right aligned in three columns, no leading zeros.
st_num3
	ldx #' '
	cmp #100
	bcc +
	sbc #100
	ldx #'1'
+	pha
	txa
	jsr st_ch
	pla
	jsr st_div10
	pha
	txa
	bne .n3_t
	lda st_lc
	cmp #' '
	beq .n3_sp
	lda #0
.n3_t
	ora #'0'
	bne .n3_p
.n3_sp
	lda #' '
.n3_p
	jsr st_ch
	pla
	ora #'0'
	jmp st_ch

; 0..99, zero padded.
st_dd
	jsr st_div10
	pha
	txa
	ora #'0'
	jsr st_ch
	pla
	ora #'0'
	jmp st_ch

; st_hi:st_a seconds (< 10 minutes) -> m:ss
st_mmss
	ldx #0
.mm
	lda st_hi
	bne .mm_sub
	lda st_a
	cmp #60
	bcc .mm_d
.mm_sub
	sec
	lda st_a
	sbc #60
	sta st_a
	lda st_hi
	sbc #0
	sta st_hi
	inx
	bne .mm
.mm_d
	txa
	ora #'0'
	jsr st_ch
	lda #':'
	jsr st_ch
	lda st_a
	jmp st_dd

; A = found, st_b = total -> A = found * 100 / total (100 if there are none). Scratch: st_tt.
st_pct
	sta st_n
	lda st_b
	bne .pc0
	lda #100
	rts
.pc0
	lda #0
	sta st_tt
	sta st_tt+1
.pc1
	lda st_n
	beq .pc2
	dec st_n
	clc
	lda st_tt
	adc #100
	sta st_tt
	bcc .pc1
	inc st_tt+1
	bcs .pc1
.pc2
	ldx #0
.pc3
	lda st_tt+1
	bne .pc4
	lda st_tt
	cmp st_b
	bcc .pc5
.pc4
	sec
	lda st_tt
	sbc st_b
	sta st_tt
	lda st_tt+1
	sbc #0
	sta st_tt+1
	inx
	cpx #100
	bcc .pc3
.pc5
	txa
	rts

st_wait_frame
	lda frame_flag
-	cmp frame_flag
	beq -
	rts

; Two frames, or none once skipped; a fire press skips the roll-in.
st_tick
	lda st_skip
	bne .tk_r
	jsr st_wait_frame
	jsr st_wait_frame
	lda in_fire
	beq .tk_r
	lda #0
	sta in_fire
	lda #1
	sta st_skip
.tk_r
	rts

; One second (Doom: between the stats).
st_pause
	ldx #25
.sp
	txa
	pha
	jsr st_tick
	pla
	tax
	dex
	bne .sp
	rts

st_release
	lda #0
	sta in_fire
	jsr st_wait_frame
	lda in_fire
	bne st_release
	rts

; st_row = matrix row, st_tg = percentage. Counts up 2 per tick, pistol every 4th, barrel at the end.
st_roll_pct
	lda #0
	sta st_cur
	sta st_n
.rp
	lda st_row
	ldx #14
	jsr st_at
	lda st_cur
	jsr st_num3
	lda #'%'
	jsr st_ch
	lda st_cur
	cmp st_tg
	bcs .rp_d
	jsr st_pistol
	jsr st_tick
	lda st_cur
	clc
	adc #2
	ldx st_skip
	beq +
	lda st_tg
+	cmp st_tg
	bcc +
	lda st_tg
+	sta st_cur
	jmp .rp
.rp_d
	jsr st_barrel
	jmp st_pause

; Pistol every 4th tick while counting (not once skipped).
st_pistol
	lda st_n
	and #3
	bne .pi_n
	lda st_skip
	bne .pi_n
	lda #SOUND_PISTOL
	jsr play_sound
.pi_n
	inc st_n
	rts

st_barrel
	lda st_skip
	bne .ba_r
	lda #SOUND_RXPLOD
	jmp play_sound
.ba_r
	rts

; X = 0 time / 2 par: st_tc,x += 3, clamped to st_tt,x.
st_add3
	lda st_skip
	bne .a3_t
	clc
	lda st_tc,x
	adc #3
	sta st_a
	lda st_tc+1,x
	adc #0
	sta st_hi
	cmp st_tt+1,x
	bcc .a3_s
	bne .a3_t
	lda st_a
	cmp st_tt,x
	bcc .a3_s
.a3_t
	lda st_tt,x
	sta st_tc,x
	lda st_tt+1,x
	sta st_tc+1,x
	rts
.a3_s
	lda st_a
	sta st_tc,x
	lda st_hi
	sta st_tc+1,x
	rts

st_roll_time
	ldx #3
	lda #0
	sta st_n
.rt_z
	sta st_tc,x
	dex
	bpl .rt_z
.rt
	lda #18
	ldx #14
	jsr st_at
	lda st_tc
	sta st_a
	lda st_tc+1
	sta st_hi
	jsr st_mmss
	lda #22
	ldx #14
	jsr st_at
	lda st_tc+2
	sta st_a
	lda st_tc+3
	sta st_hi
	jsr st_mmss
	ldx #3
.rt_c
	lda st_tc,x
	cmp st_tt,x
	bne .rt_s
	dex
	bpl .rt_c
	jmp st_barrel
.rt_s
	jsr st_pistol
	jsr st_tick
	ldx #0
	jsr st_add3
	ldx #2
	jsr st_add3
	jmp .rt

bbc_level_stats
	lda level_num			; E1M8: no stats, straight to the menu and the ending text
	cmp #MAP_NLEVELS
	bcc +
	rts
+	jsr st_count
	lda map_nenemies
	sta st_b
	lda st_k
	jsr st_pct
	sta st_pk
	lda st_it
	sta st_b
	lda st_i
	jsr st_pct
	sta st_pi
	lda st_st
	sta st_b
	lda st_secrets
	jsr st_pct
	sta st_ps
	lda st_th			; time capped at 9:59
	cmp #2
	bcc .ls_tok
	bne .ls_tcap
	lda st_tl
	cmp #$58
	bcc .ls_tok
.ls_tcap
	lda #$57
	sta st_tl
	lda #2
	sta st_th
.ls_tok
	lda st_tl
	sta st_tt
	lda st_th
	sta st_tt+1
	ldx level_num
	lda st_par-1,x
	sta st_tt+2
	lda #0
	sta st_tt+3
	sei
	jsr clear_buffers
	lda #BBC_BLACK			; one MODE 5 screen: 1 white, 2 / 3 red
	sta vp_col+0
	lda #BBC_WHITE
	sta vp_col+1
	lda #BBC_RED
	sta vp_col+2
	sta vp_col+3
	lda #<BUF_A
	sta sgl_bl
	lda #>BUF_A
	sta sgl_bh
	lda #4
	sta view_hide
	lda #0
	sta show_buf			; single buffer: the card lives in buffer A
	cli
	lda #1				; row 6: map name centred (white), row 7: finished
	sta sgl_c
	ldy #0
.ls_len
	+lda_my map_name
	beq .ls_got
	iny
	cpy #ST_W
	bcc .ls_len
.ls_got
	sty st_sy
	lda #ST_W
	sec
	sbc st_sy
	lsr
	tax
	lda #0
	jsr st_at
	ldy #0
.ls_nm
	+lda_my map_name
	beq .ls_nd
	sty st_sy
	jsr st_ch
	ldy st_sy
	iny
	cpy #ST_W
	bcc .ls_nm
.ls_nd
	lda #3
	sta sgl_c
	lda #2
	ldx #6
	jsr st_at
	lda #<st_s_fin
	ldx #>st_s_fin
	jsr st_text
	ldx #0
.ls_lb
	stx st_n
	lda st_lcol,x
	sta st_sy
	lda st_lrow,x
	ldx st_sy
	jsr st_at
	ldx st_n
	lda st_lsh,x
	sta st_sy
	lda st_lsl,x
	ldx st_sy
	jsr st_text
	ldx st_n
	inx
	cpx #5
	bcc .ls_lb
	jsr st_release
	lda #0
	sta st_skip
	lda #6
	sta st_row
	lda st_pk
	sta st_tg
	jsr st_roll_pct
	lda #10
	sta st_row
	lda st_pi
	sta st_tg
	jsr st_roll_pct
	lda #14
	sta st_row
	lda st_ps
	sta st_tg
	jsr st_roll_pct
	jsr st_roll_time
	lda #0
	sta st_skip
	jsr st_release
.ls_wt
	jsr st_wait_frame
	lda in_fire
	beq .ls_wt
	lda #0
	sta in_fire
	lda #SOUND_SGCOCK		; GBC ImRunB: shotgun cock on leaving each card
	jmp play_sound			; view_hide stays 4: the map card follows (bbc_map_card clears it)

; Doom E1 par times, seconds.
st_par	!byte 30, 75, 120, 90, 165, 180, 180, 30
; Labels: row, column, text.
st_lrow	!byte 6, 10, 14, 18, 22
st_lcol	!byte 3, 3, 3, 3, 3
st_lsl	!byte <st_s_kills, <st_s_items, <st_s_secret, <st_s_time, <st_s_par
st_lsh	!byte >st_s_kills, >st_s_items, >st_s_secret, >st_s_time, >st_s_par
st_s_fin	!text "finished",0
st_s_kills	!text "kills",0
st_s_items	!text "items",0
st_s_secret	!text "secret",0
st_s_time	!text "time",0
st_s_par	!text "par",0

; ---- Entering card map -------------------------------------------------
; The map card is a disc overlay (tools/bbc_genmap.py, src/bbc/bbcmapov.asm): MAPC (code, node
; table, sprites, names) loads over the LO pure span; MAPD is the map as real MODE 5 screen bytes
; (28 rows, 8960 B) and loads straight into shadow RAM (OSBYTE &6C) at CARD_B + 4 rows, while the
; stats page stays up in buffer A. It runs from next_level, after the stats and before the next
; level loads. No map PNG, no files: nothing happens.
!source "bbcmap_flag.asm"

bbc_map_card
!if MAP_PRESENT = 1 {
	lda level_num			; the level just finished; the last one has no "entering"
	cmp #MAP_NLEVELS
	bcs .mc_rts
	lda #'C'
	ldx #<QS_OVL
	ldy #>QS_OVL
	clc
	jsr bbc_map_io
	bcs .mc_fail
	lda #'D'				; the map: MODE 5 screen bytes, straight into the second card buffer
	ldx #<(CARD_B + 4*320)
	ldy #>(CARD_B + 4*320)
	sec
	jsr bbc_map_io
	bcs .mc_fail
	jsr a8_nmi_on
	jsr QS_OVL
.mc_fail
	jsr bbc_qs_restore_leaves
	jsr a8_nmi_on
}
.mc_rts
	lda #0
	sta view_hide			; back to the split screen (the overlay clears it too)
	rts
}
