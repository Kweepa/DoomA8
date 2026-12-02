; Screen layout, buffer selection, frame clear and room palette (BBC).
; Two 30-row buffers in shadow RAM (bbclayout.asm): 24 MODE 5 viewport rows
; (128 px = 32 byte-columns, 4 black columns each side) over a blank seam and the
; MODE 4 HUD. The split itself is driven from bbcirq.asm. Code that writes the
; shadow sits in LO (seg "leaves").
!zone bbcvideo

; HUD ink per band (black paper). Message row, then the stat rows.
HUD_INK_MSG	= BBC_WHITE
HUD_INK_STAT	= BBC_YELLOW

; A8 hue nibble -> viewport paper / ink (Steve, 2026-11-29: paper black/red/blue,
; red only where no enemies; ink never blue; red is blood).
hue_paper	!byte BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_RED, BBC_RED, BBC_BLACK, BBC_BLACK, BBC_BLUE
		!byte BBC_BLUE, BBC_BLUE, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK, BBC_BLACK
hue_ink		!byte BBC_WHITE, BBC_YELLOW, BBC_YELLOW, BBC_YELLOW, BBC_YELLOW, BBC_MAGENTA, BBC_MAGENTA, BBC_CYAN
		!byte BBC_CYAN, BBC_WHITE, BBC_CYAN, BBC_CYAN, BBC_GREEN, BBC_GREEN, BBC_GREEN, BBC_YELLOW

; Viewport logical colours 0..3 (0 is rewritten each vsync for the hurt flash).
vp_col		!byte BBC_BLACK, BBC_BLUE, BBC_RED, BBC_YELLOW
view_hide	!byte 0			; bit 0 = HUD ink off, bit 1 = viewport black, bit 2 = card (no split)

; Row tables (cell base of byte-column 0 of each viewport row) for buffer A;
; buffer B is the same plus BUF_B - BUF_A.
vpa_lo		!for r, 0, VP_ROWS-1 { !byte <(VP_A + r*ROWB) }
vpa_hi		!for r, 0, VP_ROWS-1 { !byte >(VP_A + r*ROWB) }
vp_row_lo	!fill VP_ROWS, 0	; draw buffer, set by set_draw_ptrs
vp_row_hi	!fill VP_ROWS, 0

; R12/R13 for each buffer (address / 8).
buf_r12		!byte >(BUF_A/8), >(BUF_B/8), >(CARD_B/8)
buf_r13		!byte <(BUF_A/8), <(BUF_B/8), <(CARD_B/8)

; CRTC: MODE 4/5 timing, BUF_ROWS displayed rows, vsync row GAME_R7, no interlace, no cursor.
crtc_tab	!byte 63, 40, 49, $24, 38, 0, BUF_ROWS, GAME_R7, 0, 7, $20, 0, >(BUF_A/8), <(BUF_A/8)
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
-	lda vpa_lo,x
	clc
	adc #<(BUF_B-BUF_A)
	sta vp_row_lo,x
	lda vpa_hi,x
	adc #>(BUF_B-BUF_A)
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
