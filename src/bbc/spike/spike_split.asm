; Spike 3: MODE 4 HUD (9 rows, 3 ink bands) over MODE 5 viewport (16 rows), both buffers in
; shadow, CRTC R12/R13 flip every 64 frames (A: vertical bars, B: horizontal bands).
; Split points sit in blank rows (HUD 2, 6 and seam row 8) so palette write latency is hidden.
; Visual check only; runs until killed.

!cpu 6502
!source "bbchw.inc"

*= $1100
BUF_A	= $3000
BUF_B	= $3000+25*320		; $4F40
ROWB	= 320
LINE_US	= 64
; vsync at char row R7=31 of R4+1=39 -> first displayed line is (39-31)*8 = 64 lines later
VS_TO_DISP = 64
; T1 targets (lines from first displayed line): middle of HUD rows 2, 6, 8
T_BAND1	= 2*8+3
T_BAND2	= 6*8+3
T_SEAM	= 8*8+3
VS_LAT	= 3*LINE_US		; BeebEm: vsync IRQ -> first displayed line is ~3.5 lines past R7 math; splits land at +3..+4 of each blank row
!ifndef MEASURE { MEASURE = 0 }	; 1 = fill blank HUD rows to see where splits land

ptr	= $70
frame	= $72
showb	= $73
phase	= $74

start
	lda #22
	jsr OSWRCH
	lda #4
	jsr OSWRCH		; MODE 4 via MOS sets CRTC R0-R11, ULA
	sei
	lda #$7f
	sta SV_IER
	sta UV_IER
	sta SV_IFR
	sta UV_IFR
	lda #<irq
	sta IRQ1V
	lda #>irq
	sta IRQ1V+1

	; CRTC: 25 displayed rows, vsync row 31, non-interlaced, cursor off
	ldx #0
-	lda crtc_tab,x
	bmi +
	sta CRTC_A
	lda crtc_tab+1,x
	sta CRTC_D
	inx
	inx
	bne -
+
	; fill both buffers in shadow
	lda ACCCON
	and #$7f
	ora #ACC_X+ACC_D
	sta ACCCON
	lda #<BUF_A
	ldx #>BUF_A
	ldy #0
	jsr fill_buf
	lda #<BUF_B
	ldx #>BUF_B
	ldy #1
	jsr fill_buf
	lda ACCCON
	and #$7f-ACC_X
	sta ACCCON		; display shadow (D), CPU sees main

	lda #0
	sta frame
	sta showb
	lda #$40		; User VIA T1 one-shot, PB7 off
	sta UV_ACR
	lda #$82		; System VIA CA1 (vsync)
	sta SV_IER
	lda #$c0		; User VIA T1
	sta UV_IER
	cli
idle	jmp idle

; --- IRQ: vsync starts the T1 chain ---------------------------------
; T1 free-runs (ACR $40): each hop only writes the latch for the interval after the next
; rollover, so IRQ latency and palette-write time never accumulate.
irq
	stx irq_x
	lda SV_IFR
	and #$02
	beq .not_vs
	sta SV_IFR
	lda #<D0
	sta UV_T1CL
	lda #>D0
	sta UV_T1CH		; start: counter = latch = D0
	lda #<D1
	sta UV_T1LL
	lda #>D1
	sta UV_T1LH		; reload value at hop 0
	lda #$c0
	sta UV_IER
	lda #0
	sta phase
	lda #$88		; MODE 4 HUD + band 0 palette
	sta ULA_CTL
	ldx #15
-	lda pal_hud0,x
	sta ULA_PAL
	dex
	bpl -
	inc frame		; flip every 64 frames: R12/R13 latch at the next frame start
	lda frame
	and #$40
	beq +
	lda #1
+	sta showb
	tax
	lda #12
	sta CRTC_A
	lda r12_tab,x
	sta CRTC_D
	lda #13
	sta CRTC_A
	lda r13_tab,x
	sta CRTC_D
	jmp .out
.not_vs
	lda UV_IFR
	and #$40
	beq .out
	lda UV_T1CL		; clear T1 flag
	ldx phase
	lda next_lo,x
	sta UV_T1LL
	lda next_hi,x
	sta UV_T1LH
	inc phase
	cpx #0
	bne .p1
	ldx #7			; band 1: logical 1 = cyan (entries 8-15)
-	lda pal_band1,x
	sta ULA_PAL
	dex
	bpl -
	jmp .out
.p1	cpx #1
	bne .p2
	ldx #7			; band 2: white
-	lda pal_band2,x
	sta ULA_PAL
	dex
	bpl -
	jmp .out
.p2	lda #$40		; end of chain until the next vsync
	sta UV_IER
	lda #$c4		; seam: MODE 5 + viewport palette
	sta ULA_CTL
	ldx #15
-	lda pal_view,x
	sta ULA_PAL
	dex
	bpl -
