; Quicksave (Shift+S) / quickload (Shift+L), disk builds: A8 src/a8qsave.asm on the GBC's variables.
; All of it runs from &8000-&BFFF (tools/cpc_game.py RAM_CODE: the low 16K is full), so LoadLevel and
; the HUD bank can be called from here.
;
; Slot: QSAVE.DAT, two sectors (tools/cpc_dsk.py patches QsLba). The buffer is the weapon art buffer;
; WpnVideoInit reloads the art afterwards.
; The Spectrum +3 builds this file too (IF DEF(ZX)): Caps Shift + S / L, +3 ports and sector ids, the slot
; on the disk without a file (tools/zx_dsk.py), code and buffer in ZX bank 3 (zx/game/platform.asm).
;   0 magic  1 version  2 checksum (sum of the slot == 0)  3 level
;   4 the map's counts (MapCols order: doors, triggers, things, enemies)
;   then QsInv, QsWld, the map columns that change at run time (QsCols) and wTrigInside.
; A save whose counts do not match the reloaded map (the disk was rebuilt) restores the inventory only.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "map_fields.inc"
INCLUDE "en.inc"
INCLUDE "a8const.inc"
INCLUDE "cheats.inc"
INCLUDE "sndids.inc"

SECTION "qsave", ROM0                   ; (the Spectrum: ZX bank 3, with the HUD bank; tools/zx_game.py)

IF DEF(DISK)

DEF QS_MAGIC    EQU $A5
DEF QS_VER      EQU 1
DEF QS_SECTORS  EQU 2
DEF QS_BYTES    EQU QS_SECTORS * 512
DEF QS_NCOUNT   EQU 4
DEF QS_HDR      EQU 4 + QS_NCOUNT
IF DEF(ZX)
DEF qsBuf       EQU $F800           ; the top of bank 3 (a number: not relocated; tools/zx_dsk.py checks it is free)
ELSE
DEF qsBuf       EQUS "wWpnBuf"
ENDC

