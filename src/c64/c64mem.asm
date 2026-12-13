; C64 64K memory placements. Sourced by mem.asm when PLATFORM = PLAT_C64.
; Mirrors c:\dev\Quake64\src\mem.asm so the 64K RAM map, VIC Bank 3,
; charset tail LUTs, Krill resident ($EE08), and hardware sprites fit cleanly.

BANK_RAM	= $30			; 64K RAM (game / copy_tab)
BANK_IO		= $36			; I/O + KERNAL, BASIC out (init/IRQ/LOAD)
BANK_LOADER	= $35			; I/O in, KERNAL out (Krill loadraw @ $EE08, under SEI)

!ifndef USE_KRILL {
	USE_KRILL = 0
}
KRILL_RESIDENT	= $EE08
KRILL_INSTALL	= $2000
!if USE_KRILL {
	!source "../krill/loadersymbols-c64.inc"
	!if loadraw != KRILL_RESIDENT {
		!error "Krill loadraw is not KRILL_RESIDENT $EE08"
	}
} else {
	loadaddrlo	= $60
	loadaddrhi	= $61
}

LOCODE_BASE	= $0900
HEAP_LIM	= $C000
HUD_SCR		= $C000
A8_OFF		= 0

; Mid-split delay count (menu rb_calibrate -> irq rb_delay).
rb_n_lo		= $08F5
rb_n_hi		= $08F6
RB_HI_LIM	= 8
RB_K_SPLIT	= 3
mouse_en	= $cd
MENU_COPY_TAB	= LOCODE_BASE + 3

; Menu overlay (VIC bank 1). Unused by the game image.
VIC_BANK1	= $4000
SCREEN		= $5C00
BITMAP		= $6000
BITMAP_SIZE	= 8000
BITMAP_END	= BITMAP + BITMAP_SIZE
SPLASH_MAT	= VIC_BANK1		; $4000 staging
SPLASH_COL	= SPLASH_MAT + 1000	; $43E8
SPLASH_COL_SIZE	= 1000
SPLASH_BG	= SPLASH_COL + SPLASH_COL_SIZE	; $47D0
do_splash	= SPLASH_BG + 1		; $47D1
KOALA_COL_RAM	= $d800
KOALA_TAIL	= 1000 - 768		; 232

MUSIC_BASE	= $9000
MUSIC_INIT	= MUSIC_BASE
MUSIC_PLAY	= MUSIC_BASE + 3

; 40-col HUD (rows 0-8 above VIEW_ROW=9):
;  0FFF              DoomC64
;  1                 HANGAR
;  2
;  3        B000   Health  Armour    [BlueKey]
;  4        S000                     [YelKey]
;  5        R000    100     000      [RedKey]
;  7                  trigger message
;  8 (solid black seam)
HUD_ROW		= 0
HUD_ROW_TITLE	= 0
HUD_ROW_MAP	= 1
HUD_ROW2	= 2
HUD_ROW_SHELL	= 3
HUD_ROW_SHELLS	= 4
HUD_ROW_RKT	= 5
HUD_ROW4	= 7
HUD_ROW_SEAM	= 8
HUD_COL		= 0
HUD_OFF		= HUD_ROW * 40 + HUD_COL
HUD_OFF_TITLE	= HUD_ROW_TITLE * 40 + HUD_COL
HUD_OFF_MAP	= HUD_ROW_MAP * 40 + HUD_COL
HUD_OFF2	= HUD_ROW2 * 40 + HUD_COL
HUD_OFF_SHELL	= HUD_ROW_SHELL * 40 + HUD_COL
HUD_OFF_SHELLS	= HUD_ROW_SHELLS * 40 + HUD_COL
HUD_OFF_RKT	= HUD_ROW_RKT * 40 + HUD_COL
HUD_OFF3	= HUD_OFF2
HUD_OFF4	= HUD_ROW4 * 40 + HUD_COL
HUD_TITLE_COL	= 16			; (40 - len "DoomC64") / 2
HUD_AMMO_ICON	= 6
HUD_AMMO_NUM	= 7
HUD_HP_LABEL	= 11
HUD_AR_LABEL	= 23
HUD_HP_NUM	= 13
HUD_AR_NUM	= 24
HUD_KEY_COL_BLU	= 31
HUD_KEY_COL_YEL	= 30
HUD_KEY_COL_RED	= 31
HUD_FACE_COL	= 18			; the face, rows 3-5
FACE_CH		= 1			; its 20 glyphs in the UI charset (tools/genuifont.py)

