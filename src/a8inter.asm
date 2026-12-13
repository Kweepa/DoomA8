; Level-end Stats & Phobos Intermission Map overlay (Atari 8-bit).
; Loaded at INTER_BASE ($A300) over the heap by a8_intermission (a8inter_stub.asm).
!cpu 6502
!to "inter.prg", cbm

!source "build_flags.asm"
!source "mem.asm"
!source "zp.asm"
!source "map_counts.asm"
!source "a8intersyms.asm"
!source "a8inter_data.asm"

!if end_game > INTER_BASE {
	!error "game overlaps INTER_BASE: end_game=", end_game
}

*= INTER_BASE
	jmp inter_entry

; Memory layout during intermission:
;   $A300..<$B000  overlay code + small tables (asserted <= $B000)
;   $B000..$BC00   LZ+RLE map streams at load; then reused once decompressed:
;     $B000..$B09F   MAP_CAP (4x40 Mode 2 caption)
;     $B100..$B1B7   MAP_DL  (Map Display List)
;     $B300..$B7FF   PM_BASE ($B0) single-line missiles + P0..P3
;   $C000..$C3BF   STATS_SCR (24x40 Mode 2) / $C000..$CEFF MAP_TOP (96x40 Mode E)
;   $CF00..$CF1F   STATS_DL (32 bytes)
;   $E000..$EB3F   MAP_BOT (72x40 Mode E)
;   $F800..$FFFF   resident UI font
STATS_SCR	= $C000
STATS_DL	= $CF00
PM_BASE		= $B000
MAP_CAP		= $B000
MAP_DL		= $B100
PM_P0		= $B400
PM_P1		= $B500
PM_P2		= $B600
PM_P3		= $B700
MAP_TOP		= $C000
MAP_BOT		= $E000
MAP_HPOS0	= 48
MAP_PM_Y0	= 60			; 8 ANTIC start + 20 blanks + 32 caption lines

; Local overlay state (keeps ZP usage to src_ptr/dst_ptr/init_ptr only).
in_dli_idx	!byte 0
in_vbi_cnt	!byte 0
in_prior	!byte 0
in_top_pf2	!byte 0
in_top_pf1	!byte 0
in_next_pf0	!byte 0
in_next_pf1	!byte 0
in_next_pf2	!byte 0
dli_pf0		!fill 3, 0
dli_pf1		!fill 3, 0
dli_pf2		!fill 3, 0

col_red_hue	!byte 0
col_yel_hue	!byte 0
col_map_pf0	!byte 0
col_map_pf1	!byte 0
col_map_pf2	!byte 0
col_pm_here	!byte 0

in_pk		!byte 0
in_pi		!byte 0
in_ps		!byte 0
in_skip		!byte 0
in_prev_btn	!byte 0
in_lrow		!byte 0
in_tg		!byte 0
in_cur		!byte 0
in_n		!byte 0
in_col		!byte 0
in_row		!byte 0
in_val_l	!byte 0
in_val_h	!byte 0
in_rem_l	!byte 0
in_rem_h	!byte 0
in_div		!byte 0
in_tmp		!byte 0
in_tt		!fill 4, 0
in_tc		!fill 4, 0

in_blink	!byte 0
in_splat_k	!byte 0
in_splat_r	!byte 0
in_splat_b	!byte 0
in_splat_y	!byte 0
in_splat_x	!byte 0
in_rle_cnt	!byte 0
in_rle_val	!byte 0
in_ax		!byte 0
in_tx		!byte 0

; ---------------------------------------------------------------------------
; Entry ($A300): IRQ/NMI off, DMACTL=0, $D301=$FE (RAM under OS).
; ---------------------------------------------------------------------------
inter_entry
	jsr play_sound_init
	lda #$40
	jsr a8_to_pal
	sta col_red_hue
	lda #$10
	jsr a8_to_pal
	sta col_yel_hue
	lda #$34
	jsr a8_to_pal
	sta col_map_pf0
	lda #$ca
	jsr a8_to_pal
	sta col_map_pf1
	lda #$48
	jsr a8_to_pal
	sta col_map_pf2
	sta col_pm_here

	jsr show_stats_screen
	lda level_num
	cmp #MAP_NLEVELS
	bcs .ie_wait_sfx
	jsr show_map_screen
	jmp inter_done

