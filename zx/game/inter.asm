; Level intermission (gbc/intermission.asm, itself Doom wi_stuff.c), after E1M1..E1M7:
;   1 stats    : name / "Finished"; Kills, Items, Secret count up (+2 % a tick, pistol every 4th tick,
;                barrel at the end of each, a second between), then Time and Par (+3 s a tick). Fire
;                skips to the final numbers, again goes on.
;   2 map      : the BBC port's line map with a splat on every finished level.
;   3 entering : "Entering" / next name, the "you are here" arrow blinking on the next level.
; A tick is 2 frames of 60 Hz. Called from the level change with the next level already loaded (disk
; build). The code is an overlay in GB bank 14 (ZX bank 6), drawing in screen 0: cpc/game/inter.asm with
; the map, sprites and save-under for the Spectrum screen (1bpp, colour per cell, none of it bright).
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "zx80.inc"
INCLUDE "ovgfx.inc"
INCLUDE "sndids.inc"
INCLUDE "map_fields.inc"
INCLUDE "en.inc"

DEF TICK_FR EQU 2
DEF PAUSE_TICKS EQU 30
DEF HIDDEN EQU $FF
DEF ROW_K EQU 6                     ; text is double height: the BBC card's rows
DEF ROW_I EQU 10
DEF ROW_S EQU 14
DEF ROW_T EQU 18
DEF ROW_P EQU 22
DEF COL_LABEL EQU 3
DEF COL_PCT EQU 17
DEF ST_PAUSE_K EQU 1
DEF ST_KILLS EQU 2
DEF ST_ITEMS EQU 4
DEF ST_SECRET EQU 6
DEF ST_WAIT EQU 10

SECTION "intersnap", ROMX              ; bank 3: bank 2 has no room, and this is cold

; Before LoadLevel resets them: the finished level's name and counters.
ImSnap::
IF DEF(DISK)
    ld a, [wLevel]
    ld [wImLast], a
    ld hl, wImNameA
    call ImCopyName
    ld a, [wKills]
    ld [wImFoundK], a
    ld a, [wStItems]
    ld [wImFoundI], a
    ld a, [wStSecrets]
    ld [wImFoundS], a
    call ImCountSecrets
    ld [wImTotS], a
    ld a, [wStSec]
    ld [wImSec], a
    ld a, [wStSec + 1]
    ld [wImSec + 1], a
ENDC
    ret

SECTION "interstub", ROM0

; After LoadLevel: the three screens. (The snapshot build has one level: nothing to show.)
ImRun::
IF DEF(DISK)
    call AllBlack
    ld a, 14
    call OvLoad
    ld a, 14
    ld [rROMB0], a
    call ImRunB
    jp AllBlack
ELSE
    ret
ENDC

IF DEF(DISK)
SECTION "intercount", ROMX
; -> A = secret triggers in the loaded map (the latch ORs $F0 into entered ones).
ImCountSecrets:
    ld a, [wMapHdr + H_NTRIGS]
    and a
    ret z
    ld [wLvN], a
    ld b, 0
    ld c, 0
.l:
    push bc
    ld a, F_TR_PURPOSE
    call MapGet
    pop bc
    and TRIG_PURPOSE_MASK
    cp TRIG_SECRET
    jr nz, .n
    inc b
.n:
    inc c
    ld a, [wLvN]
    cp c
    jr nz, .l
    ld a, b
    ret

