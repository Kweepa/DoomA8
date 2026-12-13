; Menu music loader + Jukebox switch. MUS1..MUS4 (tools/c64_genmusic.py)
; load at MUSIC_BASE ($9000) from disk. Krill vs KERNAL selected via USE_KRILL.

!zone menu_music

JUKE_COUNT	= 4

; run_menu entry: KERNAL IRQ alive, $01=$36, I=0.
music_pick_load
	lda #3				; default to At Doom's Gate E1M1 on boot
	sta music_track
	; fall through

; A = track 0..3 -> MUSn at $9000. Needs I=0 and $01=$36 on entry (see
; menu_sfx_done). Leaves $01=$36, I=0. music_ok = 1 when file loaded.
music_load
	clc
	adc #'1'
	sta music_name + 3
	lda #0
	sta music_ok
!if USE_KRILL {
	ldx #<music_name
	ldy #>music_name
	sei
	lda #BANK_LOADER
	sta $01
	clc				; load to PRG header address ($9000)
	jsr loadraw
	php
	lda #BANK_IO
	sta $01
	plp
	cli
} else {
	lda #4
	ldx #<music_name
	ldy #>music_name
	jsr $ffbd			; SETNAM
	lda #1
	ldx $ba
	ldy #1				; SA=1 -> PRG header address
	jsr $ffba			; SETLFS
	lda #0
	jsr $ffd5			; LOAD
	php
	lda #1
	jsr $ffc3			; CLOSE
	plp
}
	bcs .ml_rts
	inc music_ok
.ml_rts
	lda #%00000010			; absolute $dd00 write (VIC bank 1)
	sta $dd00
	rts

; A = track 0..3, menu IRQs live. Silences, reloads, restarts, repaints.
jukebox_select
	sta music_track
	lda cur_spr_en
	pha
	lda hint_spr_en
	pha
	jsr menu_sfx_done		; raster+CIA off, music silent, $01=$36, I=0
	jsr menu_blank			; no sprite DMA during the transfer
	lda music_track
	jsr music_load
	pla
	sta hint_spr_en
	pla
	sta cur_spr_en
	jsr menu_sfx_init		; MUSIC_INIT + timers + raster mux
	jsr sync_juke_title
	jmp draw_menu

; Jukebox heading follows music_track (menu id 4 = Jukebox).
sync_juke_title
	ldx music_track
	lda juke_now_lo,x
	sta section_lo + 4
	lda juke_now_hi,x
	sta section_hi + 4
	rts

juke_now_lo	!byte <str_now1, <str_now2, <str_now3, <str_now4
juke_now_hi	!byte >str_now1, >str_now2, >str_now3, >str_now4

music_name	!text "MUS1", 0
