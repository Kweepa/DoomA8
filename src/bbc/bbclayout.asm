; Screen layout constants (BBC), sourced before any code that uses them.
!zone bbclayout

ROWB		= 320			; bytes per character row (MODE 4 and 5)
BUF_ROWS	= 25
HUD_ROWS	= 9
VP_ROWS		= 16
VP_GUTTER	= 8*8			; 8 black byte-columns on the left
BUF_A		= $3000
BUF_B		= BUF_A + BUF_ROWS*ROWB	; $4F40
BUF_END		= BUF_B + BUF_ROWS*ROWB	; $6E80
CARD_ROWS	= 32			; level-end cards: 4 caption rows + the 28-row map = a full MODE 5 screen (CRTC R6, R7 = 34)
CARD_B		= BUF_A + CARD_ROWS*ROWB	; their second buffer (show_buf 2), ends $8000
VP_A		= BUF_A + HUD_ROWS*ROWB + VP_GUTTER
VP_B		= BUF_B + HUD_ROWS*ROWB + VP_GUTTER
VP_BYTES	= 24*8			; one viewport character row, gutters excluded
PAPER_FILL	= $0f			; all four pixels %01
BMP_DRAW_W	= 24			; viewport byte columns (a8stamp.asm stamp_anchor clamp)

!if BUF_END > $7000 {
	!error "screen buffers past $7000"
}