.ie_wait_sfx
	ldx #22				; let leaving-card SOUND_SGCOCK finish
	jsr wait_x_frames

inter_done
	jsr wait_vblank
	sei
	lda #0
	sta $d40e				; NMI off
	sta $d400				; DMA off
	sta $d01d				; GRACTL off
	ldx #$15
.clr_gtia
	sta $d000,x
	dex
	bpl .clr_gtia
	sta $d01a				; COLBK = 0
	sta $d201
	sta $d203
	sta $d205
	sta $d207
	jmp install_irq_vectors

; ---------------------------------------------------------------------------
; Overlay NMI (VBI + fast pre-staged DLI)
; ---------------------------------------------------------------------------
inter_nmi
	pha
	bit $d40f
	bpl .nmi_vbi
	lda in_next_pf2
	sta $d40a				; WSYNC (hits early on scanline 7)
	sta $d018				; COLPF2
	lda in_next_pf1
	sta $d017				; COLPF1
	lda in_next_pf0
	sta $d016				; COLPF0
	sta $d40f				; ack DLI
	txa
	pha
	ldx in_dli_idx
	cpx #3
	bcs .dli_done
	lda dli_pf0,x
	sta in_next_pf0
	lda dli_pf1,x
	sta in_next_pf1
	lda dli_pf2,x
	sta in_next_pf2
	inc in_dli_idx
.dli_done
	pla
	tax
	pla
	rti

.nmi_vbi
	sta $d40f				; ack VBI
	txa
	pha
	lda #0
	sta $d01a				; COLBK = black
	sta $d401				; CHACTL = 0
	sta $d016				; COLPF0 = 0
	lda #$f8
	sta $d409				; CHBASE = $F800
	lda in_prior
	sta $d01b
	lda in_top_pf2
	sta $d018
	lda in_top_pf1
	sta $d017
	lda dli_pf0
	sta in_next_pf0
	lda dli_pf1
	sta in_next_pf1
	lda dli_pf2
	sta in_next_pf2
	lda #1
	sta in_dli_idx
	lda #$c0				; arm DLIs now that frame starts at top
	sta $d40e
	inc in_vbi_cnt
	pla
	tax
	pla
	rti

; ---------------------------------------------------------------------------
; Screen 1: Level-end Stats Card (8 text rows spaced by ANTIC blank lines)
; ---------------------------------------------------------------------------
show_stats_screen
	ldx #0
	lda #$20
.clr_p
	sta STATS_SCR,x
	inx
	bne .clr_p
.clr_t
	sta STATS_SCR+256,x
	inx
	cpx #64					; 256 + 64 = 320 (8 rows)
	bcc .clr_t

	ldx #stats_dl_end - stats_dl_tmpl - 1
.cp_sdl
	lda stats_dl_tmpl,x
	sta STATS_DL,x
	dex
	bpl .cp_sdl

	; Compute percentages & cap time at 9:59 (599 = $0257)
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

	; Draw level name (text row 0), "finished" (text row 1), labels (rows 2..6)
	ldx level_num
	dex
	lda inter_name_lo,x
	pha
	lda inter_name_hi,x
	tax
	pla
	ldy #0
	jsr stats_print_centered

	lda #<str_finished
	ldx #>str_finished
	ldy #1
	jsr stats_print_centered

	ldx #0
