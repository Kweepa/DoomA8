; BBC boot (!BOOT, *OPT 4,2). Runs under the MOS, loads everything with OSFILE, then
; takes the machine and jumps to the game at $0E00.
;  - SWR images (DAT5-DAT7, GSW) and the HAZEL image (HZL) go through STAGE and are
;    copied into their banks. HZL waits in bank 7 at $A000 until after the last disk
;    access: DFS keeps its workspace in HAZEL $C000-$C3FF.
;  - GLO, GMN and EDATA load in place.
; Assembled by tools/build_bbc.py with -DPLATFORM=2 (mem.asm gives the low-RAM bytes).

!cpu 6502
!source "mem.asm"
!source "bbc/bbchw.asm"

BOOT_BASE	= $7500
STAGE		= $3000			; 16 KB, $3000-$6FFF
HZ_HOLD		= B7_SWAP_HZ		; bank 7: HAZEL image until takeover, then the MOS copy
START_LEVEL_BBC	= 1
DIFFICULTY_BBC	= 1

*= BOOT_BASE
boot
	jsr print_msg
	; Settings the menu edits live at $08FC-$08FF. Defaults, or the ones the game left in
	; SWR 7 at an episode end (B7_PERSIST).
	lda #SAMPLE_MS_PAL
	sta video_ms
	lda #START_LEVEL_BBC
	sta level_num
	lda #15
	sta effects_vol
	lda #0
	sta game_complete
	lda #DIFFICULTY_BBC
	sta difficulty
	lda #7
	sta ROMSEL_CP
	sta ROMSEL
	lda B7_PERSIST
	cmp #PST_MAGIC
	beq .warm
	lda #0				; cold start; a reboot leaves the page-1 input settings
	sta mouse_en
	sta joy_en
	beq .fresh
.warm
	lda B7_PERSIST+PST_COMPLETE
	sta game_complete
	lda B7_PERSIST+PST_DIFF
	sta difficulty
	lda B7_PERSIST+PST_VOL
	sta effects_vol
	lda #0
	sta B7_PERSIST
.fresh
	lda #SWR_CODE
	sta ROMSEL_CP
	sta ROMSEL
	ldx #0
.job
	stx job_i
	lda jobs+1,x			; name hi = 0 ends the list, $ff = run the menu
	beq .jobs_done
	cmp #$ff
	bne .jname
	jsr LOCODE_BASE			; MENU: returns with the MOS running again
	jsr print_msg			; the menu's MODE 7 reset cleared the screen
	jmp .next
.jname
	lda jobs+0,x
	sta osf_name
	lda jobs+1,x
	sta osf_name+1
	lda jobs+2,x
	sta osf_load
	lda jobs+3,x
	sta osf_load+1
	lda #$ff
	sta osf_load+2
	sta osf_load+3
	lda #0
	sta osf_exec			; 0: load at osf_load
	ldx #<osf_blk
	ldy #>osf_blk
	lda #$ff
	jsr OSFILE
	ldx job_i
	lda jobs+4,x			; SWR bank, 0 = loaded in place
	beq .next
	sta cp_bank
	lda jobs+5,x
	sta cp_dst_hi
	lda jobs+6,x
	sta cp_pages
	jsr stage_copy
.next
	lda #'.'
	jsr OSWRCH			; one progress dot per file, running on from the message
	lda job_i
	clc
	adc #8
	tax
	bne .job
.jobs_done

	; Take the machine. First record what bbcload.asm mos_enter needs to hand it
	; back: MOS hardware state, ZP $00-$EF and $0400-$0CFF (SWR 7), HAZEL by
	; exchanging it with the held game image (bank 7 then holds the MOS copy).
	sei
	lda ROMSEL_CP
	sta mhw+MHW_ROMSEL
	lda SV_IER
	sta mhw+MHW_SV_IER
	lda UV_IER
	sta mhw+MHW_UV_IER
	lda UV_ACR
	sta mhw+MHW_UV_ACR
	lda SV_DDRA
	sta mhw+MHW_SV_DDRA
	lda ACCCON
	sta mhw+MHW_ACCCON
	lda IRQ1V
	sta mhw+MHW_IRQ1V
	lda IRQ1V+1
	sta mhw+MHW_IRQ1V+1
	lda BRKV
	sta mhw+MHW_BRKV
	lda BRKV+1
	sta mhw+MHW_BRKV+1
	lda #$7f
	sta SV_IER
	sta UV_IER
	lda #ACC_Y
	sta ACCCON
	lda #7
	sta ROMSEL_CP
	sta ROMSEL
	ldx #15
-	lda mhw,x
	sta B7_MOS_HW,x
	dex
	bpl -
	ldx #0
