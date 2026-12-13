; Level intermission (gbc/intermission.asm, itself Doom wi_stuff.c), after E1M1..E1M7:
;   1 stats    : name / "Finished"; Kills, Items, Secret count up (+2 % a tick, pistol every 4th tick,
;                barrel at the end of each, a second between), then Time and Par (+3 s a tick). Fire
;                skips to the final numbers, again goes on.
;   2 map      : the BBC port's line map with a splat on every finished level.
;   3 entering : "Entering" / next name, the "you are here" arrow blinking on the next level.
; A tick is 2 frames of 60 Hz. Called from the level change with the next level already loaded (disk
; build). The code is an overlay in GB bank 14: screen B's page, drawing in screen A.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "ovgfx.inc"
INCLUDE "unpack.inc"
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
DEF COL_LABEL EQU 2
DEF INK_WHITE EQU $C0               ; both pixels of a byte in pen 1
DEF INK_RED EQU $0C                 ; pen 2
DEF IM_MAP_FILE EQU 15              ; DiskDir entry (tools/cpc_dsk.py MAP_SLOT)
DEF CAP_LINES EQU 34                ; the two caption rows and their outline
DEF CAP_BYTES EQU CAP_LINES * 80
DEF ROW_LINES EQU 18                ; a stats row and its outline
DEF ROW_BAND_BYTES EQU ROW_LINES * 80
DEF IM_SAVE_BYTES EQU CAP_BYTES + 5 * ROW_BAND_BYTES
DEF HERE_W EQU 14                   ; the outlined "you are here" and arrow, bytes by lines
DEF HERE_H EQU 18
DEF ARROW_W EQU 6
DEF ARROW_H EQU 10
DEF COL_PCT EQU 17
DEF ST_PAUSE_K EQU 1
DEF ST_KILLS EQU 2
DEF ST_ITEMS EQU 4
DEF ST_SECRET EQU 6
DEF ST_WAIT EQU 10

SECTION "interstub", ROM0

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

; HL = destination (20 bytes): the level name at wMap + 23.
ImCopyName:
    ld de, wMap + 23
    ld b, 19
.l:
    ld a, [de]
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
wImDrawn:   ds 7                    ; the values on screen: kills, items, secret, time, par
wImUnder:   ds HERE_W * HERE_H + ARROW_W * ARROW_H      ; map under "you are here" and the arrow

    OVGFX Im, 0
    ZXUNPACK Im

ImRunB:
    ld hl, wImNameB
    call ImCopyName
    call ImTargets
    call ImSetup
    ld a, IM_MAP_FILE               ; the inks are still black
    ld hl, IM_PACK_AT               ; the end of the page
    call DiskFile
    ld hl, IM_PACK_AT
    ld de, OV_SCREEN
    call ImUnpack
    call ImSaveMap

    ; ---- 1: stats
    call ImStatsText
    ld hl, InterPal
    call ImInks
    call ImResetCounts
    call ImPadSync
    call ImStatsLoop
    ld a, SND_SGCOCK
    call PlaySound

    ; ---- 2: the map with the splats
    call ImRestoreRows
    call ImSplats
    call ImPadSync
.w2:
    call ImFrame
    jr nc, .w2
    ld a, SND_SGCOCK
    call PlaySound

    ; ---- 3: entering
    ld a, INK_RED
    ld [wImC1], a
    ld a, INK_WHITE
    ld [wImC2], a
    ld hl, ImTxtEntering
    ld de, wImNameB
    call ImCapDraw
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

; HL = name (white), DE = second line (red).
ImCaption:
    ld a, INK_WHITE
    ld [wImC1], a
    ld a, INK_RED
    ld [wImC2], a
    ; fall through
