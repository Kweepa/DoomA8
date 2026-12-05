; Runtime map header + SoA pointers (filled by bind_map).
; Labels are RAM at $0400 (not emitted in GAME). From room_x through slope_flags
; they are pointers into the packed map — columns only via +lda_mx / +sta_mx /
; +cmp_mx / *_my (mapacc.asm). Never lda en_x,x (that loads the pointer word).
!zone map_bss

; Packed header bytes 0..22 — must stay contiguous (bind_map copies 23 bytes).
; $0417 is unused so room_x stays word-aligned at $0418.
map_nrooms	= $0400 + LOW_OFF
map_ndoors	= $0401 + LOW_OFF
map_ncrates	= $0402 + LOW_OFF
map_nslopes	= $0403 + LOW_OFF
map_nplats	= $0404 + LOW_OFF
map_nswitches	= $0405 + LOW_OFF
map_nelevs	= $0406 + LOW_OFF
map_nenemies	= $0407 + LOW_OFF
map_ntrigs	= $0408 + LOW_OFF
map_nthings	= $0409 + LOW_OFF
; unused streaming type pad (was the crusher count)
map_type0	= $040A + LOW_OFF
map_type1	= $040B + LOW_OFF
map_type2	= $040C + LOW_OFF
map_nux	= $040D + LOW_OFF
map_nuz	= $040E + LOW_OFF
map_nvert	= $040F + LOW_OFF
map_nedge	= $0410 + LOW_OFF

spawn_x	= $0411 + LOW_OFF
spawn_y	= $0412 + LOW_OFF
spawn_z	= $0413 + LOW_OFF
spawn_rot	= $0414 + LOW_OFF
spawn_room	= $0415 + LOW_OFF
spawn_id	= $0416 + LOW_OFF
!if spawn_id - map_nrooms != 22 {
	!error "map header BSS is not 23 packed bytes"
}

