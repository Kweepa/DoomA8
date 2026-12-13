; Apple IIe placements. Sourced by mem.asm when PLATFORM = PLAT_A2, in place of the
; A8 lines guarded by !if PLATFORM = PLAT_A8 there. The viewport constants are the
; A8's (96x128, FOCAL 100). Memory plan: src/a2/README.md.
;
; Main language card ($D000-$FFFF): everything both main and aux code use, because
; zero page, stack and the language card are all that RAMRD / RAMWRT leave alone.
;   $D000-$D8FF  the BBC / A8 low BSS ($0400-$0CFF + LOW_OFF)
;   $D900-$DEFF  play block
;   $DF00-$E3FF  bank thunks (tools/build_a2.py)
;   $E400-       heap, growing down from HEAP_LIM
LOW_OFF		= $cc00
A8_OFF		= $d900 - $ca00
THUNK_BASE	= $df00
THUNK_END	= $e400
HEAP_LIM	= $fff0

; Read-only tables at the same address in main and aux (the BBC's HAZEL layout).
sqlo		= $0800
sqhi		= $0a00
negsqlo		= $0c00
negsqhi		= $0e00
ALOGHI		= $1000
LOGTAB		= $1100
SINTAB		= $1200			; 320 bytes
invzl		= $1340			; 128
invzh		= $13c0			; 128
ALOGTAB		= $1440			; 256
A2_TABLES_END	= $1540

LOCODE_BASE	= A2_TABLES_END		; main code up to the first hi-res page
MAIN_BASE	= $6000
AUX_END		= $6000
AUX_BASE	= $2000			; to $5FFF: clear of every main code address, so the
					; build can tell the sides apart (menus reload the game)

; AI banks link here: I/O, so no operand of the game falls in the linked range.
AI_LINK_BASE	= $c000
; The quicksave overlay and boot staging are not placed yet.
QS_OVL		= $b000
QS_RESTORE_LEN	= $0700
BBC_QS_END	= QS_OVL + QS_RESTORE_LEN
TAB_STAGE	= $7000

BMP_DRAW_W	= 24			; viewport A8 byte columns (a8stamp.asm stamp_anchor clamp)
HUD_TITLE_COL	= 16
HUD_SCR		= $0900 + LOW_OFF	; 280 B text matrix
SOUND_TABLE	= $0a80 + LOW_OFF

!source "gameplay_bss.asm"

mouse_en	= $0140
joy_en		= $0141
; Typed keys for the cheats: a2input.asm (main) puts them in, a2auxstubs.asm (aux) takes them.
A2_KEYQ_N	= 4			; a power of two
a2_keyhead	= $0142
a2_keytail	= $0143
a2_keyq		= $0144			; A2_KEYQ_N bytes
a2_msg		= $0150			; a cheat message, for the HUD (main) to read

; Level store in auxiliary memory (tools/build_a2.py), read by LoadPrg.
STORE_BASE	= $6000