; HL = first line, DE = second, in wImC1 / wImC2: the caption block at the top of the screen.
ImCapDraw:
    push de
    push hl
    call ImClearBits
    pop hl
    ld d, 0
    call ImPlaceCentre
    pop hl
    ld d, 8
    call ImPlaceCentre
    ld a, LOW(ImSaveBuf)
    ld [wImBg], a
    ld a, HIGH(ImSaveBuf)
    ld [wImBg + 1], a
    xor a
    ld [wImTop], a
    ld [wImCol0], a
    ld a, 16
    ld [wImH], a
    ld a, 20
    ld [wImNCols], a
    jp ImBlock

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
    ld hl, wImDrawn
    ld b, 7
    dec a                           ; HIDDEN: nothing drawn
.d:
    ld [hl+], a
    dec b
    jr nz, .d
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
    call ImCaption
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
    ; fall through
; HL = label, D = row: red, in the columns left of the values.
ImLabel:
    push de
    push hl
    call ImClearBits
    pop hl
    ld e, COL_LABEL
    ld d, 0
    call ImPlace
    pop de
    ld a, INK_RED
    ld [wImC1], a
    xor a
    ld [wImCol0], a
    ld a, 11
    ld [wImNCols], a
    ; fall through
; D = stats row: wImBits' first eight rows over that row of the map, columns wImCol0, wImNCols.
ImRowDraw:
    ld a, d
    add a
    add a
    add a
    ld [wImTop], a
    ld a, 8
    ld [wImH], a
    ld hl, ImSaveBuf + CAP_BYTES
    ld bc, ROW_BAND_BYTES
    ld a, d
.f:
    cp ROW_K
    jr z, .got
    add hl, bc
    sub 4                           ; the stats rows are four apart
    jr .f
.got:
    ld a, l
    ld [wImBg], a
    ld a, h
    ld [wImBg + 1], a
    jp ImBlock

ImTxtFinished: db "Finished", 0
ImTxtEntering: db "Entering", 0
ImTxtKills:    db "Kills", 0
ImTxtItems:    db "Items", 0
ImTxtSecret:   db "Secret", 0
ImTxtTime:     db "Time", 0
ImTxtPar:      db "Par", 0

; Only the values that changed.
ImValues:
    ld a, [wImCntK]
    ld hl, wImDrawn
    cp [hl]
    jr z, .i
    ld [hl], a
    ld d, ROW_K
    call ImPutPct
.i:
    ld a, [wImCntI]
    ld hl, wImDrawn + 1
    cp [hl]
    jr z, .s
    ld [hl], a
    ld d, ROW_I
    call ImPutPct
.s:
    ld a, [wImCntS]
    ld hl, wImDrawn + 2
    cp [hl]
    jr z, .t
    ld [hl], a
    ld d, ROW_S
    call ImPutPct
.t:
    ld a, [wImCntT + 1]
    cp HIDDEN
    ret z
    ld hl, wImDrawn + 3
    ld de, wImCntT
    call ImEq16
    jr z, .p
    ld hl, wImCntT
    ld a, [hl+]
    ld [wImDrawn + 3], a
    ld a, [hl-]
    ld [wImDrawn + 4], a
    ld d, ROW_T
    call ImPutTime
.p:
    ld hl, wImDrawn + 5
    ld de, wImCntP
    call ImEq16
    ret z
    ld hl, wImCntP
    ld a, [hl+]
    ld [wImDrawn + 5], a
    ld a, [hl-]
    ld [wImDrawn + 6], a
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
    push de
    call ImClearBits
    ld hl, wImDigits
    ld e, COL_PCT - 5
.d:
    ld a, [hl+]
    push hl
    push de
    ld d, 0
    call ImPutChar
    pop de
    pop hl
    inc e
    ld a, e
    cp COL_PCT + 1
    jr nz, .d
    pop de
    ld a, INK_WHITE
    ld [wImC1], a
    ld a, COL_PCT - 5
    ld [wImCol0], a
    ld a, 7                         ; one more for the outline
    ld [wImNCols], a
    jp ImRowDraw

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

; ---- splats, arrow -----------------------------------------------------------------------------

