; BBC Master 128 placements. Sourced by mem.asm when PLATFORM = PLAT_BBC,
; in place of the A8 lines guarded by !if PLATFORM = PLAT_A8 there.
; Map: plan "Play-time memory" (src/bbc/README.md for the spike results).

; LO: leaves + IRQ + glue. QS_OVL overlays the leaves (restored from SWR).
LOCODE_BASE	= $0E00
QS_OVL		= $0E00

; Play block $CA00-$CFFF -> $3000-$35FF (page alignment kept).
A8_OFF		= -$9A00

; Heap grows down from here to end_game.
HEAP_LIM	= $8000

; Boot stages tab.prg here; a8_bind_tabs copies it before LoadLevel.
TAB_STAGE	= $7000

; AI banks link here (outside the SWR code bank, so genaimeta --link keeps
; $8000-$BFFF operands external).
AI_LINK_BASE	= $E000

; Viewport window (A8 values in mem.asm). 128x192 MODE 5 pixels = hires x 0..255
; (draw_line halves it), y 0..191. FOCAL 127 keeps the A8's horizontal FOV
; (atan(128/127) vs atan(96/100)) and is the largest that keeps invzh 8-bit.
SCREEN_CX	= 128
SCREEN_XMAX	= 256
SCREEN_CY	= 95
SCREEN_YMAX	= 192
SPLAT_HX_LIM	= 124			; half-x 0..123: splat_aim_half's +3 jitter stays under bit 7
CLIP_XMIN	= -128
CLIP_XMAX	= 127
CLIP_YMIN	= -96
CLIP_YMAX	= 95
FOCAL		= 127
LOG_FOCAL	= 224			; round(32*log2(127))
FOV_HALF	= 32			; yaw ticks ≈ atan(SCREEN_CX/FOCAL)
; Screen-space hit bands scaled by FOCAL 127/100.
SHOT_FAN_X	= 15
CHAIN_HIT_X	= 8
PISTOL_HIT_X	= 15
; Sprite (A8 PMG) coordinates -> viewport: the weapon stays bottom-centre
; (A8 visual centre 184 -> 128, bottom 250 -> 192). Projected sprites go
; through these both ways, so sy + VIEW_SPR_Y0 stays under 256.
VIEW_SPR_X0	= 56
VIEW_SPR_Y0	= 58

; HUD title "DoomBBC" (hud.asm), centred: (40 - 7) / 2.
HUD_TITLE_COL	= 16

; Low RAM above the A8 BSS.
HUD_SCR		= $0900			; 280 B text matrix
SOUND_TABLE	= $0A80			; SOUND_COUNT words

; Enemy knockback / damage source (enemy.asm, BBC only). $0A20-$0A7F is free.
; kb_dp[ENEMY_MAX = 24]: push direction octant << 5 | pending push 0..31.
KB_BSS		= $0A20
kb_dp		= KB_BSS
kb_acc_l	= KB_BSS + 24		; push tick accumulator ms
kb_acc_h	= KB_BSS + 25
kb_any		= KB_BSS + 26		; 1 = some enemy has a pending push
kb_tmp		= KB_BSS + 27
dmg_mode	= KB_BSS + 28		; bit0 push this damage, bit7 source is dmg_sx/dmg_sz (else the player)
dmg_sx		= KB_BSS + 29		; damage source (int world X/Z), set per damage_enemy call
dmg_sz		= KB_BSS + 30
; Level stats (bbcstats.asm): reset by init_rockets on every level load.
st_secrets	= KB_BSS + 31		; secret triggers entered
st_ms_l		= KB_BSS + 32		; level time: ms within the second
st_ms_h		= KB_BSS + 33
st_tl		= KB_BSS + 34		; level time: seconds
st_th		= KB_BSS + 35
; Scratch for rocket.asm rkt_circle and bbcstats.asm (low RAM, keeps the heap).
gc_cx	= KB_BSS + 36
gc_cxh	= KB_BSS + 37
gc_cy	= KB_BSS + 38
gc_cyh	= KB_BSS + 39
gc_ix	= KB_BSS + 40
gc_iy	= KB_BSS + 41
gc_dl	= KB_BSS + 42
gc_dh	= KB_BSS + 43
gc_tl	= KB_BSS + 44
gc_th	= KB_BSS + 45
gc_dx	= KB_BSS + 46
gc_dy	= KB_BSS + 47
gc_xal	= KB_BSS + 48
gc_xah	= KB_BSS + 49
gc_xbl	= KB_BSS + 50
gc_xbh	= KB_BSS + 51
gc_yal	= KB_BSS + 52
gc_yah	= KB_BSS + 53
gc_ybl	= KB_BSS + 54
gc_ybh	= KB_BSS + 55
st_k	= KB_BSS + 56
st_i	= KB_BSS + 57
st_it	= KB_BSS + 58
st_st	= KB_BSS + 59
st_a	= KB_BSS + 60
st_b	= KB_BSS + 61
st_hi	= KB_BSS + 62
st_col	= KB_BSS + 63
st_sy	= KB_BSS + 64
mc_on	= KB_BSS + 65
mc_t	= KB_BSS + 66
st_pk	= KB_BSS + 67
st_pi	= KB_BSS + 68
st_ps	= KB_BSS + 69
st_cur	= KB_BSS + 70
st_tg	= KB_BSS + 71
st_n	= KB_BSS + 72
st_row	= KB_BSS + 73
st_skip	= KB_BSS + 74
st_tc	= KB_BSS + 75		; time / par shown (16-bit each)
st_tt	= KB_BSS + 79		; time / par targets
st_crow	= KB_BSS + 83
st_lc	= KB_BSS + 84
sgl_c	= KB_BSS + 85
sgl_x	= KB_BSS + 86
sgl_y	= KB_BSS + 87
sgl_h	= KB_BSS + 88
sgl_t	= KB_BSS + 89
sgl_g	= KB_BSS + 90
sgl_n	= KB_BSS + 91
sgl_o	= KB_BSS + 92
sgl_bl	= KB_BSS + 93		; target buffer base (BUF_A / BUF_B)
sgl_bh	= KB_BSS + 94

