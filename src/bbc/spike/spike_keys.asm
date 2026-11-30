; Spike 4: direct keyboard matrix scan (MOS keyboard IRQ masked, auto-scan off), ADC, fire bits.
; Records each new key-down (internal key number, Shift/Ctrl ignored) until 10 are seen or
; ~8 s pass, then restores the MOS and prints R4.
; RES+0..9  key numbers in press order ($EE = none)
; RES+10    ADC ch0 high byte   RES+11 ADC ch1 high byte   RES+12 System VIA PB (fire = bits 4/5 low)
; RES+13    ADC conversions completed (expect 2)
; RES+31    $5A end marker

!cpu 6502
!source "bbchw.inc"
ADC_ST	= $fe18			; Master: uPD7002 at &FE18 (write = start ch, read = status)
ADC_HI	= $fe19

*= $1100
RES	= $2000

start
	ldx #31
	lda #$ee
-	sta RES,x
	dex
	bpl -
	sei
	lda SV_IER
	ora #$80
	sta sv_ier_save
	lda #$7f
	sta SV_IER		; MOS keyboard (CA2), 100 Hz clock (T1) etc. masked; poll vsync flag
	lda #$7f
	sta SV_DDRA		; PA0-6 out, PA7 in
	lda #$03
	sta SV_ORB		; latch bit 3 = 0: keyboard auto-scan off
	lda #0
	sta nkeys
	sta frames
	sta frames+1
	ldx #127
-	sta prev,x
	dex
	bpl -

.frame
	; wait for vsync flag (CA1) without interrupts
-	lda SV_IFR
	and #$02
	beq -
	sta SV_IFR
	inc frames
	bne +
	inc frames+1
+	lda frames+1
	cmp #2			; ~10 s at 50 Hz
	bcs .done
	ldx #2			; skip 0 (Shift) and 1 (Ctrl)
.scan
	stx SV_ORA_NH
	lda SV_ORA_NH
	and #$80
	cmp prev,x
	beq .next
	sta prev,x
	cmp #0
	beq .next		; release
	ldy nkeys
	txa
	sta RES,y
	iny
	sty nkeys
	cpy #10
	beq .done
.next	inx
	bpl .scan
	jmp .frame

.done
	; ADC: start ch0, wait EOC (status bit 7 clear), read; same for ch1
	ldx #0
.adc	txa
	sta ADC_ST
	ldy #0
	lda #20
	sta tmo
-	lda ADC_ST
	bpl .eoc
	dey
	bne -
	dec tmo
	bne -
	jmp .anext
.eoc	lda ADC_HI
	sta RES+10,x
	inc RES+13
.anext	inx
	cpx #2
	bne .adc
	lda RES+13
	cmp #$ee+2
	bne +
	lda #2
	sta RES+13		; was $EE: started from the fill value
+	lda SV_ORB
	sta RES+12

	lda #$0b
	sta SV_ORB		; auto-scan back on
	lda #$7f
	sta SV_IFR
	lda sv_ier_save
	sta SV_IER
	cli
	lda #$5a
	sta RES+31
	jsr report
hang	jmp hang

rep_name	!text "R4", 0
rep_n		!byte 32
sv_ier_save	!byte 0
nkeys		!byte 0
frames		!word 0
tmo		!byte 0
prev		!fill 128, 0
!source "report.inc"