; B = byte column, C = line -> DE = screen address.
ImPos:
    ld a, c
    and 7
    add a
    add a
    add a
    add HIGH(OV_SCREEN)
    ld d, a
    ld a, c
    rrca
    rrca
    rrca
    and $1F                         ; character row
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    push de
    ld d, h                         ; x 16
    ld e, l
    add hl, hl
    add hl, hl                      ; x 64: + x 16 = x 80
    add hl, de
    pop de
    ld a, b
    add l
    ld e, a
    ld a, h
    adc d
    ld d, a
    ret

; HL = sprite (bytes wide, lines, then mask and pixels a byte), B = byte column, C = line.
ImSprite:
    push hl
    call ImPos
    pop hl
    ld a, [hl+]
    ld [wImSprW], a
    ld a, [hl+]
    ld b, a
.y:
    push de
    ld a, [wImSprW]
    ld c, a
.x:
    ld a, [de]
    and [hl]
    inc hl
    or [hl]
    inc hl
    ld [de], a
    inc de
    dec c
    jr nz, .x
    pop de
    call ImDown
    dec b
    jr nz, .y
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
    call ImArrowRects
    ld hl, wImUnder
    call ImSave
    call ImArrowRects2
    jp ImSave

; DE = screen, B = lines, C = bytes a line -> HL (moves on).
ImSave:
    push de
    ld a, c
.x:
    push af
    ld a, [de]
    ld [hl+], a
    inc de
    pop af
    dec a
    jr nz, .x
    pop de
    call ImDown
    dec b
    jr nz, ImSave
    ret

; The two rectangles: text, then arrow. -> DE, B = lines, C = bytes. Keep HL.
ImArrowRects:
    push hl
    ld a, [wImNode]
    ld l, a
    ld a, [wImNode + 1]
    ld h, a
    inc hl                          ; arrow side, x, y, text x, y
    inc hl
    inc hl
    ld a, [hl+]
    ld b, a
    ld c, [hl]
    call ImPos
    pop hl
    ld b, HERE_H
    ld c, HERE_W
    ret
ImArrowRects2:
    push hl
    ld a, [wImNode]
    ld l, a
    ld a, [wImNode + 1]
    ld h, a
    inc hl
    ld a, [hl+]
    ld b, a
    ld c, [hl]
    call ImPos
    pop hl
    ld b, ARROW_H
    ld c, ARROW_W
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
    jr z, .hide
    ld a, [wImNode]
    ld l, a
    ld a, [wImNode + 1]
    ld h, a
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
    call ImSprite
    pop de
    ld b, d
    ld c, e
    ld hl, ImHere
    jp ImSprite
.hide:
    call ImArrowRects
    ld hl, wImUnder
    call ImBlit
    call ImArrowRects2
    jp ImBlit

; ---- the map and the text over it --------------------------------------------------------------
;
; The map is a 16K screen image, packed on the disk, unpacked into screen A. The lines text will cover
; are copied to ImSaveBuf first (the caption's, then each stats row's), and text is composed with that
; copy a byte at a time: redrawing needs no erase, and counting numbers do not flicker.

ImSaveMap:
    ld hl, ImSaveBuf
    ld c, 0
    ld b, CAP_LINES
    call .band
    ld c, ROW_K * 8
.r:
    ld b, ROW_LINES
    push bc
    call .band
    pop bc
    ld a, c
    add 32
    ld c, a
    cp ROW_P * 8 + 32
    jr nz, .r
    ret
.band:                              ; C = line, B = lines
    push bc
    push hl
    ld b, 0
    call ImPos
    pop hl
    pop bc
    ld c, MN_ROW_BYTES
    jp ImSave

; The stats rows' map back, the caption left.
ImRestoreRows:
    ld hl, ImSaveBuf + CAP_BYTES
    ld c, ROW_K * 8
.r:
    push bc
    push hl
    ld b, 0
    call ImPos
    pop hl
    ld b, ROW_LINES
    ld c, MN_ROW_BYTES
    call ImBlit
    pop bc
    ld a, c
    add 32
    ld c, a
    cp ROW_P * 8 + 32
    jr nz, .r
    ret

