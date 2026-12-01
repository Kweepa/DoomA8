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

; --- quicksave ---------------------------------------------------------------
; loader.asm qs_call (BBC branch): A = QSO_SAVE / VERIFY / RESTORE. Load QSAVE
; from SWR over the LO pure span, run it, then put the span back. C from the overlay.
qs_name_bbc	!text "QSAVE", 0

bbc_qs_call
	pha
	lda #<QS_OVL
	sta load_dest
	lda #>QS_OVL
	sta load_dest+1
	ldx #<qs_name_bbc
	ldy #>qs_name_bbc
	jsr LoadPrg				; SEI (load_irq_off); IRQs stay off
	pla
	bcs .qc_rts
	jsr QS_OVL
	php
	jsr bbc_qs_restore_leaves
	plp
.qc_rts
	rts

; Copy QS_RESTORE_LEN bytes of pristine LO back from SWR 7. IRQs must be off
; (the IRQ handler is above the span, but the copy pages bank 4 out).
bbc_qs_restore_leaves
	php
	sei
	lda #7
	jsr page_bank
	ldx #>QS_RESTORE_LEN
	lda #>B7_PRISTINE
	sta .rs+2
	lda #>QS_OVL
	sta .rd+2
	ldy #0
.rs	lda B7_PRISTINE & $ff00,y
.rd	sta QS_OVL & $ff00,y
	iny
	bne .rs
	inc .rs+2
	inc .rd+2
	dex
	bne .rs
	lda #SWR_CODE
	jsr page_bank
	plp
	rts
!if (QS_RESTORE_LEN & $ff) | (B7_PRISTINE & $ff) | (QS_OVL & $ff) {
	!error "quicksave restore copies whole pages"
}

; --- MOS calls -------------------------------------------------------------------
; The game owns ZP $00-$EF, $0400-$0CFF, HAZEL, IRQ1V and the VIAs. Boot left the
; MOS copies of the memory in SWR 7 (B7_SWAP_*) and its hardware state at
; B7_MOS_HW. mos_swap exchanges the two memory sets in place, so the same call
; enters and leaves. IRQs off throughout; no ZP used here.
mos_swap
	lda #7
	jsr page_bank
	ldx #0
-	lda $00,x
	ldy B7_SWAP_ZP,x
	sta B7_SWAP_ZP,x
	tya
	sta $00,x
	inx
	cpx #$f0
	bne -
	lda #$04
	ldx #>B7_SWAP_LO
	ldy #9
	jsr .xpages
	lda #$c0
	ldx #>B7_SWAP_HZ
	ldy #32
	jsr .xpages
	lda #SWR_CODE
	jmp page_bank
; Exchange Y pages at A<<8 with X<<8 (bank 7 paged).
.xpages
	sta .xa+2
	sta .xa2+2
	stx .xb+2
	stx .xb2+2
	sty .xn
.xp	ldx #0
.xa	lda $ff00,x
	pha
.xb	lda $ff00,x
.xa2	sta $ff00,x
	pla
.xb2	sta $ff00,x
	inx
	bne .xa
	inc .xa+2
	inc .xa2+2
	inc .xb+2
	inc .xb2+2
	dec .xn
	bne .xp
	rts
.xn	!byte 0

mos_rom	!byte 0				; MOS paged-ROM number at takeover

; Hand the machine back to the MOS (IRQs on on return).
mos_enter
	sei
	jsr mos_swap
	lda #7
	jsr page_bank
	lda #$7f
	sta SV_IER
	sta UV_IER
	lda B7_MOS_HW+MHW_IRQ1V
	sta IRQ1V
	lda B7_MOS_HW+MHW_IRQ1V+1
	sta IRQ1V+1
	lda B7_MOS_HW+MHW_UV_ACR
	sta UV_ACR
	lda B7_MOS_HW+MHW_SV_DDRA
	sta SV_DDRA
	lda B7_MOS_HW+MHW_SV_IER
	ora #$80
	sta SV_IER
	lda B7_MOS_HW+MHW_UV_IER
	ora #$80
	sta UV_IER
	lda B7_MOS_HW+MHW_ROMSEL
	sta mos_rom
	lda B7_MOS_HW+MHW_ACCCON
	and #$7f
	ora #ACC_D			; keep showing the (blanked) shadow screen
	sta ACCCON
	lda #$0b			; keyboard auto-scan on
	sta SV_ORB
	lda mos_rom
	jsr page_bank
	cli
	rts

; Take the machine back (IRQs off on return; the caller re-enables via a8_nmi_on).
mos_leave
	sei
	lda #$7f
	sta SV_IER
	sta UV_IER
	sta SV_IFR
	sta UV_IFR
	lda #ACC_PLAY
	sta ACCCON
	jsr mos_swap			; pages bank 4 on exit
	lda #<bbc_irq
	sta IRQ1V
	lda #>bbc_irq
	sta IRQ1V+1
	lda #$40
	sta UV_ACR
	lda #$7f
	sta SV_DDRA
	lda #$03			; keyboard auto-scan off
	sta SV_ORB
	rts