; HAZEL $C000-$CD3F: same relative layout as the A8 tables.
sqlo		= $C000
sqhi		= $C200
negsqlo		= $C400
negsqhi		= $C600
ALOGHI		= $C800
LOGTAB		= $C900
SINTAB		= $CA00			; 320 bytes (COSTAB = SINTAB + 64 in mem.asm)
invzl		= $CB40			; 128
invzh		= $CBC0			; 128
ALOGTAB		= $CC40			; 256

; Not placed yet (Phase 2+): LINE_TAB / LINE_TAB_END, WPN_RAM / WPN_FLASH /
; WPN_FLASH2 / WPN_EMUZ / WPN_SPLAT, BMP_A / BMP_B, GAME_DL_STAGE /
; GAME_DL_N / GAME_DL_JVB.

; Quicksave (Phase 5). The QSAVE overlay (code + 640 B slot) loads at QS_OVL over
; the first QS_RESTORE_LEN bytes of LO, which hold only pure code and read-only
; data (line drawer, frame clear, sprite rects); bbc_qs_restore_leaves copies
; them back from the pristine copy in SWR 7.
QS_RESTORE_LEN	= $0700
BBC_QS_END	= QS_OVL + QS_RESTORE_LEN

; SWR bank 7 after boot: data $8000-$8CFF, then the quicksave / MOS-call areas.
B7_DATA_END	= $8d00
B7_PRISTINE	= $8d00			; QS_RESTORE_LEN bytes of LO from $0E00
B7_SWAP_ZP	= $9400			; ZP $00-$EF: MOS copy while the game runs
B7_SWAP_LO	= $9500			; $0400-$0CFF (9 pages)
B7_MOS_HW	= $9f00			; MOS hardware state at takeover (bbcboot.asm)
B7_SWAP_HZ	= $a000			; HAZEL (8 KB): MOS copy while the game runs
; B7_MOS_HW offsets
MHW_SV_IER	= 0
MHW_UV_IER	= 1
MHW_UV_ACR	= 2
MHW_SV_DDRA	= 3
MHW_ACCCON	= 4
MHW_ROMSEL	= 5
MHW_IRQ1V	= 6			; 2 bytes
MHW_BRKV	= 8			; 2 bytes
; Episode end -> *RUN !BOOT: settings carried across the reload (bbcboot.asm).
B7_PERSIST	= $9f10
PST_MAGIC	= $a5
PST_COMPLETE	= 1
PST_DIFF	= 2
PST_VOL		= 3

; Menu input settings (Options). Page 1, above where paged ROMs build error
; blocks ($0100) and far below the stack, so the boot's DFS loads leave them.
mouse_en	= $0140
joy_en		= $0141