ImClearBits:
    ld hl, wImBits
    ld bc, 16 * 20
.c:
    xor a
    ld [hl+], a
    dec bc
    ld a, b
    or c
    jr nz, .c
    ret

; HL = string, D = font row (0 / 8): centred on the 20 columns.
ImPlaceCentre:
    push hl
    ld b, 0
.len:
    ld a, [hl+]
    and a
    jr z, .got
    inc b
    jr .len
.got:
    ld a, 20
    sub b
    srl a
    ld e, a
    pop hl
    ; fall through
; HL = string, E = column, D = font row.
ImPlace:
    ld a, [hl+]
    and a
    ret z
    push hl
    push de
    call ImPutChar
    pop de
    pop hl
    inc e
    jr ImPlace

; A = character, E = column, D = font row: its 8 rows into wImBits (20 bytes a row).
ImPutChar:
    sub 32
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    ld bc, ImFont
    add hl, bc
    push hl
    ld a, d
    add a
    add a                           ; font row x 4
    ld l, a
    ld h, 0
    ld b, h
    ld c, l
    add hl, hl
    add hl, hl
    add hl, bc                      ; x 20
    ld d, 0
    add hl, de
    ld bc, wImBits
    add hl, bc
    ld d, h
    ld e, l
    pop hl
    ld b, 8
.r:
    ld a, [hl+]
    ld [de], a
    ld a, e
    add 20
    ld e, a
    ld a, d
    adc 0
    ld d, a
    dec b
    jr nz, .r
    ret

; A = text line + 2 -> HL = its 20 bytes of bits (a blank row above and below the text). Two screen
; lines a font row.
ImRowPtr:
    sub 2
    jr c, .blank
    ld c, a
    ld a, [wImH]
    add a
    ld b, a
    ld a, c
    cp b
    jr nc, .blank
    srl a
    add a
    add a
    ld l, a
    ld h, 0
    ld b, h
    ld c, l
    add hl, hl
    add hl, hl
    add hl, bc                      ; x 20
    ld bc, wImBits
    add hl, bc
    ret
.blank:
    ld hl, wImBlank
    ret

; Draw wImBits as a block of 2 * wImH lines from line wImTop + 1, double height, with black copies one
; pixel left, right, up and down under it: composed with the map saved at wImBg (80 bytes a line, from
; line wImTop), columns wImCol0 for wImNCols. Font rows 0-7 in ink wImC1, 8-15 in wImC2.
ImBlock:
    xor a
    ld [wImY], a
.line:
    call ImMasks
    call ImEmit
    ld a, [wImBg]
    add MN_ROW_BYTES
    ld [wImBg], a
    ld a, [wImBg + 1]
    adc 0
    ld [wImBg + 1], a
    ld a, [wImH]
    add a
    add 2
    ld b, a
    ld a, [wImY]
    inc a
    ld [wImY], a
    cp b
    jr nz, .line
    ret

; Line wImY of the block -> wImG (the glyphs' pixels), wImO (the outline's), in the block's columns.
ImMasks:
    ld a, [wImY]
    inc a                           ; this line
    call ImRowPtr
    ld de, wImG
    call ImRange
.g:
    ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .g
    ld a, [wImY]                    ; the line above
    call ImRowPtr
    ld de, wImO
    call ImRange
.u:
    ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .u
    ld a, [wImY]                    ; and below
    add 2
    call ImRowPtr
    ld de, wImO
    call ImRange
.d:
    ld a, [de]
    or [hl]
    ld [de], a
    inc hl
    inc de
    dec b
    jr nz, .d
    ld hl, wImG                     ; the copy one pixel right, left to right
    ld de, wImO
    call ImRange
    ld c, 0                         ; C = the byte to the left
.right:
    ld a, c
    rra                             ; carry: its last pixel
    ld a, [hl]
    ld c, a
    rra
    push bc
    ld b, a
    ld a, [de]
    or b
    ld [de], a
    pop bc
    inc hl
    inc de
    dec b
    jr nz, .right
    dec hl                          ; one pixel left, right to left; the glyphs cut out
    dec de
    ld a, [wImNCols]
    ld b, a
    ld c, 0                         ; C = the byte to the right
