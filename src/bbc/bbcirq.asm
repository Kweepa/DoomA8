; IRQ (vsync + User VIA T1 split chain), the BBC counterpart of a8irq.asm's VBI/DLIs.
; Lives in LO. The MOS entry saves only A (in $FC). The handler saves X/Y and
; ACCCON, and clears ACCCON X so play state in main $3000-$35FF is reachable when
; a leaf was drawing.
!zone bbcirq

BBC_COL_HURT	= BBC_RED		; A8 COL_HURT_A8 $48
BBC_COL_SUIT	= BBC_GREEN		; A8 COL_SUIT_A8 $c4

; Split timing (spike_split.asm, src/bbc/README.md). Lines from the first
; displayed line; each split sits in an all-zero row (HUD 2, 6, seam 8).
LINE_US		= 64
VS_TO_DISP	= 64			; (R4+1-R7)*8
VS_LAT		= 3*LINE_US		; BeebEm-measured vsync offset
T_BAND1		= 2*8+3
T_BAND2		= 6*8+3
T_SEAM		= 8*8+3
D0		= (VS_TO_DISP+T_BAND1)*LINE_US-VS_LAT
D1		= (T_BAND2-T_BAND1)*LINE_US-2	; free-run period is latch+2
D2		= (T_SEAM-T_BAND2)*LINE_US-2

m_snap		!byte 0				; read_input copy of mouse_turn
m_snap_h	!byte 0
m_base		!byte 0				; mouse_turn already consumed
m_base_h	!byte 0
m_end		!byte 0				; mouse_turn as read this frame
m_end_h		!byte 0
vbi_count_l	!byte 0
vbi_count_h	!byte 0
vbi_last_l	!byte 0
vbi_last_h	!byte 0
irq_acc		!byte 0
irq_hop		!byte 0
pal_view	!fill 16, 0			; MODE 5 palette, rebuilt each vsync

; --- palettes (index<<4 | colour EOR 7) -----------------------------------
!macro pe .i, .c { !byte (.i<<4) | (.c XOR 7) }
pal_hud0
	!for i, 0, 7 { +pe i, BBC_BLACK }
	!for i, 8, 15 { +pe i, HUD_INK0 }
pal_band1
	!for i, 8, 15 { +pe i, HUD_INK1 }
pal_band2
	!for i, 8, 15 { +pe i, HUD_INK2 }
; MODE 5 index -> logical colour: bit 3 = hi, bit 1 = lo.
pal_lc		!for i, 0, 15 { !byte ((i >> 2) & 2) | ((i >> 1) & 1) }

init_irq
	lda #0
	sta irq_phase
	sta frame_flag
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
	ldx #11
-
	sta in_fwd,x
	dex
	bpl -
	lda #SAMPLE_MS_PAL			; always 50 Hz
	sta video_ms
	sta sample_ms
	sta sample_ms_chk
	lda #0
	sta vbi_count_l
	sta vbi_count_h
	sta vbi_last_l
	sta vbi_last_h
	sta pub_ff
	sta mouse_turn
	sta mouse_turn_h
	sta m_base
	sta m_base_h
	sta mouse_rem
	sta mouse_v
	sta mouse_f
	sta irq_hop
	lda #$7f
	sta SV_IER				; all System VIA sources off (MOS clock, keyboard)
	sta UV_IER
	sta SV_IFR
	sta UV_IFR
	lda #$40
	sta UV_ACR				; T1 free-run, PB7 off
	lda #<bbc_irq
	sta IRQ1V
	lda #>bbc_irq
	sta IRQ1V+1
	rts

; VBI on (A8: NMIEN $40) and CLI.
a8_nmi_on
	lda #$82
	sta SV_IER				; vsync (CA1)
	cli
	rts

; A8 masks NMI for transfers because SEI does not; on the BBC SEI already does.
bbc_nmi_off
	rts

bbc_irq
	txa
	pha
	tya
	pha
	lda ACCCON
	and #$7f				; never write IRR back
	sta irq_acc
	lda #ACC_PLAY
	sta ACCCON
	lda SV_IFR
	and #$02
	beq .not_vs
	sta SV_IFR
	jsr bbc_vsync
	jmp .out
