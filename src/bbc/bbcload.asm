; LoadPrg from sideways RAM (BBC). Boot copies the maps, the shared level prefix
; and the fused enemy banks into SWR 5-7 with a directory at the start of bank 5
; (tools/build_bbc.py). LoadPrg keeps the A8 contract: X/Y = 0-terminated name,
; load_dest = destination, C=0 ok / C=1 not found. Payloads carry no CBM header.
; Lives in LO: it pages the code bank out while it copies.
!zone bbcload

SWR_DIR		= $8000
SWR_DIR_N	= SWR_DIR+4
SWR_DIR_PB	= SWR_DIR+5		; shared level prefix: bank, addr, len
SWR_DIR_PA	= SWR_DIR+6
SWR_DIR_PL	= SWR_DIR+8
SWR_DIR_ENT	= SWR_DIR+16		; 16-byte entries
DIRE_NAME	= 0			; 8 bytes, 0-padded
DIRE_BANK	= 8
DIRE_FLAGS	= 9			; bit 0: copy the level prefix first
DIRE_ADDR	= 10
DIRE_LEN	= 12

cp_bank		!byte 0
cp_len		!word 0
cp_dst		!word 0			; running destination (load_dest is left as passed)
ld_ent		!fill 8, 0		; bank, flags, addr, len, pad of the match
ld_name		!fill 9, 0		; caller's name, copied out of the code bank

; A = bank. Keeps the MOS copy in step (MOS calls and IRQs read $F4).
page_bank
	sta ROMSEL_CP
	sta ROMSEL
	rts

LoadPrg
	stx .nm0+1
	sty .nm0+2
	jsr load_irq_off
	ldy #0				; names live in loader.asm (bank 4): copy before paging
.nm0	lda $ffff,y
	sta ld_name,y
	beq +
	iny
	cpy #8
	bne .nm0
	lda #0
	sta ld_name,y
+
	lda load_dest
	sta cp_dst
	lda load_dest+1
	sta cp_dst+1
	lda #SWR_DATA0
	jsr page_bank
	lda #<SWR_DIR_ENT
	sta .ent+1
	lda #>SWR_DIR_ENT
	sta .ent+2
	ldx SWR_DIR_N
	beq .fail
.next
	ldy #0
.cmp
	lda ld_name,y
.ent	cmp $ffff,y
	bne .skip
	cmp #0
	beq .found
	iny
	cpy #8
	bne .cmp
	beq .found
.skip
	clc
	lda .ent+1
	adc #16
	sta .ent+1
	bcc +
	inc .ent+2
+	dex
	bne .next
.fail
	lda #SWR_CODE
	jsr page_bank
	sec
	rts
.found
	lda .ent+1
	sta .eb+1
	lda .ent+2
	sta .eb+2
	ldy #DIRE_BANK
	ldx #0
.eb	lda $ffff,y
	sta ld_ent,x
	iny
	inx
	cpx #8
	bne .eb
	lda ld_ent+DIRE_FLAGS-DIRE_BANK
	and #1
	beq .body
	lda SWR_DIR_PB
	sta cp_bank
	lda SWR_DIR_PA
	sta .src+1
	lda SWR_DIR_PA+1
	sta .src+2
	lda SWR_DIR_PL
	sta cp_len
	lda SWR_DIR_PL+1
	sta cp_len+1
	jsr .copy
.body
	lda ld_ent
	sta cp_bank
	lda ld_ent+DIRE_ADDR-DIRE_BANK
	sta .src+1
	lda ld_ent+DIRE_ADDR-DIRE_BANK+1
	sta .src+2
	lda ld_ent+DIRE_LEN-DIRE_BANK
	sta cp_len
	lda ld_ent+DIRE_LEN-DIRE_BANK+1
	sta cp_len+1
	jsr .copy
	lda #SWR_CODE
	jsr page_bank
	clc
	rts

; Copy cp_len bytes from cp_bank:.src to cp_dst, advancing cp_dst.
; Leaves the directory bank paged.
.copy
	lda cp_dst
	sta .dst+1
	lda cp_dst+1
	sta .dst+2
	lda cp_bank
	jsr page_bank
	ldy #0
	ldx cp_len+1
	beq .tail
.page
.src	lda $ffff,y
.dst	sta $ffff,y
	iny
	bne .page
	inc .src+2
	inc .dst+2
	dex
	bne .page
.tail
	lda .src+1
	sta .s2+1
	lda .src+2
	sta .s2+2
	lda .dst+1
	sta .d2+1
	lda .dst+2
	sta .d2+2
	ldy #0
.tl	cpy cp_len
	beq .cdone
.s2	lda $ffff,y
.d2	sta $ffff,y
	iny
	bne .tl
.cdone
	clc
	lda cp_dst
	adc cp_len
	sta cp_dst
	lda cp_dst+1
	adc cp_len+1
	sta cp_dst+1
	lda #SWR_DATA0
	jmp page_bank

a8_bind_tabs					; tables are prebuilt in the HAZEL image
	lda effects_vol
	bne +
	lda #$0f
	sta effects_vol
+
	rts

bbc_boot_device
	lda #0
	rts

; Episode end: menu port is Phase 7.
a8_reboot_menu
	jmp load_fail_hang

; Quicksave: Phase 5.
bbc_qs_call
	sec
	rts
bbc_qs_restore_leaves
	rts
