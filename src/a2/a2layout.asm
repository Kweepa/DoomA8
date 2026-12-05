; Apple IIe play screen: hi-res pages 1 and 2, fat (two-dot) pixels.
; View: 96x128 fat pixels (the A8's render size) in 28 byte columns, lines 0-127.
; The 28th byte holds two spare fat pixels, left as paper.
HGR1		= $2000
HGR2		= $4000
HGR_FLIP	= (>HGR1) XOR (>HGR2)	; EOR a page-1 high byte to get page 2

VP_COL		= 6			; first view byte of a line (even: sets the colour phase)
VP_BYTES	= 28
VP_LINES	= 128
VP_W		= 96			; fat pixels

; Blue paper with bit 7 set (blue / orange palette): dots on even screen columns.
PAPER_EVEN	= $d5			; even byte columns
PAPER_ODD	= $aa			; odd byte columns
