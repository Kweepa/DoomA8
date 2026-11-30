; Spike 1: MOS IRQ path vs HAZEL, ACCCON X/E, SWR 4-7. Results printed as R1 (report.inc).
; Boot as !BOOT (*OPT 4,2). Runs with the MOS live.

!cpu 6502
!source "bbchw.inc"

*= $1100
RES	= $2000			; 32 result bytes
HZ_TEST	= $df00			; HAZEL scratch for the E-bit routine (saved/restored)

start
	ldx #31
	lda #$ee
-	sta RES,x
	dex
	bpl -

	lda $fffe
	sta RES+0
	lda $ffff
	sta RES+1
	lda ACCCON
	sta RES+15

; --- ACCCON X: shadow vs main at $3000 -------------------------
	sei
	lda ACCCON
	and #$7f
	sta acc_save
	and #$ff-ACC_X-ACC_E-ACC_Y
	sta ACCCON
	lda #$aa
	sta $3000			; main
	lda acc_save
	and #$7f-ACC_E-ACC_Y
	ora #ACC_X
	sta ACCCON
	lda #$55
	sta $3000			; shadow
	lda $3000
	sta RES+2
	lda acc_save
	and #$7f-ACC_X-ACC_E-ACC_Y
	sta ACCCON
	lda $3000
	sta RES+3
	lda acc_save
	sta ACCCON
	cli

; --- SWR 4-7: write/read $8000 and $BFFF ------------------------
	sei
	lda ROMSEL_CP
	sta romsel_save
	ldx #4
.swr
	stx ROMSEL_CP
	stx ROMSEL
	txa
	eor #$a5
	sta $8000
	lda #$5a
	sta $bfff
	lda $8000
	sta RES+4-4,x
	lda $bfff
	sta RES+8-4,x
	inx
	cpx #8
	bne .swr
	lda romsel_save
	sta ROMSEL_CP
	sta ROMSEL
	cli

; --- MOS IRQ path with HAZEL paged: 50 vsyncs ------------------
	sei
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
	lda #$82			; CA1 = vsync only
	sta SV_IER
	lda #0
	sta vs_count
	lda acc_save
	ora #ACC_Y
	sta ACCCON
	cli
	ldx #0
	ldy #0
	lda #12
	sta wait_hi
.wait
	lda vs_count
	cmp #50
	bcs .waited
	dex
	bne .wait
	dey
	bne .wait
	dec wait_hi
	bne .wait
.waited
	sei
	lda vs_count
	sta RES+12

; --- E bit: routine in HAZEL writes $3001 -----------------------
	ldx #15
-	lda HZ_TEST,x
	sta hz_save,x
	lda hz_code,x
	sta HZ_TEST,x
	dex
	bpl -
	lda acc_save
	and #$7f-ACC_X-ACC_E
	ora #ACC_Y
	sta ACCCON
	lda #$11
	sta $3001			; main
	lda acc_save
	and #$7f-ACC_E
	ora #ACC_Y+ACC_X
	sta ACCCON
	lda #$22
	sta $3001			; shadow
	lda acc_save
	and #$7f-ACC_X
	ora #ACC_Y+ACC_E
	sta ACCCON
	jsr HZ_TEST
	lda acc_save
	and #$7f-ACC_X-ACC_E
	ora #ACC_Y
	sta ACCCON
	lda $3001
	sta RES+13			; main ($11 = E steered the store to shadow)
	lda acc_save
	and #$7f-ACC_E
	ora #ACC_Y+ACC_X
	sta ACCCON
	lda $3001
	sta RES+14			; shadow ($C3 = E works from HAZEL)
	lda acc_save
	and #$7f-ACC_X-ACC_E
	ora #ACC_Y
	sta ACCCON
	ldx #15
-	lda hz_save,x
	sta HZ_TEST,x
	dex
	bpl -
	lda acc_save
	sta ACCCON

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
	cli

	lda #$5a
	sta RES+31			; marker: reached the end

; --- report ---------------------------------------------------
	jsr report
hang	jmp hang

vsync_irq
	lda SV_IFR
	and #$02
	beq +
	sta SV_IFR
	inc vs_count
+	lda $fc
	rti

hz_code
	lda #$c3
	sta $3001
	rts
	!fill 16-(*-hz_code), $ea

rep_name	!text "R1", 0
rep_n		!byte 32
!source "report.inc"
acc_save	!byte 0
romsel_save	!byte 0
sv_ier_save	!byte 0
uv_ier_save	!byte 0
irq_save	!word 0
vs_count	!byte 0
wait_hi		!byte 0
hz_save		!fill 16, 0
