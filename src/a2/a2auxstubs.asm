; Hooks that run on the auxiliary side. All STUBS (src/a2/README.md).
!zone a2auxstubs

bbc_qs_call				; quicksave
	sec
	rts

bbc_qs_restore_leaves
	rts

; Cheat key reader and tables (cheats.asm is on this side)
bbc_cheat_key				; C=0: A = the next queued key; C=1: none
	ldx a2_keytail
	cpx a2_keyhead
	sec
	beq +
	txa
	and #A2_KEYQ_N-1
	tax
	lda a2_keyq,x
	inc a2_keytail
	clc
+	rts

; There is no interrupt: apply_cheats runs the queued keys through check_cheats.
a2_cheats
-	lda a2_keytail
	cmp a2_keyhead
	beq +
	jsr check_cheats
	lda #0
	sta cheat_kdown			; each queued key is a press of its own
	beq -
+	rts

; The messages are in auxiliary memory: src_ptr's string -> a2_msg.
a2_share_msg
	ldy #$ff
-	iny
	lda (src_ptr),y
	sta a2_msg,y
	bne -
	lda #<a2_msg
	sta src_ptr
	lda #>a2_msg
	sta src_ptr+1
	rts
BBC_KC_I	= 'I'
BBC_KC_D	= 'D'
bbc_cheat_kc		!text "DQDKFAMAP"
bbc_cheat_kc_dig	!text "123456789"

; --- level store ----------------------------------------------------------------
; LoadPrg: X/Y = 0-terminated name, load_dest = destination. C = 0 ok / 1 not found.
; The store at STORE_BASE: entry count, then 14-byte entries (8-byte 0-padded name,
; flags, 0, address, length), the shared level prefix's address and length first.
; Files at $D000 up are in the auxiliary language card (bank 1).
; Flag bit 0: copy the prefix in front (maps). Runs on the aux side, so the store
; reads directly and the heap (language card) writes directly.
STORE_PREFIX	= STORE_BASE		; address, length
STORE_COUNT	= STORE_BASE+4
STORE_ENT	= STORE_BASE+5

LoadPrg
	stx .name+1
	sty .name+2
	lda #<STORE_ENT
	sta src_ptr
	lda #>STORE_ENT
	sta src_ptr+1
	ldx STORE_COUNT
.next
	ldy #0
.cmp
.name	lda $ffff,y
	cmp (src_ptr),y
	bne .skip
	cmp #0
	beq .found
	iny
	cpy #8
	bne .cmp
	beq .found
.skip
	clc
	lda src_ptr
	adc #14
	sta src_ptr
	bcc +
	inc src_ptr+1
+	dex
	bne .next
	sec
	rts
.found
	lda load_dest
	sta .dst+1
	lda load_dest+1
	sta .dst+2
	ldy #8
	lda (src_ptr),y
	and #1
	beq +
	ldx #3
-	lda STORE_PREFIX,x
	sta .from,x
	dex
	bpl -
	jsr .copy
+	ldx #0
	ldy #10
-	lda (src_ptr),y
	sta .from,x
	iny
	inx
	cpx #4
	bne -
	jsr .copy
	clc
	rts

; .from = address, length. Appends at .dst.
.copy
	lda .from
	sta .src+1
	lda .from+1
	sta .src+2
.byte
	lda .from+2
	ora .from+3
	beq .done
	sta $c009			; the auxiliary language card holds the rest of the store;
.src	lda $ffff			; the switch also moves zero page and the stack, so
	sta $c008			; nothing but this load happens with it on
.dst	sta $ffff
	inc .src+1
	bne +
	inc .src+2
+	inc .dst+1
	bne +
	inc .dst+2
+	lda .from+2
	bne +
	dec .from+3
+	dec .from+2
	jmp .byte
.done
	rts
.from	!fill 4, 0