.out	ldx irq_x
	lda $fc
	rti

irq_x	!byte 0
D0	= (VS_TO_DISP+T_BAND1)*LINE_US-VS_LAT
D1	= (T_BAND2-T_BAND1)*LINE_US-2	; free-run period is latch+2
D2	= (T_SEAM-T_BAND2)*LINE_US-2
next_lo	!byte <D2, $ff, $ff
next_hi	!byte >D2, $ff, $ff

; --- fill buffer at X:A; Y=0 bars, Y=1 bands --------------------------
fill_buf
	sta ptr
	stx ptr+1
	sty which
	lda #0
	sta row
.row
	ldy #0
.cell
	; Y = byte within row (0..319): column = Y/8 (+256 handled by second half)
	jsr pick
	sta (ptr),y
	iny
	bne .cell
	inc ptr+1
.cell2
	tya
	pha
	clc
	adc #0
	jsr pick_hi
	sta (ptr),y
	pla
	tay
	iny
	cpy #64
	bne .cell2
	dec ptr+1
	clc
	lda ptr
	adc #<ROWB
	sta ptr
	lda ptr+1
	adc #>ROWB
	sta ptr+1
	inc row
	lda row
	cmp #25
	bne .row
	rts

; byte for (row, offset Y) with offset < 256 -> column Y>>3; pick_hi: column 32+(Y>>3)
pick	tya
	lsr
	lsr
	lsr
	jmp pick_col
pick_hi	tya
	lsr
	lsr
	lsr
	clc
	adc #32
pick_col
	sta col
	lda row
	cmp #9
	bcs .view
	; HUD: checker by line within cell (Y&1); MEASURE=1 fills the blank rows too
!if MEASURE = 0 {
	cmp #2
	beq .zero
	cmp #6
	beq .zero
	cmp #8
	beq .zero
}
	tya
	and #1
	beq +
	lda #$aa
	rts
+	lda #$55
	rts
.view	lda col
	cmp #8
	bcc .zero
	cmp #32
	bcs .zero
	lda which
	bne .bands
	lda col
	sec
	sbc #8			; 0..23 -> 4 bars of 6 columns
	ldx #0
-	cmp #6
	bcc +
	sbc #6
	inx
	bne -
+	lda bar_bytes,x
	rts
.bands	lda row
	sec
	sbc #9			; 0..15 -> 4 bands of 4 rows
	lsr
	lsr
	tax
	lda band_bytes,x
	rts
.zero	lda #0
	rts

which	!byte 0
row	!byte 0
col	!byte 0
bar_bytes	!byte $0f, $f0, $ff, $0f	; paper, blood, ink, paper
band_bytes	!byte $ff, $0f, $f0, $00	; ink, paper, blood, black

r12_tab	!byte >(BUF_A/8), >(BUF_B/8)
r13_tab	!byte <(BUF_A/8), <(BUF_B/8)

crtc_tab
	!byte 6, 25		; displayed rows
	!byte 7, 31		; vsync row
	!byte 8, 0		; non-interlaced
	!byte 10, $20		; cursor off
	!byte 12, >(BUF_A/8)
	!byte 13, <(BUF_A/8)
	!byte $ff

; palette byte = index<<4 | (colour EOR 7). Colours: 0 blk 1 red 2 grn 3 yel 4 blu 5 mag 6 cyn 7 wht
!macro pe .i, .c { !byte (.i<<4) | (.c XOR 7) }
pal_hud0	; MODE 4: logical 0 = black (0-7), logical 1 = yellow (8-15)
	+pe 0,0
	+pe 1,0
	+pe 2,0
	+pe 3,0
	+pe 4,0
	+pe 5,0
	+pe 6,0
	+pe 7,0
	+pe 8,3
	+pe 9,3
	+pe 10,3
	+pe 11,3
	+pe 12,3
	+pe 13,3
	+pe 14,3
	+pe 15,3
pal_band1
	+pe 8,6
	+pe 9,6
	+pe 10,6
	+pe 11,6
	+pe 12,6
	+pe 13,6
	+pe 14,6
	+pe 15,6
pal_band2
	+pe 8,7
	+pe 9,7
	+pe 10,7
	+pe 11,7
	+pe 12,7
	+pe 13,7
	+pe 14,7
	+pe 15,7
pal_view	; MODE 5: c0 {0,1,4,5} black, c1 {2,3,6,7} blue, c2 {8,9,12,13} red, c3 {10,11,14,15} yellow
	+pe 0,0
	+pe 1,0
	+pe 2,4
	+pe 3,4
	+pe 4,0
	+pe 5,0
	+pe 6,4
	+pe 7,4
	+pe 8,1
	+pe 9,1
	+pe 10,3
	+pe 11,3
	+pe 12,1
	+pe 13,1
	+pe 14,3
	+pe 15,3