; Once per game frame. Scans Shift, S and L itself (KeyScan does not read L's line).
QuickPoll::
    call CheatRun
IF DEF(ZX)
    ld bc, $FDFE                    ; S bit 1
    IN_A_C
    ld d, a
    ld bc, $BFFE                    ; L bit 1
    IN_A_C
    ld e, a
    ld bc, $FEFE                    ; Caps Shift bit 0
    IN_A_C
    ld c, a
    ld b, 0                         ; B = 1 save, 2 load (0 bits = down)
    bit 0, c
    jr nz, .keys
    bit 1, d
    jr nz, .noS
    ld b, 1
.noS:
    bit 1, e
    jr nz, .keys
    ld b, 2
ELSE
    di
    OUTI_PORT $F40E                 ; AY register 14 (keyboard port)
    OUTI_PORT $F6C0
    OUTI_PORT $F600
    OUTI_PORT $F792                 ; PPI port A input
    ld a, $42                       ; line 2: shift 5
    call QsLine
    ld c, a
    ld a, $47                       ; line 7: S 4
    call QsLine
    ld d, a
    ld a, $44                       ; line 4: L 4
    call QsLine
    ld e, a
    OUTI_PORT $F782
    OUTI_PORT $F600
    ei
    ld b, 0                         ; B = 1 save, 2 load (0 bits = down)
    bit 5, c
    jr nz, .keys
    bit 4, d
    jr nz, .noS
    ld b, 1
.noS:
    bit 4, e
    jr nz, .keys
    ld b, 2
ENDC
.keys:
    ld hl, qsHeld                   ; one action per press
    ld a, b
    and a
    jr nz, .down
    ld a, [hl]
    ld [hl], 0
    dec a
    ret nz
    ld [wAccB], a                   ; S let go: the ticks it held since the last frame go too
    ret
.down:
    ld a, [hl]
    and a
    jr z, .new
    bit 0, b                        ; Shift+S still held: not a step backwards
    ret z
    xor a
    ld [wAccB], a
    ret
.new:
    ld [hl], b
    ld a, b
    dec a
    jr nz, .go
    ld a, [wHP]                     ; no saving a corpse
    and a
    ret z
.go:
IF DEF(ZX)
    ld a, b                         ; (the caller restores the bank)
    dec a
    jr nz, .load
    call QsSave
    jp InputReset
.load:
    call QsLoad
    jp InputReset
ELSE
    ld a, [wCurCfg]
    push af
    ld a, b
    dec a
    jr nz, .load
    call QsSave
    jr .done
.load:
    call QsLoad
.done:
    call WpnVideoInit
    pop af                          ; the bank that was mapped
    ld [wCurCfg], a
    ld b, $7F
    OUTC_A
    jp InputReset                   ; Shift+S is not a step backwards

QsLine:                             ; A = $40 + keyboard line -> A = its bits
    ld b, $F6
    OUTC_A
    ld b, $F4
    IN_A_C
    ret
ENDC

; HL = message -> the HUD message line.
QsSay:
    ld a, BANK(HudInitB)
    ld [rROMB0], a
    jp MsgShow

; ---- cheats ----------------------------------------------------------------------------------

; The typed cheats (cheats.asm); messages and the map warp are done from here.
CheatRun:
IF !DEF(ZX)                         ; (on the ZX, the same bank, and the caller restores it)
    ld a, [wCurCfg]
    push af
    ld a, BANK(CheatPoll)
    ld [rROMB0], a
ENDC
    call CheatPoll
    and a
    call nz, CheatAct
IF !DEF(ZX)
    pop af                          ; the bank that was mapped
    ld [wCurCfg], a
    ld b, $7F
    OUTC_A
ENDC
    ret

CheatAct:                           ; A = CheatPoll's result
    cp CK_GODON
    jr nc, .said
    dec a                           ; a level
IF DEF(ZX)
    call ZxQsLoadLevel
ELSE
    call LoadLevel
ENDC
    call QsWarped
    jp InputReset
.said:
    ld hl, QsMsgKfa
    ld b, SND_WPNUP
    cp CK_KFA
    jr z, .play
    ld hl, QsMsgGodOn
    ld b, SND_ITEMUP
    cp CK_GODON
    jr z, .play
    ld hl, QsMsgGodOff
.play:
    push bc
    call QsSay
    pop bc
    ld a, b
    jp PlaySound

QsWarped:                           ; A8 apply_map: the loadout and the keys stay
    call HudInit
    ld a, $FF
    ld [wPalRoom], a
    call HudUpdate
    ld hl, QsMsgMap
    jp QsSay

; ---- save ------------------------------------------------------------------------------------

QsSave:
    ld hl, qsBuf
    ld bc, QS_BYTES
.zero:
    xor a
    ld [hl+], a
    dec bc
    ld a, b
    or c
    jr nz, .zero
    ld a, QS_MAGIC
    ld [qsBuf], a
    ld a, QS_VER
    ld [qsBuf + 1], a
    ld a, [wLevel]
    ld [qsBuf + 3], a
    call QsCounts
    ld de, qsBuf + 4
    ld hl, qsCnt
    ld bc, QS_NCOUNT
    LDIR_
    xor a
    ld [qsDir], a
    ld de, qsBuf + QS_HDR
    ld hl, QsInv
    call QsTab
    ld hl, QsWld
    call QsTab
    call QsColumns
    ld hl, wTrigInside
    ld bc, 1
    call QsCopy
    call QsSum                      ; the checksum byte is still 0
    ld b, a
    xor a
    sub b
    ld [qsBuf + 2], a
    call QsWrite
    ld hl, QsMsgFail
    jr c, .say
    ld hl, QsMsgSaved
.say:
    jp QsSay

; ---- load ------------------------------------------------------------------------------------

QsLoad:
    call FdStart
    ld a, [QsLba]
    ld e, a
    ld a, [QsLba + 1]
    ld d, a
    ld b, QS_SECTORS
    ld hl, qsBuf
    call FdRead
    call FdStop
    ld a, [qsBuf]
    cp QS_MAGIC
    jr nz, .none
    ld a, [qsBuf + 1]
    cp QS_VER
    jr nz, .none
    ld a, [qsBuf + 3]
    cp MAP_NLEVELS
    jr nc, .none
    call QsSum
    and a
    jr z, .good
.none:
    ld hl, QsMsgNone
    jp QsSay
.good:
    call WpnInit                    ; a fresh loadout (and no death in progress), then the level
    ld a, [qsBuf + 3]
IF DEF(ZX)
    call ZxQsLoadLevel              ; LoadLevel leaves the level bank mapped, over this code
ELSE
    call LoadLevel
ENDC
    call HudInit
    ld a, 1
    ld [qsDir], a
    ld de, qsBuf + QS_HDR
    ld hl, QsInv
    call QsTab
    call QsCounts                   ; is this the map the save was made on?
    ld hl, qsCnt
    ld bc, qsBuf + 4
    REPT QS_NCOUNT
    ld a, [bc]
    cp [hl]
    jr nz, .refresh
    inc bc
    inc hl
    ENDR
    ld hl, QsWld
    call QsTab
    call QsColumns
    push de
    ld a, [wRoom]
IF DEF(ZX)
    call ZxQsEnterRoom              ; mesh and collision cache (clears wTrigInside)
ELSE
    call EnterRoom                  ; mesh and collision cache (clears wTrigInside)
ENDC
    pop de
    ld hl, wTrigInside
    ld bc, 1
    call QsCopy
    ld a, [wEnN]                    ; living enemies wake up idle at frame 0, hp kept
    and a
    jr z, .floor
    ld b, a
    ld c, 0
.en:
    ld e, c
    ld d, 0
    ld hl, wEnState
    add hl, de
    ld a, [hl]
    cp EN_DYING
    jr nc, .enNext
    ld [hl], EN_IDLE
    ld hl, wEnFrame
    add hl, de
    ld [hl], 0
    ld hl, wEnPainI
    add hl, de
    ld [hl], 0
.enNext:
    inc c
    dec b
    jr nz, .en
.floor:
    ld a, [wCamY + 1]
    sub EYE_HEIGHT
    ld [wFloorY], a
    xor a
    ld [wFloorYL], a
    ld [wFloorSlope], a
    ld [wFalling], a
    ld [wFallVL], a
    ld [wFallVH], a
    ld [wFallAcc], a
    ld a, $FF
    ld [wOnElev], a
    ld [wPrevElev], a
.refresh:
    ld a, $FF
    ld [wPalRoom], a
    call HudUpdate
    ld hl, QsMsgLoaded
    jp QsSay

; ---- packing ---------------------------------------------------------------------------------

; HL = table of dw length, dw address; 0 ends it. DE = slot cursor.
QsTab:
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld b, a
    or c
    ret z
    ld a, [hl+]
    ld [qsTmp], a
    ld a, [hl+]
    push hl
    ld h, a
    ld a, [qsTmp]
    ld l, a
    call QsCopy
    pop hl
    jr QsTab

; BC bytes between the variable at HL and the slot at DE (qsDir 0 = into the slot). DE advances.
QsCopy:
    ld a, [qsDir]
    and a
    jr nz, .out
    LDIR_
    ret
.out:
    EXDEHL
    LDIR_
    EXDEHL
    ret

; The map counts of the columns, into qsCnt.
QsCounts:
    ld a, [wMapHdr + H_NDOORS]
    ld [qsCnt], a
    ld a, [wMapHdr + H_NTRIGS]
    ld [qsCnt + 1], a
    ld a, [wMapHdr + H_NTHINGS]
    ld [qsCnt + 2], a
    ld a, [wMapHdr + H_NENEMIES]
    ld [qsCnt + 3], a
    ret

QsColumns:
    ld hl, QsCols
.col:
    ld a, [hl+]                     ; field
    and a
    ret z
    add a
    ld c, a
    ld a, [hl+]                     ; which count
    push hl
    push de
    ld e, a
    ld d, 0
    ld hl, qsCnt
    add hl, de
    ld a, [hl]
    ld [qsTmp], a
    ld b, 0
    ld hl, wFieldPtr
    add hl, bc
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    pop de
    ld a, [qsTmp]
    and a
    jr z, .none
    ld c, a
    ld b, 0
    call QsCopy
.none:
    pop hl
    jr .col

; -> A = 8-bit sum of the slot.
QsSum:
    ld hl, qsBuf
    ld bc, QS_BYTES
    ld d, 0
.s:
    ld a, [hl+]
    add d
    ld d, a
    dec bc
    ld a, b
    or c
    jr nz, .s
    ld a, d
    ret

; ---- disk ------------------------------------------------------------------------------------

; The slot -> its sectors. Carry = failed (write protected, no disk): three tries, then give up.
QsWrite:
    call FdStart
    ld a, [QsLba]
    ld e, a
    ld a, [QsLba + 1]
    ld d, a
    ld hl, qsBuf
    ld b, QS_SECTORS
.next:
    ld c, 3
.try:
    push bc
    push de
    push hl
    call QsSector
    jr nc, .ok
    call FdRecal
    pop hl
    pop de
    pop bc
    dec c
    jr nz, .try
    call FdStop
    scf
    ret
.ok:
    pop de                          ; (the old source: HL is past the sector)
    pop de
    pop bc
    inc de
    dec b
    jr nz, .next
    call FdStop
    and a
    ret

; DE = LBA, HL = 512 bytes (advances). Carry = the controller reported an error.
QsSector:
    push hl
    ld c, 0                         ; C = track
.t:
    ld a, d
    and a
    jr nz, .sub
    ld a, e
    cp 9
    jr c, .got
.sub:
    ld a, e
    sub 9
    ld e, a
    ld a, d
    sbc 0
    ld d, a
    inc c
    jr .t
.got:
    ld a, e
IF DEF(ZX)
    inc a                           ; +3 sector ids 1-9
ELSE
    add $C1
ENDC
    ld [qsId], a
    ld a, c
    ld [qsTrack], a
    ld a, $0F                       ; seek
    call FdCmd
    xor a
    call FdCmd
    ld a, [qsTrack]
    call FdCmd
    call FdSeekEnd
    ld a, $45                       ; write data, one sector
    call FdCmd
    xor a
    call FdCmd
    ld a, [qsTrack]
    call FdCmd
    xor a
    call FdCmd
    ld a, [qsId]
    call FdCmd
    ld a, 2
    call FdCmd
    ld a, [qsId]
    call FdCmd
    ld a, $2A
    call FdCmd
    pop hl
    di                              ; a byte every 32 us
    ld a, $FF
    call FdCmd                      ; execution starts
IF DEF(ZX)
    ld bc, $2FFD
.byte:
    IN_A_C
    db $F2                          ; jp p, .byte
    dw .byte
    and $20
    jr z, .done
    ld b, $3F
    ld a, [hl+]
    OUTC_A
    ld b, $2F
    jp .byte
ELSE
    ld bc, $FB7E
.byte:
    IN_A_C
    db $F2                          ; jp p, .byte
    dw .byte
    and $20
    jr z, .done
    inc c
    ld a, [hl+]
    OUTC_A
    dec c
    jp .byte
ENDC
.done:
    ei
    push hl
    call FdIn                       ; ST0
    call FdIn                       ; ST1: bit 7 (end of cylinder) is normal without TC
    and $7F
    ld d, a
    call FdIn                       ; ST2
    or d
    ld d, a
    push de
    call FdDrain
    pop de
    pop hl
    ld a, d
    and a
    ret z                           ; (carry clear)
    scf
    ret

; ---- data ------------------------------------------------------------------------------------

MACRO QSF                           ; address, length
    dw \2, \1
ENDM

; Always restored: health .. secrets (contiguous), backpack / armour kind / powerup, key cards.
QsInv:
    QSF wHP, 15
    QSF wHavePack, 5
    QSF wHaveKeys, 1
    dw 0
; Restored onto the same map: view, room, triggers, pickups and enemies, lifts, unhide timers.
QsWld:
    QSF wCamX, 7
    QSF wRoom, 1
    QSF wTrigSeen, 1
    QSF wKeyUseWas, 1
    QSF wThTaken, 393
    QSF wEnDir, 72
    QSF wElevY, 32
    QSF wUhTag, 13
    dw 0
ASSERT wAmmoRkt + 1 - wHP == 15
ASSERT wPuMs + 2 - wHavePack == 5
ASSERT wYaw + 1 - wCamX == 7
ASSERT wEnPainI + 24 - wThTaken == 393
ASSERT wEnAtk + 24 - wEnDir == 72
ASSERT wElevAcc + 16 - wElevY == 32
ASSERT wUhHide + 1 - wUhTag == 13

; Map columns the game writes: field, count index (qsCnt).
QsCols:
    db F_DOOR_KEY, 0
    db F_DOOR_TYPE, 0
    db F_TR_PURPOSE, 1
    db F_TH_Y, 2
    db 0

QsMsgSaved:  db "quicksaved", 0
QsMsgLoaded: db "quickloaded", 0
QsMsgNone:   db "no quicksave", 0
QsMsgFail:   db "save failed", 0
QsMsgMap:    db "change map", 0
QsMsgGodOn:  db "godmode on", 0
QsMsgGodOff: db "godmode off", 0
QsMsgKfa:    db "keys, full ammo", 0

IF !DEF(ZX)                         ; the Spectrum's is resident (zx/game/disk.asm): the build patches it there
QsLba::      dw 0                   ; first sector of QSAVE.DAT (tools/cpc_dsk.py)
ENDC
qsHeld:      db 0
qsDir:       db 0
qsTmp:       db 0
qsId:        db 0
qsTrack:     db 0
qsCnt:       ds QS_NCOUNT, 0
ENDC
