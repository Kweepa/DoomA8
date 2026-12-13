; Level-end Stats & Phobos Intermission Map overlay (C64).
; Loaded at INTER_BASE ($A700) in heap by c64_intermission, overwritten by next LoadLevel.
; The file runs on past HEAP_LIM into SCR_A (blanked, and restored from SCR_B on exit): only the map
; tiles may sit up there, and inter_entry copies them to the charsets before SCR_A is drawn on.
!cpu 6510
!to "inter.prg", cbm

!source "build_flags.asm"
!source "mem.asm"
!source "zp.asm"
!source "intersyms.asm"

*= INTER_BASE

; Local ZP scratch (game main loop halted, IRQs masked; flush/update_sfx use $8a/$8b, $da).
in_col		= $b0
in_row		= $b1
in_val_l	= $b2
in_val_h	= $b3
in_div		= $b4
in_rem_l	= $b5
in_rem_h	= $b6
in_tmp		= $b7
in_prev_kb	= $b8
in_prev_joy	= $b9
in_kb		= $ba
in_joy		= $bb
in_blink	= $bc
in_base_en	= $bd
in_act_en	= $be
in_xmsb		= $bf

; Entry ($A700): $01 = BANK_IO ($36), IRQs off, DEN=0.
inter_entry
	lda effects_vol
	and #$0f
	sta $d418
	jsr copy_map_tiles
	jsr show_stats_screen
	lda level_num
	cmp #8
	bcs .ie_wait_sfx
	jsr show_map_screen
	jmp .ie_done
.ie_wait_sfx
	ldx #22				; let leaving-card SOUND_SGCOCK play out
.ie_sfx_lp
	txa
	pha
	jsr wait_vblank
	pla
	tax
	dex
	bne .ie_sfx_lp
.ie_done
	jsr wait_vblank
	lda #$0b
	sta $d011
	lda #0
	sta $d015
	sta $d01c			; the game's sprites are hires
	sta $d020
	sta $d021
	lda #$08
	sta $d016
	; Restore SCR_A ($C000..$C3E7) from untouched SCR_B ($C400..$C7E7)
	lda #<SCR_B
	sta src_ptr
	lda #>SCR_B
	sta src_ptr+1
	lda #<SCR_A
	sta dst_ptr
	lda #>SCR_A
	sta dst_ptr+1
	ldx #3
	ldy #0
.rest_p
	lda (src_ptr),y
	sta (dst_ptr),y
	iny
	bne .rest_p
	inc src_ptr+1
	inc dst_ptr+1
	dex
	bne .rest_p
	ldy #231
.rest_t
	lda (src_ptr),y
	sta (dst_ptr),y
	dey
	bne .rest_t
	lda (src_ptr),y
	sta (dst_ptr),y
	rts

; ---------------------------------------------------------------------------
; Screen 1: Level-end Stats Card (uses Bank 3 SCR_A $C000 + UI font $F800)
; ---------------------------------------------------------------------------
show_stats_screen
	lda #$20
	jsr fill_scr_a
	lda #1
	jsr fill_col_ram

	; Row colours: text red; level name (row 4) and the stats' values white
	lda #2
	ldx #2
	jsr set_row_col
	lda #1
	ldx #4
	jsr set_row_col
	ldx #8
	jsr set_label_row_col
	ldx #10
	jsr set_label_row_col
	ldx #12
	jsr set_label_row_col
	ldx #15
	jsr set_label_row_col
	ldx #17
	jsr set_label_row_col
	lda #2
	ldx #21
	jsr set_row_col

	lda #<str_finished
	ldx #>str_finished
	ldy #2
	jsr print_centered

	ldx level_num
	dex
	lda inter_name_lo,x
	pha
	lda inter_name_hi,x
	tax
	pla
	ldy #4
	jsr print_centered

	; Static labels on the left
	ldy #8
	ldx #9
	jsr set_cursor
	lda #<str_kills
	ldx #>str_kills
	jsr print_str

	ldy #10
	ldx #9
	jsr set_cursor
	lda #<str_items
	ldx #>str_items
	jsr print_str

	ldy #12
	ldx #9
	jsr set_cursor
	lda #<str_secrets
	ldx #>str_secrets
	jsr print_str

	ldy #15
	ldx #9
	jsr set_cursor
	lda #<str_time
	ldx #>str_time
	jsr print_str

	ldy #17
	ldx #9
	jsr set_cursor
	lda #<str_par
	ldx #>str_par
	jsr print_str

	; Compute final percentages & cap time at 9:59 ($0257 = 599s)
	lda st_k
	ldx st_kt
	jsr calc_pct
	sta in_pk
	lda st_i
	ldx st_it
	jsr calc_pct
	sta in_pi
	lda st_secrets
	ldx st_st
	jsr calc_pct
	sta in_ps

	lda st_th
	cmp #2
	bcc .st_tok
	bne .st_tcap
	lda st_tl
	cmp #$58
	bcc .st_tok
