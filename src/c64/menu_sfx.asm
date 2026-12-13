; Menu raster mux (MCM Doom logo rows 0..7 + hires rows 8..24 + bottom hint sprites)
; and CIA1 Timer A 50Hz music + UI SFX playback.

!zone menu_sfx

MENU_MUSIC_ZP	= $f0
MENU_MUSIC_ZP_N	= 16
MUX_LOGO_RASTER	= 30			; above row 0 badline (scanline 50)
MUX_HIRES_RASTER = 116			; first non-badline of blank row 8 (after row 7 ends @ 114)
MUX_HINT_RASTER	= 223			; after row 19 skull ends @ 221, before badline 227
CIA_50HZ_CYCLES	= 19656			; ~50.1 Hz PAL clock (SID player tempo)

menu_sfx_init
	sei
	lda #0
	ldx #$17
.msi_clr
	sta $d400,x
	dex
	bpl .msi_clr
	lda effects_vol
	and #$0f
	sta $d418

	jsr sfx_init

	lda #$7f
	sta $dc0d
	sta $dd0d
	lda $dc0d
	lda $dd0d

	lda #0
	sta music_zp_init
	lda music_ok
	beq .msi_nomus

	ldx #MENU_MUSIC_ZP_N - 1
.msi_save0
	lda MENU_MUSIC_ZP,x
	sta menu_zp_tmp,x
	lda #0
	sta MENU_MUSIC_ZP,x
	dex
	bpl .msi_save0

	lda #0
	tax
	tay
	jsr MUSIC_INIT

	ldx #MENU_MUSIC_ZP_N - 1
.msi_save1
	lda MENU_MUSIC_ZP,x
	sta music_zp_save,x
	lda menu_zp_tmp,x
	sta MENU_MUSIC_ZP,x
	dex
	bpl .msi_save1
	lda #1
	sta music_zp_init

	; Tracks 0..2 (SidTracker) program $dc04/$dc05 in MUSIC_INIT; track 3
	; (At Doom's Gate) is a 50Hz player and needs CIA_50HZ_CYCLES loaded.
	lda music_track
	cmp #3
	bne .msi_have_rate

.msi_nomus
	lda #<CIA_50HZ_CYCLES
	sta $dc04
	lda #>CIA_50HZ_CYCLES
	sta $dc05

.msi_have_rate
	lda #BANK_LOADER		; $35: I/O on, KERNAL off ($fffe/$ffff live)
	sta $01
	lda #<menu_irq
	sta $fffe
	lda #>menu_irq
	sta $ffff

	lda #$11			; start + force-load Timer A latch
	sta $dc0e
	lda #$81			; enable Timer A IRQ
	sta $dc0d

	lda #0
	sta menu_mux_phase
	sta music_due
	lda #MUX_LOGO_RASTER
	sta $d012
	lda $d011
	and #$7f
	sta $d011
	lda #$ff
	sta $d019
	lda #$01			; raster IRQ enable
	sta $d01a
	cli
	rts

menu_sfx_done
	sei
	lda #0
	sta $d01a
	sta $dc0e
	sta $d015
	sta $d418
	sta $d404
	sta $d40b
	sta $d412
	lda #$7f
	sta $dc0d
	sta $dd0d
	lda $dc0d
	lda $dd0d
	lda #$ff
	sta $d019

	lda #BANK_IO			; $36: restore KERNAL IRQ & Timer A
	sta $01
	lda #<$ea31
	sta $0314
	lda #>$ea31
	sta $0315
	lda #$25
	sta $dc04
	lda #$40
	sta $dc05
	lda #$11
	sta $dc0e
	lda #$81
	sta $dc0d
	cli
	rts

; $d019 is sampled once per entry. The CIA tick drifts against the raster, so a
; raster IRQ can latch mid-handler; a second read would run its zone (and step
; the phase) without the $d016 write above it. Unsampled, it stays pending and
; re-enters after rti.
menu_irq
	pha
	lda $d019
	sta $d019			; ack only what this sample saw
	and #$01
	sta mi_raster
	beq .mi_rest
	lda menu_raster_en
	beq .mi_rest
	lda menu_mux_phase
	bne .mi_ph1
	lda #%11011000			; MCM on + CSEL (40 cols)
	sta $d016
	jmp .mi_rest
.mi_ph1
	cmp #1
	bne .mi_rest
	lda #%11001000			; Hires (MCM off) + CSEL
	sta $d016
.mi_rest
	txa
	pha
	tya
	pha
	lda $01
	pha
	lda #BANK_LOADER
	sta $01

	lda mi_raster
	beq .mi_cia

	lda menu_raster_en
	beq .mi_cia

	lda menu_mux_phase
	beq .mi_zone_logo
	cmp #1
	beq .mi_zone_hires
	jmp .mi_zone_hint

.mi_zone_logo
	; Top rows 0-7: MCM bitmap Doom logo
	lda logo_bg_col
	sta $d021
	lda #0
	sta $d015			; no cursor/hint sprites over logo
	lda #1
	sta menu_mux_phase
	lda #MUX_HIRES_RASTER
	sta $d012
	jmp .mi_cia

.mi_zone_hires
	; Middle rows 8-22: hires bitmap menu + blinking skull cursor
	lda #$00
	sta $d021
	jsr mux_apply_cursor
	lda #2
	sta menu_mux_phase
	lda #MUX_HINT_RASTER
	sta $d012
	jmp .mi_cia

.mi_zone_hint
	; Bottom rows 23-24: hint sprite strip (W/S, A/D, RETURN)
	jsr mux_apply_hint
	inc frame_tick
	lda #0
	sta menu_mux_phase
	lda #MUX_LOGO_RASTER
	sta $d012

.mi_cia
	lda $dc0d
	and #$01
	beq .mi_due
	lda #1
	sta music_due
.mi_due
	; Only run MUSIC_PLAY during phase 0 (line 222..30 gap after hint sprites),
	; with I=0 so raster mux IRQs preempt MUSIC_PLAY without wobbling.
	lda menu_mux_phase
	bne .mi_exit
	lda music_due
	beq .mi_exit
	lda #0
	sta music_due

	lda music_ok
	beq .mi_sfx
	lda music_zp_init
	beq .mi_sfx

	ldx #MENU_MUSIC_ZP_N - 1
.mi_sw0
	lda MENU_MUSIC_ZP,x
	sta menu_zp_tmp,x
	lda music_zp_save,x
	sta MENU_MUSIC_ZP,x
	dex
	bpl .mi_sw0

	cli
	jsr MUSIC_PLAY
	sei

	ldx #MENU_MUSIC_ZP_N - 1
.mi_sw1
	lda MENU_MUSIC_ZP,x
	sta music_zp_save,x
	lda menu_zp_tmp,x
	sta MENU_MUSIC_ZP,x
	dex
	bpl .mi_sw1

.mi_sfx
	jsr sfx_tick

.mi_exit
	pla
	sta $01
	pla
	tay
	pla
	tax
	pla
	rti

music_zp_save	!fill MENU_MUSIC_ZP_N, 0
menu_zp_tmp	!fill MENU_MUSIC_ZP_N, 0
music_zp_init	!byte 0
menu_raster_en	!byte 0
menu_mux_phase	!byte 0
mi_raster	!byte 0			; 1 = this entry owns a raster IRQ (I=1 until used)
music_due	!byte 0
frame_tick	!byte 0
music_ok	!byte 0
music_track	!byte 0
logo_bg_col	!byte 0