; --- quicksave slot over OSFILE ---------------------------------------------------
; A = OP_READ ($52) / OP_WRITE ($57), X/Y = slot buffer (QSO_BYTES). C=1 on any
; MOS error (no disc, read-only, not found): BRKV catches it and unwinds.
QSO_BYTES_BBC	= 640
qio_op		!byte 0
qio_sp		!byte 0
qio_name	!text "QSLOT", 13
qio_blk
qio_bname	!word qio_name
qio_load	!word 0, $ffff
qio_exec	!word 0, $ffff
qio_start	!word 0, $ffff
qio_end		!word 0, $ffff

bbc_qso_io
	sta qio_op
	stx qio_load
	stx qio_exec
	stx qio_start
	sty qio_load+1
	sty qio_exec+1
	sty qio_start+1
	clc
	txa
	adc #<QSO_BYTES_BBC
	sta qio_end
	tya
	adc #>QSO_BYTES_BBC
	sta qio_end+1
	jsr mos_enter
	lda BRKV
	sta qio_brkv
	lda BRKV+1
	sta qio_brkv+1
	lda #<qio_brk
	sta BRKV
	lda #>qio_brk
	sta BRKV+1
	tsx
	stx qio_sp
	ldx #<qio_blk
	ldy #>qio_blk
	lda qio_op
	cmp #$57
	beq .save
	lda #0
	sta qio_exec			; exec lo 0: load at qio_load
	lda #$ff
	jsr OSFILE
	jmp .ok
.save
	lda #0
	jsr OSFILE
.ok
	clc
.done
	php
	sei
	lda qio_brkv
	sta BRKV
	lda qio_brkv+1
	sta BRKV+1
	jsr mos_leave
	plp
	rts
qio_brk
	ldx qio_sp
	txs
	sec
	jmp .done
qio_brkv	!word 0

; --- level-end map (MAP1 / MAP2 over OSFILE) ----------------------------------
; Each file is 8 viewport character rows x 192 bytes (tools/bbc_genmap.py). The load goes
; to the quicksave stage (the LO pure span, 1536 B of it); bbc_map_blit copies the rows
; into both viewport buffers, then bbc_qs_restore_leaves puts the leaves back.
MAP_STAGE	= QS_OVL
map_nm		!text "MAP1", 13

; A = '1' / '2'. C=1 if the file is missing or the disc is not there.
bbc_map_io
	sta map_nm+3
	lda #<map_nm
	sta qio_bname
	lda #>map_nm
	sta qio_bname+1
	lda #$52
	ldx #<MAP_STAGE
	ldy #>MAP_STAGE
	jsr bbc_qso_io
	php
	lda #<qio_name
	sta qio_bname
	lda #>qio_name
	sta qio_bname+1
	plp
	rts

; A = first viewport character row (0 / 8): the staged 8 rows -> buffers A and B.
bbc_map_blit
	sta mb_row0
	lda #ACC_DRAW
	sta ACCCON
	ldx #7
.mb_r
	lda mb_sl,x
	sta src_ptr
	lda mb_sh,x
	sta src_ptr+1
	txa
	clc
	adc mb_row0
	sta mb_y
	tay
	lda vpa_lo,y
	sta init_ptr
	lda vpa_hi,y
	sta init_ptr+1
	jsr .mb_copy
	ldy mb_y
	lda vpb_lo,y
	sta init_ptr
	lda vpb_hi,y
	sta init_ptr+1
	jsr .mb_copy
	dex
	bpl .mb_r
	lda #ACC_PLAY
	sta ACCCON
	rts
.mb_copy
	ldy #191
-	lda (src_ptr),y
	sta (init_ptr),y
	dey
	cpy #$ff
	bne -
	rts
mb_row0	!byte 0
mb_y	!byte 0
mb_sl	!for r, 0, 7 { !byte <(MAP_STAGE + r*192) }
mb_sh	!for r, 0, 7 { !byte >(MAP_STAGE + r*192) }

; --- episode end ---------------------------------------------------------------
; loader.asm episode_done -> REBOOT_STUB -> reboot_game -> here. The A8 reloads
; MENU then GAME from disk; the BBC gives the machine back to the MOS and runs
; !BOOT again, which reloads everything (and the menu, once ported). Settings the
; menu needs ride in SWR 7 (B7_PERSIST), which the reload leaves alone.
rb_cmd	!text "RUN !BOOT", 13

a8_reboot_menu
	sei
	lda #7
	jsr page_bank
	lda game_complete
	sta B7_PERSIST+PST_COMPLETE
	lda difficulty
	sta B7_PERSIST+PST_DIFF
	lda effects_vol
	sta B7_PERSIST+PST_VOL
	lda mouse_en
	sta B7_PERSIST+PST_MOUSE
	lda #PST_MAGIC
	sta B7_PERSIST
	lda #SWR_CODE
	jsr page_bank
	jsr bbc_silence_all
	jsr mos_enter
	lda #<rb_fail
	sta BRKV
	lda #>rb_fail
	sta BRKV+1
	ldx #<rb_cmd
	ldy #>rb_cmd
	jsr OSCLI				; does not return
rb_fail
	sei
	jsr bbc_fail_colour
-	jmp -

bbc_silence_all
	jmp bbc_sfx_silence