.st_tcap
	lda #$57
	sta in_tt+0
	lda #2
	sta in_tt+1
	bne .st_par
.st_tok
	lda st_tl
	sta in_tt+0
	lda st_th
	sta in_tt+1
.st_par
	ldx level_num
	dex
	lda inter_par_lo,x
	sta in_tt+2
	lda inter_par_hi,x
	sta in_tt+3

	jsr wait_vblank
	lda #D018_A_UI
	sta $d018
	lda #$08
	sta $d016
	lda #0
	sta $d020
	sta $d021
	sta $d015
	lda #$1b
	sta $d011

	jsr wait_release
	lda #0
	sta in_skip

	lda #8
	ldx in_pk
	jsr roll_pct
	lda #10
	ldx in_pi
	jsr roll_pct
	lda #12
	ldx in_ps
	jsr roll_pct
	jsr roll_time

	lda #<str_press
	ldx #>str_press
	ldy #21
	jsr print_centered

	lda in_skip
	beq +
	jsr wait_release
+
	jsr wait_confirm
	lda #SOUND_SGCOCK
	jmp play_sound

; 2 frames (or 0 if in_skip != 0); sets in_skip=1 on key/fire rising edge.
st_tick
	lda in_skip
	bne .tk_rts
	jsr wait_vblank
	jsr wait_vblank
	jsr check_confirm
	beq .tk_rts
	lda #1
	sta in_skip
.tk_rts
	rts

; ~1 second pause between stats (50 frames = 25 ticks).
st_pause
	ldx #25
.pause_lp
	txa
	pha
	jsr st_tick
	pla
	tax
	dex
	bne .pause_lp
	rts

st_pistol
	lda in_n
	and #3
	bne .pi_no
	lda in_skip
	bne .pi_no
	lda #SOUND_PISTOL
	jsr play_sound
.pi_no
	inc in_n
	rts

st_barrel
	lda in_skip
	bne .ba_no
	lda #SOUND_RXPLOD
	jmp play_sound
.ba_no
	rts

; A = screen row, X = target percent (0..100).
roll_pct
	sta in_lrow
	stx in_tg
	lda #0
	sta in_cur
	sta in_n
.rp_lp
	ldy in_lrow
	ldx #27
	jsr set_cursor
	lda in_cur
	jsr print_num3
	lda #'%'
	jsr put_char
	lda in_cur
	cmp in_tg
	bcs .rp_done
	jsr st_pistol
	jsr st_tick
	lda in_cur
	clc
	adc #2
	ldx in_skip
	beq +
	lda in_tg
+	cmp in_tg
	bcc +
	lda in_tg
+	sta in_cur
	jmp .rp_lp
.rp_done
	jsr st_barrel
	jmp st_pause

; Advance 16-bit in_tc,x by 3 clamped to in_tt,x (X = 0 time, X = 2 par).
st_add3
	lda in_skip
	bne .a3_cap
	clc
	lda in_tc,x
	adc #3
	sta in_val_l
	lda in_tc+1,x
	adc #0
	sta in_val_h
	cmp in_tt+1,x
	bcc .a3_set
	bne .a3_cap
	lda in_val_l
	cmp in_tt,x
	bcc .a3_set
.a3_cap
	lda in_tt,x
	sta in_tc,x
	lda in_tt+1,x
	sta in_tc+1,x
	rts
