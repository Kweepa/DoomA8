; Apple IIe boot loader: track 0 sectors 0 and 1. Loads the chunk list below from track 1 on
; into main memory, auxiliary memory and the language card, then enters the game.
; Sectors are read with the Disk II boot ROM's own routine ($Cn5C: track $41, sector
; $3D, buffer ($26); it ends with jmp $0801 once $3D reaches the byte at $0800).
; The code runs at $0400 (the unused text page): the ROM keeps its buffers at
; $0300-$03FF, and the last chunk overwrites $0800. Assembled by tools/build_a2.py, which writes boot_cfg.asm (START
; and the chunk_list macro) first.
!cpu 6502

SLOT_SAVE	= $2b			; ROM: slot * 16
BUF		= $26			; ROM: buffer pointer
SECTOR		= $3d			; ROM: sector wanted
TRACK		= $41			; ROM: track expected in the address field
src		= $06
dst		= $08
halftrack	= $0a
index		= $0b			; position in the sector order
page		= $0c			; next staged page 0..16
chunk		= $0d			; offset into the chunk list
count		= $0e
STAGE		= $40			; one track, main $4000-$4FFF (hi-res page 2, not shown)
LOADER		= $0400

!source "boot_cfg.asm"

*= $0800
	!byte 2				; sectors the ROM loads

	ldx #0				; move to $0400
-	lda $0800,x
	sta LOADER,x
	lda $0900,x
	sta LOADER+$100,x
	inx
	bne -
	jmp main

!pseudopc LOADER + (* - $0800) {
main
	sei
	cld
	ldx #$ff
	txs
	sta $c000			; 80STORE off
	sta $c002			; RAMRD main
	sta $c004			; RAMWRT main
	sta $c008			; main zero page
	lda #$4c			; jmp rom_return at $0801, where the ROM comes back
	sta $0801
	lda #<rom_return
	sta $0802
	lda #>rom_return
	sta $0803

	lda #$20			; blank both hi-res pages and show page 1
	sta dst+1
	lda #0
	sta dst
	tay
-	sta (dst),y
	iny
	bne -
	inc dst+1
	ldx dst+1
	cpx #$60
	bne -
	sta $c050
	sta $c052
	sta $c054
	sta $c057

	lda $c08b			; language card: read and write, bank 1
	lda $c08b
	lda #$d0			; zero the shared variables $D000-$DEFF
	sta dst+1
	lda #0
	tay
-	sta (dst),y
	iny
	bne -
	inc dst+1
	ldx dst+1
	cpx #$df
	bne -

	lda #0
	sta halftrack
	sta chunk
	sta TRACK
	lda #16
	sta page			; nothing staged

next_chunk
	ldx chunk
	lda chunks,x			; bank: 0 main, 1 aux, 2 card, 3 aux card; $ff end
	bmi done
	lda chunks+1,x
	sta dst+1
	lda chunks+2,x
	sta count
	lda #0
	sta dst
next_page
	lda page
	cmp #16
	bcc +
	jsr read_track
+	lda page
	clc
	adc #STAGE
	sta src+1
	lda #0
	sta src
	ldx chunk
	lda chunks,x
	cmp #3
	beq aux_card
	cmp #1
	bne +
	sta $c005			; writes to auxiliary memory (reads stay main)
+	ldy #0
-	lda (src),y
	sta (dst),y
	iny
	bne -
	sta $c004
page_done
	inc page
	inc dst+1
	dec count
	bne next_page
	lda chunk
	clc
	adc #3
	sta chunk
	bne next_chunk

done
	ldx SLOT_SAVE
	lda $c088,x			; motor off
	lda #STAGE			; blank the staged track out of page 2
	sta dst+1
	lda #0
	sta dst
	tay
-	sta (dst),y
	iny
	bne -
	inc dst+1
	ldx dst+1
	cpx #STAGE+16
	bne -
	ldx #$02
	lda #0
-	sta $00,x
	inx
	cpx #$f0
	bne -
	jmp START

; The auxiliary language card needs ALTZP, which also moves zero page and the stack:
; copy with absolute addresses only.
aux_card
	lda src+1
	sta .from+2
	lda dst+1
	sta .to+2
	ldy #0
	sta $c009
.from	lda STAGE*256,y
.to	sta $d000,y
	iny
	bne .from
	sta $c008
	beq page_done

; Step to the next track and stage its 16 sectors, four apart so the ROM's decoding
; does not cost a revolution each.
read_track
	jsr step
	jsr step
	inc TRACK
	lda #0
	sta index
read_next
	ldx index
	lda order,x
	sta SECTOR
	clc
	adc #STAGE
	sta BUF+1
	lda #0
	sta BUF
	lda SECTOR
	clc
	adc #1
	sta $0800			; the ROM returns after this one sector
	ldx SLOT_SAVE
	txa
	lsr
	lsr
	lsr
	lsr
	ora #$c0
	sta rom_jmp+2
rom_jmp
	jmp $c05c
rom_return
	inc index
	lda index
	cmp #16
	bne read_next
	lda #0
	sta page
	rts

; One half track outward: next phase on, then the previous one off.
step
	inc halftrack
	lda halftrack
	and #3
	asl
	ora SLOT_SAVE
	tax
	lda $c081,x
	jsr delay
	lda halftrack
	sec
	sbc #1
	and #3
	asl
	ora SLOT_SAVE
	tax
	lda $c080,x
delay					; about 20 ms
	ldx #16
	ldy #0
-	dey
	bne -
	dex
	bne -
	rts

order		!byte 0,4,8,12, 1,5,9,13, 2,6,10,14, 3,7,11,15
chunks
	+chunk_list
	!byte $ff
}
!if * > $0a00 {
	!error "boot loader is more than two sectors"
}
