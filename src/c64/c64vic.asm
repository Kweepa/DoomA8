; VIC Bank 3, 24x16 unique-char viewport (192x128), double-buffer swap
!zone vic

init_vic
	; Absolute write to $dd00 (Krill DDRA=$03 rule: never RMW $dd00).
	lda #$00
	sta $dd00

	lda #$0b				; 25 rows, YSCROLL=3, text, DEN off
	sta $d011
	lda #$08				; 40 cols, no MCM
	sta $d016

	lda #D018_A_UI
	sta $d018
	lda #COL_BORDER
	sta $d020
	sta vic_border
	lda #COL_HUD_BG
	sta $d021

	lda #1
	sta den_arm				; view split sets DEN after first apply_show
	lda #0
	sta $d015				; sprites off until init_weapon
	sta palette_dirty
	sta draw_buf
	sta show_buf
	sta pub_ph
	lda #$ff
	sta palette_room
	lda #D018_A_BOT
	sta show_d018_bot
	jmp set_draw_ptrs

; Colour RAM: outside = background (invisible), viewport = vector colour
fill_colour
	ldx #0
	lda #COL_OUTSIDE
-
	sta $d800,x
	sta $d900,x
	sta $da00,x
	sta $db00,x
	inx
	bne -

	lda #COL_LINE
fill_vp						; A = colour for the VIEW_W x VIEW_H viewport
	tax
	lda #<($d800 + VIEW_OFF)
	sta init_ptr
	lda #>($d800 + VIEW_OFF)
	sta init_ptr+1
	lda #VIEW_H
	sta init_row
.vrow
	ldy #0
	txa
.vcol
	sta (init_ptr),y
	iny
	cpy #VIEW_W
	bne .vcol
	clc
	lda init_ptr
	adc #40
	sta init_ptr
	bcc +
	inc init_ptr+1
+
	dec init_row
	bne .vrow
	rts

; 24x16 viewport only — uses col_line (room palette)
fill_viewport_colour
	lda col_line
	jmp fill_vp

; Translate Atari GTIA room_bg (hue<<4 | lum) into C64 col_bg + contrasting
; col_line / col_fx / col_wpn. Sets palette_dirty = 1 for the flyback IRQ.
apply_room_palette
	ldx room_idx
	+lda_mx room_bg
	pha
	and #$0f
	sta proc_tmp0				; lum 0..14
	pla
	lsr
	lsr
	lsr
	lsr
	tay					; hue 0..15
	beq .arp_grey
	lda a8_hue_c64_dark,y
	ldx proc_tmp0
	cpx #8
	bcc .arp_have_bg
	lda a8_hue_c64_lit,y
	jmp .arp_have_bg
.arp_grey
	ldx proc_tmp0
	lda #0					; black
	cpx #2
	bcc .arp_have_bg
	lda #11					; dark grey
	cpx #6
	bcc .arp_have_bg
	lda #12					; medium grey
	cpx #10
	bcc .arp_have_bg
	lda #15					; light grey
	cpx #14
	bcc .arp_have_bg
	lda #1					; white
.arp_have_bg
	sta col_bg
	tax
	lda c64_bg_line,x
	sta col_line
	lda c64_bg_wpn,x
	sta col_wpn
	lda c64_bg_fx,x
	sta col_fx
	lda #1
	sta palette_dirty
	lda room_idx
	sta palette_room
	rts

; Atari GTIA hues 0..15 -> C64 VIC-II color indices (dark/lit variants).
a8_hue_c64_dark
	!byte 0, 9, 9, 2, 2, 4, 6, 6, 6, 6, 3, 5, 5, 5, 9, 8
a8_hue_c64_lit
	!byte 15, 7, 8, 10, 10, 4, 14, 14, 14, 3, 3, 13, 13, 13, 7, 7

; Per-C64-background (0..15) contrasting vector line, weapon sprite, and FX colors.
; 0 blk, 1 wht, 2 red, 3 cyn, 4 pur, 5 grn, 6 blu, 7 yel, 8 org, 9 brn, 10 lrd, 11 dgy, 12 mgy, 13 lgn, 14 lbl, 15 lgy
c64_bg_line
	!byte 7, 0, 7, 0, 7, 7, 7, 0, 1, 7, 0, 7, 7, 0, 0, 0
c64_bg_wpn
	!byte 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
c64_bg_fx
	!byte 1, 2, 1, 2, 1, 1, 1, 2, 1, 1, 2, 1, 1, 2, 1, 2

; Call once per frame after movement — skips if room unchanged
maybe_room_palette
	lda room_idx
	cmp palette_room
	beq .mrpdone
	jsr apply_room_palette