.not_vs
	lda UV_IFR
	and #$40
	beq .out
	jsr bbc_hop
.out
	lda irq_acc
	sta ACCCON
	pla
	tay
	pla
	tax
	lda $fc
	rti

; --- vsync: start the split chain, flip, then the VBI work -----------------
bbc_vsync
	lda #<D0
	sta UV_T1CL
	lda #>D0
	sta UV_T1CH				; start: counter = latch = D0
	lda #<D1
	sta UV_T1LL
	lda #>D1
	sta UV_T1LH				; reload at hop 0
	lda #$c0
	sta UV_IER
	lda #0
	sta irq_hop
	lda #ULA_MODE4
	sta ULA_CTL
	ldx #15
-	lda pal_hud0,x
	sta ULA_PAL
	dex
	bpl -
	; Only writer of the displayed buffer: R12/R13 latch at the next frame start.
	ldx show_buf
	lda #12
	sta CRTC_A
	lda buf_r12,x
	sta CRTC_D
	lda #13
	sta CRTC_A
	lda buf_r13,x
	sta CRTC_D
	; Display held off while den_arm = 1 (LoadLevel / quickload), as a8_vbi.
	lda #8
	sta CRTC_A
	ldx #$30
	lda den_arm
	cmp #1
	beq +
	ldx #0
+	stx CRTC_D
	jsr build_pal_view
	inc frame_flag
	inc vbi_count_l
	bne +
	inc vbi_count_h
+
	jsr bbc_input
	jsr check_cheats
	jsr flush_sfx
	jmp update_sfx

; Colour 0 is the hurt / radsuit flash (A8 COLBK). view_hide blanks the viewport.
build_pal_view
	lda hurt_flash_l
	ora hurt_flash_h
	beq .nb
	lda #BBC_COL_HURT
	bne .bk
.nb
	lda pu_kind
	beq .bk
	lda #BBC_COL_SUIT
.bk
	sta vp_col
	ldx #15
-	lda view_hide
	bne .blk
	ldy pal_lc,x
	lda vp_col,y
	!byte $2c			; bit abs: skip the black
.blk	lda #BBC_BLACK
	eor #7
	sta pv_tmp
	txa
	asl
	asl
	asl
	asl
	ora pv_tmp
	sta pal_view,x
	dex
	bpl -
	rts
pv_tmp	!byte 0

; --- T1 hops (latch already holds the interval after the next rollover) -----
bbc_hop
	lda UV_T1CL				; clear T1 flag
	ldx irq_hop
	inc irq_hop
	cpx #0
	bne .h1
	lda #<D2
	sta UV_T1LL
	lda #>D2
	sta UV_T1LH
	ldx #7
-	lda pal_band1,x
	sta ULA_PAL
	dex
	bpl -
	rts
.h1	cpx #1
	bne .h2
	lda #$ff				; nothing after the seam until vsync restarts T1
	sta UV_T1LL
	sta UV_T1LH
	ldx #7
-	lda pal_band2,x
	sta ULA_PAL
	dex
	bpl -
	rts
.h2	lda #$40				; seam is the last hop this frame
	sta UV_IER
	lda #ULA_MODE5
	sta ULA_CTL
	ldx #15
-	lda pal_view,x
	sta ULA_PAL
	dex
	bpl -
	rts

; Keyboard / joystick / mouse: Phase 3.
bbc_input
	rts

; C=1: no key down. C=0: A = internal key number (cheats.asm).
bbc_cheat_key
	sec
	rts

; Internal key numbers (spike_keys: D $32, F $43, A $41, 1 $30 confirmed).
BBC_KC_I	= $25
BBC_KC_D	= $32
bbc_cheat_kc	!byte $32, $10, $32			; D Q D
		!byte $46, $43, $41			; K F A
		!byte $65, $41, $37			; M A P
bbc_cheat_kc_dig !byte $30, $31, $11, $12, $13, $34, $24, $15, $26	; 1..9

!source "input_core.asm"
