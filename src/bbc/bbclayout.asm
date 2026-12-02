; Screen layout constants (BBC), sourced before any code that uses them.
; Play screen, 30 character rows per buffer:
;   rows 0-23   MODE 5 viewport, 128x192 (32 byte-columns, 4 black columns each side)
;   row 24      blank seam: MODE 5 -> MODE 4 split
;   row 25      HUD message (white)
;   row 26      blank: palette hop to yellow
;   rows 27-29  HUD stats (yellow)
!zone bbclayout

ROWB		= 320			; bytes per character row (MODE 4 and 5)
BUF_ROWS	= 30
VP_ROWS		= 24
HUD_SEAM	= VP_ROWS		; first row below the viewport (all zero)
HUD_MSG_ROW	= HUD_SEAM + 1
HUD_GAP_ROW	= HUD_SEAM + 2
HUD_STAT_ROW	= HUD_SEAM + 3		; three stat rows
GAME_R7		= 34			; CRTC vsync row: same top as the 32-row cards (33 cut the last HUD row)
VP_GUTTER	= 4*8			; 4 black byte-columns on the left
BUF_A		= $3000
BUF_B		= BUF_A + BUF_ROWS*ROWB	; $5580
BUF_END		= BUF_B + BUF_ROWS*ROWB	; $7B00
CARD_ROWS	= 32			; level-end cards: 4 caption rows + the 28-row map = a full MODE 5 screen (CRTC R6, R7 = 34)
CARD_B		= BUF_A + CARD_ROWS*ROWB	; their second buffer (show_buf 2), ends $8000
VP_A		= BUF_A + VP_GUTTER
VP_B		= BUF_B + VP_GUTTER
VP_BYTES	= 32*8			; one viewport character row, gutters excluded
PAPER_FILL	= $0f			; all four pixels %01
BMP_DRAW_W	= 32			; viewport byte columns (a8stamp.asm stamp_anchor clamp)

!if BUF_END > $7C00 {
	!error "screen buffers past $7C00 (the MOS mode 7 screen in shadow)"
}
!if VP_BYTES != SCREEN_XMAX {
	!error "viewport bytes and SCREEN_XMAX disagree"
}
!if VP_ROWS*8 != SCREEN_YMAX {
	!error "viewport rows and SCREEN_YMAX disagree"
}