.mrpdone
	rts

; $FF in unused col 24 / char 192, all four charset halves. Call at $01=$30.
fill_margin_glyph
	lda #$ff
	ldx #7
-
	sta CH_A_TOP + 24 * 64,x
	sta CH_A_BOT + 24 * 64,x
	sta CH_B_TOP + 24 * 64,x
	sta CH_B_BOT + 24 * 64,x
	dex
	bpl -
	rts

clear_charsets
	lda #>CH_A_TOP
	jsr .six
	lda #>CH_A_BOT
	jsr .six
	lda #>CH_B_TOP
	jsr .six
	lda #>CH_B_BOT
.six
	sta init_ptr+1
	lda #0
	sta init_ptr
	tay
	ldx #6				; 24 cols = 6 pages; skip tail LUTs
.cl
	sta (init_ptr),y
	iny
	bne .cl
	inc init_ptr+1
	dex
	bne .cl
	rts

; Wipe 24 live columns (6 pages/half). Skip cols 24-31.
clear_draw
	lda draw_top_hi
	sta .c00+2
	clc
	adc #1
	sta .c01+2
	adc #1
	sta .c02+2
	adc #1
	sta .c03+2
	adc #1
	sta .c04+2
	adc #1
	sta .c05+2
	lda draw_bot_hi
	sta .c06+2
	clc
	adc #1
	sta .c07+2
	adc #1
	sta .c08+2
	adc #1
	sta .c09+2
	adc #1
	sta .c10+2
	adc #1
	sta .c11+2
	lda #0
	tax
.clp
.c00	sta $ff00,x
.c01	sta $ff00,x
.c02	sta $ff00,x
.c03	sta $ff00,x
.c04	sta $ff00,x
.c05	sta $ff00,x
.c06	sta $ff00,x
.c07	sta $ff00,x
.c08	sta $ff00,x
.c09	sta $ff00,x
.c10	sta $ff00,x
.c11	sta $ff00,x
	inx
	bne .clp
	rts

apply_show
	ldx show_buf
	lda show_bot_tab,x
	sta show_d018_bot
	lda frame_flag
	sta pub_ff
	lda irq_phase
	sta pub_ph
	rts

wait_draw_free
	lda pub_ph
	beq .wdf_ok
.wdf_w
	lda frame_flag
	cmp pub_ff
	bne .wdf_ok
	lda pub_ph
	cmp #1
	beq .wdf_top
	jmp .wdf_w
.wdf_top
	lda irq_phase
	cmp #1
	beq .wdf_w
.wdf_ok
	rts

set_draw_ptrs
	lda draw_buf
	bne .b
	lda #>CH_A_TOP
	sta draw_top_hi
	lda #>CH_A_BOT
	sta draw_bot_hi
	rts
.b
	lda #>CH_B_TOP
	sta draw_top_hi
	lda #>CH_B_BOT
	sta draw_bot_hi
	rts

; Flyback: border (hurt / radsuit / black), colour RAM if dirty, sprites. $01 already BANK_IO.
irq_publish_vic
	lda hurt_flash_l
	ora hurt_flash_h
	bne .ipv_hurt
	lda pu_kind
	beq .ipv_norm
	lda #COL_SUIT
	bne .ipv_bord
.ipv_hurt
	lda vic_border
	jmp .ipv_bord
.ipv_norm
	lda #COL_BORDER
.ipv_bord
	sta $d020
	lda palette_dirty
	beq .ipv_spr
	lda #0
	sta palette_dirty
	jsr fill_viewport_colour
.ipv_spr
	lda #COL_HUD_ARMOUR		; the armour label and number, green or (combat armour) blue
	ldx combat_armor
	beq +
	lda #COL_HUD_COMBAT
+	ldx #5
-	sta $d800 + HUD_OFF_SHELL + HUD_AR_LABEL,x
	dex
	bpl -
	sta $d800 + HUD_OFF_RKT + HUD_AR_NUM
	sta $d800 + HUD_OFF_RKT + HUD_AR_NUM + 1
	sta $d800 + HUD_OFF_RKT + HUD_AR_NUM + 2
	lda col_wpn
	sta $d027
	sta $d028
	sta $d029
	sta $d02a
	lda flash4_col
	sta $d02b
	lda flash5_col
	sta $d02c
	lda emuz_col
	sta $d02d
	lda splat_col
	sta $d02e
	jmp apply_xy

show_top_tab
	!byte D018_A_TOP, D018_B_TOP
show_bot_tab
	!byte D018_A_BOT, D018_B_BOT
