; Main-memory platform hooks the shared sources call. The video ones are real;
; everything marked STUB is still to be written (src/a2/README.md).
!zone a2stubs

a2_page		!byte 0			; 0 = draw page 1, HGR_FLIP = draw page 2
vbi_count_l	!byte 0
vbi_count_h	!byte 0
vbi_last_l	!byte 0
vbi_last_h	!byte 0

init_vic				; hi-res, full screen, page 1 shown
	sta $c000			; 80STORE off
	sta $c00c			; 40 columns
	sta $c050			; graphics
	sta $c052			; not mixed
	sta $c054			; page 1
	sta $c057			; hi-res
	; fall through

; The draw page is the buffer draw_buf names (0 = page 1).
set_draw_ptrs
	lda draw_buf
	beq +
	lda #HGR_FLIP
+	sta a2_page
	rts

; Show the buffer just drawn. The switch waits for vertical blank (RDVBL bit 7 clear).
apply_show
-	jsr tick_poll
	lda $c019
	bmi -
	ldx show_buf
	sta $c054,x
	rts

wait_draw_free
	rts

; --- STUBS -------------------------------------------------------------------
a8_nmi_on
bbc_nmi_off
a8_pokey_play				; speaker effects
bbc_sfx_silence
bbc_sfx_gate_off
bbc_sfx_write_tone
face_init				; HUD (hud.asm writes HUD_SCR; nothing shows it yet)
face_tick
apply_room_palette			; one palette on this machine
maybe_room_palette
bbc_blank_screen
bbc_fail_colour
fill_colour
st_time_tick				; level stats
bbc_level_stats
bbc_map_card
a8_reboot_menu				; menu
a8_bind_tabs				; tables are loaded in place
	rts

bbc_boot_device
	lda #0
	rts