.st_lbl
	stx in_n
	lda st_lrow,x
	tay
	ldx #9
	jsr stats_cursor
	ldx in_n
	lda st_lsl,x
	pha
	lda st_lsh,x
	tax
	pla
	jsr print_str
	ldx in_n
	inx
	cpx #5
	bcc .st_lbl

	; Pre-stage DLI palette bands: white -> red -> yellow -> grey
	lda #0
	sta dli_pf0
	sta dli_pf0+1
	sta dli_pf0+2
	sta dli_pf2+2
	lda col_red_hue
	sta dli_pf2
	lda #$0a
	sta dli_pf1
	lda col_yel_hue
	sta dli_pf2+1
	lda #$0e
	sta dli_pf1+1
	lda #$08
	sta dli_pf1+2

	; Enable ANTIC display (VBI arms DLIs at top of frame)
	sei
	lda #0
	sta in_prior
	sta in_top_pf2
	sta $d01d
	sta $d40e
	sta $d40f
	lda #$0e
	sta in_top_pf1
	lda #<inter_nmi
	sta $fffa
	lda #>inter_nmi
	sta $fffb
	lda #<STATS_DL
	sta $d402
	lda #>STATS_DL
	sta $d403
	lda #$22
	sta $d400
	lda #$40
	sta $d40e
	cli
	jsr wait_vblank

	jsr wait_release
	lda #0
	sta in_skip
	sta in_prev_btn

	lda #2
	ldx in_pk
	jsr roll_pct
	lda #3
	ldx in_pi
	jsr roll_pct
	lda #4
	ldx in_ps
	jsr roll_pct
	jsr roll_time

	lda #<str_press
	ldx #>str_press
	ldy #7
	jsr stats_print_centered

	lda in_skip
	beq +
	jsr wait_release
+
	jsr wait_confirm
	lda #SOUND_SGCOCK
	jmp play_sound

st_lrow	!byte 2, 3, 4, 5, 6
st_lsl	!byte <str_kills, <str_items, <str_secrets, <str_time, <str_par
st_lsh	!byte >str_kills, >str_items, >str_secrets, >str_time, >str_par

stats_dl_tmpl
	!byte $70,$70,$30
	!byte $70,$70
	!byte $42,<STATS_SCR,>STATS_SCR
	!byte $f0
	!byte $02
	!byte $70,$70,$f0
	!byte $02
	!byte $70
	!byte $02
	!byte $70
	!byte $02
	!byte $70,$70
	!byte $02
	!byte $70
	!byte $02
	!byte $70,$70,$f0
	!byte $02
	!byte $41,<STATS_DL,>STATS_DL
stats_dl_end

; ---------------------------------------------------------------------------
; Stats roll-up logic
; ---------------------------------------------------------------------------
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

roll_pct
	sta in_lrow
	stx in_tg
	lda #0
	sta in_cur
	sta in_n
.rp_lp
	ldy in_lrow
	ldx #27
	jsr stats_cursor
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
	ldy #5
	ldx #26
	jsr stats_cursor
	lda in_tc+0
	ldx in_tc+1
	jsr print_mmss

	ldy #6
	ldx #26
	jsr stats_cursor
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
; Screen 2 & 3: Phobos Intermission Map (Mode 2 caption + 160x168 Mode E + PMG)
; ---------------------------------------------------------------------------
show_map_screen
	jsr wait_vblank
	sei
	lda #0
	sta $d40e
	sta $d400
	sta $d01d
	cli

	; Decompress LZ+RLE map streams BEFORE clearing $B000..$B7FF
	lda #<inter_map_top
	sta src_ptr
	lda #>inter_map_top
	sta src_ptr+1
	lda #<MAP_TOP
	sta dst_ptr
	lda #>MAP_TOP
	sta dst_ptr+1
	jsr lz_decompress

	lda #<inter_map_bot
	sta src_ptr
	lda #>inter_map_bot
	sta src_ptr+1
	lda #<MAP_BOT
	sta dst_ptr
	lda #>MAP_BOT
	sta dst_ptr+1
	jsr lz_decompress

	; Zero $B000..$B7FF (caption, DL, missiles, P0..P3)
	lda #<PM_BASE
	sta dst_ptr
	lda #>PM_BASE
	sta dst_ptr+1
	ldx #8
	ldy #0
	tya
.z_pm
	sta (dst_ptr),y
	iny
	bne .z_pm
	inc dst_ptr+1
	dex
	bne .z_pm

	jsr build_map_dl

	; Stamp splats for previous finished levels 0 .. level_num-2
	lda #0
	sta in_splat_k
.prev_sp
	ldx level_num
	dex
	cpx in_splat_k
	bcc .sp_done
	beq .sp_done
	lda in_splat_k
	jsr stamp_splat
	inc in_splat_k
	bne .prev_sp
