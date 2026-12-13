; Level-end map card, Apple IIe (the BBC's: src/bbc/bbcmapov.asm). Auxiliary side. Runs from next_level
; after the stats card, before the level counter moves: level_num is the level just finished.
;   1  map + splats for the levels before it, "<level> / finished", one second
;   2  the new splat lands (explosion), fire
;   3  map + all splats, "Entering / <next level>", the "you are here" arrow + text blinking, fire
; Each picture is built row by row into ov_row (map stream, then the sprites that cover the line) and
; written to the hidden hi-res page, which is then shown: the arrow blinks by flipping pages. The map
; art, sprites and names are tools/a2_genmap.py's, in auxiliary RAM at MAP_A and MAP_B. Aux code reads
; its own memory and writes the main screen with RAMWRT off. Captions are main's bbc_stat_glyph.
!zone a2auxmap

!source "a2map.asm"

ov_row		!fill 40
ov_a40		!byte 0, 40, 80
ov_page		!byte 0			; hi byte of the page being built: $20 or $40
ov_y		!byte 0			; line
ov_q		!byte 0
ov_n		!byte 0
ov_c		!byte 0
ov_ns		!byte 0			; splats drawn: nodes 0 .. ov_ns-1
ov_arrow	!byte 0			; $ff none, else the node
ov_cur		!byte 0			; page shown while blinking
ov_i		!byte 0
ov_t		!byte 0
ov_s_fin	!text "finished",0
ov_s_ent	!text "Entering",0

bbc_map_card
	lda level_num
	cmp #MAP_NLEVELS		; E1M8: no card (and no stats card)
	bcc +
	rts
+	jsr st_release
	lda #$ff
	sta ov_arrow
	ldx level_num
	dex
	stx ov_ns			; splats for the levels before this one
	lda #$40			; picture 1 on page 2
	jsr ov_page_set
	jsr ov_scene
	jsr ov_cap1
	ldx #1
	jsr ov_show
	jsr st_pause
	lda #$20			; the new splat, on page 1
	jsr ov_page_set
	inc ov_ns
	jsr ov_scene
	jsr ov_cap1
	ldx #0
	jsr ov_show
	lda #SOUND_RXPLOD
	jsr st_play
	jsr ov_wait
	lda #SOUND_SGCOCK
	jsr st_play
	lda level_num			; Entering: with the arrow on page 2, without it on page 1
	sta ov_arrow
	lda #$40
	jsr ov_page_set
	jsr ov_scene
	jsr ov_cap2
	ldx #1
	jsr ov_show
	lda #$ff
	sta ov_arrow
	lda #$20
	jsr ov_page_set
	jsr ov_scene
	jsr ov_cap2
	lda #1
	sta ov_cur
.blink
	ldx #20
.tick
	txa
	pha
	jsr st_wait_frame
	pla
	tax
	lda in_fire
	bne .go
	dex
	bne .tick
	lda ov_cur
	eor #1
	sta ov_cur
	tax
	jsr ov_show
	jmp .blink
.go
	lda #0
	sta in_fire
	sta sgl_bh
	lda #SOUND_SGCOCK
	jsr st_play
	jmp a2_card_end

; A = hi byte of the page to build; captions go to the same page.
ov_page_set
	sta ov_page
	sec
	sbc #$20
	sta sgl_bh
	rts

; X = 0 / 1: show that page.
ov_show
	sta $c054,x
	rts

; Wait for a fire press.
ov_wait
	jsr st_wait_frame
	lda in_fire
	beq ov_wait
	lda #0
	sta in_fire
	rts

; Captions: the finished level, then "finished"; "Entering", then the next level.
ov_cap1
	lda #2				; white name, orange text
	sta sgl_c
	ldx level_num
	dex
	lda #0
	jsr ov_name
	lda #3
	sta sgl_c
	lda #2
	ldx #6
	jsr st_at
	lda #<ov_s_fin
	ldx #>ov_s_fin
	jmp st_text

ov_cap2
	lda #3
	sta sgl_c
	lda #0
	ldx #6
	jsr st_at
	lda #<ov_s_ent
	ldx #>ov_s_ent
	jsr st_text
	lda #2
	sta sgl_c
	ldx level_num
	lda #2
	; fall through

; X = node, A = row: the level's name centred in the 20 columns.
ov_name
	pha
	lda MAP_NAME_LO,x
	sta src_ptr
	lda MAP_NAME_HI,x
	sta src_ptr+1
	ldy #0
.len
	lda (src_ptr),y
	beq +
	iny
	bne .len
+	sty ov_t
	lda #ST_W
	sec
	sbc ov_t
	lsr
	tax
	pla
	jsr st_at
	lda src_ptr
	ldx src_ptr+1
	jmp st_text

; One picture on the page ov_page names: all 192 lines.
ov_scene
	lda #<MAP_A
	sta src_ptr
	lda #>MAP_A
	sta src_ptr+1
	lda #0
	sta ov_y
.line
	ldx #39
	lda #0
-	sta ov_row,x
	dex
	bpl -
	lda ov_y
	cmp #MAP_Y0
	bcc +
	jsr ov_decode
+	jsr ov_sprites
	jsr ov_put
	inc ov_y
	lda ov_y
	cmp #192
	bne .line
	rts

; src_ptr -> the next byte of the map stream. Keeps X.
ov_next
	ldy #0
	lda (src_ptr),y
	inc src_ptr
	bne +
	inc src_ptr+1
+	rts

ov_decode
	jsr ov_next
	cmp #$ff			; the first part ends: on from MAP_B
	bne +
	lda #<MAP_B
	sta src_ptr
	lda #>MAP_B
	sta src_ptr+1
	jsr ov_next
+	sta ov_n
	ldx #0
.seg
	lda ov_n
	beq .rts
	dec ov_n
	jsr ov_next			; skip
	sta ov_c
	txa
	clc
	adc ov_c
	tax
	jsr ov_next			; count
	sta ov_c
.cp
	jsr ov_next
	sta ov_row,x
	inx
	dec ov_c
	bne .cp
	beq .seg
.rts
	rts

; The splats, the arrow and the "you are here" text that cover line ov_y, OR-ed into ov_row. dst_ptr walks
; the records. MAP_HERE is patched through dst_ptr: its address falls in main's low segment, so an absolute
; operand would be relocated by build_a2.
ov_sprites
	ldx #0
.next
	stx ov_i
	cpx ov_ns
	bcs .extra
	lda MAP_SPLAT_LO,x
	sta dst_ptr
	lda MAP_SPLAT_HI,x
	sta dst_ptr+1
.rec
	ldy #1				; the record: column, line, rows, bytes a row
	lda ov_y
	sec
	sbc (dst_ptr),y
	bcc .skip			; above it
	iny
	cmp (dst_ptr),y
	bcs .skip			; below it
	sta ov_c			; its row
	ldy #3
	lda (dst_ptr),y
	sta ov_t			; bytes a row
	lda #4				; the row's first byte: 4 + row * bytes
	ldx ov_c
	beq +
-	clc
	adc ov_t
	dex
	bne -
+	sta ov_c
	ldy #0
	lda (dst_ptr),y
	sta ov_n			; column
.orb
	ldy ov_c
	lda (dst_ptr),y
	inc ov_c
	ldx ov_n
	ora ov_row,x
	sta ov_row,x
	inc ov_n
	dec ov_t
	bne .orb
.skip
	ldx ov_i
	inx
	jmp .next
.done
	rts
.extra
	ldy ov_arrow			; past the splats: the arrow and the text, if any
	bmi .done
	lda MAP_ARROW_LO,y		; -> the text's column and line, then the arrow's record
	sta dst_ptr
	lda MAP_ARROW_HI,y
	sta dst_ptr+1
	txa
	sec
	sbc ov_ns
	beq .arrow
	cmp #1
	bne .done
	ldy #0
	lda (dst_ptr),y
	pha
	iny
	lda (dst_ptr),y
	tax				; .skip reloads X
	lda #<MAP_HERE
	sta dst_ptr
	lda #>MAP_HERE
	sta dst_ptr+1
	txa
	sta (dst_ptr),y
	dey
	pla
	sta (dst_ptr),y
.torec
	jmp .rec
.arrow
	lda dst_ptr
	clc
	adc #2
	sta dst_ptr
	bcc .torec
	inc dst_ptr+1
	bne .torec			; always

; ov_row -> line ov_y of the page ov_page names, in main memory.
ov_put
	lda ov_y
	and #7
	asl
	asl
	clc
	adc ov_page
	sta dst_ptr+1			; $2000 / $4000 + line in the block * $400
	lda ov_y
	lsr
	lsr
	lsr
	sta ov_q			; text row
	and #7
	lsr				; row in the block / 2, carry = its low bit
	pha
	lda #0
	ror
	sta dst_ptr			; * $80
	pla
	clc
	adc dst_ptr+1
	sta dst_ptr+1
	lda ov_q
	lsr
	lsr
	lsr
	tax				; third of the screen: + 40 each
	lda dst_ptr
	clc
	adc ov_a40,x
	sta dst_ptr
	sta $c004			; write main memory (the code keeps reading aux)
	ldy #39
-	lda ov_row,y
	sta (dst_ptr),y
	dey
	bpl -
	sta $c005
	rts