-	lda $00,x
	sta B7_SWAP_ZP,x
	inx
	cpx #$f0
	bne -
	ldx #9				; $0400-$0CFF -> B7_SWAP_LO
	ldy #0
.lo	lda $0400,y
	sta B7_SWAP_LO,y
	iny
	bne .lo
	inc .lo+2
	inc .lo+5
	dex
	bne .lo
	ldx #>QS_RESTORE_LEN		; pristine LO span -> B7_PRISTINE
	ldy #0
.pr	lda QS_OVL,y
	sta B7_PRISTINE,y
	iny
	bne .pr
	inc .pr+2
	inc .pr+5
	dex
	bne .pr
	; Play block $3000-$35FF clean: boot staging (STAGE = $3000) left file data there, and
	; flags like splat_trk must start at 0 (the A8 gets zeroed RAM).
	lda #0
	tax
-	sta $3000,x
	sta $3100,x
	sta $3200,x
	sta $3300,x
	sta $3400,x
	sta $3500,x
	inx
	bne -
	; Low BSS clean for the game, except EDATA $0701-$084F.
	lda #0
	tax
-	sta $0400,x
	sta $0500,x
	sta $0600,x
	inx
	bne -
	ldx #ENEMY_DATA_LIMIT-$0800
-	sta $0800,x
	inx
	cpx #$f6
	bne -
	; HAZEL <-> held game image.
	ldy #0
	ldx #32
.hz	lda HZ_HOLD,y
	pha
.hz1	lda $c000,y
.hz2	sta HZ_HOLD,y
	pla
.hz3	sta $c000,y
	iny
	bne .hz
	inc .hz+2
	inc .hz1+2
	inc .hz2+2
	inc .hz3+2
	dex
	bne .hz
	lda #SWR_CODE
	sta ROMSEL_CP
	sta ROMSEL

	jmp LOCODE_BASE

; Copy cp_pages pages from STAGE to cp_bank:cp_dst_hi<<8. IRQs off while paged.
stage_copy
	lda #>STAGE
	sta .sc+2
	lda cp_dst_hi
	sta .sc+5
	php
	sei
	lda ROMSEL_CP
	pha
	lda cp_bank
	sta ROMSEL_CP
	sta ROMSEL
	ldx cp_pages
	ldy #0
.sc	lda $ff00,y
	sta $ff00,y
	iny
	bne .sc
	inc .sc+2
	inc .sc+5
	dex
	bne .sc
	pla
	sta ROMSEL_CP
	sta ROMSEL
	plp
	rts

; name, load address, SWR bank (0 = in place), bank dest hi, pages
!macro job .name, .load, .bank, .dsthi, .pages {
	!word .name, .load
	!byte .bank, .dsthi, .pages, 0
}
; MENU first so it shows after 23K, not 83K: it uses no SWR. MENU ($0E00-$6BFF) overlaps
; STAGE, so the SWR jobs must follow the run-menu entry.
jobs
	+job n_menu, LOCODE_BASE, 0, 0, 0
	!word $ff00, 0			; name hi = $ff: run the menu
	!byte 0, 0, 0, 0
	+job n_dat5, STAGE, 5, $80, 64
	+job n_dat6, STAGE, 6, $80, 64
	+job n_dat7, STAGE, 7, $80, >(B7_DATA_END-$8000)
	+job n_hzl, STAGE, 7, >HZ_HOLD, 32
	+job n_gsw, STAGE, SWR_CODE, $80, 64
	+job n_gmn, $3600, 0, 0, 0
	+job n_glo, LOCODE_BASE, 0, 0, 0
	+job n_edata, ENEMY_DATA_BASE, 0, 0, 0
	!word 0

n_dat5	!text "DAT5", 13
n_dat6	!text "DAT6", 13
n_dat7	!text "DAT7", 13
n_hzl	!text "HZL", 13
n_gsw	!text "GSW", 13
n_menu	!text "MENU", 13
n_gmn	!text "GMN", 13
n_glo	!text "GLO", 13
n_edata	!text "EDATA", 13
; "Init DOOM refresh daemon" then a dot per loaded file (no newline).
print_msg
	ldx #0
-	lda msg,x
	beq +
	jsr OSWRCH
	inx
	bne -
+	rts
msg	!text 13, 10, "Init DOOM refresh daemon", 0

osf_blk
osf_name	!word 0
osf_load	!word 0, 0
osf_exec	!word 0, 0
		!word 0, 0, 0, 0
job_i		!byte 0
cp_bank		!byte 0
cp_dst_hi	!byte 0
cp_pages	!byte 0
mhw		!fill 16, 0
boot_end
!if boot_end > $7c00 {
	!error "boot runs into the MODE 7 screen"
}
