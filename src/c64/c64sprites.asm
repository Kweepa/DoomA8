; C64 VIC-II hardware sprite driver for Doom weapons, muzzle flashes, enemy muzzle, and hit splat.
; Weapon body sprites occupy $C800+ (up to 6 cells when no muzzle flash, 4 cells for guns).
; Muzzle flash uses sprite 4 ($C900). Enemy muzzle uses sprite 6 ($C980). Splat uses sprite 7 ($C9C0).
!zone c64sprites

c64_wpn_y	!byte WPN_Y_PISTIDLE
c64_flash_alt	!byte 0
c64_flash_prev	!byte 0
c64_rem		!byte 0
cur_emuz_src	!word $ffff
cur_splat_src	!word $ffff
c64_dx		!fill 6, 0
c64_dy		!fill 6, 0

; Down only, so weapon never lifts off viewport bottom.
saw_dy
	ldx cur_weapon
	cpx #WPN_SAW
	bne .sd_rts
	ldx saw_flip
	cpx #1
	beq .sd_add
	cpx #3
	bne .sd_rts
.sd_add
	clc
	adc saw_amp
.sd_rts
	rts

; A = wpn_y + walk bob ((SINTAB[0..127] + 8) >> 5). Called under BANK_RAM ($30).
wpn_y_bob
	ldy wpn_bob_ph
	lda SINTAB,y
	clc
	adc #8
	lsr
	lsr
	lsr
	lsr
	lsr
	clc
	adc wpn_y
	rts

; Called from doom_main.asm when player is alive ($01 = BANK_RAM).
stamp_view
	jsr wpn_y_bob
	jsr saw_dy
	sta c64_wpn_y

	ldx cur_weapon
	cpx #WPN_FIST
	bne .sv_not_fist
	lda wpn_pose
	bne .sv_fist_punch
	lda #1					; spr_hand
	bne .sv_have_fr
.sv_fist_punch
	lda #0					; spr_fist
	beq .sv_have_fr
.sv_not_fist
	lda wpn_fr_base,x
	clc
	adc wpn_fr
.sv_have_fr
	cmp c64_spr_fr
	beq .sv_world
	sta c64_spr_fr
	jsr c64_unpack_weapon_frame
.sv_world
	lda flash_phase
	bne .sv_fl_on
	sta c64_flash_prev
	beq .sv_emuz_chk
.sv_fl_on
	ldx c64_flash_prev
	bne .sv_emuz_chk
	sta c64_flash_prev
	inc c64_flash_alt
	lda c64_flash_alt
	lsr
	bcc .sv_fl_b
	lda #<spr_muzzle
	ldy #>spr_muzzle
	bne .sv_fl_go			; Y = >spr_muzzle is always nonzero
.sv_fl_b
	lda #<spr_muzzle_b
	ldy #>spr_muzzle_b
.sv_fl_go
	jsr blit_flash
.sv_emuz_chk
	lda emuz_on
	beq .sv_splat
	lda emuz_src
	cmp cur_emuz_src
	bne .sv_emuz_up
	lda emuz_src+1
	cmp cur_emuz_src+1
	beq .sv_splat
.sv_emuz_up
	lda emuz_src
	sta cur_emuz_src
	ldy emuz_src+1
	sty cur_emuz_src+1
	jsr blit_emuz
.sv_splat
	lda splat_on
	beq .sv_done
	jsr splat_track
	bcs .sv_splat_ok
	lda #0
	sta splat_on
	rts
.sv_splat_ok
	lda splat_src
	cmp cur_splat_src
	bne .sv_splat_up
	lda splat_src+1
	cmp cur_splat_src+1
	beq .sv_done
.sv_splat_up
	lda splat_src
	sta cur_splat_src
	ldy splat_src+1
	sty cur_splat_src+1
	jsr blit_splat
.sv_done
	rts

c64_reset_spr_cache
	lda #0
	sta c64_body_en
	sta c64_flash_alt
	sta c64_flash_prev
	lda #$ff
	sta c64_spr_fr
	sta cur_emuz_src
	sta cur_emuz_src+1
	sta cur_splat_src
	sta cur_splat_src+1
	rts

