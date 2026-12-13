; F5/F7 quick save for Doom64 (C64). Loaded over screen A ($C000) by poll_quick_keys.
!cpu 6510
!to "qsave.prg", cbm

!source "build_flags.asm"
!source "mem.asm"
!source "zp.asm"
!source "qsyms.asm"

QS_VERSION	= 1
QB_START	= PROC_KIND		; $CB70
QB_END		= CH_A_TOP		; $D000, exclusive
QS_LOAD		= SCR_B
QS_ZP_N		= 13

*= SCR_A

qs_entry
	lda qs_cmd
	beq +
	jmp qs_load
+
!if USE_KRILL = 0 {
	jmp qs_save
} else {
	lda #0
	sec
	jmp qs_exit
}

!if USE_KRILL = 0 {

qs_save
	jsr qs_pack
	jsr qs_checksum
	lda qs_sum
	sta qs_csum
	lda qs_sum+1
	sta qs_csum+1
	lda map_base
	sta load_dest
	lda map_base+1
	sta load_dest+1
	lda #<SCR_A
	sta save_end
	lda #>SCR_A
	sta save_end+1
	ldx #<qm_name
	ldy #>qm_name
	jsr qs_save_file

	lda #<qs_hdr
	sta load_dest
	lda #>qs_hdr
	sta load_dest+1
	lda #<qs_hdr_end
	sta save_end
	lda #>qs_hdr_end
	sta save_end+1
	ldx #<qs_name
	ldy #>qs_name
	jsr qs_save_file

	lda #<QB_START
	sta load_dest
	lda #>QB_START
	sta load_dest+1
	lda #<QB_END
	sta save_end
	lda #>QB_END
	sta save_end+1
	ldx #<qb_name
	ldy #>qb_name
	jsr qs_save_file
	clc
	jmp qs_exit

qs_save_file
	jsr SavePrg
	bcc +
	pla
	pla
	jmp qs_soft
+
	rts

; KERNAL SAVE. X/Y = 0-terminated 2-char name. load_dest..save_end.
SavePrg
	stx load_name_l
	sty load_name_h
	jsr load_irq_off
	lda $0314
	pha
	lda $0315
	pha
	lda #<$ea31
	sta $0314
	lda #>$ea31
	sta $0315
	lda #0
	sta $98
	sta $90
	sta $9d
	cli
	jsr $ffe7
	jsr SavePrg_scratch
	bcs .sp_done
	lda #2
	ldx load_name_l
	ldy load_name_h
	jsr $ffbd
	lda #1
	ldx load_device
	ldy #1
	jsr $ffba
	lda load_dest
	sta nlo
	lda load_dest+1
	sta nhi
	ldx save_end
	ldy save_end+1
	lda #nlo
	jsr $ffd8
.sp_done
	sei
	lda #0
	rol
	pha
	jsr load_irq_off
	pla
	tay
	pla
	sta $0315
	pla
	sta $0314
	jsr mulset_init
	tya
	lsr
	cld
	rts

SavePrg_scratch
	lda load_name_l
	sta src_ptr
	lda load_name_h
	sta src_ptr+1
	ldy #1
.sc_cp
	lda (src_ptr),y
	sta save_cmd_name,y
	dey
	bpl .sc_cp
	lda #5
	ldx #<save_cmd
	ldy #>save_cmd
	jsr $ffbd
	lda #15
	ldx load_device
	ldy #15
	jsr $ffba
	jsr $ffc0
	bcs .sc_err
	lda #0
	sta nlo
	ldx #15
	jsr $ffc6
	bcs .sc_shut
	jsr $ffcf
	sta nlo
	jsr $ffcf
	sta nhi
.sc_drain
	jsr $ffcf
	cmp #$0d
	beq .sc_shut
	lda $90
	beq .sc_drain
.sc_shut
	jsr $ffcc
	lda #15
	jsr $ffc3
	lda nlo
	cmp #'0'
	beq .sc_ok
	cmp #'6'
	bne .sc_err
	lda nhi
	cmp #'2'
	bne .sc_err
.sc_ok
	clc
	rts
.sc_err
	sec
	rts

save_cmd
	!text "S0:"
save_cmd_name
	!text "XX"

}

