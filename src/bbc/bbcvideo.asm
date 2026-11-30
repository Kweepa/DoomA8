; Screen layout, buffer selection, frame clear and room palette (BBC).
; Two 25-row buffers in shadow RAM: 9 MODE 4 HUD rows over 16 MODE 5 viewport
; rows (96 px = 24 byte-columns, 8 black columns each side). The split itself is
; driven from bbcirq.asm. Code that writes the shadow sits in LO (seg "leaves").
!zone bbcvideo

ROWB		= 320			; bytes per character row (MODE 4 and 5)
BUF_ROWS	= 25
HUD_ROWS	= 9
VP_ROWS		= 16
VP_GUTTER	= 8*8			; 8 black byte-columns on the left
BUF_A		= $3000
BUF_B		= BUF_A + BUF_ROWS*ROWB	; $4F40
BUF_END		= BUF_B + BUF_ROWS*ROWB	; $6E80
VP_A		= BUF_A + HUD_ROWS*ROWB + VP_GUTTER
VP_B		= BUF_B + HUD_ROWS*ROWB + VP_GUTTER
VP_BYTES	= 24*8			; one viewport character row, gutters excluded
PAPER_FILL	= $0f			; all four pixels %01
BMP_DRAW_W	= 24			; viewport byte columns (a8stamp.asm stamp_anchor clamp)

!if BUF_END > $7000 {
	!error "screen buffers past $7000"
}

; HUD ink per band (black paper). Band 0: rows 0-1, band 1: rows 3-5, band 2: row 7.
HUD_INK0	= BBC_YELLOW
HUD_INK1	= BBC_YELLOW
HUD_INK2	= BBC_WHITE

; A8 hue nibble -> viewport paper / ink (Steve, 2026-11-29: paper black/red/blue,
; red only where no enemies; ink never blue; red is blood).
hue_paper	!byte BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_RED, BBC_RED, BBC_BLACK, BBC_BLACK, BBC_BLUE
		!byte BBC_BLUE, BBC_BLUE, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK
hue_ink		!byte BBC_WHITE, BBC_YELLOW, BBC_YELLOW, BBC_YELLOW, BBC_YELLOW, BBC_MAGENTA, BBC_MAGENTA, BBC_CYAN
		!byte BBC_CYAN, BBC_WHITE, BBC_CYAN, BBC_CYAN, BBC_GREEN, BBC_GREEN, BBC_GREEN, BBC_YELLOW

; Viewport logical colours 0..3 (0 is rewritten each vsync for the hurt flash).
vp_col		!byte BBC_BLACK, BBC_BLUE, BBC_RED, BBC_YELLOW
view_hide	!byte 0			; 1 = viewport palette all black (entering card)

; Row tables (cell base of byte-column 0 of each viewport row), per buffer.
vpa_lo		!for r, 0, VP_ROWS-1 { !byte <(VP_A + r*ROWB) }
vpa_hi		!for r, 0, VP_ROWS-1 { !byte >(VP_A + r*ROWB) }
vpb_lo		!for r, 0, VP_ROWS-1 { !byte <(VP_B + r*ROWB) }
vpb_hi		!for r, 0, VP_ROWS-1 { !byte >(VP_B + r*ROWB) }
vp_row_lo	!fill VP_ROWS, 0	; draw buffer, set by set_draw_ptrs
vp_row_hi	!fill VP_ROWS, 0

; R12/R13 for each buffer (address / 8).
buf_r12		!byte >(BUF_A/8), >(BUF_B/8)
buf_r13		!byte <(BUF_A/8), <(BUF_B/8)

; CRTC: MODE 4/5 timing, 25 displayed rows, vsync row 31, no interlace, no cursor.
crtc_tab	!byte 63, 40, 49, $24, 38, 0, BUF_ROWS, 31, 0, 7, $20, 0, >(BUF_A/8), <(BUF_A/8)
CRTC_N		= 14

init_vic
	ldx #CRTC_N-1
-	stx CRTC_A
	lda crtc_tab,x
	sta CRTC_D
	dex
	bpl -
	lda #ULA_MODE4
	sta ULA_CTL
	ldx #15
-	txa
	asl
	asl
	asl
	asl
	ora #BBC_BLACK XOR 7
	sta ULA_PAL
	dex
	bpl -
	jsr clear_buffers
	jsr hud_invalidate
	lda #$ff
	sta palette_room
	jmp set_draw_ptrs

set_draw_ptrs
	ldx #VP_ROWS-1
	lda draw_buf
	bne .sb
-	lda vpa_lo,x
	sta vp_row_lo,x
	lda vpa_hi,x
	sta vp_row_hi,x
	dex
	bpl -
	rts
.sb
-	lda vpb_lo,x
	sta vp_row_lo,x
	lda vpb_hi,x
	sta vp_row_hi,x
	dex
	bpl -
	rts

; show_buf is the publish; the vsync IRQ loads R12/R13 from it. The HUD text
; changed this frame goes out first (hud.asm writes HUD_SCR during update).
apply_show
	jsr hud_flush
	lda frame_flag
	sta pub_ff
	rts

wait_draw_free
-
	lda frame_flag
	cmp pub_ff
	beq -
	rts

fill_colour
	rts

; room_idx -> room_bg (A8 colour byte) -> BBC paper / ink by hue.
apply_room_palette
	ldx room_idx
	+lda_mx room_bg
	sta col_bg
	lsr
	lsr
	lsr
	lsr
	tax
	lda hue_paper,x
	sta vp_col+1
	lda hue_ink,x
	sta vp_col+3
	lda room_idx
	sta palette_room
	rts

maybe_room_palette
	lda room_idx
	cmp palette_room
	beq .mrpdone
	jsr apply_room_palette
.mrpdone
	rts

; Display off until the next publish (vsync keeps it off while den_arm = 1).
bbc_blank_screen
	lda #8
	sta CRTC_A
	lda #$30
	sta CRTC_D
	rts

; Entering card: hud_enter_rows wrote rows 0-1. Viewport and lower HUD bands go
; black (A8 shows only those two rows through enter_dl).
bbc_enter_view
	lda #1
	sta view_hide
	jmp hud_flush

bbc_game_view
	lda #0
	sta view_hide
	rts

; Load failure: whole screen red, no split.
bbc_fail_colour
	sei
	lda #8
	sta CRTC_A
	lda #0
	sta CRTC_D
	lda #ULA_MODE5
	sta ULA_CTL
	ldx #15
-	txa
	asl
	asl
	asl
	asl
	ora #BBC_RED XOR 7
	sta ULA_PAL
	dex
	bpl -
	rts