.a3_set
	lda in_val_l
	sta in_tc,x
	lda in_val_h
	sta in_tc+1,x
	rts

roll_time
	ldx #3
	lda #0
	sta in_n
.rt_z
	sta in_tc,x
	dex
	bpl .rt_z
.rt_lp
	ldy #15
	ldx #26
	jsr set_cursor
	lda in_tc+0
	ldx in_tc+1
	jsr print_mmss

	ldy #17
	ldx #26
	jsr set_cursor
	lda in_tc+2
	ldx in_tc+3
	jsr print_mmss

	ldx #3
.rt_cmp
	lda in_tc,x
	cmp in_tt,x
	bne .rt_step
	dex
	bpl .rt_cmp
	jmp st_barrel
.rt_step
	jsr st_pistol
	jsr st_tick
	ldx #0
	jsr st_add3
	ldx #2
	jsr st_add3
	jmp .rt_lp

; ---------------------------------------------------------------------------
; Screen 2: Phobos Intermission Map (160x168 2-bank MCM under 4-row caption)
; ---------------------------------------------------------------------------
; Top tiles -> CH_A_TOP ($D000), bottom tiles -> CH_A_BOT ($D800), sprites -> $C800
copy_map_tiles
	lda #BANK_RAM
	sta $01
	lda #<inter_tiles_top
	ldx #>inter_tiles_top
	ldy #>CH_A_TOP
	jsr copy_6pages
	lda #<inter_tiles_bot
	ldx #>inter_tiles_bot
	ldy #>CH_A_BOT
	jsr copy_6pages
	ldx #0
.copy_spr
	lda inter_sprites,x
	sta WPN_RAM,x
	inx
	bne .copy_spr
	lda #BANK_IO
	sta $01
	rts

show_map_screen
	jsr wait_vblank
	lda #$0b
	sta $d011
	lda #0
	sta $d015

	; Copy inter_map (840 B) -> SCR_A + 160 ($C0A0)
	lda #<inter_map
	sta src_ptr
	lda #>inter_map
	sta src_ptr+1
	lda #<(SCR_A + 160)
	sta dst_ptr
	lda #>(SCR_A + 160)
	sta dst_ptr+1
	ldx #3
	ldy #0
.cm_p
	lda (src_ptr),y
	sta (dst_ptr),y
	iny
	bne .cm_p
	inc src_ptr+1
	inc dst_ptr+1
	dex
	bne .cm_p
	ldy #71
.cm_t
	lda (src_ptr),y
	sta (dst_ptr),y
	dey
	bpl .cm_t

	; inter_colours (420 B, two cells a byte, bit 3 = MCM) -> Color RAM rows 4..24 ($D8A0..$DBE7)
	lda #<inter_colours
	sta src_ptr
	lda #>inter_colours
	sta src_ptr+1
	lda #<($D800 + 160)
	sta dst_ptr
	lda #>($D800 + 160)
	sta dst_ptr+1
	ldx #21
.cc_row
	ldy #0
.cc_p
	tya
	pha
	lsr
	tay
	lda (src_ptr),y
	sta in_tmp
	pla
	tay
	lda in_tmp
	sta (dst_ptr),y			; colour RAM keeps the low nibble
	iny
	lsr
	lsr
	lsr
	lsr
	sta (dst_ptr),y
	iny
	cpy #40
	bne .cc_p
	clc
	lda src_ptr
	adc #20
	sta src_ptr
	bcc +
	inc src_ptr+1
	clc
+	lda dst_ptr
	adc #40
	sta dst_ptr
	bcc +
	inc dst_ptr+1
+	dex
	bne .cc_row

	; Setup completed splat sprites (slots 0..5); separate prev splats vs new finished splat
	lda #$3f
	sta $d01c			; multicolour splats, hires arrow and label
	lda #SPLAT_MC1
	sta $d025
	lda #SPLAT_MC2
	sta $d026
	lda #0
	sta $d017
	sta $d01d
	sta $d01b
	sta in_prev_en
	sta in_new_bit
	sta in_xmsb

	; s0 = max(0, level_num - 6) so finished node (level_num - 1) always fits in 0..5
	lda level_num
	sec
	sbc #6
	bcs +
	lda #0
