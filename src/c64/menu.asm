; C64 Main Menu overlay ($0900..<$5300) — hires bitmap + top MCM Doom logo,
; blinking MCM skull cursor sprites, bottom keycap hints, proportional font,
; 4-track SID Jukebox & UI SFX, RB split calibration, and TAB copy_tab helper.
!cpu 6502
!to "menu.prg", cbm

!source "build_flags.asm"
!source "mem.asm"

*= LOCODE_BASE
	jmp run_menu			; +0 ($0900): boot calls jsr LOCODE_BASE
	jmp copy_tab			; +3 ($0903): boot calls jsr MENU_COPY_TAB

; VIC Bank 1 workspace ($5300-$5FFF below SCREEN=$5C00 / BITMAP=$6000)
CURSOR_SPR_RAM	= $5300			; <=7 sprites * 64 = 448 B ($5300-$54BF)
HINT_SPR_RAM	= $5500			; 6 sprites * 64 = 384 B ($5500-$567F)
glyph_lj	= $5700			; 96 * 8 = 768 B ($5700-$59FF)
dbl_hi		= $5A00			; 256 B
dbl_lo		= $5B00			; 256 B

CURSOR_PTR_BASE	= (CURSOR_SPR_RAM - VIC_BANK1) / 64	; $4C
HINT_PTR_BASE	= (HINT_SPR_RAM - VIC_BANK1) / 64	; $54

; Zero-page pointers (disjoint from Krill $60-$64, SFX $b2-$c3, Music $f0-$ff)
ptr_l		= $10
ptr_h		= $11
aux_l		= $12
aux_h		= $13
ui_str_l	= $14
ui_str_h	= $15
ptr_r_l		= $16
ptr_r_h		= $17
ptr_r2_l	= $18
ptr_r2_h	= $19
gptr_l		= $1a
gptr_h		= $1b
ft_b_l		= $1c
ft_b_h		= $1d
ft_br_l		= $1e
ft_br_h		= $1f
ft_br2_l	= $20
ft_br2_h	= $21
tmp0		= $22
tmp1		= $23
tmp2		= $24
tmp3		= $25
tmp4		= $26
pr_drop		= $27
pr_scale	= $28
pr_prev		= $29
pr_si		= $2a
cpy_src_l	= $2c
cpy_src_h	= $2d
cpy_dst_l	= $2e
cpy_dst_h	= $2f
clr_cnt		= $30
txt_ptr_l	= $31
txt_ptr_h	= $32

; Screen colours (hires cell byte = (fg<<4)|bg, paper=0 black)
COL_MAIN	= $00
COL_BOX		= $20			; red unselected menu items on black
COL_SEL		= $70			; yellow selected item on black
COL_SEL_DIM	= $10			; white alternate
COL_TITLE	= $70			; yellow section headings on black
COL_TEXT	= $f0			; lt grey text on black
COL_MONO	= $70			; yellow monospace highlight on black
COL_CREDIT	= $20			; red jukebox credit on black
COL_HINT	= $b0			; dark grey bottom hints on black
COL_DIM		= $c0

MARK_TITLE	= $ff			; line prefix byte for centered pink title
MARK_CARET	= $1e			; '^' in ACME !scr
FONT_GAP	= 1
SPACE_W		= 3
HYPHEN_I	= '-' - ' '
MENU_LOGO_ROWS	= 8			; rows 0-7 MCM logo; rows 8-24 hires

UI_UP		= $01
UI_DOWN		= $02
UI_LEFT		= $04
UI_RIGHT	= $08
UI_SELECT	= $10
UI_ESC		= $20

NM_START	= $80
NM_BACK		= $81
NM_CTRL		= $82
NM_HELP		= $83
NM_CREDITS	= $84
NM_QUIT		= $85
NM_JUKE		= $86
NM_ORDER	= $87

HINT_Y		= 229
HINT_GAP	= 8
HINT_TEXT_ROW	= 23

; ---------------------------------------------------------------------------
; copy_tab (+3): unpack TAB ($8000 staging from gentables.py) to bank 3 tails
; Uses BANK_RAM ($30) because targets sit under $D000-$FFFF (LOGTAB=$EF00).
; ---------------------------------------------------------------------------
copy_tab
	php
	sei
	lda $01
	pha
	lda #BANK_RAM
	sta $01

	ldx #0
.ct_256
	lda $8000,x			; tab_alog lo -> ALOGTAB ($DF00)
	sta ALOGTAB,x
	lda $8100,x			; tab_alog hi -> ALOGHI ($E700)
	sta ALOGHI,x
	lda $8200,x			; tab_log -> LOGTAB ($EF00)
	sta LOGTAB,x
	lda $8300,x			; tab_sin[0..255] -> SINTAB ($D608)
	sta SINTAB,x
	inx
	bne .ct_256

	ldx #63
.ct_64
	lda $8400,x			; tab_sin[256..319] -> SINTAB+$100
	sta SINTAB + $100,x
	dex
	bpl .ct_64

	ldx #127
.ct_128
	lda $8440,x			; tab_invzl -> invzl ($DE08)
	sta invzl,x
	lda $84c0,x			; tab_invzh -> invzh ($E608)
	sta invzh,x
	dex
	bpl .ct_128

	pla
	sta $01
	plp
	rts

