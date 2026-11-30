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
