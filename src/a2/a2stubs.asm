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

; Show the buffer just drawn. The switch waits for vertical blank (RDVBL bit 7 clear), and
; comes before the tick that blank brings: its sound burst can outlast the blank.
apply_show
-	lda $c019
	bpl +
	jsr tick_poll
	jmp -
+	ldx show_buf
	sta $c054,x
	jsr tick_poll
	jsr a2_border			; radsuit strips
	jsr a2_play			; sounds queued for the frame now shown
	jmp hud_flush			; text changed since the last frame (a2hud.asm)

wait_draw_free
	rts

; Back to the menu: boot the disk again. The signature tells the loader (a2boot.asm) to
; have the menu show the ending pages.
a8_reboot_menu
	lda game_complete
	cmp #1
	bne +
	lda #$5a
	sta game_complete
	lda #$a5
	sta difficulty
+	lda $c082			; ROM
	sta $c051			; text
	jmp $c600			; slot 6

; room_idx -> the paper (a2leaves.asm): the hue of the editor's colour picks it. An orange room flashes
; blue when hurt and draws orange things white.
apply_room_palette
	ldx room_idx
	+lda_mx room_bg
	lsr
	lsr
	lsr
	lsr
	tax
	lda hue_paper,x
	tax
	lda paper_odd,x
	sta pap_odd
	lda paper_xor,x
	sta pap_xor
	lda #PK_ORANGE			; the hurt flash
	ldy #$ff
	cpx #PK_ORANGE
	bne +
	lda #PK_BLUE
	ldy #0
+	sty red_ok
	tax
	lda paper_odd,x
	sta fl_odd
	lda paper_xor,x
	sta fl_xor
	lda room_idx
	sta palette_room
	rts

maybe_room_palette
	lda room_idx
	cmp palette_room
	beq +
	jmp apply_room_palette
+	rts

; --- STUBS -------------------------------------------------------------------
a8_nmi_on
bbc_nmi_off
bbc_blank_screen
bbc_fail_colour
fill_colour
a8_bind_tabs				; tables are loaded in place
	rts

bbc_boot_device
	lda #0
	rts