+	sta in_tmp			; node k = s0 .. level_num - 1
	ldx #0				; sprite slot 0..5
.sp_lp
	lda in_tmp
	cmp level_num
	bcs .sp_urh
	stx in_col			; save slot index
	tay				; Y = node k
	txa
	asl
	tax				; X = 2 * slot

	sec
	lda inter_node_x_lo,y
	sbc #SPLAT_DX
	sta $d000,x
	lda inter_node_x_hi,y
	sbc #0
	beq +
	ldy in_col
	lda in_xmsb
	ora bit_tab,y
	sta in_xmsb
	ldy in_tmp
+
	sec
	lda inter_node_y,y
	sbc #SPLAT_DY
	sta $d001,x

	ldx in_col
	lda #WPN_PTR0
	sta $c3f8,x
	lda #2				; red splat
	sta $d027,x

	ldy in_tmp
	iny
	cpy level_num
	beq .sp_is_new
	lda in_prev_en
	ora bit_tab,x
	sta in_prev_en
	bne .sp_next
.sp_is_new
	lda bit_tab,x
	sta in_new_bit
.sp_next
	inc in_tmp
	inx
	bne .sp_lp

.sp_urh
	ldy level_num			; next-level node index (1..7)
	lda inter_node_x_hi,y
	bne .urh_left
	lda inter_node_x_lo,y
	cmp #220
	bcs .urh_left
	; WIURH0 (down-left arrow tip at (0,7)) at (x, y-7), text at (x+10, y-8)
	lda inter_node_x_lo,y
	sta $d00e
	lda inter_node_x_hi,y
	beq +
	lda in_xmsb
	ora #$80
	sta in_xmsb
+
	sec
	lda inter_node_y,y
	sbc #7
	sta $d00f
	lda #(WPN_PTR0 + 1)
	sta $c3ff

	clc
	lda inter_node_x_lo,y
	adc #10
	sta $d00c
	lda inter_node_x_hi,y
	adc #0
	beq +
	lda in_xmsb
	ora #$40
	sta in_xmsb
+
	sec
	lda inter_node_y,y
	sbc #8
	sta $d00d
	jmp .urh_finish

.urh_left
	; WIURH1 (down-right arrow tip at (7,7)) at (x-7, y-7), text at (x-36, y-8)
	sec
	lda inter_node_x_lo,y
	sbc #7
	sta $d00e
	lda inter_node_x_hi,y
	sbc #0
	beq +
	lda in_xmsb
	ora #$80
	sta in_xmsb
+
	sec
	lda inter_node_y,y
	sbc #7
	sta $d00f
	lda #(WPN_PTR0 + 2)
	sta $c3ff

	sec
	lda inter_node_x_lo,y
	sbc #36
	sta $d00c
	lda inter_node_x_hi,y
	sbc #0
	beq +
	lda in_xmsb
	ora #$40
	sta in_xmsb
+
	sec
	lda inter_node_y,y
	sbc #8
	sta $d00d

.urh_finish
	lda #(WPN_PTR0 + 3)
	sta $c3fe
	lda #7				; yellow "YOU ARE HERE" and arrow
	sta $d02d
	sta $d02e
	lda in_xmsb
	sta $d010

	; Phase 1: "<finished level> / FINISHED" with ONLY previous splats (~1s)
	lda #0
	jsr draw_map_caption
	lda in_prev_en
	sta in_base_en
	sta in_act_en

	jsr sample_confirm
	jsr wait_vblank
	lda #$1b
	sta $d011

	ldx #50
.p1_lp
	txa
	pha
	jsr map_frame
	pla
	tax
	dex
	bne .p1_lp

	; Phase 2: new splat lands with explosion (~1s or skip on key/fire), then shotgun pump
	lda in_base_en
	ora in_new_bit
	sta in_base_en
	sta in_act_en
	lda #SOUND_RXPLOD
	jsr play_sound
	jsr sample_confirm
	ldx #50
.p2_lp
	txa
	pha
	jsr map_frame
	jsr check_confirm
	beq +
	pla
	jmp .p2_done