; A = frame index 0..8 -> unpack ncells zeromask cells into WPN_RAM ($C800+),
; update c64_body_en / c64_dx / c64_dy.
c64_unpack_weapon_frame
	tax
	lda wpn_fr_enable,x
	sta c64_body_en
	lda wpn_fr_ncells,x
	sta .cuf_n+1
	sta c64_rem
	lda wpn_fr_off,x
	sta .cuf_idx+1
	tay
	ldx #0
.cuf_meta
	lda wpn_cell_dx,y
	sta c64_dx,x
	lda wpn_cell_dy,y
	sta c64_dy,x
	iny
	inx
.cuf_n
	cpx #0
	bcc .cuf_meta

	lda #<WPN_RAM
	sta dst_ptr
	lda #>WPN_RAM
	sta dst_ptr+1
.cuf_cell
	lda dst_ptr
	ldy dst_ptr+1
	jsr set_unpack_dst
.cuf_idx
	ldx #0
	lda wpn_cell_lo,x
	ldy wpn_cell_hi,x
	jsr unpack_fx
	inc .cuf_idx+1
	clc
	lda dst_ptr
	adc #64
	sta dst_ptr
	bcc +
	inc dst_ptr+1
+
	dec c64_rem
	bne .cuf_cell
	rts

; Unpack zeromask sprite (src in A/Y) -> dst in set_unpack_dst.
unpack_fx
	sta .us + 1
	clc
	adc #8
	sta .us2 + 1
	tya
	sta .us + 2
	adc #0
	sta .us2 + 2
	lda #0
	tax
.uclr
.ud0
	sta $ffff,x
	inx
	cpx #64
	bne .uclr
	ldy #0
	ldx #0
.umask
.us	lda $ffff,y
	iny
	sta wpn_tmp0
	lda #8
.ubit
	lsr wpn_tmp0
	bcc .uz
	pha
.us2	lda $ffff
	inc .us2 + 1
	bne .ud1
	inc .us2 + 2
.ud1	sta $ffff,x
	pla
.uz
	inx
	sec
	sbc #1
	bne .ubit
	cpx #64
	bcc .umask
	rts

set_unpack_dst
	sta .ud0 + 1
	sta .ud1 + 1
	sty .ud0 + 2
	sty .ud1 + 2
	rts

blit_flash
	ldx #<WPN_FLASH
	beq .blit_c9
blit_emuz
	ldx #<WPN_EMUZ
	bne .blit_c9
blit_splat
	ldx #<WPN_SPLAT
.blit_c9
	stx .ud0 + 1
	stx .ud1 + 1
	ldx #>WPN_FLASH
	stx .ud0 + 2
	stx .ud1 + 2
	jmp unpack_fx

; IRQ (I/O on): weapon/muzzle/emuz/splat XY, sprite pointers, $d015, $d010.
apply_xy
	lda #0
	sta $d010

	ldx #0
	lda #WPN_PTR0
-	sta $c3f8,x
	sta $c7f8,x
	clc
	adc #1
	inx
	cpx #8
	bcc -

	ldy #0
.axy_slot
	lda wpn_x
	clc
	adc c64_dx,y
	pha
	lda c64_wpn_y
	clc
	adc c64_dy,y
	pha
	tya
	asl
	tax
	pla
	sta $d001,x
	pla
	sta $d000,x
	iny
	cpy #6
	bcc .axy_slot

	lda flash_phase
	beq .ae_nofl
	lda #FLASH_X_C
	sta $d008
	lda c64_wpn_y
	clc
	adc wpn_flash_dy
	sta $d009
.ae_nofl
	lda player_hp
	bne .ae_alive
	lda #0
	beq .ae_world
.ae_alive
	lda c64_body_en
	ldx flash_phase
	beq .ae_world
	ora #FLASH_EN_L
.ae_world
	ldx emuz_on
	beq .ae6
	ora #EMUZ_MSB
.ae6
	ldx splat_on
	beq .ae7
	ora #SPLAT_MSB
.ae7
	sta wpn_flash_en
	sta spr_en
	sta $d015
	lda emuz_vx
	sta $d00c
	lda emuz_vy
	sta $d00d
	lda splat_vx
	sta $d00e
	lda splat_vy
	sta $d00f
	lda emuz_xmsb
	ora splat_xmsb
	sta $d010
	rts