.sp_done

	; Load PMG arrow (P0) & "YOU ARE HERE" (P1..P3) for next level (node = level_num)
	ldy level_num
	lda inter_arrow_x,y
	clc
	adc #MAP_HPOS0
	sta in_ax
	lda inter_text_x,y
	clc
	adc #MAP_HPOS0
	sta in_tx

	lda inter_arrow_side,y
	bne .arr1
	lda #<inter_spr_arrow0
	sta src_ptr
	lda #>inter_spr_arrow0
	jmp .arr_cp
.arr1
	lda #<inter_spr_arrow1
	sta src_ptr
	lda #>inter_spr_arrow1
.arr_cp
	sta src_ptr+1
	lda inter_arrow_y,y
	clc
	adc #MAP_PM_Y0
	tax
	ldy #0
.acp_lp
	lda (src_ptr),y
	sta PM_P0,x
	inx
	iny
	cpy #8
	bcc .acp_lp

	ldy level_num
	lda inter_text_y,y
	clc
	adc #MAP_PM_Y0
	tax
	ldy #0
.hcp_lp
	lda inter_spr_here0,y
	sta PM_P1,x
	lda inter_spr_here1,y
	sta PM_P2,x
	lda inter_spr_here2,y
	sta PM_P3,x
	inx
	iny
	cpy #16
	bcc .hcp_lp

	; Phase 1: "<Finished Level> / Finished" (~1s)
	lda #0
	jsr draw_map_caption

	sei
	lda #1
	sta in_prior			; players over playfield
	lda #>PM_BASE
	sta $d407				; PMBASE
	lda #0
	sta $d008				; SIZEP0..3 = normal
	sta $d009
	sta $d00a
	sta $d00b
	sta $d000				; HPOSP0..3 = 0 (hidden)
	sta $d001
	sta $d002
	sta $d003
	lda #$0e
	sta $d012				; COLPM0 = white arrow
	lda col_pm_here
	sta $d013				; COLPM1..3 = bright red
	sta $d014
	sta $d015
	lda #0
	sta $d40e
	sta $d40f
	lda #<inter_nmi
	sta $fffa
	lda #>inter_nmi
	sta $fffb
	lda #<MAP_DL
	sta $d402
	lda #>MAP_DL
	sta $d403
	lda #$03
	sta $d01d				; GRACTL: players + missiles
	lda #$3e
	sta $d400				; DMACTL: 1-line PMG + normal playfield
	lda #$40
	sta $d40e
	cli
	jsr wait_vblank
	jsr sample_confirm

	ldx #50
	jsr wait_x_frames

	; Phase 2: new splat lands with explosion (~1s, skippable)
	ldx level_num
	dex
	txa
	jsr stamp_splat
	lda #SOUND_RXPLOD
	jsr play_sound
	jsr sample_confirm
	ldx #50
.p2_lp
	txa
	pha
	jsr wait_vblank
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

	; Phase 3: "Entering / <Next Level>" + blinking arrow & "YOU ARE HERE"
	lda #1
	jsr draw_map_caption
	lda #0
	sta in_blink
	jsr sample_confirm

.p3_lp
	jsr wait_vblank
	lda in_blink
	and #31
	cmp #20
	bcs .p3_hide
	lda in_ax
	sta $d000
	lda in_tx
	sta $d001
	clc
	adc #8
	sta $d002
	clc
	adc #8
	sta $d003
	jmp .p3_chk
.p3_hide
	lda #0
	sta $d000
	sta $d001
	sta $d002
	sta $d003
.p3_chk
	inc in_blink
	jsr check_confirm
	beq .p3_lp

	lda #SOUND_SGCOCK
	jsr play_sound
	ldx #22
	jmp wait_x_frames

; Build MAP_DL at $B100.
build_map_dl
	lda #<MAP_DL
	sta dst_ptr
	lda #>MAP_DL
	sta dst_ptr+1
	ldx #0
.hdr
	lda map_dl_head,x
	jsr emit_byte
	inx
	cpx #map_dl_head_end - map_dl_head
	bcc .hdr

	ldx #95
	jsr emit_mode_e
	lda #$4e
	jsr emit_byte
	lda #<MAP_BOT
	jsr emit_byte
	lda #>MAP_BOT
	jsr emit_byte
	ldx #71
	jsr emit_mode_e
	lda #$41
	jsr emit_byte
	lda #<MAP_DL
	jsr emit_byte
	lda #>MAP_DL
	jmp emit_byte