qs_load
	lda #<QS_LOAD
	sta load_dest
	lda #>QS_LOAD
	sta load_dest+1
	ldx #<qs_name
	ldy #>qs_name
	jsr LoadPrg
	bcc +
	jmp qs_soft
+
	jsr qs_verify_hdr
	bcc +
	jmp qs_soft
+
	lda #0
	sta qs_switched
	lda QS_LOAD + (qs_level - qs_hdr)
	cmp level_num
	beq .ql_base
	sta level_num
	lda #1
	sta qs_switched
	sta load_in_play
	jsr LoadLevel
	php
	lda #0
	sta load_in_play
	plp
	bcc .ql_base
	jmp qs_salvage
.ql_base
	lda QS_LOAD + (qs_map - qs_hdr)
	cmp map_base
	bne .ql_miss
	lda QS_LOAD + (qs_map - qs_hdr) + 1
	cmp map_base+1
	beq .ql_files
.ql_miss
	lda qs_switched
	beq +
	jmp qs_salvage
+
	jmp qs_soft
.ql_files
	lda map_base
	sta load_dest
	lda map_base+1
	sta load_dest+1
	ldx #<qm_name
	ldy #>qm_name
	jsr LoadPrg
	bcs qs_salvage
	lda #<QB_START
	sta load_dest
	lda #>QB_START
	sta load_dest+1
	ldx #<qb_name
	ldy #>qb_name
	jsr LoadPrg
	bcs qs_salvage
	jsr qs_checksum
	lda qs_sum
	cmp QS_LOAD + (qs_csum - qs_hdr)
	bne qs_salvage
	lda qs_sum+1
	cmp QS_LOAD + (qs_csum - qs_hdr) + 1
	bne qs_salvage
	jsr qs_unpack
	lda #$ff
	sta stream_room
	sta palette_room
	ldx #RKT_MAX - 1
.ql_gst
	lda gr_on,x
	sta QS_LOAD,x
	dex
	bpl .ql_gst
	jsr maybe_stream_room
	ldx #RKT_MAX - 1
.ql_grs
	lda QS_LOAD,x
	sta gr_on,x
	dex
	bpl .ql_grs
	lda #0
	ldy #key_use_was - in_fwd
.ql_zin
	sta in_fwd,y
	dey
	bpl .ql_zin
	ldy #key_wpn_rkt - in_fire
.ql_zw
	sta in_fire,y
	dey
	bpl .ql_zw
	sta in_wpn_pist
	sta key_wpn_pist
	clc
	jmp qs_exit

qs_soft
	lda #0
	sec
	jmp qs_exit

qs_salvage
	lda #QS_FAIL_SALVAGE
	sec
	jmp qs_exit

qs_verify_hdr
	ldx #4
.vh_lp
	lda QS_LOAD,x
	cmp qs_hdr,x
	bne .vh_bad
	dex
	bpl .vh_lp
	clc
	rts
.vh_bad
	sec
	rts

qs_checksum
	lda #0
	sta qs_sum
	sta qs_sum+1
	lda #<QB_START
	sta src_ptr
	lda #>QB_START
	sta src_ptr+1
	lda #<QB_END
	sta qs_lim
	lda #>QB_END
	sta qs_lim+1
	jsr qs_sum_span
	lda map_base
	sta src_ptr
	lda map_base+1
	sta src_ptr+1
	lda #<SCR_A
	sta qs_lim
	lda #>SCR_A
	sta qs_lim+1
	jmp qs_sum_span

qs_sum_span
	ldy #0
.ss
	lda src_ptr+1
	cmp qs_lim+1
	bcc .ss_go
	bne .ss_done
	lda src_ptr
	cmp qs_lim
	bcs .ss_done
.ss_go
	lda (src_ptr),y
	clc
	adc qs_sum
	sta qs_sum
	bcc +
	inc qs_sum+1
+
	inc src_ptr
	bne .ss
	inc src_ptr+1
	jmp .ss
.ss_done
	rts