SECTION "intercopy", ROM0              ; (the overlay calls this too)
; HL = destination (20 bytes): the level name at wMap + 23, in lower case (the font's small capitals,
; as all the intermission's text).
ImCopyName:
    ld de, wMap + 23
    ld b, 19
.l:
    ld a, [de]
    cp 'A'
    jr c, .put
    cp 'Z' + 1
    jr nc, .put
    add 32
.put:
    ld [hl+], a
    and a
    ret z
    inc de
    dec b
    jr nz, .l
    ld [hl], 0
    ret

SECTION "interres", WRAM0
wImNameA:  ds 20
wImLast:   ds 1
wImFoundK: ds 1
wImFoundI: ds 1
wImFoundS: ds 1
wImTotS:   ds 1
wImSec:    ds 2

SECTION "inter", ROMX, BANK[14]
INCLUDE "interov.inc"
ImFont:
INCLUDE "menufont.inc"

wImNameB:   ds 20
wImTgtK:    db 0
wImTgtI:    db 0
wImTgtS:    db 0
wImTgtT:    dw 0
wImTgtP:    dw 0
wImCntK:    db 0
wImCntI:    db 0
wImCntS:    db 0
wImCntT:    dw 0
wImCntP:    dw 0
wImState:   db 0
wImPause:   db 0
wImFr:      db 0                    ; frames within a tick
wImTick:    db 0
wImPadPrev: db 0
wImBlinkOn: db 0                    ; entering screen: 1 once the blink runs
wImShown:   db 0
wImDirty:   db 0
wImNode:    dw 0
wImDigits:  ds 6
wImRx:      db 0                    ; rectangle: byte column, line, bytes, lines
wImRy:      db 0
wImRw:      db 0
wImRh:      db 0
wImRMode:   db 0
wImUnder:   ds 6 * 16 + 2 * 8 + 6 * 2 + 2    ; map under "you are here" and the arrow, pixels and attributes

    OVGFX Im, 0

ImRunB:
    ld hl, wImNameB
    call ImCopyName
    call ImTargets
    call ImSetup

    ; ---- 1: stats
    call ImStatsText
    call ImResetCounts
    call ImPadSync
    call ImStatsLoop
    ld a, SND_SGCOCK
    call PlaySound

    ; ---- 2: the map with the splats
    call ImClear
    call ImDrawMap
    ld hl, wImNameA
    ld de, ImTxtFinished
    call ImCaption
    call ImSplats
    call ImPadSync
.w2:
    call ImFrame
    jr nc, .w2
    ld a, SND_SGCOCK
    call PlaySound

    ; ---- 3: entering
    call ImClear
    call ImDrawMap
    ld a, INK_RED
    ld [ImColour], a
    ld hl, ImTxtEntering
    ld d, 0
    call ImCentre
    ld a, INK_WHITE
    ld [ImColour], a
    ld hl, wImNameB
    ld d, 2
    call ImCentre
    call ImSplats
    call ImArrowSave
    xor a
    ld [wImTick], a
    ld [wImFr], a
    ld [wImShown], a
    inc a
    ld [wImBlinkOn], a
    call ImPadSync
.w3:
    call ImFrame
    jr nc, .w3
    ld a, SND_SGCOCK
    jp PlaySound

; HL = name (white, rows 0-1), DE = second line (red, rows 2-3).
ImCaption:
    push de
    ld a, INK_WHITE
    ld [ImColour], a
    ld d, 0
    call ImCentre
    pop hl
    ld a, INK_RED
    ld [ImColour], a
    ld d, 2
    jp ImCentre

; ---- screen 1 ----------------------------------------------------------------------------------

ImStatsLoop:
.f:
    call ImFrame                    ; carry: fire pressed
    jr nc, .noA
    ld a, [wImState]
    cp ST_WAIT
    ret z
    call ImFinishCounts
    ld a, SND_RXPLOD
    call PlaySound
    jr .dirty
.noA:
    ld a, [wImFr]
    cp TICK_FR
    jr c, .f
    xor a
    ld [wImFr], a
    ld hl, wImTick
    inc [hl]
    call ImStatsTick
.dirty:
    ld a, 1
    ld [wImDirty], a
    jr .f

ImResetCounts:
    ld a, HIDDEN
    ld [wImCntK], a
    ld [wImCntI], a
    ld [wImCntS], a
    ld [wImCntT + 1], a
    ld [wImCntP + 1], a
    ld a, ST_PAUSE_K
    ld [wImState], a
    ld a, PAUSE_TICKS
    ld [wImPause], a
    xor a
    ld [wImTick], a
    ld [wImBlinkOn], a
    ld [wImDirty], a
    ret

ImFinishCounts:
    ld a, [wImTgtK]
    ld [wImCntK], a
    ld a, [wImTgtI]
    ld [wImCntI], a
    ld a, [wImTgtS]
    ld [wImCntS], a
    ld a, [wImTgtT]
    ld [wImCntT], a
    ld a, [wImTgtT + 1]
    ld [wImCntT + 1], a
    ld a, [wImTgtP]
    ld [wImCntP], a
    ld a, [wImTgtP + 1]
    ld [wImCntP + 1], a
    ld a, ST_WAIT
    ld [wImState], a
    ret

; One tick of the state machine (odd states are pauses).
ImStatsTick:
    ld a, [wImState]
    cp ST_WAIT
    ret z
    bit 0, a
    jr z, .count
    ld hl, wImPause
    dec [hl]
    ret nz
.next:
    ld a, [wImState]
    inc a
    ld [wImState], a
    ld a, PAUSE_TICKS
    ld [wImPause], a
    ret
.count:
    ld a, [wImTick]
    and 3
    jr nz, .nosnd
    ld a, SND_PISTOL
    call PlaySound
.nosnd:
    ld a, [wImState]
    cp ST_KILLS
    ld hl, wImCntK
    ld de, wImTgtK
    jr z, .pct
    cp ST_ITEMS
    ld hl, wImCntI
    ld de, wImTgtI
    jr z, .pct
    cp ST_SECRET
    ld hl, wImCntS
    ld de, wImTgtS
    jr z, .pct
    jr .time
.pct:                               ; Doom: -1, then +2 a tick
    ld a, [hl]
    cp HIDDEN
    jr nz, .inc
    ld a, 1
    jr .add
.inc:
    add 2
.add:
    ld b, a
    ld a, [de]
    ld c, a
    ld a, b
    cp c
    jr c, .store
    ld [hl], c
    ld a, SND_RXPLOD
    call PlaySound
    jr .next
.store:
    ld [hl], a
    ret
.time:                              ; time and par together, +3 s each
    ld a, [wImCntT + 1]
    cp HIDDEN
    jr nz, .tinc
    xor a
    ld [wImCntT], a
    ld [wImCntT + 1], a
    ld [wImCntP], a
    ld [wImCntP + 1], a
    jr .tcheck
.tinc:
    ld hl, wImCntT
    ld de, wImTgtT
    call ImAdd3Clamp
    ld hl, wImCntP
    ld de, wImTgtP
    call ImAdd3Clamp
.tcheck:
    ld hl, wImCntT
    ld de, wImTgtT
    call ImEq16
    ret nz
    ld hl, wImCntP
    ld de, wImTgtP
    call ImEq16
    ret nz
    ld a, SND_RXPLOD
    call PlaySound
    jr .next

; [hl..hl+1] += 3, clamped to [de..de+1].
ImAdd3Clamp:
    ld a, [hl+]
    add 3
    ld c, a
    ld a, [hl]
    adc 0
    ld b, a
    ld a, [de]
    sub c
    inc de
    ld a, [de]
    sbc b
    jr nc, .keep
    ld a, [de]
    ld b, a
    dec de
    ld a, [de]
    ld c, a
.keep:
    ld a, b
    ld [hl-], a
    ld a, c
    ld [hl], a
    ret

ImEq16:
    ld a, [de]
    cp [hl]
    ret nz
    inc hl
    inc de
    ld a, [de]
    cp [hl]
    ret

ImTargets:
    ld a, [wImLast]
    ld c, a
    add a
    add c
    ld e, a
    ld d, 0
    ld hl, InterStats
    add hl, de
    ld a, [hl+]
    ld c, a
    ld a, [wImFoundK]
    call ImPercent
    ld [wImTgtK], a
    ld a, [hl+]
    ld c, a
    ld a, [wImFoundI]
    call ImPercent
    ld [wImTgtI], a
    ld a, [wImTotS]
    ld c, a
    ld a, [wImFoundS]
    call ImPercent
    ld [wImTgtS], a
    ld a, [wImSec]
    ld [wImTgtT], a
    ld a, [wImSec + 1]
    ld [wImTgtT + 1], a
    ld a, [hl]
    ld [wImTgtP], a
    xor a
    ld [wImTgtP + 1], a
    ret

; A = found, C = total -> A = percent (100 when the total is 0, at most 100). Keeps HL.
ImPercent:
    push hl
    ld b, a
    ld a, c
    and a
    jr z, .full
    ld a, b
    cp c
    jr nc, .full
    ld hl, 0
    ld de, 100
.m:
    ld a, b
    and a
    jr z, .md
    add hl, de
    dec b
    jr .m
.md:
    ld d, h
    ld e, l
    ld b, 0
    call Div24x8                    ; DE = B:D:E / C
    ld a, e
    pop hl
    ret
.full:
    pop hl
    ld a, 100
    ret

ImStatsText:
    ld hl, wImNameA
    ld de, ImTxtFinished
    call ImCaption                  ; (leaves red ink)
    ld d, ROW_K
    ld hl, ImTxtKills
    call ImLabel
    ld d, ROW_I
    ld hl, ImTxtItems
    call ImLabel
    ld d, ROW_S
    ld hl, ImTxtSecret
    call ImLabel
    ld d, ROW_T
    ld hl, ImTxtTime
    call ImLabel
    ld d, ROW_P
    ld hl, ImTxtPar
ImLabel:
    ld e, COL_LABEL
    push hl
    call ImAt
    pop hl
    jp ImText

ImTxtFinished: db "finished", 0
ImTxtEntering: db "entering", 0
ImTxtKills:    db "kills", 0
ImTxtItems:    db "items", 0
ImTxtSecret:   db "secret", 0
ImTxtTime:     db "time", 0
ImTxtPar:      db "par", 0

ImValues:
    ld a, INK_RED
    ld [ImColour], a
    ld a, [wImCntK]
    ld d, ROW_K
    call ImPutPct
    ld a, [wImCntI]
    ld d, ROW_I
    call ImPutPct
    ld a, [wImCntS]
    ld d, ROW_S
    call ImPutPct
    ld a, [wImCntT + 1]
    cp HIDDEN
    ret z
    ld hl, wImCntT
    ld d, ROW_T
    call ImPutTime
    ld hl, wImCntP
    ld d, ROW_P
    jp ImPutTime

; The value field is built right to left in wImDigits (6 characters), then drawn up to column
; COL_PCT. HL -> the last character.
ImFieldClear:
    ld hl, wImDigits
    ld b, 6
.c:
    ld [hl], ' '
    inc hl
    dec b
    jr nz, .c
    dec hl
    ret

; D = row: the field ends in column COL_PCT.
ImFieldDraw:
    ld e, COL_PCT - 5
    call ImAt
    ld hl, wImDigits
    ld b, 6
.d:
    ld a, [hl+]
    call ImChar
    dec b
    jr nz, .d
    ret

; A = percentage ($FF hidden), D = row.
ImPutPct:
    cp HIDDEN
    ret z
    push de
    ld c, a
    call ImFieldClear
    ld [hl], '%'
    dec hl
    ld a, c
    ld c, 0
.t:
    cp 10
    jr c, .o
    sub 10
    inc c
    jr .t
.o:
    add '0'
    ld [hl-], a
    ld a, c                         ; tens (0..10)
    and a
    jr z, .done
    cp 10
    jr nc, .hund
    add '0'
    ld [hl], a
    jr .done
.hund:
    ld [hl], '0'
    dec hl
    ld [hl], '1'
.done:
    pop de
    jr ImFieldDraw

; HL -> 16-bit seconds, D = row: "m:ss" / "mm:ss".
ImPutTime:
    push de
    ld a, [hl+]
    ld c, a
    ld b, [hl]
    ld d, 0                         ; minutes
.m:
    ld a, b
    and a
    jr nz, .sub
    ld a, c
    cp 60
    jr c, .md
.sub:
    ld a, c
    sub 60
    ld c, a
    ld a, b
    sbc 0
    ld b, a
    inc d
    jr .m
.md:
    call ImFieldClear
    ld a, c
    ld b, 0
.s10:
    cp 10
    jr c, .s1
    sub 10
    inc b
    jr .s10
.s1:
    add '0'
    ld [hl-], a
    ld a, b
    add '0'
    ld [hl-], a
    ld [hl], ':'
    dec hl
    ld a, d
    ld b, 0
.m10:
    cp 10
    jr c, .m1
    sub 10
    inc b
    jr .m10
.m1:
    add '0'
    ld [hl-], a
    ld a, b
    and a
    jr z, .done
    add '0'
    ld [hl], a
.done:
    pop de
    jr ImFieldDraw

; ---- per frame ---------------------------------------------------------------------------------

; One 60 Hz frame: values, blink. Carry = fire newly pressed.
ImFrame:
    call ImWait
    ld a, [wImDirty]
    and a
    jr z, .clean
    xor a
    ld [wImDirty], a
    call ImValues
.clean:
    ld hl, wImFr
    inc [hl]
    ld a, [wImBlinkOn]
    and a
    jr z, .pad
    ld a, [wImFr]
    cp TICK_FR
    jr c, .blink
    xor a
    ld [wImFr], a
    ld hl, wImTick
    inc [hl]
.blink:
    call ImBlink
.pad:
    ld a, [wPadLive]
    ld b, a
    di
    ld a, [wPadLatch]
    ld c, a
    xor a
    ld [wPadLatch], a
    ei
    ld a, [wImPadPrev]
    ld d, a
    ld a, b
    ld [wImPadPrev], a
    bit 4, d
    jr nz, .no                      ; held from before
    bit 4, b
    jr nz, .yes
    bit 4, c                        ; a tap shorter than a frame
    jr z, .no
.yes:
    scf
    ret
.no:
    and a
    ret

ImPadSync:
    ld a, [wPadLive]
    ld [wImPadPrev], a
    xor a
    ld [wPadLatch], a
    ld [wImFr], a
    ld [wImDirty], a
    ret

; ---- map, splats, arrow ------------------------------------------------------------------------

; Zero run length coded (0, n = n zero bytes; 0, 0 ends): the map's pixels, 32 bytes a line from
; IM_MAP_Y, then its attributes.
ImDrawMap:
    ld hl, InterMap
    ld de, OV_SCREEN + ((IM_MAP_Y & $C0) << 5) + ((IM_MAP_Y & 7) << 8) + ((IM_MAP_Y & $38) << 2)
    ld c, 32                        ; bytes left on this line
.b:
    ld a, [hl+]
    and a
    jr z, .run
    call .put
    jr .b
.run:
    ld a, [hl+]
    and a
    jr z, .attrs
    ld b, a
.z:
    xor a
    call .put
    dec b
    jr nz, .z
    jr .b
.put:
    ld [de], a
    inc e
    dec c
    ret nz
    ld c, 32
    ld a, e                         ; back to the line's start, one line down
    sub 32
    ld e, a
    jp ImDown
.attrs:
    ld hl, InterMapAttr
    ld de, OV_ATTRS + IM_MAP_Y / 8 * 32
.ab:
    ld a, [hl+]
    and a
    jr z, .arun
    ld [de], a
    inc de
    jr .ab
.arun:
    ld a, [hl+]
    and a
    ret z
    ld b, a
    xor a
.az:
    ld [de], a
    inc de
    dec b
    jr nz, .az
    jr .ab

; B = byte column, C = line -> DE = screen address. Clobbers A.
ImPos:
    ld a, c
    and 7
    ld d, a
    ld a, c
    and $C0
    rrca
    rrca
    rrca
    or d
    add HIGH(OV_SCREEN)
    ld d, a
    ld a, c
    and $38
    add a
    add a
    add b
    ld e, a
    ret

; B = byte column, C = line -> DE = attribute of its cell. Clobbers A.
ImAttrPos:
    ld a, c
    and $F8
    ld e, a
    ld d, 0
    sla e
    rl d
    sla e
    rl d
    ld a, e
    add b
    ld e, a
    ld a, d
    add HIGH(OV_ATTRS)
    ld d, a
    ret

; wImRy, wImRh -> B = character rows the rectangle touches.
ImRectRows:
    ld a, [wImRy]
    ld c, a
    ld a, [wImRh]
    add c
    dec a
    rrca
    rrca
    rrca
    and $1F
    ld b, a
    ld a, c
    rrca
    rrca
    rrca
    and $1F
    ld c, a
    ld a, b
    sub c
    inc a
    ld b, a
    ret

; HL = sprite (bytes wide, lines, pixels), B = byte column, C = line, A = 0: ORed in, its cells red ink
; (splat); 1: drawn whole, its cells white on black (arrow, "you are here").
ImSprite:
    ld [wImRMode], a
    ld a, b
    ld [wImRx], a
    ld a, c
    ld [wImRy], a
    ld a, [hl+]
    ld [wImRw], a
    ld a, [hl+]
    ld [wImRh], a
    call ImPos
    ld a, [wImRh]
    ld b, a
.line:
    push de
    ld a, [wImRw]
    ld c, a
.x:
    ld a, [wImRMode]
    and a
    ld a, [hl+]
    jr nz, .put
    push bc
    ld b, a
    ld a, [de]
    or b
    pop bc
.put:
    ld [de], a
    inc de
    dec c
    jr nz, .x
    pop de
    call ImDown
    dec b
    jr nz, .line
    ld a, [wImRx]
    ld b, a
    ld a, [wImRy]
    ld c, a
    call ImAttrPos
    call ImRectRows
.arow:
    push de
    ld a, [wImRw]
    ld c, a
.ax:
    ld a, [wImRMode]
    and a
    ld a, INK_WHITE
    jr nz, .st
    ld a, [de]
    and $38
    or INK_RED & 7
.st:
    ld [de], a
    inc de
    dec c
    jr nz, .ax
    pop de
    ld a, e
    add 32
    ld e, a
    jr nc, .n
    inc d
.n:
    dec b
    jr nz, .arow
    ret

; The rectangle wImRx / Ry / Rw / Rh between the screen and HL (pixels, then attributes).
; A = 0: screen -> HL; 1: HL -> screen. Returns HL past it.
ImRect:
    ld [wImRMode], a
    ld a, [wImRx]
    ld b, a
    ld a, [wImRy]
    ld c, a
    call ImPos
    ld a, [wImRh]
    ld b, a
.line:
    push de
    ld a, [wImRw]
    ld c, a
.x:
    call .xfer
    dec c
    jr nz, .x
    pop de
    call ImDown
    dec b
    jr nz, .line
    ld a, [wImRx]
    ld b, a
    ld a, [wImRy]
    ld c, a
    call ImAttrPos
    call ImRectRows
.arow:
    push de
    ld a, [wImRw]
    ld c, a
.ax:
    call .xfer
    dec c
    jr nz, .ax
    pop de
    ld a, e
    add 32
    ld e, a
    jr nc, .n
    inc d
.n:
    dec b
    jr nz, .arow
    ret
.xfer:
    ld a, [wImRMode]
    and a
    jr nz, .r
    ld a, [de]
    ld [hl+], a
    inc de
    ret
.r:
    ld a, [hl+]
    ld [de], a
    inc de
    ret

; A = level -> HL = its 7-byte node.
ImNodeAt:
    ld e, a
    ld d, 0
    ld hl, InterNodes
    ld b, 7
.m:
    add hl, de
    dec b
    jr nz, .m
    ret

ImSplats:
    ld c, 0
.n:
    push bc
    ld a, c
    call ImNodeAt
    ld a, [hl+]
    ld b, a
    ld c, [hl]
    ld hl, ImSplat
    xor a
    call ImSprite
    pop bc
    ld a, [wImLast]
    cp c
    ret z
    inc c
    jr .n

; The map under the arrow and text of the next level, and the node.
ImArrowSave:
    ld a, [wImLast]
    inc a
    call ImNodeAt
    inc hl
    inc hl
    ld a, l
    ld [wImNode], a
    ld a, h
    ld [wImNode + 1], a
    xor a
    ; fall through
; A = 0 save, 1 restore: text, then arrow, in wImUnder.
ImArrowXfer:
    push af
    call ImTextRect
    pop af
    push af
    ld hl, wImUnder
    call ImRect
    push hl
    call ImArrowRect
    pop hl
    pop af
    jp ImRect

; The rectangles (wImRx...) of the text and of the arrow.
ImTextRect:
    call ImNodeHL
    inc hl                          ; side, arrow x, y, text x, y
    inc hl
    inc hl
    ld a, 6
    ld b, 16
    jr ImSetRect
ImArrowRect:
    call ImNodeHL
    inc hl
    ld a, 2
    ld b, 8
ImSetRect:
    ld [wImRw], a
    ld a, b
    ld [wImRh], a
    ld a, [hl+]
    ld [wImRx], a
    ld a, [hl]
    ld [wImRy], a
    ret
ImNodeHL:
    ld a, [wImNode]
    ld l, a
    ld a, [wImNode + 1]
    ld h, a
    ret

; Shown while tick & 31 < 20.
ImBlink:
    ld a, [wImTick]
    and 31
    cp 20
    ld a, 0
    jr nc, .off
    inc a
.off:
    ld hl, wImShown
    cp [hl]
    ret z
    ld [hl], a
    and a
    ld a, 1
    jr z, ImArrowXfer               ; hide: the map back
    call ImNodeHL
    ld a, [hl+]                     ; side
    push af
    ld a, [hl+]
    ld b, a
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld d, a
    ld a, [hl]
    ld e, a                         ; B C = arrow x y, D E = text x y
    pop af
    push de
    and a
    ld hl, ImArrow0
    jr z, .arrow
    ld hl, ImArrow1
.arrow:
    ld a, 1
    call ImSprite
    pop de
    ld b, d
    ld c, e
    ld hl, ImHere
    ld a, 1
    jp ImSprite
ENDC