emit_mode_e
	lda #$0e
	jsr emit_byte
	dex
	bne emit_mode_e
	rts

emit_byte
	ldy #0
	sta (dst_ptr),y
	inc dst_ptr
	bne +
	inc dst_ptr+1
+	rts

map_dl_head
	!byte $70,$70,$30
	!byte $70
	!byte $c2,<MAP_CAP,>MAP_CAP
	!byte $02
	!byte $f0
	!byte $4e,<MAP_TOP,>MAP_TOP
map_dl_head_end

; A = 0 -> "<finished name> / finished" (white / red)
; A != 0 -> "entering / <next name>" (red / white)
draw_map_caption
	pha
	ldx #79
	lda #$20
.clr_cap
	sta MAP_CAP,x
	dex
	bpl .clr_cap
	lda #0
	sta dli_pf0
	lda col_map_pf0
	sta dli_pf0+1
	lda col_map_pf1
	sta dli_pf1+1
	lda col_map_pf2
	sta dli_pf2+1
	pla
	bne .cap_enter

	lda #$00
	sta in_top_pf2
	lda #$0e
	sta in_top_pf1
	lda col_red_hue
	sta dli_pf2
	lda #$0a
	sta dli_pf1

	ldx level_num
	dex
	lda inter_name_lo,x
	pha
	lda inter_name_hi,x
	tax
	pla
	ldy #0
	jsr map_print_centered
	lda #<str_finished
	ldx #>str_finished
	ldy #1
	jmp map_print_centered

.cap_enter
	lda col_red_hue
	sta in_top_pf2
	lda #$0a
	sta in_top_pf1
	lda #$00
	sta dli_pf2
	lda #$0e
	sta dli_pf1

	lda #<str_entering
	ldx #>str_entering
	ldy #0
	jsr map_print_centered
	ldx level_num
	lda inter_name_lo,x
	pha
	lda inter_name_hi,x
	tax
	pla
	ldy #1
	jmp map_print_centered

; Decompress LZSS+RLE ($00 EOF) from src_ptr to dst_ptr.
lz_decompress
.lz_lp
	jsr get_src_byte
	beq .lz_done
	bpl .lz_lit
	cmp #$c0
	bcs .lz_ref
	; RLE: (c & $3F) + 3 copies of next byte
	and #$3f
	clc
	adc #3
	sta in_rle_cnt
	jsr get_src_byte
	ldy in_rle_cnt
	dey
.lz_rpl
	sta (dst_ptr),y
	dey
	bpl .lz_rpl
	jsr lz_adv_dst
	jmp .lz_lp
.lz_ref
	; LZ backref: len = (c & $3F) + 3, dist = next byte
	and #$3f
	clc
	adc #3
	sta in_rle_cnt
	jsr get_src_byte
	sta in_rle_val
	sec
	lda dst_ptr
	sbc in_rle_val
	sta init_ptr
	lda dst_ptr+1
	sbc #0
	sta init_ptr+1
	ldy #0
.lz_cp
	lda (init_ptr),y
	sta (dst_ptr),y
	iny
	cpy in_rle_cnt
	bcc .lz_cp
	jsr lz_adv_dst
	jmp .lz_lp
.lz_lit
	; Literal run: A bytes
	sta in_rle_cnt
	ldy #0
.lz_llp
	lda (src_ptr),y
	sta (dst_ptr),y
	iny
	cpy in_rle_cnt
	bcc .lz_llp
	clc
	lda src_ptr
	adc in_rle_cnt
	sta src_ptr
	bcc +
	inc src_ptr+1
+	jsr lz_adv_dst
	jmp .lz_lp
.lz_done
	rts

get_src_byte
	ldy #0
	lda (src_ptr),y
	inc src_ptr
	bne +
	inc src_ptr+1
+	cmp #0
	rts

lz_adv_dst
	clc
	lda dst_ptr
	adc in_rle_cnt
	sta dst_ptr
	bcc +
	inc dst_ptr+1
+	rts

