; IRQ (vsync + User VIA T1 split chain), the BBC counterpart of a8irq.asm's VBI/DLIs.
; Lives in LO. The MOS entry saves only A (in $FC). The handler saves X/Y and
; ACCCON, and clears ACCCON X so play state in main $3000-$35FF is reachable when
; a leaf was drawing.
!zone bbcirq

BBC_COL_HURT	= BBC_RED		; A8 COL_HURT_A8 $48
BBC_COL_SUIT	= BBC_GREEN		; A8 COL_SUIT_A8 $c4

; Split timing (spike_split.asm, src/bbc/README.md). Lines from the first
; displayed line; each split sits in an all-zero row (seam, HUD gap; bbclayout.asm).
; Vsync starts the frame in MODE 5 (viewport on top).
LINE_US		= 64
VS_TO_DISP	= (39-GAME_R7)*8	; (R4+1-R7)*8
VS_LAT		= 3*LINE_US		; BeebEm-measured vsync offset
T_SEAM		= HUD_SEAM*8+3
T_GAP		= HUD_GAP_ROW*8+3
D0		= (VS_TO_DISP+T_SEAM)*LINE_US-VS_LAT
D1		= (T_GAP-T_SEAM)*LINE_US-2	; free-run period is latch+2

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
	!for i, 8, 15 { +pe i, HUD_INK_MSG }
pal_stat
	!for i, 8, 15 { +pe i, HUD_INK_STAT }
pal_band_off
	!for i, 8, 15 { +pe i, BBC_BLACK }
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
	lda #$7f
	sta SV_DDRA				; PA0-6 key number out, PA7 key in
	lda #$03
	sta SV_ORB				; addressable latch 3 = 0: keyboard auto-scan off
	lda #<bbc_irq
	sta IRQ1V
	lda #>bbc_irq
	sta IRQ1V+1
	rts

; VBI on (A8: NMIEN $40) and CLI.
a8_nmi_on
	jsr bbc_input_on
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
	bne .t1
	jsr bbc_amx				; CB1 / CB2: AMX mouse (enabled only with mouse_en)
	jmp .out
.t1	jsr bbc_hop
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
	lda view_hide			; bit 2: stats card, one MODE 5 screen, no split
	and #4
	beq .vs_split
	lda #$40
	sta UV_IER
	lda #ULA_MODE5
	sta ULA_CTL
	ldx #15
-	lda pal_view,x
	sta ULA_PAL
	dex
	bpl -
	bmi .vs_flip
.vs_split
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
	lda #ULA_MODE5
	sta ULA_CTL
	ldx #15
-	lda pal_view,x
	sta ULA_PAL
	dex
	bpl -
	; Only writer of the displayed buffer: R12/R13 latch at the next frame start.
.vs_flip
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
	jsr update_sfx
	jmp bbc_noise

; Colour 0 is the hurt / radsuit flash (A8 COLBK). view_hide bit 1 blanks the viewport, bit 0 the HUD ink.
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
	and #2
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
; Hop 0, seam row: MODE 4, black paper, message ink. Hop 1, gap row: stat ink.
bbc_hop
	lda UV_T1CL				; clear T1 flag
	ldx irq_hop
	inc irq_hop
	cpx #0
	bne .h1
	lda #$ff				; nothing after the gap until vsync restarts T1
	sta UV_T1LL
	sta UV_T1LH
	; Palette before the mode: a MODE 4 zero byte can use any index 0-7, and the
	; viewport palette has paper on 2/3/6/7. MODE 5 zero bytes only use 0/1/4/5.
	ldx #15
-	lda pal_hud0,x
	sta ULA_PAL
	dex
	bpl -
	lda #ULA_MODE4
	sta ULA_CTL
	lda view_hide
	and #1
	bne .hoff
	rts
.h1	lda #$40				; the gap is the last hop this frame
	sta UV_IER
	lda view_hide
	and #1
	bne .hoff
	ldx #7
-	lda pal_stat,x
	sta ULA_PAL
	dex
	bpl -
	rts
.hoff
	ldx #7
-	lda pal_band_off,x
	sta ULA_PAL
	dex
	bpl -
	rts

