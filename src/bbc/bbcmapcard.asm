; Entering-card map (BBC). In the SWR code bank to keep the main heap: only called from game
; code, and the MOS call inside returns with bank 4 paged back.
!zone bbcmapcard
!source "bbcmap_data.asm"


bbc_map_card
!if MAP_PRESENT = 0 {
	lda #3
	sta view_hide
	jmp hud_flush
} else {
	lda #'1'
	jsr bbc_map_io
	bcs .mc_fail
	lda #0
	jsr bbc_map_blit
	lda #'2'
	jsr bbc_map_io
	bcc .mc_ok
.mc_fail
	jsr bbc_qs_restore_leaves
	jsr a8_nmi_on
	lda #3
	sta view_hide
	jmp hud_flush
.mc_ok
	lda #8
	jsr bbc_map_blit
	jsr bbc_qs_restore_leaves
	jsr a8_nmi_on
	lda map_pal+1
	sta vp_col+1
	lda map_pal+2
	sta vp_col+2
	lda map_pal+3
	sta vp_col+3
	; splats, both buffers
	lda #0
	sta draw_buf
	jsr set_draw_ptrs
	jsr .mc_splats
	lda #1
	sta draw_buf
	jsr set_draw_ptrs
	jsr .mc_splats
	ldx level_num
	dex
	lda map_nx,x
	sta st_a
	lda map_ny,x
	sta st_b
	ldy #0
.mc_ar
	sty st_hi
	lda st_a
	clc
	adc mp_ax0,y
	sta x0
	lda st_b
	clc
	adc mp_ay0,y
	sta y0
	lda st_a
	clc
	adc mp_ax1,y
	sta x1
	lda st_b
	clc
	adc mp_ay1,y
	sta y1
	jsr draw_line
	ldy st_hi
	iny
	cpy #3
	bcc .mc_ar
	lda #0
	sta show_buf
	sta mc_t
	lda #1
	sta mc_on
	jmp apply_show
; Disc r = 1..7 on every node before the current level.
.mc_splats
	ldx #0
.mc_sp
	inx
	cpx level_num
	bcs .mc_spd
	stx st_k
	dex
	lda map_nx,x
	sta gc_cx
	lda map_ny,x
	sta gc_cy
	lda #0
	sta gc_cxh
	sta gc_cyh
	lda #1
	sta st_i
.mc_r
	lda st_i
	sta gdo_r
	jsr rkt_circle_sc
	inc st_i
	lda st_i
	cmp #8
	bcc .mc_r
	ldx st_k
	jmp .mc_sp
.mc_spd
	rts

; Arrow pointing down at the node: stem, head.
mp_ax0	!byte 0, 0, 0
mp_ay0	!byte $fd, $fd, $fd
mp_ax1	!byte 0, $fa, 6
mp_ay1	!byte $f0, $f7, $f7
}