; Stamp 8x16 Mode E splat (color %11) for level index A (0..7).
stamp_splat
	tax
	lda inter_splat_x,x
	sta in_splat_x
	lda inter_splat_y,x
	sta in_splat_y
	lda #0
	sta in_splat_r
.ss_row
	ldx in_splat_r
	lda inter_spr_splat,x
	beq .ss_next
	sta in_splat_b
	lda in_splat_y
	clc
	adc in_splat_r
	cmp #96
	bcc .ss_top
	sbc #96
	ldx #>MAP_BOT
	bne .ss_addr
.ss_top
	ldx #>MAP_TOP
.ss_addr
	jsr mul40_base
	ldx #0					; dx = 0..7
.ss_bit
	asl in_splat_b
	bcc .ss_bnext
	txa
	clc
	adc in_splat_x
	pha
	lsr
	lsr
	tay					; byte column = px >> 2
	pla
	and #3
	sta in_div
	lda (dst_ptr),y
	stx in_tmp
	ldx in_div
	ora mode_e_mask,x
	sta (dst_ptr),y
	ldx in_tmp
.ss_bnext
	inx
	cpx #8
	bcc .ss_bit
.ss_next
	inc in_splat_r
	lda in_splat_r
	cmp #16
	bcc .ss_row
	rts

mode_e_mask
	!byte $c0, $30, $0c, $03

; ---------------------------------------------------------------------------
; Helpers: VBI wait, input, text, math
; ---------------------------------------------------------------------------
wait_x_frames
	txa
	pha
	jsr wait_vblank
	pla
	tax
	dex
	bne wait_x_frames
	rts

wait_vblank
	lda in_vbi_cnt
-	cmp in_vbi_cnt
	beq -
	jsr flush_sfx
	jmp update_sfx

read_confirm
	lda $d010				; port 1 joystick fire (0 = pressed)
	beq .rc_yes
	lda mouse_en
	beq .rc_start
	lda $d011				; port 2 ST mouse left button (0 = pressed)
	beq .rc_yes
.rc_start
	lda $d01f				; console START (bit 0 = 0)
	and #$01
	beq .rc_yes
	lda $d20f				; SKSTAT bit 2 = 0 if any key down
	and #$04
	beq .rc_yes
	lda #0
	rts
.rc_yes
	lda #1
	rts

sample_confirm
	jsr read_confirm
	sta in_prev_btn
	rts

check_confirm
	jsr read_confirm
	sta in_tmp
	eor in_prev_btn
	and in_tmp
	bne .cc_yes
	lda in_tmp
	sta in_prev_btn
	lda #0
	rts
.cc_yes
	lda in_tmp
	sta in_prev_btn
	lda #1
	rts

wait_release
	jsr wait_vblank
	jsr read_confirm
	bne wait_release
	rts

wait_confirm
	jsr wait_vblank
	jsr sample_confirm
.wc_lp
	jsr wait_vblank
	jsr check_confirm
	beq .wc_lp
	rts

; Set dst_ptr = (X << 8) + A * 40.
mul40_base
	stx in_tmp
	sta dst_ptr
	lda #0
	sta dst_ptr+1
	asl dst_ptr
	rol dst_ptr+1			; *2
	asl dst_ptr
	rol dst_ptr+1			; *4
	asl dst_ptr
	rol dst_ptr+1			; *8
	lda dst_ptr
	pha
	lda dst_ptr+1
	pha
	asl dst_ptr
	rol dst_ptr+1			; *16
	asl dst_ptr
	rol dst_ptr+1			; *32
	pla
	sta in_div
	pla
	clc
	adc dst_ptr
	sta dst_ptr
	lda in_div
	adc dst_ptr+1
	clc
	adc in_tmp
	sta dst_ptr+1
	rts

; Set dst_ptr = (X << 8) + in_row * 40 + in_col.
set_cursor_base
	lda in_row
	jsr mul40_base
	clc
	lda dst_ptr
	adc in_col
	sta dst_ptr
	bcc +
	inc dst_ptr+1
+	rts

stats_cursor
	stx in_col
	sty in_row
	ldx #>STATS_SCR
	jmp set_cursor_base

