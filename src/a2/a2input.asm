; Apple IIe time base, keyboard and joystick, in place of the BBC's vsync IRQ. Main memory.
; There is no interrupt: tick_poll watches RDVBL and is called from the clear, the line
; drawer and the page-flip wait. Each vertical blank it sees counts one tick (17 ms,
; NTSC) and samples the keys into the shared hold-ms accumulators (input_core.asm).
; A blank that passes between two calls is lost.
!zone a2input

KBD		= $c000			; bit 7 = new press, 6-0 = last key
AKD		= $c010			; read: bit 7 = any key down; clears the new-press bit
RDVBL		= $c019			; bit 7 clear during vertical blank
PB_OPEN		= $c061			; Open-Apple
PB_CLOSED	= $c062			; Closed-Apple
PDL0		= $c064			; bit 7 set while the paddle timer runs
PDL1		= $c065
PTRIG		= $c070			; starts both timers; a timer lasts about 11 cycles a count
JOY_TRIES	= 32
JOY_TICKS	= 4			; read the stick every 4th tick (about 2 ms a read)

A2K_LEFT	= $08
A2K_DOWN	= $0a
A2K_UP		= $0b
A2K_RIGHT	= $15

m_snap		!byte 0			; read_input mouse fields (no mouse: mouse_en = 0)
m_snap_h	!byte 0
m_base		!byte 0
m_base_h	!byte 0
m_end		!byte 0
m_end_h		!byte 0

vbl_seen	!byte 0			; RDVBL bit 7 at the last call
a2_key		!byte 0
a2_dirs		!byte 0			; this tick: bit 0 fwd, back, strafe L, R, turn L, turn R
joy_bits	!byte 0			; a2_dirs from the stick at the last read
joy_armed	!byte 0			; 1 = the stick has been seen centred
joy_tries	!byte 0			; reads left before giving up on a stick never centred
joy_x		!byte 0
joy_y		!byte 0

; Preserves A, X, Y and C. Clobbers N, Z.
tick_poll
	pha
	lda RDVBL
	eor vbl_seen
	bmi .edge
	pla
	rts
.edge
	eor vbl_seen			; back to RDVBL as read
	and #$80
	sta vbl_seen
	bmi .done			; left the blank
	php				; irq_add_ms moves C
	inc vbi_count_l
	bne +
	inc vbi_count_h
+	txa
	pha
	tya
	pha
	jsr a2_input
	pla
	tay
	pla
	tax
	plp
.done
	pla
	rts

; Directions come from the stick and the one held key together, each counted once.
; With Closed-Apple the turn directions strafe, as the strafe keys Z / X do.
a2_input
	lda vbi_count_l
	and #JOY_TICKS-1
	bne +
	lda joy_armed
	ora joy_tries
	beq +				; no stick: stop paying for the read
	jsr a2_joy
+	lda joy_bits
	sta a2_dirs
	jsr a2_keys
	lda PB_CLOSED
	bpl +
	lda a2_dirs
	and #$30
	lsr
	lsr
	sta joy_x
	lda a2_dirs
	and #$0f
	ora joy_x
	sta a2_dirs
+	ldy #0				; offset from in_fwd
.apply
	lsr a2_dirs
	bcc +
	jsr irq_add_ms			; keeps Y
+	iny
	iny
	cpy #12
	bne .apply
	rts

; Both axes at once: sample the timers after about 64 counts (still low = left / up)
; and after about 192 (still running = right / down). With no joystick the timers
; never expire in time, so the stick is never seen centred and stays ignored, and after
; JOY_TRIES reads (about 2 s) is no longer read.
a2_joy
	lda joy_tries
	beq +
	dec joy_tries
+
	sta PTRIG
	ldx #140			; about 700 cycles
-	dex
	bne -
	lda PDL0
	sta joy_x
	lda PDL1
	sta joy_y
	ldy #2				; about 1400 more
--	ldx #139
-	dex
	bne -
	dey
	bne --
	lda #0
	ldx PDL1			; back
	bpl +
	ora #$02
+	ldx joy_y			; fwd
	bmi +
	ora #$01
+	ldx PDL0			; right
	bpl +
	ora #$20
+	ldx joy_x			; left
	bmi +
	ora #$10
+	tax
	bne +
	lda #1				; centred
	sta joy_armed
	txa
+	ldx joy_armed
	bne +
	txa
+	sta joy_bits
	rts

; The keyboard shows one held key. Open-Apple (or space) fires.
a2_keys
	lda PB_OPEN
	bpl +
	lda #1
	sta in_fire
+	ldx KBD				; a tap shorter than a tick still counts once
	lda AKD
	bmi .down
	txa
	bmi .down
	lda #0
	sta wpn1_held
	rts
.down
	lda KBD
	and #$7f
	cmp #'a'
	bcc +
	and #$df			; upper case
+	sta a2_key
	cmp #'1'
	bne .not1
	lda wpn1_held			; key 1 toggles once per press
	bne .w1rts
	lda #1
	sta wpn1_held
	sta in_wpn_1
.w1rts
	rts
.not1
	ldx #0
	stx wpn1_held
	cmp #' '
	bne +
	lda #1
	sta in_fire
	rts
+	cmp #'2'
	bcc .move
	cmp #'5'+1
	bcs .move
	tax
	lda #1
	cpx #'2'
	bne +
	sta in_wpn_pist
	rts
+	sta in_wpn_shot - '3', x	; 3, 4, 5: shotgun, chaingun, rocket
	rts
.move
	ldx #A2_NKEY-1
-	cmp a2_move_key,x
	beq .hit
	dex
	bpl -
	rts
.hit
	lda a2_dirs
	ora a2_move_bit,x
	sta a2_dirs
	rts

a2_move_key	!byte A2K_UP, A2K_DOWN, 'Z', 'X', A2K_LEFT, A2K_RIGHT
a2_move_bit	!byte $01, $02, $04, $08, $10, $20
A2_NKEY		= * - a2_move_bit

init_irq
	lda #0
	sta turn_acc_l
	sta turn_acc_h
	sta wish_dx
	sta wish_dxh
	sta wish_dz
	sta wish_dzh
	sta sfx_q_len
	sta in_qsave
	sta in_qload
	sta spd_trip
	sta qk_held
	sta joy_bits
	sta joy_armed
	lda #JOY_TRIES
	sta joy_tries
	lda #0
	sta wpn1_held
	sta in_fire
	sta in_wpn_pist
	ldx #3
-	sta in_wpn_1,x
	dex
	bpl -
	ldx #11
-	sta in_fwd,x
	dex
	bpl -
	sta vbi_count_l
	sta vbi_count_h
	sta vbi_last_l
	sta vbi_last_h
	sta mouse_en			; these two are in the stack page: not zeroed by the loader
	sta joy_en
	lda RDVBL
	and #$80
	sta vbl_seen
	lda #SAMPLE_MS_NTSC
	sta video_ms
	sta sample_ms
	sta sample_ms_chk
	bit AKD				; drop a key left over from the boot
	rts
