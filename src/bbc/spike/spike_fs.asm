; Spike 2: MOS-call stash. Snapshot ZP $00-$EF, $0400-$0CFF and HAZEL into SWR 7, trash them
; with the game's IRQ installed, restore, then OSFILE-load DATA (2 KB) and verify it.
; Also reports how many bytes the load changed per region (vs the restored snapshot).
; Printed as R2 (report.inc).
;
; RES+0      $5A = DATA verified
; RES+1      vsyncs seen while trashed (expect 25)
; RES+2      bytes of ZP $00-$EF changed by the load
; RES+3      bytes of $0400-$0CFF changed
; RES+4..11  bytes changed per 1K page of HAZEL ($C000, $C400 ... $DC00), saturating at $FF
; RES+12     ZP/low/HAZEL restore compare errors (expect 0)
; RES+31     $5A end marker

!cpu 6502
!source "bbchw.inc"

*= $1100
RES	= $2000
LOADAT	= $3000
SNAP_HZ	= $8000			; SWR 7: HAZEL copy
SNAP_ZP	= $a000			; ZP $00-$EF
SNAP_LO	= $a100			; $0400-$0CFF (9 pages)
ptr	= $70			; scratch ZP (also in snapshot; restored)
ptr2	= $72

start
	ldx #31
	lda #$ee
-	sta RES,x
	dex
	bpl -
	lda ACCCON
	and #$7f
	sta acc_save
	lda ROMSEL_CP
	sta romsel_save

; --- snapshot ----------------------------------------------------
	sei
	lda #7
	sta ROMSEL_CP
	sta ROMSEL
	lda acc_save
	ora #ACC_Y
	sta ACCCON
	ldx #0
-	lda $00,x
	sta SNAP_ZP,x
	inx
	cpx #$f0
	bne -
	; low pages $04-$0C -> SNAP_LO, HAZEL $C0-$DF -> SNAP_HZ, using abs,x per page (SMC)
	lda #$04
	ldy #>SNAP_LO
	ldx #9
	jsr copy_pages
	lda #$c0
	ldy #>SNAP_HZ
	ldx #32
	jsr copy_pages

; --- install game-style IRQ and trash ---------------------------
	lda SV_IER
	ora #$80
	sta sv_ier_save
	lda UV_IER
	ora #$80
	sta uv_ier_save
	lda IRQ1V
	sta irq_save
	lda IRQ1V+1
	sta irq_save+1
	lda #<vsync_irq
	sta IRQ1V
	lda #>vsync_irq
	sta IRQ1V+1
	lda #$7f
	sta SV_IER
	sta UV_IER
	sta SV_IFR
	sta UV_IFR
	lda #$82
	sta SV_IER
	lda #$e5
	ldx #0
-	sta $00,x
	inx
	cpx #$f0
	bne -
	lda #$04
	ldx #9
	jsr fill_pages
	lda #$c0
	ldx #32
	jsr fill_pages
	lda #0
	sta vs_count
	cli
-	lda vs_count
	cmp #25
	bcc -
	sei
	lda vs_count
	sta vs_seen

; --- restore ------------------------------------------------------
	lda #7
	sta ROMSEL_CP
	sta ROMSEL
	ldx #0
-	lda SNAP_ZP,x
	sta $00,x
	inx
	cpx #$f0
	bne -
	lda #>SNAP_LO
	ldy #$04
	ldx #9
	jsr copy_pages
	lda #>SNAP_HZ
	ldy #$c0
	ldx #32
	jsr copy_pages
	lda #$7f
	sta SV_IER
	sta UV_IER
	lda irq_save
	sta IRQ1V
	lda irq_save+1
	sta IRQ1V+1
	lda sv_ier_save
	sta SV_IER
	lda uv_ier_save
	sta UV_IER
	lda romsel_save
	sta ROMSEL_CP
	sta ROMSEL
	lda acc_save
	sta ACCCON
	cli

; --- MOS call: OSFILE load DATA to LOADAT -------------------------
	ldx #<osf_blk
	ldy #>osf_blk
	lda #$ff
	jsr OSFILE

; --- verify + footprint (ZP scratch is clobbered from here) -------
	sei
	lda vs_seen
	sta RES+1
	ldx #0
	stx err
-	txa
	asl
	asl
	asl			; 8i
	sta tmp
	txa
	asl			; 2i ... pattern = 7i+3 = 8i - i + 3
	txa
	eor #$ff
	sec
	adc tmp			; 8i - i
	clc
	adc #3
	cmp LOADAT,x
	beq +
	inc err
+	cmp LOADAT+$700,x
	beq +
	inc err
+	inx
	bne -
	lda err
	bne +
	lda #$5a
	sta RES+0
+
	lda #7
	sta ROMSEL_CP
	sta ROMSEL
	lda acc_save
	ora #ACC_Y
	sta ACCCON
	; ZP diff (ptr/ptr2 area is ours: exclude $70-$73 by counting anyway; it's noted)
	ldx #0
	ldy #0
-	lda $00,x
	cmp SNAP_ZP,x
	beq +
	iny
+	inx
	cpx #$f0
	bne -
	sty RES+2
	lda #$04
	ldy #>SNAP_LO
	ldx #9
	jsr diff_pages
	sta RES+3
	ldx #0
-	stx tmp
	txa
	asl
	asl
	clc
	adc #$c0
	pha
	txa
	asl
	asl
	clc
	adc #>SNAP_HZ
	tay
	pla
	ldx #4
	jsr diff_pages
	ldx tmp
	sta RES+4,x
	inx
	cpx #8
	bne -
	lda #0
	sta RES+12
	lda romsel_save
	sta ROMSEL_CP
	sta ROMSEL
	lda acc_save
	sta ACCCON
	cli
	lda #$5a
	sta RES+31
	jsr report
hang	jmp hang

; copy X pages from A<<8 to Y<<8
copy_pages
	sta .cs+2
	sty .cd+2
	ldy #0
.cp	
.cs	lda $ff00,y
.cd	sta $ff00,y
	iny
	bne .cp
	inc .cs+2
	inc .cd+2
	dex
	bne .cp
	rts

; fill X pages from A<<8 with $E5
fill_pages
	sta .fd+2
	ldy #0
	lda #$e5
.fp
.fd	sta $ff00,y
	iny
	bne .fp
	inc .fd+2
	dex
	bne .fp
	rts

; count bytes differing between X pages at A<<8 and Y<<8; A = count (saturates $FF)
diff_pages
	sta .da+2
	sty .db+2
	lda #0
	sta cnt
	sta cnt+1
	ldy #0
.dl
.da	lda $ff00,y
.db	cmp $ff00,y
	beq +
	inc cnt
	bne +
	inc cnt+1
+	iny
	bne .dl
	inc .da+2
	inc .db+2
	dex
	bne .dl
	lda cnt+1
	beq +
	lda #$ff
	rts
+	lda cnt
	rts

vsync_irq
	lda SV_IFR
	and #$02
	beq +
	sta SV_IFR
	inc vs_count
+	lda $fc
	rti

fname		!text "DATA", 13
osf_blk
	!word fname
	!word LOADAT, $ffff
	!byte 0, 0, 0, 0		; exec byte 0 = 0: load at given address
	!word 0, 0, 0, 0
rep_name	!text "R2", 0
rep_n		!byte 32
acc_save	!byte 0
romsel_save	!byte 0
sv_ier_save	!byte 0
uv_ier_save	!byte 0
irq_save	!word 0
vs_count	!byte 0
vs_seen		!byte 0
err		!byte 0
tmp		!byte 0
cnt		!word 0
!source "report.inc"