put_char
	ldy #0
	sta (dst_ptr),y
	inc dst_ptr
	bne +
	inc dst_ptr+1
+	rts

print_str
	sta src_ptr
	stx src_ptr+1
	ldy #0
.ps_lp
	lda (src_ptr),y
	beq .ps_done
	sty in_tmp
	jsr put_char
	ldy in_tmp
	iny
	bne .ps_lp
.ps_done
	rts

measure_center
	sta src_ptr
	stx src_ptr+1
	sty in_row
	ldy #0
.mc_lp
	lda (src_ptr),y
	beq .mc_got
	iny
	cpy #40
	bcc .mc_lp
.mc_got
	sty in_tmp
	lda #40
	sec
	sbc in_tmp
	lsr
	sta in_col
	rts

stats_print_centered
	jsr measure_center
	ldx #>STATS_SCR
	jsr set_cursor_base
	lda src_ptr
	ldx src_ptr+1
	jmp print_str

map_print_centered
	jsr measure_center
	ldx #>MAP_CAP
	jsr set_cursor_base
	lda src_ptr
	ldx src_ptr+1
	jmp print_str

; Print A (0..100) right-aligned in 3 columns.
print_num3
	cmp #100
	bcc .n3_lt100
	lda #'1'
	jsr put_char
	lda #'0'
	jsr put_char
	lda #'0'
	jmp put_char
.n3_lt100
	ldx #0
	sec
.n3_div10
	cmp #10
	bcc .n3_d10_done
	sbc #10
	inx
	bne .n3_div10
.n3_d10_done
	pha
	lda #' '
	jsr put_char
	txa
	beq .n3_sp2
	ora #'0'
	bne .n3_p2
.n3_sp2
	lda #' '
.n3_p2
	jsr put_char
	pla
	ora #'0'
	jmp put_char

; Print seconds (A=lo, X=hi, < 600) as m:ss.
print_mmss
	sta in_val_l
	stx in_val_h
	ldx #0
.mm_lp
	lda in_val_h
	bne .mm_sub
	lda in_val_l
	cmp #60
	bcc .mm_done
.mm_sub
	sec
	lda in_val_l
	sbc #60
	sta in_val_l
	lda in_val_h
	sbc #0
	sta in_val_h
	inx
	bne .mm_lp
.mm_done
	txa
	ora #'0'
	jsr put_char
	lda #':'
	jsr put_char
	lda in_val_l
	ldx #0
	sec
.mm_d10
	cmp #10
	bcc .mm_s2
	sbc #10
	inx
	bne .mm_d10
.mm_s2
	pha
	txa
	ora #'0'
	jsr put_char
	pla
	ora #'0'
	jmp put_char

; A = found, X = total -> A = found * 100 / total (100 if total == 0).
calc_pct
	stx in_div
	cpx #0
	bne .cp_go
	lda #100
	rts
.cp_go
	sta in_tmp
	lda #0
	sta in_rem_l
	sta in_rem_h
.cp_mul
	lda in_tmp
	beq .cp_div
	dec in_tmp
	clc
	lda in_rem_l
	adc #100
	sta in_rem_l
	bcc .cp_mul
	inc in_rem_h
	bne .cp_mul
.cp_div
	ldx #0
.cp_sub
	lda in_rem_h
	bne .cp_do
	lda in_rem_l
	cmp in_div
	bcc .cp_done
.cp_do
	sec
	lda in_rem_l
	sbc in_div
	sta in_rem_l
	lda in_rem_h
	sbc #0
	sta in_rem_h
	inx
	cpx #100
	bcc .cp_sub
.cp_done
	txa
	rts

str_finished	!text "finished",0
str_entering	!text "entering",0
str_kills	!text "kills",0
str_items	!text "items",0
str_secrets	!text "secret",0
str_time	!text "time",0
str_par		!text "par",0
str_press	!text "press fire",0

	+a8_inter_tables

inter_code_end = *
!if inter_code_end > PM_BASE {
	!error "a8inter code/tables reach PM_BASE ($B000), end=", inter_code_end
}

	+a8_inter_map_rle

inter_end = *
!if inter_end > HEAP_LIM {
	!error "a8inter.prg overflows HEAP_LIM ($BC00), end=", inter_end
}