!if USE_KRILL = 0 {

qs_pack
	lda level_num
	sta qs_level
	lda difficulty
	sta qs_diff
	lda map_base
	sta qs_map
	lda map_base+1
	sta qs_map+1
	ldx #QS_ZP_N - 1
.pk_lp
	lda qs_zp_lo,x
	sta .pk+1
.pk
	lda $00
	sta qs_zp,x
	dex
	bpl .pk_lp
	rts

}

qs_unpack
	lda QS_LOAD + (qs_level - qs_hdr)
	sta level_num
	lda QS_LOAD + (qs_diff - qs_hdr)
	sta difficulty
	ldx #QS_ZP_N - 1
.up_lp
	lda qs_zp_lo,x
	sta .up+1
	lda QS_LOAD + (qs_zp - qs_hdr),x
.up
	sta $00
	dex
	bpl .up_lp
	rts

qs_zp_lo
	!byte <cam_xl, <cam_xh, <cam_yl, <cam_yh, <cam_zl, <cam_zh
	!byte <yaw, <pitch, <room_idx, <floor_y, <floor_yl, <pl_on_elev, <msg_on

qs_name	!text "QS"
	!byte 0
qb_name	!text "QB"
	!byte 0
qm_name	!text "QM"
	!byte 0

qs_sum	!byte 0, 0
qs_lim	!byte 0, 0
qs_switched	!byte 0

qs_hdr
qs_magic	!text "D64S"
qs_ver		!byte QS_VERSION
qs_csum		!byte 0, 0
qs_level	!byte 0
qs_diff		!byte 0
qs_map		!byte 0, 0
qs_zp		!fill QS_ZP_N, 0
qs_hdr_end

QS_TAIL		= $C3E8

!if * < SCR_A + VIEW_ROW * 40 {
	!error "qsave exit is inside the HUD rows init_hud clears"
}
!if * >= QS_TAIL {
	!error "qsave image reaches the tail pad at $", *
}

qs_exit
	php
	pha
	lda #BANK_RAM
	sta $01
	jsr load_view_trig
	jsr mulset_init
	jsr game_zp_init
	lda #BANK_IO
	sta $01
	jsr init_hud
	jsr hud_ammo
	jsr hud_keys
	jsr setup_weapon
	ldx #0
	lda #WPN_PTR0
.qx_ptr
	sta $c3f8,x
	sta $c7f8,x
	clc
	adc #1
	inx
	cpx #8
	bcc .qx_ptr
	lda #1
	sta den_arm
	lda $d011
	and #%11101111
	sta $d011
	jsr init_irq
	ldx #qs_tail_end - qs_tail_tmpl - 1
.qx_stub
	lda qs_tail_tmpl,x
	sta QS_TAIL,x
	dex
	bpl .qx_stub
	lda #<(SCR_B + VIEW_ROW * 40)
	sta src_ptr
	lda #>(SCR_B + VIEW_ROW * 40)
	sta src_ptr+1
	lda #<(SCR_A + VIEW_ROW * 40)
	sta dst_ptr
	lda #>(SCR_A + VIEW_ROW * 40)
	sta dst_ptr+1
	ldy #0
.qx1
	lda (src_ptr),y
	sta (dst_ptr),y
	inc src_ptr
	bne +
	inc src_ptr+1
+
	inc dst_ptr
	bne +
	inc dst_ptr+1
+
	lda dst_ptr+1
	cmp #>qs_exit
	bcc .qx1
	bne +
	lda dst_ptr
	cmp #<qs_exit
	bcc .qx1
+
	jmp QS_TAIL

qs_tail_tmpl
	ldx #0
.qt
	lda SCR_B + (qs_exit - SCR_A),x
	sta qs_exit,x
	inx
	cpx #qs_tail_end - qs_exit
	bne .qt
	pla
	plp
	rts
qs_tail_end

!if qs_tail_end - qs_tail_tmpl != $10 {
	!error "qs tail must be exactly 16 bytes"
}
!if qs_tail_end - qs_exit > 255 {
	!error "qsave exit is longer than one indexed copy"
}
!if qs_tail_end > QS_TAIL {
	!error "qsave exit overlaps the tail pad at $", qs_tail_end
}
!if qs_hdr_end - qs_hdr >= VIEW_ROW * 40 {
	!error "QS header reaches matrix B viewport"
}