.left:
    ld a, c
    rla                             ; carry: its first pixel
    ld a, [hl]
    ld c, a
    rla
    push bc
    ld b, a
    ld a, [de]
    or b
    ld b, a
    ld a, c
    cpl
    and b
    ld [de], a
    pop bc
    dec hl
    dec de
    dec b
    jr nz, .left
    ret

; HL, DE -> column wImCol0 of their rows, B = wImNCols.
ImRange:
    ld a, [wImCol0]
    ld c, a
    ld b, 0
    add hl, bc
    ld a, c
    add e
    ld e, a
    ld a, d
    adc 0
    ld d, a
    ld a, [wImNCols]
    ld b, a
    ret

; One line of the block to the screen.
ImEmit:
    ld a, [wImY]
    cp 17                           ; output lines 1..16 are font rows 0..7
    ld a, [wImC1]
    jr c, .ink
    ld a, [wImC2]
.ink:
    ld [wImInk], a
    ld a, [wImCol0]
    add a
    add a
    ld b, a                         ; byte column: four a text column
    ld a, [wImY]
    ld c, a
    ld a, [wImTop]
    add c
    ld c, a
    call ImPos
    ld a, [wImCol0]
    add a
    add a
    ld c, a
    ld a, [wImBg]
    add c
    ld l, a
    ld a, [wImBg + 1]
    adc 0
    ld h, a
    ld a, [wImCol0]
    ld [wImI], a
    ld a, [wImNCols]
    ld [wImLeft], a
.col:
    push hl
    ld a, [wImI]
    ld c, a
    ld b, 0
    ld hl, wImG
    add hl, bc
    ld a, [hl]
    ld [wImGB], a
    ld hl, wImO
    add hl, bc
    ld a, [hl]
    ld [wImOB], a
    pop hl
    ld b, a
    ld a, [wImGB]
    or b
    jr nz, .text
    REPT 4
    ld a, [hl+]
    ld [de], a
    inc de
    ENDR
    jr .next
.text:
    ld b, 4                         ; bytes: two font pixels each
.px:
    push bc
    ld c, 0                         ; C = the glyph's pixels
    ld a, [wImGB]
    add a
    jr nc, .g1
    ld c, $AA
.g1:
    add a
    ld [wImGB], a
    jr nc, .g2
    ld a, c
    or $55
    ld c, a
.g2:
    ld b, 0                         ; B = the outline's
    ld a, [wImOB]
    add a
    jr nc, .o1
    ld b, $AA
.o1:
    add a
    ld [wImOB], a
    jr nc, .o2
    ld a, b
    or $55
    ld b, a
.o2:
    ld a, b
    or c
    cpl
    and [hl]                        ; the map where neither
    ld b, a
    ld a, [wImInk]
    and c
    or b                            ; black (pen 0) where only the outline
    ld [de], a
    inc hl
    inc de
    pop bc
    dec b
    jr nz, .px
.next:
    ld a, [wImI]
    inc a
    ld [wImI], a
    ld a, [wImLeft]
    dec a
    ld [wImLeft], a
    jr nz, .col
    ret

wImBits:  ds 16 * 20
wImBlank: ds 20
wImG:     ds 20
wImO:     ds 20
wImY:     db 0
wImH:     db 0
wImTop:   db 0
wImCol0:  db 0
wImNCols: db 0
wImBg:    dw 0
wImC1:    db 0
wImC2:    db 0
wImInk:   db 0
wImI:     db 0
wImLeft:  db 0
wImGB:    db 0
wImOB:    db 0
wImSprW:  db 0
ImSaveBuf:                          ; IM_SAVE_BYTES of the overlay's page past its end (not on the disk)
ASSERT ImSaveBuf + IM_SAVE_BYTES <= $8000
ASSERT ImSaveBuf <= IM_PACK_AT      ; the load must not reach the code
ENDC
