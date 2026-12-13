; Constants: the pinned GBC/CPC generators' equates, the GIME and PIA registers, this port's layout.
 SECTION "const", dp
 INCLUDE "a8const.inc"
 INCLUDE "map_fields.inc"
 INCLUDE "sndids.inc"
 INCLUDE "wpn_ids.inc"
 INCLUDE "cc3const.inc"

; View width in fat pixels: 160 (the game), or 112 (VIEW_FAT=112: the CPC's, for tools/cc3_diff.py).
 ifndef VIEW_FAT
VIEW_FAT equ 160
 endif
VIEW_COLS equ VIEW_FAT/4            ; view in 8-pixel units of the square (2 * VIEW_FAT) x 160 coordinates
VIEW_ROWS equ 20
VIEW_W  equ VIEW_COLS*8
VIEW_H  equ VIEW_ROWS*8
CX      equ VIEW_W/2
CY      equ VIEW_H/2
EYE_HEIGHT equ 3
FOCAL_HALF equ 58
ROWB    equ 80                      ; bytes a screen row
VIEW_B  equ VIEW_FAT/2              ; bytes of the view in a row
VIEW_X  equ (ROWB-VIEW_B)/2         ; the first
WPN_X   equ 12-VIEW_X               ; weapon art counts its columns from byte 12 of a row

JOY_RIGHT equ $01
JOY_LEFT  equ $02
JOY_UP    equ $04
JOY_DOWN  equ $08
JOY_A     equ $10
JOY_B     equ $20
JOY_SELECT equ $40
JOY_START equ $80

PR_N    equ 4
ITEM_FIREBALL equ 23
ITEM_CRACK equ 22
CRACK_MS equ 1000
CRACK_BORN equ 1
CRACK_HOLD equ 2

; pens beside 0 paper, 1 ink, 4 HUD paper, 6 HUD text, 9 surround, 15 weapon
PEN_RED equ 2                       ; (and 3, over ink)
PEN_FACE equ 7
PEN_YEL equ 8                       ; muzzle flashes, ammo, the yellow key
PEN_ARM equ 10
PEN_BLUE equ 11
PEN_HAIR equ 12

; physical 8K blocks (first of two) for SetBank, and the screens
BANK_LEVEL equ $34
BANK_ENT   equ $36
BANK_AI    equ $38
BANK_LOGIC equ $3A
SCR_A   equ $30
SCR_B   equ $32

; vertex record (16 bytes): view X Y Z, screen x y (words), front flag, outcode, fat x, y
VX      equ 0
VY      equ 2
VZ      equ 4
VSX     equ 6
VSY     equ 8
VF      equ 10
VOC     equ 11
VSX8    equ 12
VSY8    equ 13

; GIME
INIT0   equ $FF90
INIT1   equ $FF91                   ; bit 5 timer source, bit 0 MMU task
IRQEN   equ $FF92
FIRQEN  equ $FF93
TIMER   equ $FF94
VMODE   equ $FF98
VRES    equ $FF99
BORDER  equ $FF9A
VSTART  equ $FF9D
MMU0    equ $FFA0
MMU1    equ $FFA8
PAL     equ $FFB0
T0      equ $20                     ; INIT1 values: timer at 279 ns, task 0 / 1
T1      equ $21
PIA0    equ $FF00
PIA1    equ $FF20

; D = -D
NEGD macro
 nega
 negb
 sbca #0
 endm

; A = field \1 [B]. B kept, X clobbered.
MAPF macro
 ldx wFieldPtr+2*\1
 abx
 lda ,x
 endm

SEC macro
 orcc #1
 endm
CLC macro
 andcc #$FE
 endm
; Call a routine of another bank and put the caller's bank back. Carry and X, Y, U come back; D is lost.
FARC macro
 ldb <wBank
 pshs b
 ldb #\2
 jsr SetBankB
 jsr \1
 puls b
 jsr SetBankB
 endm