; --- keyboard (direct matrix scan; auto-scan off in init_irq) -------------
; Internal key numbers. Moves feed the A8 hold-ms accumulators (in_fwd + Y), as
; a8_stick does for the stick: Y = 0 fwd, 2 back, 4 strafe L, 6 strafe R, 8 turn L,
; 10 turn R.
BK_SHIFT	= $00
BK_UP		= $39
BK_DOWN	= $29
BK_LEFT	= $19
BK_RIGHT	= $79
BK_Z		= $61
BK_X		= $42
BK_SPACE	= $62
BK_RETURN	= $49
BK_S		= $51
BK_L		= $56
BK_1		= $30
BK_2		= $31
BK_3		= $11
BK_4		= $12
BK_5		= $13

; X = key number. C=1 if down. Clobbers A.
key_test
	stx SV_ORA_NH
	lda SV_ORA_NH
	asl
	rts

move_keys	!byte BK_UP, BK_DOWN, BK_Z, BK_X, BK_LEFT, BK_RIGHT
move_ofs	!byte 0, 2, 4, 6, 8, 10
kb_i		!byte 0

bbc_input
	jsr bbc_joy
!ifdef BBC_TEST_EPISODE {
	ldx #$22			; E: episode end (test builds only)
	jsr key_test
	bcc +
	jmp episode_done
+
}
	ldy #0
	sty kb_i
.mv	ldy kb_i
	ldx move_keys,y
	jsr key_test
	bcc .mnext
	lda move_ofs,y
	cmp #8					; turn L / R
	bcc .mofs
	ldx mouse_en				; mouse on: cursors strafe (a8_stick)
	beq .mofs
	sbc #4					; C=1: 8/10 -> 4/6
.mofs	tay
	jsr irq_add_ms
.mnext	inc kb_i
	lda kb_i
	cmp #6
	bne .mv
	ldx #BK_SPACE
	jsr key_test
	bcs .fire
	ldx #BK_RETURN
	jsr key_test
	bcc .nofire
.fire
	lda #1
	sta in_fire
.nofire
	; a8_keys: key 1 once per press; 2-5 while held; Shift-S / Shift-L once.
	ldx #BK_1
	jsr key_test
	bcc .k2
	lda wpn1_held
	bne .kany
	lda #1
	sta wpn1_held
	sta in_wpn_1
	rts
.k2	ldx #BK_2
	jsr key_test
	bcc .k3
	lda #1
	sta in_wpn_pist
	rts
.k3	ldx #BK_3
	jsr key_test
	bcc .k4
	lda #1
	sta in_wpn_shot
	rts
.k4	ldx #BK_4
	jsr key_test
	bcc .k5
	lda #1
	sta in_wpn_chain
	rts
.k5	ldx #BK_5
	jsr key_test
	bcc .ks
	lda #1
	sta in_wpn_rkt
	rts
.ks	ldy #0
	ldx #BK_S
	jsr key_test
	bcs .kq
	iny
	ldx #BK_L
	jsr key_test
	bcc .knone
.kq	ldx #BK_SHIFT
	jsr key_test
	bcc .kany
	lda qk_held
	bne .kany
	lda #1
	sta qk_held
	sta in_qsave,y
.kany
	rts
.knone
	lda #0
	sta qk_held
	sta wpn1_held
	rts

; Cheats sample "the key that is down" (A8 KBCODE). Cheat alphabet only, so held
; movement keys don't mask it. C=1: none. C=0: A = internal key number.
cheat_scan	!byte $25, $32, $10, $46, $43, $41, $65, $37	; I D Q K F A M P
		!byte $30, $31, $11, $12, $13, $34, $24, $15, $26	; 1..9
CHEAT_SCAN_N	= * - cheat_scan
bbc_cheat_key
	ldy #0
-	ldx cheat_scan,y
	jsr key_test
	bcs +
	iny
	cpy #CHEAT_SCAN_N
	bne -
	sec
	rts
+	txa
	clc
	rts

; Internal key numbers (spike_keys: D $32, F $43, A $41, 1 $30 confirmed).
BBC_KC_I	= $25
BBC_KC_D	= $32
bbc_cheat_kc	!byte $32, $10, $32			; D Q D
		!byte $46, $43, $41			; K F A
		!byte $65, $41, $37			; M A P
bbc_cheat_kc_dig !byte $30, $31, $11, $12, $13, $34, $24, $15, $26	; 1..9

!source "input_core.asm"