+	pla
	tax
	dex
	bne .p2_lp
.p2_done
	lda #SOUND_SGCOCK
	jsr play_sound

	; Phase 3: "ENTERING / <next level>" + blinking arrow & "YOU ARE HERE"
	lda #1
	jsr draw_map_caption
	lda #0
	sta in_blink
	lda in_base_en
	ora #$c0
	sta in_act_en
	jsr sample_confirm

.p3_lp
	jsr map_frame
	inc in_blink
	lda in_blink
	and #$10
	bne .blink_off
	lda in_base_en
	ora #$c0
	bne .blink_st
.blink_off
	lda in_base_en
.blink_st
	sta in_act_en
	jsr check_confirm
	beq .p3_lp

	lda #SOUND_SGCOCK
	jsr play_sound
	ldx #22				; let shotgun pump finish before blanking
.p4_lp
	txa
	pha
	jsr map_frame
	pla
	tax
	dex
	bne .p4_lp
	rts

; Copy 6 pages ($0600 B) from A/X to page Y * $100 (covers <= 192 tiles).
copy_6pages
	sta src_ptr
	stx src_ptr+1
	lda #0
	sta dst_ptr
	sty dst_ptr+1
	ldx #6
	ldy #0
.c6_lp
	lda (src_ptr),y
	sta (dst_ptr),y
	iny
	bne .c6_lp
	inc src_ptr+1
	inc dst_ptr+1
	dex
	bne .c6_lp
	rts

; A = 0 -> "<finished name> / FINISHED", A != 0 -> "ENTERING / <next name>"
draw_map_caption
	pha
	ldx #160
	lda #$20
.clr_cap
	sta SCR_A - 1,x
	dex
	bne .clr_cap
	pla
	bne .cap_enter

	lda #1
	ldx #1
	jsr set_row_col
	lda #2
	ldx #2
	jsr set_row_col
	ldx level_num
	dex
	lda inter_name_lo,x
	pha
	lda inter_name_hi,x
	tax
	pla
	ldy #1
	jsr print_centered
	lda #<str_finished
	ldx #>str_finished
	ldy #2
	jmp print_centered

.cap_enter
	lda #2
	ldx #1
	jsr set_row_col
	lda #1
	ldx #2
	jsr set_row_col
	lda #<str_entering
	ldx #>str_entering
	ldy #1
	jsr print_centered
	ldx level_num
	lda inter_name_lo,x
	pha
	lda inter_name_hi,x
	tax
	pla
	ldy #2
	jmp print_centered

; One full frame with hires caption (rows 0..3), CH_A_TOP above INTER_SPLIT, CH_A_BOT below it,
; and SID SFX tick at vblank.
map_frame
.w_top
	bit $d011
	bmi .w_top
	lda $d012
	cmp #78
	bcs .w_top

	lda #D018_A_UI
	sta $d018
	lda #$08
	sta $d016
	lda #0
	sta $d021
	sta $d015

	lda #82
.w_mid
	cmp $d012			; 7-cycle loop -> exits cycle 2..8 of line 82
	bne .w_mid
	lda #INTER_MC1
	sta $d022
	lda #INTER_MC2
	sta $d023
	ldx #6				; push switches into hblank (59..73, strictly >55 & <75)
.hbl1
	dex
	bne .hbl1
	nop
	nop
	lda #INTER_BG			; %00
	ldx #$18
	ldy #D018_A_TOP
	sta $d021
	stx $d016
	sty $d018
	lda in_act_en
	sta $d015

	lda #INTER_SPLIT			; no sprite crosses it (c64_geninter.py check_split)
.w_bot
	cmp $d012			; 7-cycle loop -> exits cycle 2..8 of the line
	bne .w_bot
	ldx #10				; switch $d018 in hblank before the next row's badline (59..65)
.hbl2
	dex
	bne .hbl2
	lda #D018_A_BOT
	sta $d018

	jmp wait_vblank

; ---------------------------------------------------------------------------
; Helpers
; ---------------------------------------------------------------------------
wait_vblank
-	bit $d011
	bmi -
-	bit $d011
	bpl -
tick_sfx
	jsr flush_sfx
	jmp update_sfx

