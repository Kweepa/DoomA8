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

; HUD title "DoomBBC" (hud.asm), centred: (40 - 7) / 2.
HUD_TITLE_COL	= 16

; Low RAM above the A8 BSS.
HUD_SCR		= $0900			; 280 B text matrix
SOUND_TABLE	= $0A80			; SOUND_COUNT words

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
PST_MOUSE	= 4
