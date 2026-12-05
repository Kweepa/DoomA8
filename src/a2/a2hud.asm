; Apple IIe HUD and face, in place of bbchud.asm / bbcface.asm. Main memory.
; hud.asm keeps writing the A8 40x7 text matrix at HUD_SCR; hud_flush draws the cells that
; changed as 7-dot glyphs (40 cells = 280 dots) into BOTH hi-res pages, below the view.
; Matrix row 5 (message) -> screen text row 17, rows 2-4 (ammo / health / armour / keys)
; -> text rows 19-21. Title and map name (rows 0-1) are not shown. White on black: the boot
; loader blanks both pages and nothing else writes below line 127.
;
; Face: 4 cells x 3 stat rows from HUD_FACE_COL, with the BBC's art and look cadence
; (bbcface.asm). face_init puts $ff in HUD_SCR and hud_last there, so the flush skips them.
!zone a2hud

HF_FIRST	= HUD_OFF_SHELL			; first matrix byte shown
HF_N		= 4*40
FACE_ROWB	= HUD_FACE_W * 8
FACE_EYES	= face_gfx + FACE_ROWB		; left, centre, right
FACE_LOOK_MIN	= 13				; ticks

!macro hud_row_addr .row {			; page-1 address of text row .row, column 0
	!word HGR1 + (.row AND 7)*$80 + (.row >> 3)*$28
}

HF_FMS_N	= 3				; frame ms: matrix row 0, columns 0-2

; Row slots: the three stat rows, then the message.
hud_rows
	+hud_row_addr 19
	+hud_row_addr 20
	+hud_row_addr 21
	+hud_row_addr 17

; --- side strips -------------------------------------------------------------
; The A8's border colour: byte columns 0-5 and 34-39 beside the view go green while the
; radsuit runs, and orange for the player's death. Both pages, written only when the colour
; changes (about 40 ms), so not for the hurt flash: that is the paper (a2leaves.asm).
; Columns 0 and 34 are even.
BORD_N		= VP_COL			; byte columns a side
BORD_RIGHT	= VP_COL + VP_BYTES

bord_even	!byte $00, $aa, $2a		; black, orange, green: even byte columns
bord_odd	!byte $00, $d5, $55
bord_now	!byte 0
bord_pair	!byte 0, 0
bord_line	!byte 0

; Preserves nothing.
a2_border
	ldx #0
	lda pu_kind
	beq a2_strips
	ldx #2
; X = colour: 0 black, 1 orange, 2 green.
a2_strips
	cpx bord_now
	beq .bdone
	stx bord_now
	lda bord_even,x
	sta bord_pair
	lda bord_odd,x
	sta bord_pair+1
	lda #VP_LINES-1
	sta bord_line
.bline
	jsr tick_poll
	ldx bord_line
	lda a2_row_lo,x			; first view byte of the line, page 1
	sec
	sbc #VP_COL
	sta .bl1+1
	sta .bl2+1
	clc
	adc #BORD_RIGHT			; no carry: line bases end at $D0
	sta .br1+1
	sta .br2+1
	lda a2_row_hi,x
	sta .bl1+2
	sta .br1+2
	eor #HGR_FLIP
	sta .bl2+2
	sta .br2+2
	ldy #BORD_N-1
.bcol
	tya
	and #1
	tax
	lda bord_pair,x
.bl1	sta $ffff,y
.br1	sta $ffff,y
.bl2	sta $ffff,y
.br2	sta $ffff,y
	dey
	bpl .bcol
	dec bord_line
	bpl .bline
.bdone
	rts

hud_last	!fill HF_N, 0
!if HUD_FRAME_MS = 1 {
hud_fms_last	!fill HF_FMS_N, 0
}
hf_x		!byte 0
hf_col		!byte 0
face_dirty	!byte 0				; nonzero: redraw all three rows on the next tick
face_due	!byte 0				; vbi_count_l of the next look
face_t		!byte 0
face_row	!byte 0				; row slot being drawn
face_c		!byte 0

; After each page flip. Preserves nothing.
hud_flush
!if HUD_FRAME_MS = 1 {
	ldx #HF_FMS_N-1			; on the last stat row, left of the ammo icon
.fms
	lda HUD_SCR + HUD_OFF,x
	cmp hud_fms_last,x
	beq +
	sta hud_fms_last,x
	stx hf_x
	jsr hud_src
	lda hf_x
	ldy #2
	jsr hud_cell
	ldx hf_x
+	dex
	bpl .fms
}
	ldx #HF_N-1
.scan
	lda HUD_SCR + HF_FIRST,x
	cmp hud_last,x
	bne .changed