sample_confirm
	jsr read_kb_joy
	lda in_kb
	sta in_prev_kb
	lda in_joy
	sta in_prev_joy
	rts

; Returns A != 0 on new key or Port 2 button/dir rising edge.
check_confirm
	jsr read_kb_joy
	lda in_kb
	eor in_prev_kb
	and in_kb
	bne .cc_yes
	lda in_joy
	eor in_prev_joy
	and in_joy
	bne .cc_yes
	lda in_kb
	sta in_prev_kb
	lda in_joy
	sta in_prev_joy
	lda #0
	rts
.cc_yes
	lda #1
	rts

wait_release
	jsr wait_vblank
	jsr read_kb_joy
	lda in_kb
	ora in_joy
	bne wait_release
	rts

wait_confirm
	jsr wait_vblank
	jsr sample_confirm
.wc_lp
	jsr wait_vblank
	jsr check_confirm
	beq .wc_lp
-	bit $d011
	bmi -
	rts

read_kb_joy
	lda #$ff
	sta $dc02
	lda #$00
	sta $dc00
	lda $dc01
	eor #$ff
	sta in_kb
	lda #$00
	sta $dc02
	lda $dc00
	eor #$ff
	and #$1f
	sta in_joy
	lda #$ff
	sta $dc02
	sta $dc00
	rts

fill_scr_a
	ldx #0
-	sta SCR_A,x
	sta SCR_A + $100,x
	sta SCR_A + $200,x
	dex
	bne -
	ldx #232
-	sta SCR_A + $300 - 1,x
	dex
	bne -
	rts

fill_col_ram
	ldx #0
-	sta $d800,x
	sta $d900,x
	sta $da00,x
	dex
	bne -
	ldx #232
-	sta $db00 - 1,x
	dex
	bne -
	rts

; A = color, X = row 0..24
set_row_col
	pha
	jsr col_row_ptr
	pla
	ldy #39
-	sta (dst_ptr),y
	dey
	bpl -
	rts

; X = row: cols 0..25 red (2), cols 26..39 white (1)
set_label_row_col
	jsr col_row_ptr
	ldy #25
	lda #2
-	sta (dst_ptr),y
	dey
	bpl -
	ldy #39
	lda #1
-	sta (dst_ptr),y
	dey
	cpy #26
	bcs -
	rts

col_row_ptr
	lda scr_row_lo,x
	sta dst_ptr
	lda scr_row_hi,x
	clc
	adc #($d8 - >SCR_A)
	sta dst_ptr+1
	rts

; X = col, Y = row -> sets dst_ptr into SCR_A
set_cursor
	stx in_col
	clc
	lda scr_row_lo,y
	adc in_col
	sta dst_ptr
	lda scr_row_hi,y
	adc #0
	sta dst_ptr+1
	rts

print_str
	sta src_ptr
	stx src_ptr+1
	ldy #0
.ps_l
	lda (src_ptr),y
	beq .ps_d
	sta (dst_ptr),y
	iny
	bne .ps_l
.ps_d
	tya
	clc
	adc dst_ptr
	sta dst_ptr
	bcc +
	inc dst_ptr+1
+	rts

; A/X = string, Y = row -> centered on 40 cols
print_centered
	sta src_ptr
	stx src_ptr+1
	sty in_row
	ldy #0
.pc_len
	lda (src_ptr),y
	beq .pc_got
	iny
	bne .pc_len
.pc_got
	sty in_tmp
	lda #40
	sec
	sbc in_tmp
	lsr
	tax
	ldy in_row
	jsr set_cursor
	lda src_ptr
	ldx src_ptr+1
	jmp print_str

; A = count, X = total -> A = 0..100 (100 if total == 0)
calc_pct
	stx in_div
	beq .cp_100
	cmp in_div
	bcs .cp_100
	sta in_rem_l
	lda #0
	sta in_rem_h
	asl in_rem_l
	rol in_rem_h
	asl in_rem_l
	rol in_rem_h			; *4
	lda in_rem_l
	sta in_val_l
	lda in_rem_h
	sta in_val_h
	ldx #3