; Judd quarter-square (disk sqt @ $F000)
sqlo		= $F000
sqhi		= $F200
negsqlo		= $F400
negsqhi		= $F600

; Cassette buffer / $0334-$03FF (204 B)
LINE_TAB	= $0334
LINE_TAB_END	= LINE_TAB + 72
SOUND_TABLE	= LINE_TAB_END

QS_OVL		= $C000
QS_FAIL_SALVAGE	= 1
INTER_BASE	= $A700			; loaded over heap between levels (dumped by LoadLevel)
AI_LINK_BASE	= $A000
KB_BSS		= $074C
!source "kb_bss.asm"
!if KB_BSS + KB_BSS_N > $0801 {
	!error "KB_BSS overlaps boot loader"
}

; Unique charset-tail LUTs in VIC bank 3 ($D608..$EFFF).
; $EE08-$EEF3 is reserved for Krill resident.
SINTAB		= $D608			; 320 bytes
invzl		= $DE08			; 128
ALOGTAB		= $DF00			; 256
invzh		= $E608			; 128
ALOGHI		= $E700			; 256
LOGTAB		= $EF00			; 256

; VIC-II hardware sprites in Bank 3 ($C800-$C9FF)
WPN_RAM		= $C800			; 4 body sprites (256 bytes)
WPN_FLASH	= $C900			; sprite 4 muzzle flash
WPN_FLASH2	= $C940			; sprite 5 chaingun R flash
WPN_EMUZ	= $C980			; sprite 6 enemy muzzle
WPN_SPLAT	= $C9C0			; sprite 7 impact splat
WPN_PTR0	= (WPN_RAM - $C000) / 64	; $20
WPN_PTR_FLASH	= (WPN_FLASH - $C000) / 64	; $24
WPN_PTR_FLASH2	= (WPN_FLASH2 - $C000) / 64	; $25
WPN_PTR_EMUZ	= (WPN_EMUZ - $C000) / 64	; $26
WPN_PTR_SPLAT	= (WPN_SPLAT - $C000) / 64	; $27

COL_WPN		= 0			; default black silhouette (room-adjusted)
COL_FX		= 1			; white
COL_FLASH_Y	= 7			; yellow
COL_FLASH_R	= 2			; red
COL_SPLAT_HIT	= 2			; red (blood)
COL_SPLAT_MISS	= 7			; yellow spark
COL_SUIT	= 5			; green border while radsuit active

; C64-private play BSS in the $08C0..$08F4 hole (above MOUSE_BSS_END, below RB_CELL)
C64_BSS_BASE	= $08C0
mouse_pb0	= C64_BSS_BASE
mouse_ok	= mouse_pb0 + 1
qs_cmd		= mouse_ok + 1
save_end	= qs_cmd + 1		; 2 bytes
joy_pins	= save_end + 2
kb_rows1	= joy_pins + 1
col_line	= kb_rows1 + 1
col_fx		= col_line + 1
col_wpn		= col_fx + 1
c64_spr_wpn	= col_wpn + 1
c64_spr_fr	= c64_spr_wpn + 1
c64_body_en	= c64_spr_fr + 1
c64_dx_0	= c64_body_en + 1	; 4 bytes
c64_dy_0	= c64_dx_0 + 4		; 4 bytes
c64_flash_x4	= c64_dy_0 + 4
c64_flash_x5	= c64_flash_x4 + 1
st_secrets	= c64_flash_x5 + 1
st_ms_l		= st_secrets + 1
st_ms_h		= st_ms_l + 1
st_tl		= st_ms_h + 1
st_th		= st_tl + 1
st_k		= st_th + 1
st_kt		= st_k + 1
st_i		= st_kt + 1
st_it		= st_i + 1
st_st		= st_it + 1
c64_bss_end	= st_st + 1
!if c64_bss_end > $08F5 {
	!error "C64 private BSS overlaps rb_n cell"
}
