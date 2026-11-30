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

BOOT_BASE	= $7400
STAGE		= $3000			; 16 KB, $3000-$6FFF
HZ_HOLD		= $a000			; bank 7: HAZEL image until takeover
START_LEVEL_BBC	= 1
DIFFICULTY_BBC	= 1

*= BOOT_BASE
boot
	ldx #0
-	lda msg,x
	beq +
	jsr OSWRCH
	inx
	bne -
+
	ldx #0
.job
	stx job_i
	lda jobs+1,x			; name hi = 0 ends the list
	beq .jobs_done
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
	lda job_i
	clc
	adc #8
	tax
	bne .job
.jobs_done

	; Take the machine: no MOS interrupts from here, HAZEL paged for good.
	sei
	lda #$7f
	sta SV_IER
	sta UV_IER
	; Low BSS clean (MOS workspace until now), except EDATA $0701-$084F.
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
	lda #ACC_Y
	sta ACCCON
	lda #7
	sta ROMSEL_CP
	sta ROMSEL
	ldy #0
	ldx #32
.hz	lda HZ_HOLD,y
	sta $c000,y
	iny
	bne .hz
	inc .hz+2
	inc .hz+5
	dex
	bne .hz
	lda #SWR_CODE
	sta ROMSEL_CP
	sta ROMSEL

	lda #SAMPLE_MS_PAL
	sta video_ms
	lda #START_LEVEL_BBC
	sta level_num
	lda #15
	sta effects_vol
	lda #0
	sta game_complete
	sta mouse_en
	lda #DIFFICULTY_BBC
	sta difficulty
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
jobs
	+job n_dat5, STAGE, 5, $80, 64
	+job n_dat6, STAGE, 6, $80, 64
	+job n_dat7, STAGE, 7, $80, 32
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
n_gmn	!text "GMN", 13
n_glo	!text "GLO", 13
n_edata	!text "EDATA", 13
msg	!text 22, 7, "Init DOOM refresh daemon...", 13, 10, 0

osf_blk
osf_name	!word 0
osf_load	!word 0, 0
osf_exec	!word 0, 0
		!word 0, 0, 0, 0
job_i		!byte 0
cp_bank		!byte 0
cp_dst_hi	!byte 0
cp_pages	!byte 0
boot_end
!if boot_end > $7c00 {
	!error "boot runs into the MODE 7 screen"
}
