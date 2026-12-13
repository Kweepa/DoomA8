; Atari 8-bit level stats tracking and intermission overlay loader ($A300 INTER.PRG).
; Sourced inside src/loader.asm when PLATFORM = PLAT_A8.
!zone a8inter_stub

inter_dos
	!text "INTER", 0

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

; update_triggers calls this in place of trig_enter. X = trigger.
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

; Count kills, items, secrets in the bound map into st_k/st_kt/st_i/st_it/st_st.
a8_st_count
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

a8_intermission
	jsr a8_st_count
	jsr load_irq_off
	jsr blank_screen
	lda #<INTER_BASE
	sta load_dest
	lda #>INTER_BASE
	sta load_dest+1
	ldx #<inter_dos
	ldy #>inter_dos
	jsr LoadPrg
	bcs .ai_done
	jsr INTER_BASE
.ai_done
	rts
