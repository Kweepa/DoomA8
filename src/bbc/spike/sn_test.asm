; SN76489 test: tone 0 at 440 Hz (N = 284), full volume for 0.5 s, then silent, repeating every 2 s.
; Uses the same write sequence as src/bbc/bbcmusic.asm sn_write. Interrupts off, vsync polled.
; Build: python tools/build_sn_test.py -> build/bbc/sn_test.ssd (boot option 2: *RUN !BOOT).
!cpu 6502
!source "bbchw.inc"

SV_ORA_NH	= $fe4f
OSWRCH		= $ffee

N440		= 284			; 125000 / 440
ON_FRAMES	= 25			; 0.5 s at 50 Hz
PERIOD_FRAMES	= 100			; 2 s

*= $1100
start
	ldx #0
-	lda msg,x
	beq +
	jsr OSWRCH
	inx
	bne -
+
	sei
	lda #$7f
	sta SV_IER			; no interrupts: MOS keyboard scan would also use port A
	sta SV_IFR
	sta SV_DDRA
	lda #$03
	sta SV_ORB			; keyboard auto-scan off
	jsr silence
loop
	lda #$80 | (N440 & 15)		; tone 0, low 4 bits
	jsr sn_write
	lda #N440 >> 4			; high 6 bits
	jsr sn_write
	lda #$90			; attenuation 0 = full volume
	jsr sn_write
	ldx #ON_FRAMES
	jsr wait_frames
	jsr silence
	ldx #PERIOD_FRAMES - ON_FRAMES
	jsr wait_frames
	jmp loop

silence
	lda #$9f
	jsr sn_write
	lda #$bf
	jsr sn_write
	lda #$df
	jsr sn_write
	lda #$ff
	jmp sn_write

; X frames (vsync CA1 polled)
wait_frames
-	lda SV_IFR
	and #$02
	beq -
	sta SV_IFR
	dex
	bne -
	rts

sn_write
	pha
	lda #$ff
	sta SV_DDRA
	pla
	sta SV_ORA_NH
	lda #$00
	sta SV_ORB
	nop
	nop
	nop
	nop
	nop
	nop
	lda #$08
	sta SV_ORB
	lda #$7f
	sta SV_DDRA
	rts

msg	!text 22, 7, "SN76489 test: 440 Hz, 0.5 s every 2 s", 13, 10, 0