-	asl in_rem_l
	rol in_rem_h
	dex
	bne -				; *32
	clc
	lda in_val_l
	adc in_rem_l
	sta in_val_l
	lda in_val_h
	adc in_rem_h
	sta in_val_h
	asl in_rem_l
	rol in_rem_h			; *64
	clc
	lda in_val_l
	adc in_rem_l
	sta in_val_l
	lda in_val_h
	adc in_rem_h
	sta in_val_h
	ldx #0
.div_lp
	lda in_val_h
	bne .div_sub
	lda in_val_l
	cmp in_div
	bcc .div_done
.div_sub
	sec
	lda in_val_l
	sbc in_div
	sta in_val_l
	lda in_val_h
	sbc #0
	sta in_val_h
	inx
	bne .div_lp
.div_done
	txa
	rts
.cp_100
	lda #100
	rts

; A = 0..100 right-aligned in 3 columns.
print_num3
	ldx #' '
	cmp #100
	bcc +
	sbc #100
	ldx #'1'
+	pha
	txa
	sta in_tmp			; remember whether hundreds was space
	jsr put_char
	pla
	jsr div10
	pha				; ones
	txa
	bne .pn_t
	lda in_tmp
	cmp #' '
	beq .pn_sp
	lda #0
.pn_t
	ora #'0'
	bne .pn_p
.pn_sp
	lda #' '
.pn_p
	jsr put_char
	pla
	ora #'0'
	jmp put_char

; A = sec lo, X = sec hi -> prints M:SS or MM:SS (clamped < 60m)
print_mmss
	sta in_val_l
	stx in_val_h
	ldx #0
.pm_lp
	lda in_val_h
	bne .pm_sub
	lda in_val_l
	cmp #60
	bcc .pm_out
.pm_sub
	sec
	lda in_val_l
	sbc #60
	sta in_val_l
	lda in_val_h
	sbc #0
	sta in_val_h
	inx
	cpx #60
	bcc .pm_lp
.pm_out
	txa
	jsr div10
	pha
	txa
	beq +
	ora #'0'
	bne ++
+	lda #' '
++	jsr put_char
	pla
	ora #'0'
	jsr put_char
	lda #':'
	jsr put_char
	lda in_val_l
	jsr div10
	pha
	txa
	ora #'0'
	jsr put_char
	pla
	ora #'0'
	jmp put_char

div10
	ldx #0
	sec
-	cmp #10
	bcc +
	sbc #10
	inx
	bne -
+	rts

put_char
	ldy #0
	sta (dst_ptr),y
	inc dst_ptr
	bne +
	inc dst_ptr+1
+	rts

scr_row_lo
	!for r, 0, 24 { !byte <(SCR_A + r * 40) }
scr_row_hi
	!for r, 0, 24 { !byte >(SCR_A + r * 40) }
bit_tab
	!byte $01, $02, $04, $08, $10, $20, $40, $80

in_pk		!byte 0
in_pi		!byte 0
in_ps		!byte 0
in_cur		!byte 0
in_tg		!byte 0
in_n		!byte 0
in_skip		!byte 0
in_lrow		!byte 0
in_prev_en	!byte 0
in_new_bit	!byte 0
in_tt		!byte 0, 0, 0, 0
in_tc		!byte 0, 0, 0, 0

str_finished	!text "finished",0
str_kills	!text "kills",0
str_items	!text "items",0
str_secrets	!text "secrets",0
str_time	!text "time",0
str_par		!text "par",0
str_press	!text "press fire or space",0
str_entering	!text "entering",0

!source "inter_data.asm"

!if INTER_TOP_BYTES > $0600 {
	!error "inter_tiles_top exceeds CH_A_TOP 1.5KB window ($0600)"
}
!if INTER_BOT_BYTES > $0600 {
	!error "inter_tiles_bot exceeds CH_A_BOT 1.5KB window ($0600)"
}

inter_end = *
!if inter_tiles_top > SCR_A {
	!error "INTER code and data reach SCR_A ($C000); tiles start=$", inter_tiles_top
}
!if inter_end > SCR_A + 1000 {
	!error "INTER overlay exceeds SCR_A ($C3E8); end=$", inter_end
}
