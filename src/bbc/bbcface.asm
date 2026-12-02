; HUD face (BBC): VicDoom's status-bar face, 3 rows x HUD_FACE_W cells from HUD_FACE_COL
; on the stat rows (tools/gen_bbc_face.py). Written straight into both buffers, like
; hud_glyph. hud_flush leaves the cells alone: face_init puts $ff in HUD_SCR and hud_last
; there, and hud_invalidate only ever writes $ff, so they always compare equal.
; Look cadence from Wolf64 (id's faceframe): after a random wait, look left / centre /
; right with odds 1:2:1 (rnd8 >> 6, 3 -> centre). Wolf waits (rnd8*4 + 256) ms; here
; 13 + rnd8*3/16 vsyncs, 260-1200 ms. Counted in vsyncs, so frame rate does not change it.
; SWR bank 4 (paged for play); the buffers are only touched under ACC_DRAW.
!zone bbcface

FACE_ROWB	= HUD_FACE_W * 8
FACE_A		= BUF_A + HUD_STAT_ROW*ROWB + HUD_FACE_COL*8
FACE_EYES	= face_gfx + FACE_ROWB	; left, centre, right
FACE_LOOK_MIN	= 13			; vsyncs

face_dirty	!byte 0			; nonzero: redraw all three rows on the next tick
face_due	!byte 0			; vbi_count_l of the next look
face_t		!byte 0

face_row_lo	!for r, 0, 2 { !byte <(FACE_A + r*ROWB) }
face_row_hi	!for r, 0, 2 { !byte >(FACE_A + r*ROWB) }
face_eye_lo	!for e, 0, 2 { !byte <(FACE_EYES + e*FACE_ROWB) }
face_eye_hi	!for e, 0, 2 { !byte >(FACE_EYES + e*FACE_ROWB) }

; init_hud: claim the cells from hud_flush; draw on the next face_tick (buffers may
; still be cleared or showing a card before play resumes).
face_init
	lda #$ff
	ldx #HUD_FACE_W-1
-	sta HUD_SCR + HUD_OFF_SHELL + HUD_FACE_COL,x
	sta HUD_SCR + HUD_OFF_SHELLS + HUD_FACE_COL,x
	sta HUD_SCR + HUD_OFF_RKT + HUD_FACE_COL,x
	sta hud_last + HUD_OFF_SHELL + HUD_FACE_COL,x
	sta hud_last + HUD_OFF_SHELLS + HUD_FACE_COL,x
	sta hud_last + HUD_OFF_RKT + HUD_FACE_COL,x
	dex
	bpl -
	sta face_dirty
	rts

; Once per game frame.
face_tick
	lda face_dirty
	beq .look
	lda #0
	sta face_dirty
	ldx #0
	lda #<face_gfx
	ldy #>face_gfx
	jsr .row
	ldx #2
	lda #<(face_gfx + 4*FACE_ROWB)
	ldy #>(face_gfx + 4*FACE_ROWB)
	jsr .row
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
	jsr rnd8
	lsr
	lsr
	lsr
	sta face_t			; rnd8 >> 3
	lsr
	adc face_t			; + rnd8 >> 4
	adc #FACE_LOOK_MIN
	adc vbi_count_l
	sta face_due
	ldx #1
	lda face_eye_lo,y
	pha
	lda face_eye_hi,y
	tay
	pla
	; fall through

; X = face row 0..2, A/Y = 32 source bytes. Writes the row into both buffers.
.row
	sta .src+1
	sty .src+2
	lda face_row_lo,x
	sta .da+1
	clc
	adc #<(BUF_B-BUF_A)
	sta .db+1
	lda face_row_hi,x
	sta .da+2
	adc #>(BUF_B-BUF_A)
	sta .db+2
	lda #ACC_DRAW
	sta ACCCON
	ldy #FACE_ROWB-1
.cp
.src	lda $ffff,y
.da	sta $ffff,y
.db	sta $ffff,y
	dey
	bpl .cp
	lda #ACC_PLAY
	sta ACCCON
.rts	rts

!source "bbc_face.asm"			; face_gfx (tools/gen_bbc_face.py)