; 16-bit pointers into the packed map blob
room_x	= $0418 + LOW_OFF
room_y	= $041A + LOW_OFF
room_z	= $041C + LOW_OFF
room_sx	= $041E + LOW_OFF
room_sy	= $0420 + LOW_OFF
room_sz	= $0422 + LOW_OFF
room_bg	= $0424 + LOW_OFF
slope_flags	= $0426 + LOW_OFF		; was room_line
; Dead slots (room_fx / room_wpn / room_id, room_evert, room_efaces, door_id)
; were closed up; field ids are address-derived, so everything below is dense.
rc_x	= $0428 + LOW_OFF
rc_y	= $042A + LOW_OFF
rc_z	= $042C + LOW_OFF
rc_sx	= $042E + LOW_OFF
rc_sy	= $0430 + LOW_OFF
rc_sz	= $0432 + LOW_OFF
rb_x	= $0434 + LOW_OFF
rb_y	= $0436 + LOW_OFF
rb_z	= $0438 + LOW_OFF
rb_sx	= $043A + LOW_OFF
rb_sy	= $043C + LOW_OFF
rb_sz	= $043E + LOW_OFF
room_nv	= $0440 + LOW_OFF
room_ne	= $0442 + LOW_OFF
room_vo	= $0444 + LOW_OFF
room_eo	= $0446 + LOW_OFF
room_nx	= $0448 + LOW_OFF
room_nz	= $044A + LOW_OFF
room_uo	= $044C + LOW_OFF
room_zo	= $044E + LOW_OFF
room_door_o	= $0450 + LOW_OFF
room_ndoor	= $0452 + LOW_OFF
room_ux	= $0454 + LOW_OFF
room_uz	= $0456 + LOW_OFF
room_vy	= $0458 + LOW_OFF
room_xid	= $045A + LOW_OFF
room_zid	= $045C + LOW_OFF
room_col	= $045E + LOW_OFF
room_e0	= $0460 + LOW_OFF
room_e1	= $0462 + LOW_OFF
door_x	= $0464 + LOW_OFF
door_y	= $0466 + LOW_OFF
door_z	= $0468 + LOW_OFF
door_sx	= $046A + LOW_OFF
door_sy	= $046C + LOW_OFF
door_sz	= $046E + LOW_OFF
door_face	= $0470 + LOW_OFF
door_key	= $0472 + LOW_OFF
door_type	= $0474 + LOW_OFF
door_other	= $0476 + LOW_OFF
door_tag	= $0478 + LOW_OFF
crate_x	= $047A + LOW_OFF
crate_y	= $047C + LOW_OFF
crate_z	= $047E + LOW_OFF
crate_sx	= $0480 + LOW_OFF
crate_sy	= $0482 + LOW_OFF
crate_sz	= $0484 + LOW_OFF
crate_room	= $0486 + LOW_OFF
crate_flags	= $0488 + LOW_OFF		; nonzero = stroke all 12 edges
slope_x	= $048A + LOW_OFF
slope_y	= $048C + LOW_OFF
slope_z	= $048E + LOW_OFF
slope_sx	= $0490 + LOW_OFF
slope_sy	= $0492 + LOW_OFF
slope_sz	= $0494 + LOW_OFF
slope_axis	= $0496 + LOW_OFF
slope_dir	= $0498 + LOW_OFF
slope_room	= $049A + LOW_OFF
room_slope_o	= $049C + LOW_OFF
plat_x	= $049E + LOW_OFF
plat_y	= $04A0 + LOW_OFF
plat_z	= $04A2 + LOW_OFF
plat_sx	= $04A4 + LOW_OFF
plat_sz	= $04A6 + LOW_OFF
plat_room	= $04A8 + LOW_OFF
plat_solid	= $04AA + LOW_OFF
room_plat_o	= $04AC + LOW_OFF
elev_x	= $04AE + LOW_OFF
elev_y0	= $04B0 + LOW_OFF
elev_z	= $04B2 + LOW_OFF
elev_sx	= $04B4 + LOW_OFF
elev_sy	= $04B6 + LOW_OFF
elev_sz	= $04B8 + LOW_OFF
elev_home	= $04BA + LOW_OFF
elev_dest	= $04BC + LOW_OFF
elev_room	= $04BE + LOW_OFF
elev_id	= $04C0 + LOW_OFF
sw_x	= $04C2 + LOW_OFF
sw_y	= $04C4 + LOW_OFF
sw_z	= $04C6 + LOW_OFF
sw_sx	= $04C8 + LOW_OFF
sw_sy	= $04CA + LOW_OFF
sw_sz	= $04CC + LOW_OFF
sw_kind	= $04CE + LOW_OFF
sw_tag	= $04D0 + LOW_OFF
sw_room	= $04D2 + LOW_OFF
sw_face	= $04D4 + LOW_OFF
en_tag	= $04D6 + LOW_OFF		; cooked enemy tag id; 0 = untagged. Hole was sw_id.
en_x	= $04D8 + LOW_OFF
en_y	= $04DA + LOW_OFF
en_z	= $04DC + LOW_OFF
en_type	= $04DE + LOW_OFF
en_rot	= $04E0 + LOW_OFF
en_room	= $04E2 + LOW_OFF
elev_grp	= $04E4 + LOW_OFF		; cooked tag group; 0 = none. Hole was en_patrol.
elev_flags	= $04E6 + LOW_OFF		; bit0 = quarter speed. Hole was en_id.
tr_x	= $04E8 + LOW_OFF
tr_y	= $04EA + LOW_OFF
tr_z	= $04EC + LOW_OFF
tr_sx	= $04EE + LOW_OFF
tr_sy	= $04F0 + LOW_OFF
tr_sz	= $04F2 + LOW_OFF
tr_room	= $04F4 + LOW_OFF
tr_purpose	= $04F6 + LOW_OFF
tr_arg	= $04F8 + LOW_OFF
room_trig_o	= $04FA + LOW_OFF
th_x	= $04FC + LOW_OFF
th_y	= $04FE + LOW_OFF
th_z	= $0500 + LOW_OFF
th_type	= $0502 + LOW_OFF
th_room	= $0504 + LOW_OFF
room_th_o	= $0506 + LOW_OFF
map_name	= $0508 + LOW_OFF
map_text	= $050A + LOW_OFF
!if (map_text - room_x) & 1 {
	!error "map pointer table is not aligned words"
}
!if (map_text - room_x) / 2 > 255 {
	!error "map pointer table exceeds 256 fields"
}
; MAP_BSS_END = $050C  size=268
; $050C..$0523 is a gap; play BSS still starts at $0524.
