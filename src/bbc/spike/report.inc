; report: print "<name>:" + hex(RES[0..n-1]) + " END" to screen and printer (VDU 2).
; In: rep_name (CR-terminated via !text ... 13 is NOT used; zero-terminated), RES, rep_n.
; MOS must be live with IRQs on (the printer buffer drains from IRQ).

report
	lda #5				; *FX5,1: parallel printer
	ldx #1
	ldy #0
	jsr OSBYTE
	lda #6				; *FX6,0: don't drop LF
	ldx #0
	ldy #0
	jsr OSBYTE
	lda #2
	jsr OSWRCH			; VDU 2
	ldx #0
-	lda rep_name,x
	beq +
	jsr OSWRCH
	inx
	bne -
+	lda #':'
	jsr OSWRCH
	ldx #0
-	lda RES,x
	jsr hex2
	lda #' '
	jsr OSWRCH
	inx
	cpx rep_n
	bne -
	ldx #0
-	lda rep_end,x
	beq +
	jsr OSASCI
	inx
	bne -
+	lda #3
	jmp OSWRCH			; VDU 3

hex2	pha
	lsr
	lsr
	lsr
	lsr
	jsr .nyb
	pla
	and #$0f
.nyb	cmp #10
	bcc +
	adc #6
+	adc #'0'
	jmp OSWRCH

rep_end	!text "END", 13, 0