.next
	dex
	cpx #$ff
	bne .scan
	rts
.changed
	sta hud_last,x
	jsr tick_poll
	stx hf_x
	jsr hud_src
	; X = matrix offset from HF_FIRST -> Y = row slot, A = column
	txa
	ldy #0
-	cmp #40
	bcc +
	sbc #40
	iny
	bne -
+	jsr hud_cell
	ldx hf_x
	jmp .next

; A = character: glyph source = a2_font + (A - 32) * 8; outside 32..127 is a space.
; Preserves X.
hud_src
	sec
	sbc #32
	cmp #96
	bcc +
	lda #0
+	ldy #0
	sty hc_src+2
	asl
	rol hc_src+2
	asl
	rol hc_src+2
	asl
	rol hc_src+2
	clc
	adc #<a2_font
	sta hc_src+1
	lda hc_src+2
	adc #>a2_font
	sta hc_src+2
	rts

; Copy the 8 bytes at hc_src to column A of row slot Y, on both pages.
hud_cell
	sta hf_col
	tya
	asl
	tay
	lda hud_rows,y
	clc
	adc hf_col			; no carry: row bases end at $D0 + 39
	sta .d1+1
	sta .d2+1
	lda hud_rows+1,y
	sta .d1+2
	eor #HGR_FLIP
	sta .d2+2
	ldy #0
.line
hc_src	lda $ffff,y
.d1	sta $ffff
.d2	sta $ffff
	lda .d1+2			; next line of the text row: +$400
	clc
	adc #4
	sta .d1+2
	eor #HGR_FLIP
	sta .d2+2
	iny
	cpy #8
	bne .line
	rts

; init_hud: claim the cells from hud_flush; draw on the next face_tick.
face_init
	lda #$ff
	ldx #HUD_FACE_W-1
-	sta HUD_SCR + HUD_OFF_SHELL + HUD_FACE_COL,x
	sta HUD_SCR + HUD_OFF_SHELLS + HUD_FACE_COL,x
	sta HUD_SCR + HUD_OFF_RKT + HUD_FACE_COL,x
	sta hud_last + HUD_OFF_SHELL - HF_FIRST + HUD_FACE_COL,x
	sta hud_last + HUD_OFF_SHELLS - HF_FIRST + HUD_FACE_COL,x
	sta hud_last + HUD_OFF_RKT - HF_FIRST + HUD_FACE_COL,x
	dex
	bpl -
	sta face_dirty
.rts	rts

; Once per game frame.
face_tick
	lda face_dirty
	beq .look
	lda #0
	sta face_dirty
	tax				; head: stat row 0
	lda #<face_gfx
	ldy #>face_gfx
	jsr face_draw
	ldx #2				; mouth
	lda #<(face_gfx + 4*FACE_ROWB)
	ldy #>(face_gfx + 4*FACE_ROWB)
	jsr face_draw
	ldy #1				; centre
	bne .eyes

.look
	lda vbi_count_l
	sec
	sbc face_due
	bmi .rts
	jsr rnd8
	asl
	rol
	rol
	and #3
	tay
	cpy #3
	bne .eyes
	ldy #1
; Y = 0 left, 1 centre, 2 right. Draw that eye row and roll the next wait.
.eyes
	sty face_t
	jsr rnd8
	lsr
	lsr
	lsr
	sta face_c			; rnd8 >> 3
	lsr
	adc face_c			; + rnd8 >> 4
	adc #FACE_LOOK_MIN
	adc vbi_count_l
	sta face_due
	lda face_t
	asl
	asl
	asl
	asl
	asl				; * FACE_ROWB
	clc
	adc #<FACE_EYES
	pha
	lda #>FACE_EYES
	adc #0
	tay
	pla
	ldx #1				; eye row
	; fall through

; X = stat row 0..2, A/Y = FACE_ROWB source bytes, cell by cell.
face_draw
	sta face_src
	sty face_src+1
	stx face_row
	lda #0
	sta face_c
-	lda face_c
	asl
	asl
	asl
	clc
	adc face_src
	sta hc_src+1
	lda face_src+1
	adc #0
	sta hc_src+2
	lda face_c
	clc
	adc #HUD_FACE_COL
	ldy face_row
	jsr hud_cell
	inc face_c
	lda face_c
	cmp #HUD_FACE_W
	bcc -
	rts

face_src	!word 0

a2_font		!binary "a2font.bin"		; ASCII 32..127, 8 bytes each (build_a2.py)
!source "a2face.asm"				; face_gfx (build_a2.py)