; ---------------------------------------------------------------------------
; run_menu (+0): called with $01=$36, I=0, $dd00 = VIC Bank 1 (#$02).
; Returns with game config set (difficulty, effects_vol, mouse_en) & VIC blank.
; ---------------------------------------------------------------------------
run_menu
	lda #15
	sta effects_vol
	lda #0
	sta mouse_en
	sta menu_id
	sta menu_item
	sta menu_stack_d
	sta menu_raster_en
	sta cur_spr_en
	sta hint_spr_en
	sta cursor_tick
	sta cursor_frame

	; Blank cleanly in lower border so splash->menu transition is solid black
-	bit $d011
	bpl -
	lda #%00101011			; DEN=0 (blank black), bitmap, 25 rows
	sta $d011
	lda #%00000010			; VIC bank 1 hires matrix=$5C00 / bitmap=$6000
	sta $dd00
	lda #0
	sta $d020
	sta $d021
	sta $d015
	lda #%11001000			; hires CSEL
	sta $d016
	lda #%01111000			; screen=$5C00, bitmap=$6000
	sta $d018

	jsr rb_calibrate
	jsr init_font_tabs
	jsr copy_menu_sprites
	jsr detect_mouse
	jsr music_pick_load		; picks & loads MUS4 ($9000) under $01=$36
	jsr sync_juke_title
	jsr sync_vol_strings
	jsr sync_mouse_string
	jsr clear_screen_all
	jsr blit_logo_mcm
	jsr menu_sfx_init		; MUSIC_INIT + raster mux + 50Hz CIA1 Timer A

	lda game_complete
	cmp #1
	bne .rm_draw
	lda #0
	sta game_complete
	jsr show_ending_pages
.rm_draw
	jsr draw_menu

.rm_loop
	jsr ui_read_keys
	jsr wait_frame

	lda #UI_UP
	and ui_pressed
	beq .rm_nou
	jsr menu_move_up
.rm_nou
	lda #UI_DOWN
	and ui_pressed
	beq .rm_nod
	jsr menu_move_down
.rm_nod
	lda menu_id
	cmp #3
	bne .rm_nov
	jsr menu_vol_input
.rm_nov
	lda #UI_ESC
	and ui_pressed
	beq .rm_noe
	jsr menu_esc
.rm_noe
	lda #UI_SELECT
	and ui_pressed
	beq .rm_acted
	jsr menu_select
	bcs .rm_done
.rm_acted
	lda ui_pressed
	beq .rm_loop
.rm_rel
	jsr wait_frame
	jsr ui_read_keys
	lda ui_keys
	bne .rm_rel
	jmp .rm_loop

.rm_done
	jsr menu_sfx_done
	lda #%00101011			; blank DEN (keep bit 7 = 0) while boot loads game
	sta $d011
	lda #0
	sta $d015
	rts

; ---------------------------------------------------------------------------
; 1351 mouse presence check on Port 1 (POTX $d419). Safe fallback = Off.
; ---------------------------------------------------------------------------
detect_mouse
	sei
	lda #$40
	sta $dc00
	ldx #0
	ldy #4
.dm_wait
	dex
	bne .dm_wait
	dey
	bne .dm_wait
	lda $d419
	cmp #$ff
	beq .dm_no
	cmp #$20
	bcc .dm_no
	cmp #$c0
	bcs .dm_no
	lda #1
	bne .dm_set
.dm_no
	lda #0
.dm_set
	sta mouse_en
	lda #$ff
	sta $dc00
	cli
	rts

; ---------------------------------------------------------------------------
; Blit MCM Doom logo into rows 0..7 (BITMAP+$0000, SCREEN+$0000, $D800)
; ---------------------------------------------------------------------------
blit_logo_mcm
	lda #LOGO_MCM_BG
	sta logo_bg_col
	lda #<menu_logo_bmp
	sta cpy_src_l
	lda #>menu_logo_bmp
	sta cpy_src_h
	lda #<BITMAP
	sta cpy_dst_l
	lda #>BITMAP
	sta cpy_dst_h
	ldx #10				; 2560 = 10 * 256 bytes
	jsr copy_pages

	ldx #0
.blm_sc
	lda menu_logo_mat,x
	sta SCREEN,x
	lda menu_logo_col,x
	sta $d800,x
	inx
	bne .blm_sc
	ldx #63				; remaining 320 - 256 = 64 cells
.blm_tail
	lda menu_logo_mat + 256,x
	sta SCREEN + 256,x
	lda menu_logo_col + 256,x
	sta $d800 + 256,x
	dex
	bpl .blm_tail
	rts

copy_pages
	ldy #0
.cp_p
	lda (cpy_src_l),y
	sta (cpy_dst_l),y
	iny
	bne .cp_p
	inc cpy_src_h
	inc cpy_dst_h
	dex
	bne .cp_p
	rts

; Copy cursor & hint sprites into VIC Bank 1 ($5300 / $5500)
copy_menu_sprites
	lda #<menu_cursor_spr
	sta cpy_src_l
	lda #>menu_cursor_spr
	sta cpy_src_h
	lda #<CURSOR_SPR_RAM
	sta cpy_dst_l
	lda #>CURSOR_SPR_RAM
	sta cpy_dst_h
	ldx #((CURSOR_SPR_COUNT * 64 + 255) / 256)
	jsr copy_pages

	lda #<menu_hint_spr
	sta cpy_src_l
	lda #>menu_hint_spr
	sta cpy_src_h
	lda #<HINT_SPR_RAM
	sta cpy_dst_l
	lda #>HINT_SPR_RAM
	sta cpy_dst_h
	ldx #((HINT_SPR_COUNT * 64 + 255) / 256)
	jmp copy_pages

; ---------------------------------------------------------------------------
; Raster sprite mux helpers (called from menu_irq)
; ---------------------------------------------------------------------------
mux_apply_cursor
	lda cur_spr_en
	bne .mac_on
	sta $d015
	rts
.mac_on
	lda #0
	sta $d01c			; hires sprites
	sta $d017			; no Y expand
	sta $d01d			; no X expand
	sta $d01b			; in front of bitmap
	lda cursor_spr_x_hi
	sta $d010
	lda cursor_spr_x
	!for i, 0, 6 {
		sta $d000 + i * 2
	}
	lda cursor_spr_y
	!for i, 0, 6 {
		sta $d001 + i * 2
	}
	!for i, 0, 6 {
		lda cursor_spr_cols + i
		sta $d027 + i
		lda #(CURSOR_PTR_BASE + i)
		sta SCREEN + $03f8 + i
	}
	lda #CURSOR_BASE_MASK
	ldx cursor_frame
	beq .mac_en
	ora #CURSOR_OVERLAY_MASK
.mac_en
	sta $d015
	rts

mux_apply_hint
	lda hint_spr_en
	bne .mah_on
	sta $d015
	rts
.mah_on
	lda #0
	sta $d01c
	sta $d017
	sta $d01d
	sta $d01b
	lda hint_x_msb
	sta $d010
	lda hint_spr_x
	sta $d000
	sta $d002
	lda hint_spr_x + 1
	sta $d004
	sta $d006
	lda hint_spr_x + 2
	sta $d008
	sta $d00a
	lda #HINT_Y
	!for i, 0, 5 {
		sta $d001 + i * 2
	}
	lda #$01			; white foreground keycaps
	sta $d027
	sta $d029
	sta $d02b
	lda #$0b			; dark grey keycap rims
	sta $d028
	sta $d02a
	sta $d02c
	!for i, 0, 5 {
		lda #(HINT_PTR_BASE + i)
		sta SCREEN + $03f8 + i
	}
	lda hint_spr_en
	sta $d015
	rts

; ---------------------------------------------------------------------------
; Clear hires area (rows 8..24) or entire screen (rows 0..24)
; ---------------------------------------------------------------------------
menu_blank
	sei
	lda #0
	sta menu_raster_en
	sta $d015
	lda #%00101011			; DEN=0, bitmap, 25 rows, raster bit 8 = 0
	sta $d011
	cli
	rts

menu_unblank
	sei
-
	bit $d011			; wait for raster >= 256 (lower border)
	bpl -
	lda #%11001000			; hires (MCM off) + CSEL cleanly in vblank
	sta $d016
	lda #0
	sta menu_mux_phase
	lda #MUX_LOGO_RASTER
	sta $d012
	lda #$ff
	sta $d019
	lda #%00111011			; DEN=1, bitmap, 25 rows, raster bit 8 = 0
	sta $d011
	lda #1
	sta menu_raster_en
	cli
	rts

clear_screen_all
	lda #<BITMAP
	sta ptr_l
	lda #>BITMAP
	sta ptr_h
	lda #<(BITMAP + BITMAP_SIZE)
	sta ptr_r_l
	lda #>(BITMAP + BITMAP_SIZE)
	sta ptr_r_h
	jsr clr_bmp_range

	lda clear_bg
	ldx #0
.csa_m
	sta SCREEN,x
	sta SCREEN + $100,x
	sta SCREEN + $200,x
	dex
	bne .csa_m
	ldx #0
.csa_t
	sta SCREEN + $300,x
	inx
	cpx #232
	bne .csa_t
	rts

clear_screen
	lda #<(BITMAP + MENU_LOGO_ROWS * 320)
	sta ptr_l
	lda #>(BITMAP + MENU_LOGO_ROWS * 320)
	sta ptr_h
	lda #<(BITMAP + BITMAP_SIZE)
	sta ptr_r_l
	lda #>(BITMAP + BITMAP_SIZE)
	sta ptr_r_h
	jsr clr_bmp_range

	lda clear_bg
	ldx #0
.cs_m
	cpx #(MENU_LOGO_ROWS * 40 - 256)
	bcc +
	sta SCREEN + $100,x
+
	sta SCREEN + $200,x
	dex
	bne .cs_m
	ldx #0
.cs_t
	sta SCREEN + $300,x
	inx
	cpx #232
	bne .cs_t
	rts

clr_bmp_range
	ldy #0
	lda #0
.cbr_l
	sta (ptr_l),y
	inc ptr_l
	bne +
	inc ptr_h
+
	lda ptr_l
	cmp ptr_r_l
	bne .cbr_clr
	lda ptr_h
	cmp ptr_r_h
	beq .cbr_done
.cbr_clr
	lda #0
	beq .cbr_l
.cbr_done
	rts

; ---------------------------------------------------------------------------
; Navigation & Selection
; ---------------------------------------------------------------------------
menu_move_up
	lda menu_item
	sta menu_prev
	tax
	dex
	bpl .mmu
	ldx menu_size
	dex
.mmu
	stx menu_item
	jsr update_selection
	jmp sfx_movegun2

menu_move_down
	lda menu_item
	sta menu_prev
	tax
	inx
	cpx menu_size
	bcc .mmd
	ldx #0
.mmd
	stx menu_item
	jsr update_selection
	jmp sfx_movegun2

update_selection
	ldx menu_prev
	stx tmp4
	jsr draw_menu_item
	ldx menu_item
	stx tmp4
	jsr draw_menu_item
	jsr update_cursor_pos
	jmp draw_track_credit

menu_esc
	lda menu_stack_d
	beq .me_rts
	tax
	dex
	stx menu_stack_d
	lda menu_stk_m,x
	sta menu_id
	lda menu_stk_i,x
	sta menu_item
	jsr sfx_escpressed
	jmp draw_menu
.me_rts
	rts

menu_vol_input
	lda menu_item
	beq .mvi_vol
	cmp #1
	bne .mvi_o
	lda #UI_RIGHT
	ora #UI_LEFT
	and ui_pressed
	beq .mvi_o
	jsr mouse_toggle
	jmp sfx_movegun1
.mvi_vol
	lda #UI_RIGHT
	and ui_pressed
	bne .mvi_i
	lda #UI_LEFT
	and ui_pressed
	beq .mvi_o
	jsr vol_fx_dec
	jmp sfx_movegun1
.mvi_i
	jsr vol_fx_inc
	jmp sfx_movegun1
.mvi_o
	rts

vol_fx_inc
	inc effects_vol
	lda effects_vol
	and #15
	sta effects_vol
	sta $d418
	jmp sync_redraw

vol_fx_dec
	dec effects_vol
	lda effects_vol
	and #15
	sta effects_vol
	sta $d418
	; fall through

sync_redraw
	jsr sync_vol_strings
	jsr sync_mouse_string
	ldx menu_item
	stx tmp4
	jmp draw_menu_item

mouse_toggle
	lda mouse_en
	eor #1
	sta mouse_en
	jmp sync_redraw

sync_mouse_string
	ldx #2
	lda mouse_en
	bne .sms_on
.sms_off
	lda str_moff,x
	sta str_mouse + 15,x
	dex
	bpl .sms_off
	rts
.sms_on
	lda str_mon,x
	sta str_mouse + 15,x
	dex
	bpl .sms_on
	rts

str_mon		!scr "On "
str_moff	!scr "Off"

sync_vol_strings
	lda #<str_fx_vol
	sta ptr_l
	lda #>str_fx_vol
	sta ptr_h
	ldx #13				; "Audio volume " = 13 chars
	lda effects_vol
	jmp write_vol2

write_vol2
	sta tmp0
	txa
	tay
	lda tmp0
	cmp #10
	bcc .wv1
	lda #'1'
	sta (ptr_l),y
	iny
	lda tmp0
	sec
	sbc #10
	clc
	adc #'0'
	sta (ptr_l),y
	rts
.wv1
	lda #' '
	sta (ptr_l),y
	iny
	lda tmp0
	clc
	adc #'0'
	sta (ptr_l),y
	rts

menu_select
	lda menu_id
	asl
	asl
	asl
	clc
	adc menu_item
	tax
	lda next_menu,x
	sta tmp0

	cmp #NM_BACK
	bne .ms_nb
	jsr menu_esc
	jmp .ms_st
.ms_nb
	lda tmp0
	cmp #NM_START
	bne .ms_nv
	lda menu_id
	cmp #2				; difficulty menu
	beq .ms_go
	jmp .ms_st
.ms_go
	lda menu_item
	sta difficulty
	jsr sfx_shoot
	ldx #14
	jsr wait_frames_x
	jsr menu_blank
	jsr clear_screen_all
	sec
	rts
.ms_nv
	lda tmp0
	bmi .ms_tx
	cmp menu_id
	bne .ms_ne
	cmp #3
	bne .ms_stay
	lda menu_item
	cmp #1
	bne .ms_stay
	jsr mouse_toggle
	jsr sfx_shoot
.ms_stay
	jmp .ms_st
.ms_ne
	jsr sfx_shoot
	lda tmp0
	ldx menu_stack_d
	lda menu_id
	sta menu_stk_m,x
	lda menu_item
	sta menu_stk_i,x
	inx
	stx menu_stack_d
	lda #0
	sta menu_item
	lda tmp0
	sta menu_id
	cmp #2				; Skill defaults to Hurt me plenty
	bne .ms_nsk
	lda #1
	sta menu_item
.ms_nsk
	lda menu_id
	cmp #4				; Jukebox defaults to active track
	bne .ms_nj
	lda music_track
	sta menu_item
.ms_nj
	jsr draw_menu
	jmp .ms_st

.ms_tx
	jsr sfx_shoot
	lda tmp0
	cmp #NM_ORDER
	beq .ms_ord
	cmp #NM_CTRL
	beq .ms_ctl
	cmp #NM_HELP
	beq .ms_hlp
	cmp #NM_CREDITS
	beq .ms_crd
	cmp #NM_QUIT
	beq quit_to_basic
	cmp #NM_JUKE
	beq .ms_juke
	jmp .ms_st

.ms_juke
	lda menu_item
	cmp music_track
	beq .ms_st
	jsr jukebox_select
	jmp .ms_st

.ms_ord
	ldx #0
.ms_or
	txa
	pha
	lda order_lo,x
	ldy order_hi,x
	jsr show_text_screen
	pla
	tax
	inx
	cpx #ORDER_PAGES
	bne .ms_or
	jmp .ms_ret

.ms_ctl
	lda #<control_text
	ldy #>control_text
	jsr show_text_screen
	jmp .ms_ret

.ms_hlp
	ldx #0
.ms_rt
	txa
	pha
	lda readthis_lo,x
	ldy readthis_hi,x
	jsr show_text_screen
	pla
	tax
	inx
	cpx #READTHIS_PAGES
	bne .ms_rt
	jmp .ms_ret

.ms_crd
	ldx #0
.ms_cr
	txa
	pha
	lda credits_lo,x
	ldy credits_hi,x
	jsr show_text_screen
	pla
	tax
	inx
	cpx #CREDITS_PAGES
	bne .ms_cr
.ms_ret
	jsr draw_menu
.ms_st
	clc
	rts

quit_to_basic
	jsr menu_sfx_done
	lda #%00000011			; VIC bank 0
	sta $dd00
	lda #$37			; BASIC + KERNAL ROM + I/O
	sta $01
	jsr $ff81			; SCINIT: default VIC + screen clear
	cli
	jmp $a474			; BASIC READY

next_menu
	!byte 1, 3, NM_CTRL, NM_HELP, NM_CREDITS, 4, 0, 0
	!byte 2, NM_ORDER, NM_ORDER, NM_BACK, 0, 0, 0, 0
	!byte NM_START, NM_START, NM_START, NM_BACK, 0, 0, 0, 0
	!byte 3, 3, NM_BACK, 0, 0, 0, 0, 0
	!byte NM_JUKE, NM_JUKE, NM_JUKE, NM_JUKE, NM_BACK, 0, 0, 0

menu_sizes
	!byte 6, 4, 4, 3, 5

; ---------------------------------------------------------------------------
; Menu drawing (hires proportional 2x menus + 1x Jukebox + cursor/hint sprites)
; ---------------------------------------------------------------------------
draw_menu
	lda #COL_MAIN
	sta clear_bg
	jsr menu_blank
	jsr clear_screen

	ldx menu_id
	lda menu_sizes,x
	sta menu_size

	jsr calc_box
	jsr draw_section_title

	ldx #0
.dm_l
	stx tmp4
	jsr draw_menu_item
	ldx tmp4
	inx
	cpx menu_size
	bcc .dm_l

	jsr draw_hint
	jsr draw_track_credit
	lda #1
	sta cur_spr_en
	jsr update_cursor_pos
	jmp menu_unblank

update_cursor_pos
	lda box_left
	sta cursor_col
	asl
	asl
	asl
	clc
	adc #24				; C64 sprite X offset
	sta cursor_spr_x
	lda #0
	adc #0
	sta cursor_spr_x_hi
	lda menu_item
	ldx menu_id
	cpx #4
	beq +
	asl				; 2x items occupy 2 rows
+
	clc
	adc box_top
	sta cursor_row
	asl
	asl
	asl
	ldx menu_id
	cpx #4
	beq .ucp_1x
	clc
	adc #49				; center 21px skull over 16px row
	bne .ucp_y
.ucp_1x
	clc
	adc #44				; center 21px skull over 8px row
.ucp_y
	sta cursor_spr_y
	rts

calc_box
	lda #1
	ldx menu_id
	cpx #4
	bne +
	lda #0				; Jukebox stays 1x
+
	sta pr_scale
	lda menu_id
	bne .cb_sub
	lda #9				; Main: 6 x 2 = 12 rows (9..20)
	bne .cb_set_top
.cb_sub
	cmp #3
	beq .cb_opt
	cmp #4
	beq .cb_juke
	lda #13				; Episode/Skill: 4 x 2 = 8 rows (13..20)
	bne .cb_set_top
.cb_opt
	lda #14				; Options: 3 x 2 = 6 rows (14..19)
	bne .cb_set_top
.cb_juke
	lda #12				; Jukebox: 5 x 1 = 5 rows (12..16)
.cb_set_top
	sta box_top
	lda #0
	sta tmp1				; max pixel len
	sta tmp2
	ldx #0
.cb_ml
	cpx menu_size
	bcs .cb_gotw
	stx tmp4
	jsr get_item_str
	jsr str_pix_len
	lda pr_len_h
	cmp tmp2
	bcc .cb_nxt
	bne .cb_upd
	lda pr_len
	cmp tmp1
	bcc .cb_nxt
.cb_upd
	lda pr_len
	sta tmp1
	lda pr_len_h
	sta tmp2
.cb_nxt
	ldx tmp4
	inx
	bne .cb_ml
.cb_gotw
	; Convert max pixel width to char cols (+4 left for skull + gap)
	lda tmp1
	clc
	adc #7
	sta tmp1
	lda tmp2
	adc #0
	lsr
	ror tmp1
	lsr
	ror tmp1
	lsr
	ror tmp1
	lda tmp1
	clc
	adc #4
	cmp #41
	bcc +
	lda #40
+
	sta box_width
	lda #40
	sec
	sbc box_width
	lsr
	sta box_left
	rts

draw_section_title
	ldx menu_id
	lda section_lo,x
	sta ui_str_l
	lda section_hi,x
	sta ui_str_h
	ldy #0
	lda (ui_str_l),y
	beq .dst_rts
	lda #0
	sta pr_drop
	sta pr_mono
	ldx menu_id
	cpx #4
	beq .dst_juke
	lda #1				; 2x yellow title on rows 9..10
	sta pr_scale
	lda #9
	sta pr_row
	lda #COL_TITLE
	bne .dst_draw
.dst_juke
	lda #0				; 1x red "Now playing" on row 10
	sta pr_scale
	lda #10
	sta pr_row
	lda #COL_BOX
.dst_draw
	sta ft_color
	jsr str_pix_len
	jsr center_col_shift
	lda #1
	sta pr_setcol
	jmp draw_prop_str
.dst_rts
	rts

draw_track_credit
	lda menu_id
	cmp #4
	bne .dtc_rts
	; Clear entire row 18 before redrawing credit (widths differ)
	lda #0
	ldx #18
	jsr bmp_cell_addr
	ldy #0
	lda #0
.dtc_c0
	sta (ptr_l),y
	iny
	bne .dtc_c0
	inc ptr_h
	ldy #63
.dtc_c1
	sta (ptr_l),y
	dey
	bpl .dtc_c1
	ldy #39
	lda #COL_MAIN
.dtc_ca
	sta (aux_l),y
	dey
	bpl .dtc_ca

	lda menu_item
	cmp #4				; Back follows playing track
	bne +
	lda music_track
+
	cmp #3				; 0..2 Mandy Kane, 3 At Doom's Gate (Nordischsound)
	bcc .dtc_mk
	lda #<str_credit_ns
	sta ui_str_l
	lda #>str_credit_ns
	sta ui_str_h
	bne .dtc_pr
.dtc_mk
	lda #<str_credit_mk
	sta ui_str_l
	lda #>str_credit_mk
	sta ui_str_h
.dtc_pr
	lda #0
	sta pr_scale
	sta pr_drop
	sta pr_mono
	jsr str_pix_len
	jsr center_col_shift
	lda #18
	sta pr_row
	lda #COL_CREDIT
	sta ft_color
	lda #1
	sta pr_setcol
	jmp draw_prop_str
.dtc_rts
	rts

draw_menu_item
	ldx tmp4
	jsr get_item_str
	lda #1
	ldx menu_id
	cpx #4
	bne +
	lda #0
+
	sta pr_scale
	lda tmp4
	ldx pr_scale
	beq +
	asl				; 2x items take 2 rows
+
	clc
	adc box_top
	sta pr_row
	lda box_left
	clc
	adc #4				; 3 cols skull + 1 col gap
	sta pr_col
	lda #0
	sta pr_shift
	sta pr_mono
	sta pr_drop
	lda #1
	sta pr_setcol
	; Clear row cells first so dynamic strings (vol/mouse) erase leftovers
	jsr clear_box_item_row
	lda #COL_BOX
	ldx tmp4
	cpx menu_item
	bne +
	lda #COL_SEL
+
	sta ft_color
	jmp draw_prop_str

clear_box_item_row
	lda pr_row
	jsr clr_one_box_row
	lda pr_scale
	beq +
	lda pr_row
	clc
	adc #1
	jsr clr_one_box_row
+
	lda #$ff
	sta ft_row
	rts
clr_one_box_row
	tax				; X = row
	lda box_left			; A = col
	jsr bmp_cell_addr
	lda box_width
	sta tmp0
.cobr_c
	ldy #7
	lda #0
.cobr_b
	sta (ptr_l),y
	dey
	bpl .cobr_b
	ldy #0
	lda #COL_MAIN
	sta (aux_l),y
	clc
	lda ptr_l
	adc #8
	sta ptr_l
	bcc +
	inc ptr_h
+
	inc aux_l
	bne +
	inc aux_h
+
	dec tmp0
	bne .cobr_c
	rts

get_item_str
	lda menu_id
	asl
	asl
	asl
	clc
	adc tmp4
	tax
	lda menu_str_lo,x
	sta ui_str_l
	lda menu_str_hi,x
	sta ui_str_h
	rts

; ---------------------------------------------------------------------------
; Bottom hint strip: sprite keycaps + 1x labels ("move", "adjust", "select")
; ---------------------------------------------------------------------------
draw_hint
	lda #0
	sta pr_scale
	sta pr_drop
	sta pr_mono
	lda #1
	sta pr_setcol
	lda #COL_HINT
	sta ft_color

	; Compute widths of 3 groups: keycap (HINT_SPR_W + HINT_GAP) + label text
	lda #<str_hint_move
	sta ui_str_l
	lda #>str_hint_move
	sta ui_str_h
	jsr str_pix_len
	lda pr_len
	clc
	adc #HINT_SPR_W + HINT_GAP
	sta hint_w0

	lda menu_id
	cmp #3
	bne .dh_noadj
	lda #<str_hint_adjust
	sta ui_str_l
	lda #>str_hint_adjust
	sta ui_str_h
	jsr str_pix_len
	lda pr_len
	clc
	adc #HINT_SPR_W + HINT_GAP
	bne .dh_w1
.dh_noadj
	lda #0
.dh_w1
	sta hint_w1

	lda #<str_hint_select
	sta ui_str_l
	lda #>str_hint_select
	sta ui_str_h
	jsr str_pix_len
	lda pr_len
	clc
	adc #HINT_SPR_W + HINT_GAP
	sta hint_w2

	; Center horizontally across 320px: 160 - total_w / 2
	lda hint_w0
	clc
	adc hint_w1
	clc
	adc hint_w2
	clc
	adc #HINT_GAP
	ldx hint_w1
	beq +
	clc
	adc #HINT_GAP
+
	lsr
	sta tmp3
	lda #160
	sec
	sbc tmp3
	sta tmp1				; start_px_lo
	lda #0
	sta tmp2

	; Place group 0 (W/S move)
	lda #0
	jsr place_hint_group
	lda #<str_hint_move
	sta ui_str_l
	lda #>str_hint_move
	sta ui_str_h
	jsr draw_hint_label

	; Advance X past group 0 + gap
	lda tmp1
	clc
	adc hint_w0
	adc #HINT_GAP
	sta tmp1
	bcc +
	inc tmp2
+
	lda hint_w1
	beq .dh_g2
	lda #1
	jsr place_hint_group
	lda #<str_hint_adjust
	sta ui_str_l
	lda #>str_hint_adjust
	sta ui_str_h
	jsr draw_hint_label
	lda tmp1
	clc
	adc hint_w1
	adc #HINT_GAP
	sta tmp1
	bcc +
	inc tmp2
+
.dh_g2
	lda #2
	jsr place_hint_group
	lda #<str_hint_select
	sta ui_str_l
	lda #>str_hint_select
	sta ui_str_h
	jsr draw_hint_label

	lda #%00110011			; W/S + Return always
	ldx hint_w1
	beq +
	ora #%00001100			; + A/D in Options
+
	sta hint_spr_en
	rts

; A = group index (0..2), tmp1/tmp2 = 16-bit bitmap pixel X (0..319)
place_hint_group
	tax
	lda tmp1
	clc
	adc #24				; C64 sprite X offset
	sta hint_spr_x,x
	lda tmp2
	adc #0
	beq .phg_no_msb
	txa
	asl
	tay
	lda hint_x_msb
	ora bit_pair_mask,y
	sta hint_x_msb
	rts
.phg_no_msb
	txa
	asl
	tay
	lda bit_pair_mask,y
	eor #$ff
	and hint_x_msb
	sta hint_x_msb
	rts

bit_pair_mask
	!byte %00000011, 0, %00001100, 0, %00110000, 0

draw_hint_label
	lda tmp1
	clc
	adc #HINT_SPR_W + HINT_GAP	; past 24px sprite keycap + 8px gap
	sta tmp3
	lda tmp2
	adc #0
	pha
	lda tmp3
	and #7
	sta pr_shift
	pla
	lsr
	lda tmp3
	ror
	lsr
	lsr
	sta pr_col
	lda #HINT_TEXT_ROW
	sta pr_row
	jmp draw_prop_str

; ---------------------------------------------------------------------------
; Full text screens (Credits, Controls, Read This!, Episode Ending)
; A = str lo, Y = str hi
; ---------------------------------------------------------------------------
show_text_screen
	sta txt_ptr_l
	sty txt_ptr_h
	jsr menu_blank
	lda #0
	sta cur_spr_en
	sta hint_spr_en
	lda #COL_MAIN
	sta clear_bg
	jsr clear_screen

	; Measure line count (sts_lines) & max pixel width (sts_max_h:sts_max_l)
	lda txt_ptr_l
	sta tmp2
	lda txt_ptr_h
	sta tmp3
	lda #0
	sta sts_lines
	sta sts_max_l
	sta sts_max_h
.sts_meas
	ldy #0
	lda (tmp2),y
	beq .sts_meas_done
	lda tmp2
	sta ui_str_l
	lda tmp3
	sta ui_str_h
	lda (tmp2),y
	cmp #MARK_TITLE
	bne .sts_m_len
	inc ui_str_l
	bne +
	inc ui_str_h
+
.sts_m_len
	jsr marked_str_pix_len
	lda pr_len_h
	cmp sts_max_h
	bcc .sts_m_next
	bne .sts_m_upd
	lda pr_len
	cmp sts_max_l
	bcc .sts_m_next
.sts_m_upd
	lda pr_len
	sta sts_max_l
	lda pr_len_h
	sta sts_max_h
.sts_m_next
	ldy #0
.sts_m_sk
	lda (tmp2),y
	beq .sts_m_sk1
	iny
	bne .sts_m_sk
.sts_m_sk1
	iny
	tya
	clc
	adc tmp2
	sta tmp2
	bcc +
	inc tmp3
+
	inc sts_lines
	bne .sts_meas

.sts_meas_done
	; sts_left = max(1, (320 - sts_max) / 16) so block is cell-centered (pr_shift = 0)
	lda #<320
	sec
	sbc sts_max_l
	sta tmp2
	lda #>320
	sbc sts_max_h
	bpl .sts_w_ok
	lda #1
	bne .sts_set_left
.sts_w_ok
	lsr
	ror tmp2
	lsr
	ror tmp2
	lsr
	ror tmp2
	lsr
	ror tmp2
	lda tmp2
	bne .sts_set_left
	lda #1
.sts_set_left
	sta sts_left

	; Vertical centering in rows 9..22 (14 rows): pr_row = 9 + ((14 - sts_lines) >> 1)
	lda #9
	ldx sts_lines
	cpx #14
	bcs .sts_set_row
	lda #14
	sec
	sbc sts_lines
	lsr
	clc
	adc #9
.sts_set_row
	sta pr_row
	lda #0
	sta pr_scale
	sta pr_drop
	lda #1
	sta pr_setcol

.sts_line
	ldy #0
	lda (txt_ptr_l),y
	beq .sts_wait

	; Count to end of string -> next pointer in stack or tmp
	lda txt_ptr_l
	sta ui_str_l
	lda txt_ptr_h
	sta ui_str_h

	; MARK_TITLE prefix -> centered pink section heading, else col 1 body text
	ldy #0
	lda (txt_ptr_l),y
	cmp #MARK_TITLE
	bne .sts_body
	inc ui_str_l
	bne +
	inc ui_str_h
+
	jsr marked_str_pix_len
	jsr center_col_shift
	lda #COL_TITLE
	sta ft_color
	bne .sts_draw
.sts_body
	lda sts_left
	sta pr_col
	lda #0
	sta pr_shift
	lda #COL_TEXT
	sta ft_color
.sts_draw
	jsr draw_marked_str

	; Advance txt_ptr past 0 terminator
	ldy #0
.sts_sk
	lda (txt_ptr_l),y
	beq .sts_sk1
	iny
	bne .sts_sk
.sts_sk1
	iny
	tya
	clc
	adc txt_ptr_l
	sta txt_ptr_l
	bcc +
	inc txt_ptr_h
+
	inc pr_row
	jmp .sts_line

.sts_wait
	lda #<str_press_key
	sta ui_str_l
	lda #>str_press_key
	sta ui_str_h
	lda #0
	sta pr_scale
	sta pr_drop
	sta pr_mono
	jsr str_pix_len
	jsr center_col_shift
	lda #24
	sta pr_row
	lda #COL_DIM
	sta ft_color
	jsr draw_prop_str

	jsr menu_unblank
	jsr wait_any_key
	jmp sfx_movegun2

str_press_key	!scr "Press any key or Fire",0

show_ending_pages
	ldx #0
.sep_l
	txa
	pha
	lda ending_lo,x
	ldy ending_hi,x
	jsr show_text_screen
	pla
	tax
	inx
	cpx #ENDING_PAGES
	bne .sep_l
	rts

; ---------------------------------------------------------------------------
; Hires proportional font engine (1x & 2x, drop shadow, ^mono^ toggle)
; Adapted from SquareDoom/menu.asm for C64 hires VIC Bank 1 ($5C00/$6000)
; ---------------------------------------------------------------------------
center_col_shift
	; pr_len / pr_len_h -> center on 320px -> pr_col, pr_shift
	lda #<320
	sec
	sbc pr_len
	sta tmp1
	lda #>320
	sbc pr_len_h
	bpl +
	lda #0
	sta tmp1
+
	lsr
	ror tmp1				; px / 2
	lda tmp1
	and #7
	sta pr_shift
	lda tmp1
	lsr
	lsr
	lsr
	sta pr_col
	rts

draw_prop_str
	lda #$ff
	sta pr_prev
	lda #0
	sta pr_si
.dps_l
	ldy pr_si
	lda (ui_str_l),y
	beq .dps_d
	jsr scr_to_font
	sta ft_idx
	jsr font_put_glyph
	inc pr_si
	bne .dps_l
.dps_d
	rts

draw_marked_str
	lda #0
	sta pr_mono
	lda #$ff
	sta pr_prev
	lda #0
	sta pr_si
.dms_l
	ldy pr_si
	lda (ui_str_l),y
	beq .dms_d
	cmp #MARK_CARET
	bne .dms_ch
	lda pr_mono
	eor #1
	sta pr_mono
	beq .dms_next
	; Snap to cell boundary for tabular alignment
	lda pr_shift
	beq .dms_next
	lda #0
	sta pr_shift
	inc pr_col
	jmp .dms_next
.dms_ch
	jsr scr_to_font
	sta ft_idx
	jsr font_put_glyph
.dms_next
	inc pr_si
	bne .dms_l
.dms_d
	rts

font_put_glyph
	ldx ft_idx
	lda glyph_w_tab,x
	sta glyph_w
	beq .fpg_space

	cpx pr_prev
	bne .fpg_nk
	cpx #HYPHEN_I
	bne .fpg_nk
	jsr pix_back1
.fpg_nk
	stx pr_prev

	jsr bmp_sync_ptr
	jsr font_set_gptr

	lda pr_col
	cmp #40
	bcs .fpg_adv

	lda pr_scale
	bne .fpg_2x

	; 1x proportional glyph (8 rows into ptr / ptr_r)
	ldy #0
	sty ft_spill
.f1x_r
	lda (gptr_l),y
	beq .f1x_n
	ldx pr_shift
	beq .f1x_ns
	sta tmp0
	lda shift_lo,x
	sta do_shift_j + 1
	lda shift_hi,x
	sta do_shift_j + 2
	lda tmp0
	jsr do_shift
	pha
	lda ft_right
	beq +
	ora (ptr_r_l),y
	sta (ptr_r_l),y
	sta ft_spill
+
	pla
.f1x_ns
	ora (ptr_l),y
	sta (ptr_l),y
.f1x_n
	iny
	cpy #8
	bne .f1x_r

	lda pr_setcol
	beq .fpg_adv
	ldy #0
	lda ft_color
	sta (aux_l),y
	lda ft_spill
	beq .fpg_adv
	lda pr_col
	cmp #39
	bcs .fpg_adv
	iny
	lda ft_color
	sta (aux_l),y
.fpg_adv
	jmp bmp_advance

.fpg_space
	lda #$ff
	sta pr_prev
	lda pr_mono
	bne .fpg_sp_mono
	lda #SPACE_W
	bne .fpg_sp_go
.fpg_sp_mono
	lda #8
.fpg_sp_go
	sta glyph_w
	jmp bmp_advance

.fpg_2x
	; 2x hires glyph (8 src rows -> 16 dest rows across 3 cells wide)
	lda #0
	sta ft_spill
	sta ft_spill2
	ldy #0
.f2x_r
	sty tmp1
	lda (gptr_l),y
	beq .f2x_n
	tax
	lda dbl_hi,x
	sta tmp2
	lda dbl_lo,x
	sta tmp3

	; Shift 16-bit doubled row (tmp2:tmp3) right by pr_shift bits -> ft_left, ft_occ, ft_hi
	lda #0
	sta ft_hi
	ldx pr_shift
	beq .f2x_shd
.f2x_shl
	lsr tmp2
	ror tmp3
	ror ft_hi
	dex
	bne .f2x_shl
.f2x_shd
	lda tmp2
	sta ft_left
	lda tmp3
	sta ft_occ

	; Write row * 2 and row * 2 + 1
	lda tmp1
	asl
	sta tmp0			; dest pixel row 0..14
	jsr blit_2x_row
	inc tmp0
	jsr blit_2x_row
.f2x_n
	ldy tmp1
	iny
	cpy #8
	bne .f2x_r
	jmp blit_2x_col

blit_2x_row
	lda tmp0
	and #7
	tay
	lda tmp0
	cmp #8
	bcs .b2_bel
	lda ft_left
	ora (ptr_l),y
	sta (ptr_l),y
	lda ft_occ
	beq .b2_c0
	ora (ptr_r_l),y
	sta (ptr_r_l),y
	sta ft_spill
.b2_c0
	lda ft_hi
	beq .b2_d0
	ora (ptr_r2_l),y
	sta (ptr_r2_l),y
	sta ft_spill2
.b2_d0
	rts
.b2_bel
	lda ft_left
	jsr ora_below_l
	lda ft_occ
	beq .b2_c1
	jsr ora_below_r
	sta ft_spill
.b2_c1
	lda ft_hi
	beq .b2_d1
	jsr ora_below_r2
	sta ft_spill2
.b2_d1
	rts

blit_2x_col
	lda pr_setcol
	beq .b2x_adv
	ldy #0
	lda ft_color
	sta (aux_l),y
	lda ft_spill
	beq .b2_s2
	lda pr_col
	cmp #39
	bcs .b2_s2
	ldy #1
	lda ft_color
	sta (aux_l),y
.b2_s2
	lda ft_spill2
	beq .b2_bl
	lda pr_col
	cmp #38
	bcs .b2_bl
	ldy #2
	lda ft_color
	sta (aux_l),y
.b2_bl
	jsr color_below
	lda ft_spill2
	beq .b2x_adv
	lda pr_col
	cmp #38
	bcs .b2x_adv
	lda aux_h
	pha
	lda aux_l
	pha
	clc
	adc #42
	sta aux_l
	bcc .b2_c
	inc aux_h
.b2_c
	ldy #0
	lda ft_color
	sta (aux_l),y
	pla
	sta aux_l
	pla
	sta aux_h
.b2x_adv
	jmp bmp_advance

do_shift
	ldx #0
	stx ft_right
do_shift_j
	jmp shift0
shift0	rts
shift1	lsr : ror ft_right : rts
shift2	lsr : ror ft_right : lsr : ror ft_right : rts
shift3	lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : rts
shift4	lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : rts
shift5	lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : rts
shift6	lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : rts
shift7	lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : lsr : ror ft_right : rts

shift_lo !byte <shift0,<shift1,<shift2,<shift3,<shift4,<shift5,<shift6,<shift7
shift_hi !byte >shift0,>shift1,>shift2,>shift3,>shift4,>shift5,>shift6,>shift7

color_below
	lda aux_h
	pha
	lda aux_l
	pha
	clc
	adc #40
	sta aux_l
	bcc .cb_a
	inc aux_h
.cb_a
	ldy #0
	lda ft_color
	sta (aux_l),y
	lda ft_spill
	beq .cb_d
	lda pr_col
	cmp #39
	bcs .cb_d
	iny
	lda ft_color
	sta (aux_l),y
.cb_d
	pla
	sta aux_l
	pla
	sta aux_h
	rts

bmp_advance
	lda glyph_w
	ldx pr_mono
	beq .ba_g
	lda #8
	bne .ba_ns
.ba_g
	clc
	adc #FONT_GAP
.ba_ns
	ldx pr_scale
	beq .ba_s
	asl
.ba_s
	clc
	adc pr_shift
	sta pr_shift
	lsr
	lsr
	lsr
	clc
	adc pr_col
	sta pr_col
	lda pr_shift
	and #7
	sta pr_shift
	rts

pix_back1
	lda pr_shift
	bne .pb_s
	lda pr_col
	beq .pb_d
	dec pr_col
	lda #7
	sta pr_shift
	rts
.pb_s
	dec pr_shift
.pb_d
	rts

; A = col, X = row -> ptr = BITMAP + row*320 + col*8, aux = SCREEN + row*40 + col
bmp_cell_addr
	stx tmp0
	tax				; X = col
	lda tmp0			; A = row
	jsr mat_row_addr
	; ptr = BITMAP + row*320 + col*8 = BITMAP + (row*40 + col)*8
	sec
	lda aux_l
	sbc #<SCREEN
	sta ptr_l
	lda aux_h
	sbc #>SCREEN
	sta ptr_h
	asl ptr_l
	rol ptr_h
	asl ptr_l
	rol ptr_h
	asl ptr_l
	rol ptr_h
	clc
	lda ptr_l
	adc #<BITMAP
	sta ptr_l
	lda ptr_h
	adc #>BITMAP
	sta ptr_h
	rts

; A = row, X = col -> aux = SCREEN + row*40 + col
mat_row_addr
	stx pr_col_tmp
	tay
	lda row_mat_lo,y
	clc
	adc pr_col_tmp
	sta aux_l
	lda row_mat_hi,y
	adc #0
	sta aux_h
	rts
pr_col_tmp !byte 0

row_mat_lo
	!for r, 0, 24 { !byte <(SCREEN + r * 40) }
row_mat_hi
	!for r, 0, 24 { !byte >(SCREEN + r * 40) }

bmp_sync_ptr
	lda pr_row
	cmp ft_row
	bne .sp_re
	lda pr_col
	cmp ft_cell
	beq sync_ptr_r
	bcc .sp_re
.sp_fw
	inc ft_cell
	lda ptr_l
	clc
	adc #8
	sta ptr_l
	bcc .sp_p
	inc ptr_h
.sp_p
	lda pr_setcol
	beq .sp_a
	inc aux_l
	bne .sp_a
	inc aux_h
.sp_a
	lda pr_col
	cmp ft_cell
	bne .sp_fw
	jmp sync_ptr_r
.sp_re
	lda pr_col
	ldx pr_row
	jsr bmp_cell_addr
	lda pr_col
	sta ft_cell
	lda pr_row
	sta ft_row
sync_ptr_r
	clc
	lda ptr_l
	adc #<320
	sta ft_b_l
	sta ora_below_l + 1
	sta ora_below_l + 4
	lda ptr_h
	adc #>320
	sta ft_b_h
	sta ora_below_l + 2
	sta ora_below_l + 5
	lda pr_col
	cmp #39
	bcc .spr_ok
	jsr sync_sink_r
	jmp sync_sink_r2
.spr_ok
	lda ptr_l
	clc
	adc #8
	sta ptr_r_l
	lda ptr_h
	adc #0
	sta ptr_r_h
	clc
	lda ptr_r_l
	adc #<320
	sta ft_br_l
	sta ora_below_r + 1
	sta ora_below_r + 4
	lda ptr_r_h
	adc #>320
	sta ft_br_h
	sta ora_below_r + 2
	sta ora_below_r + 5
	lda pr_col
	cmp #38
	bcc .spr_r2
	jmp sync_sink_r2
.spr_r2
	lda ptr_l
	clc
	adc #16
	sta ptr_r2_l
	lda ptr_h
	adc #0
	sta ptr_r2_h
	clc
	lda ptr_r2_l
	adc #<320
	sta ft_br2_l
	sta ora_below_r2 + 1
	sta ora_below_r2 + 4
	lda ptr_r2_h
	adc #>320
	sta ft_br2_h
	sta ora_below_r2 + 2
	sta ora_below_r2 + 5
	rts

sync_sink_r
	lda #<ft_sink
	sta ptr_r_l
	sta ft_br_l
	sta ora_below_r + 1
	sta ora_below_r + 4
	lda #>ft_sink
	sta ptr_r_h
	sta ft_br_h
	sta ora_below_r + 2
	sta ora_below_r + 5
	rts

sync_sink_r2
	lda #<ft_sink
	sta ptr_r2_l
	sta ft_br2_l
	sta ora_below_r2 + 1
	sta ora_below_r2 + 4
	lda #>ft_sink
	sta ptr_r2_h
	sta ft_br2_h
	sta ora_below_r2 + 2
	sta ora_below_r2 + 5
	rts

ora_below_l	ora $ffff,y : sta $ffff,y : rts
ora_below_r	ora $ffff,y : sta $ffff,y : rts
ora_below_r2	ora $ffff,y : sta $ffff,y : rts
glyph_lda	lda $ffff,y : rts

font_set_gptr
	lda #0
	sta ft_hi
	lda ft_idx
	asl
	rol ft_hi
	asl
	rol ft_hi
	asl
	rol ft_hi
	clc
	ldx pr_mono
	bne .fss_raw
	adc #<glyph_lj
	sta gptr_l
	lda ft_hi
	adc #>glyph_lj
	sta gptr_h
	rts
.fss_raw
	adc #<menufont_udgs
	sta gptr_l
	lda ft_hi
	adc #>menufont_udgs
	sta gptr_h
	rts

init_dbl_tabs
	ldx #0
.idt
	txa
	lsr
	lsr
	lsr
	lsr
	tay
	lda dbl_nib,y
	sta dbl_hi,x
	txa
	and #$0f
	tay
	lda dbl_nib,y
	sta dbl_lo,x
	inx
	bne .idt
	rts

dbl_nib
	!byte $00,$03,$0c,$0f,$30,$33,$3c,$3f
	!byte $c0,$c3,$cc,$cf,$f0,$f3,$fc,$ff

init_font_tabs
	jsr init_dbl_tabs
	lda #<menufont_udgs
	sta glyph_lda + 1
	lda #>menufont_udgs
	sta glyph_lda + 2
	lda #<glyph_lj
	sta gptr_l
	lda #>glyph_lj
	sta gptr_h
	ldx #0
.ift
	stx ft_idx
	jsr font_scan
	ldx ft_idx
	lda glyph_w
	sta glyph_w_tab,x
	ldy #0
.ift_c
	jsr glyph_lda
	ldx glyph_lead
	beq .ift_s
.ift_a
	asl
	dex
	bne .ift_a
.ift_s
	sta (gptr_l),y
	iny
	cpy #8
	bne .ift_c
	lda gptr_l
	clc
	adc #8
	sta gptr_l
	bcc .ift_g
	inc gptr_h
.ift_g
	lda glyph_lda + 1
	clc
	adc #8
	sta glyph_lda + 1
	bcc .ift1
	inc glyph_lda + 2
.ift1
	ldx ft_idx
	inx
	cpx #96
	bne .ift
	lda #$ff
	sta ft_row
	rts

font_scan
	lda #0
	sta ft_occ
	ldy #7
.fs_or
	jsr glyph_lda
	ora ft_occ
	sta ft_occ
	dey
	bpl .fs_or
	lda ft_occ
	bne .fs_ink
	lda #0
	sta glyph_lead
	sta glyph_w
	rts
.fs_ink
	ldx #0
.fs_lead
	lda ft_occ
	bmi .fs_gotl
	asl ft_occ
	inx
	cpx #8
	bcc .fs_lead
.fs_gotl
	stx glyph_lead
	ldx #0
	lda ft_occ
.fs_w
	inx
	asl
	bne .fs_w
	stx glyph_w
	rts

scr_to_font
	cmp #27
	bcs .stf_asc
	cmp #1
	bcc .stf_sp
	clc
	adc #'a' - 1
	bne .stf_idx
.stf_asc
	cmp #' '
	bcc .stf_sp
	cmp #128
	bcc .stf_idx
.stf_sp
	lda #' '
.stf_idx
	sec
	sbc #' '
	rts

add_prop_w
	lda glyph_w_tab,x
	bne .apw_a
	lda #SPACE_W
.apw_a
	clc
	adc #FONT_GAP
	cpx pr_prev
	bne .apw_add
	cpx #HYPHEN_I
	bne .apw_add
	sec
	sbc #1
.apw_add
	stx pr_prev
	clc
	adc pr_len
	sta pr_len
	bcc .apw_d
	inc pr_len_h
.apw_d
	rts

str_pix_len
	lda #0
	sta pr_len
	sta pr_len_h
	lda #$ff
	sta pr_prev
	ldy #0
.spl
	lda (ui_str_l),y
	beq .spl_d
	sty ft_src
	jsr scr_to_font
	tax
	jsr add_prop_w
	ldy ft_src
	iny
	bne .spl
.spl_d
	lda pr_scale
	beq .spl_r
	asl pr_len
	rol pr_len_h
.spl_r
	rts

marked_str_pix_len
	lda #0
	sta pr_len
	sta pr_len_h
	sta pr_mono
	lda #$ff
	sta pr_prev
	ldy #0
.mspl
	lda (ui_str_l),y
	beq .mspl_d
	cmp #MARK_CARET
	bne .mspl_ch
	lda pr_mono
	eor #1
	sta pr_mono
	beq .mspl_s
	; snap pr_len up to multiple of 8
	lda pr_len
	clc
	adc #7
	and #$f8
	sta pr_len
	bcc .mspl_s
	inc pr_len_h
	jmp .mspl_s
.mspl_ch
	ldx pr_mono
	bne .mspl_8
	sty ft_src
	jsr scr_to_font
	tax
	jsr add_prop_w
	ldy ft_src
	jmp .mspl_s
.mspl_8
	lda #$ff
	sta pr_prev
	lda pr_len
	clc
	adc #8
	sta pr_len
	bcc .mspl_s
	inc pr_len_h
.mspl_s
	iny
	bne .mspl
.mspl_d
	rts

; ---------------------------------------------------------------------------
; Timing + Input (CIA1 keyboard matrix & Joystick Port 2)
; ---------------------------------------------------------------------------
wait_frame
	lda frame_tick
.wf_l
	cmp frame_tick
	beq .wf_l
	inc cursor_tick
	lda cursor_tick
	cmp #20
	bcc .wf_d
	lda #0
	sta cursor_tick
	lda cursor_frame
	eor #1
	sta cursor_frame
.wf_d
	rts

wait_frames_x
.wfx
	jsr wait_frame
	dex
	bne .wfx
	rts

ui_read_keys
	lda #0
	sta ui_keys

	; Read Joystick Port 2 cleanly with $dc02=$00 (DDR A input)
	lda #$00
	sta $dc02
	lda $dc00
	eor #$ff
	and #$1f
	sta tmp0
	lda #$ff
	sta $dc02
	lda tmp0
	and #$01
	beq +
	lda #UI_UP
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$02
	beq +
	lda #UI_DOWN
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$04
	beq +
	lda #UI_LEFT
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$08
	beq +
	lda #UI_RIGHT
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$10
	beq +
	lda #UI_SELECT
	ora ui_keys
	sta ui_keys
+
	; Scan CIA1 keyboard rows (active low)
	; Row 1 ($fd): W (col1=$02), A (col2=$04), S (col5=$20)
	lda #$fd
	sta $dc00
	lda $dc01
	eor #$ff
	sta tmp0
	and #$02
	beq +
	lda #UI_UP
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$04
	beq +
	lda #UI_LEFT
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$20
	beq +
	lda #UI_DOWN
	ora ui_keys
	sta ui_keys
+
	; Row 2 ($fb): D (col2=$04)
	lda #$fb
	sta $dc00
	lda $dc01
	eor #$ff
	and #$04
	beq +
	lda #UI_RIGHT
	ora ui_keys
	sta ui_keys
+
	; Row 0 ($fe): Return (col1=$02), CRSR R/L (col2=$04), CRSR D/U (col7=$80)
	lda #$bf			; check R-Shift (row 6 col 4)
	sta $dc00
	lda $dc01
	and #$10
	eor #$10
	sta tmp1
	lda #$fd			; check L-Shift (row 1 col 7)
	sta $dc00
	lda $dc01
	and #$80
	eor #$80
	ora tmp1
	sta tmp1			; non-zero = shift held
	lda #$fe
	sta $dc00
	lda $dc01
	eor #$ff
	sta tmp0
	and #$02
	beq +
	lda #UI_SELECT
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$04
	beq +
	lda #UI_RIGHT
	ldx tmp1
	beq ++
	lda #UI_LEFT
++	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$80
	beq +
	lda #UI_DOWN
	ldx tmp1
	beq ++
	lda #UI_UP
++	ora ui_keys
	sta ui_keys
+
	; Row 7 ($7f): Space (col4=$10), Run/Stop (col7=$80)
	lda #$7f
	sta $dc00
	lda $dc01
	eor #$ff
	sta tmp0
	and #$10
	beq +
	lda #UI_SELECT
	ora ui_keys
	sta ui_keys
+	lda tmp0
	and #$80
	beq +
	lda #UI_ESC
	ora ui_keys
	sta ui_keys
+
	lda #$ff
	sta $dc00

	lda ui_keys
	eor ui_old
	and ui_keys
	sta ui_pressed
	lda ui_keys
	sta ui_old
	rts

; Exit on any new keyboard column or Port 2 joystick press edge (never blocks
; on held mouse/paddle bits when Control Port 1 has a 1351 mouse attached).
wait_any_key
	jsr wait_frame
	jsr read_kb_joy
	lda tmp0
	sta prev_kb
	lda tmp1
	sta prev_joy
.wak_lp
	jsr wait_frame
	jsr read_kb_joy
	lda tmp0
	eor prev_kb
	and tmp0
	bne .wak_done
	lda tmp1
	eor prev_joy
	and tmp1
	bne .wak_done
	lda tmp0
	sta prev_kb
	lda tmp1
	sta prev_joy
	jmp .wak_lp
.wak_done
	jmp ui_read_keys

; Returns active-high keyboard column mask in tmp0, Port 2 bits in tmp1.
read_kb_joy
	lda #$ff
	sta $dc02
	lda #$00
	sta $dc00
	lda $dc01
	eor #$ff
	sta tmp0
	lda #$00
	sta $dc02
	lda $dc00
	eor #$ff
	and #$1f
	sta tmp1
	lda #$ff
	sta $dc02
	sta $dc00
	rts

; ---------------------------------------------------------------------------
; Menu State & Strings
; ---------------------------------------------------------------------------
menu_id		!byte 0
menu_item	!byte 0
menu_prev	!byte 0
menu_size	!byte 0
menu_stack_d	!byte 0
hint_spr_en	!byte 0
cur_spr_en	!byte 0
cursor_frame	!byte 0
cursor_tick	!byte 0
hint_spr_x	!byte 0, 0, 0
hint_x_msb	!byte 0
cursor_spr_x	!byte 0
cursor_spr_x_hi	!byte 0
cursor_spr_y	!byte 0
cursor_col	!byte 0
cursor_row	!byte 0
hint_w0		!byte 0
hint_w1		!byte 0
hint_w2		!byte 0
menu_stk_m	!byte 0, 0, 0
menu_stk_i	!byte 0, 0, 0
box_top		!byte 0
box_left	!byte 0
box_width	!byte 0
ui_keys		!byte 0
ui_old		!byte 0
ui_pressed	!byte 0
prev_kb		!byte 0
prev_joy	!byte 0
pr_row		!byte 0
pr_col		!byte 0
pr_shift	!byte 0
pr_mono		!byte 0
pr_setcol	!byte 1
pr_len		!byte 0
pr_len_h	!byte 0
glyph_lead	!byte 0
glyph_w		!byte 0
ft_cell		!byte 0
ft_row		!byte $ff
ft_color	!byte 0
ft_occ		!byte 0
ft_hi		!byte 0
ft_idx		!byte 0
ft_src		!byte 0
ft_left		!byte 0
ft_right	!byte 0
ft_spill	!byte 0
ft_spill2	!byte 0
cell_bg		!byte 0
clear_bg	!byte COL_MAIN
sts_left	!byte 1
sts_lines	!byte 0
sts_max_l	!byte 0
sts_max_h	!byte 0
glyph_w_tab	!fill 96, 0
ft_sink		!fill 8, 0

str_credit_mk	!scr "Track by Mandy Kane",0
str_credit_ns	!scr "Track by Nordischsound",0
str_hint_move	!scr "move",0
str_hint_adjust	!scr "adjust",0
str_hint_select	!scr "select",0
str_new_game	!scr "New game",0
str_sound	!scr "Options",0
str_juke	!scr "Jukebox",0
str_control	!scr "Controls",0
str_read_this	!scr "Read This!",0
str_credits	!scr "Credits",0
str_back	!scr "Back",0

str_e1		!scr "Knee-Deep in the Dead",0
str_e2		!scr "The Shores of Hell",0
str_e3		!scr "Inferno",0

str_sk0		!scr "I'm too young to die",0
str_sk1		!scr "Hurt me plenty",0
str_sk2		!scr "Ultra-violence",0

str_fx_vol	!scr "Audio volume 15",0
str_mouse	!scr "Mouse (port 1) Off",0

str_trk1	!scr "MK Doom 21",0
str_trk2	!scr "MK Doom 5",0
str_trk3	!scr "E1M1 Mix",0
str_trk4	!scr "At Doom's Gate",0

str_sec_main	!byte 0
str_sec_new	!scr "Which episode?",0
str_sec_skill	!scr "Choose difficulty",0
str_sec_sound	!scr "Options",0
str_now1	!scr "Now playing: MK Doom 21",0
str_now2	!scr "Now playing: MK Doom 5",0
str_now3	!scr "Now playing: E1M1 Mix",0
str_now4	!scr "Now playing: At Doom's Gate",0

section_lo
	!byte <str_sec_main, <str_sec_new, <str_sec_skill, <str_sec_sound, <str_now1
section_hi
	!byte >str_sec_main, >str_sec_new, >str_sec_skill, >str_sec_sound, >str_now1

menu_str_lo
	!byte <str_new_game, <str_sound, <str_control, <str_read_this
	!byte <str_credits, <str_juke, 0, 0
	!byte <str_e1, <str_e2, <str_e3, <str_back
	!byte 0, 0, 0, 0
	!byte <str_sk0, <str_sk1, <str_sk2, <str_back
	!byte 0, 0, 0, 0
	!byte <str_fx_vol, <str_mouse, <str_back, 0
	!byte 0, 0, 0, 0
	!byte <str_trk1, <str_trk2, <str_trk3, <str_trk4
	!byte <str_back, 0, 0, 0

menu_str_hi
	!byte >str_new_game, >str_sound, >str_control, >str_read_this
	!byte >str_credits, >str_juke, 0, 0
	!byte >str_e1, >str_e2, >str_e3, >str_back
	!byte 0, 0, 0, 0
	!byte >str_sk0, >str_sk1, >str_sk2, >str_back
	!byte 0, 0, 0, 0
	!byte >str_fx_vol, >str_mouse, >str_back, 0
	!byte 0, 0, 0, 0
	!byte >str_trk1, >str_trk2, >str_trk3, >str_trk4
	!byte >str_back, 0, 0, 0

ORDER_PAGES = 2

order1_text
	!scr "Sure, don't order doom. sit back with",0
	!scr "your milk and cookies and let the",0
	!scr "universe go to hell. don't face the",0
	!scr "onslaught of demons and spectres that",0
	!scr "await you on the shores of hell.",0
	!scr "avoid the terrifying confrontations",0
	!scr "with cacodemons and lost souls that",0
	!scr "infest inferno.",0
	!byte 0

order2_text
	!scr "Or, act like a man! slap a few shells",0
	!scr "into your shotgun and let's kick some",0
	!scr "demonic butt. order the entire doom",0
	!scr "trilogy now! after all, you'll",0
	!scr "probably end up in hell eventually.",0
	!scr "shouldn't you know your way around",0
	!scr "before you make the extended visit?",0
	!scr " ",0
	!scr "To order doom, call 1-800-idgames",0
	!byte 0

order_lo
	!byte <order1_text, <order2_text
order_hi
	!byte >order1_text, >order2_text

!source "c64/menu_text.asm"
!source "menu_logo_mcm.asm"
!source "c64/menu_hint_spr.asm"
!source "menu_cursor_spr.asm"
!source "menufont.asm"
!source "c64/rbcal.asm"
!source "c64/menu_sfx.asm"
!source "c64/menu_playsound.asm"
!source "c64/menu_music.asm"

!if CURSOR_SPR_COUNT != 7 {
	!error "Unrolled mux_apply_cursor expects CURSOR_SPR_COUNT=7"
}
!if HINT_SPR_COUNT != 6 {
	!error "Unrolled mux_apply_hint expects HINT_SPR_COUNT=6"
}
end_menu = *
!if end_menu > CURSOR_SPR_RAM {
	!error "Menu overlaps CURSOR_SPR_RAM ($5300); end=$", end_menu
}
