; Quicksave / quickload (A8 src/a8qsave.asm, poll_quick_keys in src/loader.asm), in battery-backed cart RAM.
; Start is the A8's Shift: Start + A = quicksave, Start + B = quickload. One slot. Dead: no save, a load works.
;
; Slot (QS_SIZE bytes at $A000, zero padded):
;   0 magic  1 version  2 checksum (16-bit sum of everything after it)  4 level  5 map sum (16-bit)
;   7 the QsInv fields, the QsWld fields, then the map payload columns of QsCols.
; The map sum (map_sums.inc, tools/gbc_genmap.py) is that of the cooked level: when the level was rebuilt since
; the save, only the inventory is restored (A8: when the map counts differ).
; Bump QS_VER when a field table changes: the battery RAM outlives the ROM.
;
; Differences from the A8 slot: elevators and their riders are plain data here, so a moving car is saved as it
; is and moves on (the A8 parks it at its stop); unfinished falls and the level statistics are kept too.

INCLUDE "hw.inc"
INCLUDE "map_fields.inc"
INCLUDE "en.inc"

DEF QS_SRAM   EQU $A000
DEF QS_SIZE   EQU 1024
DEF QS_MAGIC  EQU $A5
DEF QS_VER    EQU 1
DEF QS_SUM    EQU QS_SRAM + 2
DEF QS_LEVEL  EQU QS_SRAM + 4
DEF QS_MAP    EQU QS_SRAM + 5
DEF QS_FIELDS EQU QS_SRAM + 7

DEF rRAMG     EQU $0000                 ; MBC5: $0A enables the cart RAM
DEF rRAMB     EQU $4000

SECTION "qsave", ROMX

INCLUDE "map_sums.inc"                  ; QsMapSums (a word per level), QS_COLS_MAX

; Once per game frame, between LevelUpdate and WpnUpdate (ROM0 stub QuickKeys).
; A = 0, or level + 1: load that level, then call QuickRestoreB.
QuickKeysB::
    ld a, [wHP]
    and a
    call z, ReadJoy                     ; dead: UpdateMove has not read the pad
    ldh a, [hJoy]
    ld b, a
    ld hl, wQkPrev
    ld a, [hl]
    ld [hl], b
    cpl
    and b
    ld c, a                             ; buttons that went down this frame
    bit 4, b
    jr nz, .aHeld
    xor a
    ld [wQkMask], a
.aHeld:
    bit 7, b                            ; Start
    jr nz, .shift
    ld a, [wQkMask]                     ; the A of a save does not fire once Start is let go
    and a
    jr z, .none
    res 4, b
    ld a, b
    ldh [hJoy], a
    jr .none
.shift:
    res 4, b                            ; no shot while Start is down
    ld a, b
    ldh [hJoy], a
    bit 4, c
    jr nz, QsSave
    bit 5, c
    jr nz, QsVerify
.none:
    xor a
    ret

QsSave:
    ld a, 1
    ld [wQkMask], a
    ld a, [wHP]
    and a
    ret z                               ; dead: nothing to save (A = 0)
    call QsOpen
    ld hl, QS_SRAM
    ld bc, QS_SIZE
.clr:
    xor a
    ld [hl+], a
    dec bc
    ld a, b
    or c
    jr nz, .clr
    xor a
    ldh [hQsLoad], a
    ld a, [wLevel]
    ld [QS_LEVEL], a
    call QsMapSum
    ld a, l
    ld [QS_MAP], a
    ld a, h
    ld [QS_MAP + 1], a
    ld de, QS_FIELDS
    ld hl, QsInv
    call QsFields
    ld hl, QsWld
    call QsFields
    call QsColumns
    call QsSum
    ld a, l
    ld [QS_SUM], a
    ld a, h
    ld [QS_SUM + 1], a
    ld a, QS_VER
    ld [QS_SRAM + 1], a
    ld a, QS_MAGIC
    ld [QS_SRAM], a
    call QsCheck                        ; read it back
    ld a, QSM_SAVED
    jr z, QsDone
    ld a, QSM_FAIL
; A = message for HudUpdate. Returns A = 0 (nothing to load).
QsDone:
    ld [wQsMsg], a
    call QsClose
    xor a
    ret

QsVerify:
    call QsOpen
    call QsCheck
    ld a, QSM_NONE
    jr nz, QsDone
    call QsClose.keep                   ; B = level
    ld a, b
    inc a
    ret

; After LoadLevel. A = room to enter, D = its occupied triggers (EnterRoom clears them).
QuickRestoreB::
    call QsOpen
    ld a, 1
    ldh [hQsLoad], a
    ld de, QS_FIELDS
    ld hl, QsInv
    call QsFields
    call QsMapSum
    ld a, [QS_MAP]
    cp l
    jr nz, .inv
    ld a, [QS_MAP + 1]
    cp h
    jr nz, .inv
    ld hl, QsWld
    call QsFields
    call QsColumns
    ld hl, wEnState                     ; living enemies wake up idle at frame 0, hp kept
    ld bc, 0
.en:
    ld hl, wEnState
    add hl, bc
    ld a, [hl]
    cp EN_DYING
    jr nc, .enNx
    ld [hl], EN_IDLE
    xor a
    ld hl, wEnFrame
    add hl, bc
    ld [hl], a
    ld hl, wEnPainI
    add hl, bc
    ld [hl], a
.enNx:
    inc c
    ld a, c
    cp 24
    jr nz, .en
.inv:
    xor a                               ; A8 switch_weapon: at rest, ready to fire
    ld [wWpnTimer], a
    ld [wWpnAnim], a
    ld [wFlashTimer], a
    ld [wFireEvent], a
    ld [wPickupMs], a
    ld [wPickupMs + 1], a
    ld [wHurtMs], a
    ld [wHurtMs + 1], a
    ld [wDeadMs], a
    ld [wDeadMs + 1], a
    ld [wTurnFrac], a
    dec a
    ld [wPalRoom], a                    ; room numbers repeat between levels: rebuild the palettes
    ld a, QSM_LOADED
    ld [wQsMsg], a
    call QsClose
    ld a, [wTrigInside]
    ld d, a
    ld a, [wRoom]
    ret

QsOpen:
    xor a
    ld [rRAMB], a
    ld a, $0A
    ld [rRAMG], a
    ret

QsClose:
    ld a, [QS_LEVEL]
    ld b, a
.keep:
    xor a
    ld [rRAMG], a
    ret

; Z = the slot holds a save (magic, version, checksum, level); B = its level.
QsCheck:
    ld a, [QS_SRAM]
    cp QS_MAGIC
    ret nz
    ld a, [QS_SRAM + 1]
    cp QS_VER
    ret nz
    call QsSum
    ld a, [QS_SUM]
    cp l
    ret nz
    ld a, [QS_SUM + 1]
    cp h
    ret nz
    ld a, [QS_LEVEL]
    ld b, a
    cp MAP_NLEVELS
    jr nc, .bad
    xor a
    ret
.bad:
    or 1
    ret

; HL = sum of the slot after the checksum.
QsSum:
    ld hl, 0
    ld de, QS_LEVEL
    ld bc, QS_SIZE - (QS_LEVEL - QS_SRAM)
.l:
    ld a, [de]
    inc de
    add l
    ld l, a
    ld a, h
    adc 0
    ld h, a
    dec bc
    ld a, b
    or c
    jr nz, .l
    ret

; HL = QsMapSums[wLevel].
QsMapSum:
    ld a, [wLevel]
    add a
    ld c, a
    ld b, 0
    ld hl, QsMapSums
    add hl, bc
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ret

; HL = field table, DE = slot cursor (advances).
QsFields:
    ld a, [hl+]
    and a
    ret z
    ld c, a
    ld a, [hl+]
    ld b, [hl]
    inc hl
    push hl
    ld h, b
    ld l, a
    call QsCopy
    pop hl
    jr QsFields

; The map payload columns that play changes (WRAM bank 2), one byte per element of this map.
QsColumns:
    ld hl, QsCols
.l:
    ld a, [hl+]
    cp $FF
    ret z
    ld c, a
    ld a, [hl+]
    push hl
    push af
    ld b, 0
    ld hl, wMapHdr
    add hl, bc
    ld c, [hl]                          ; element count
    pop af
    add a
    ld l, a
    ld h, HIGH(wFieldPtr)
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ld a, 2
    ldh [rSVBK], a
    call QsCopy
    ld a, 1
    ldh [rSVBK], a
    pop hl
    jr .l

; C bytes between HL (game) and DE (slot), hQsLoad: 0 = to the slot, 1 = from it.
QsCopy:
    ld a, c
    and a
    ret z
    ldh a, [hQsLoad]
    and a
    jr nz, .ld
.st:
    ld a, [hl+]
    ld [de], a
    inc de
    dec c
    jr nz, .st
    ret
.ld:
    ld a, [de]
    ld [hl+], a
    inc de
    dec c
    jr nz, .ld
    ret

DEF QS_BYTES = 0
MACRO QsF                               ; \1 = bytes, \2 = address
    db \1
    dw \2
    DEF QS_BYTES += \1
ENDM

; Always restored.
QsInv:
    QsF 1, wHP
    QsF 1, wArmor
    QsF 1, wArmorKind
    QsF 1, wAmmoBul
    QsF 1, wAmmoShl
    QsF 1, wAmmoRkt
    QsF 1, wHaveWpn
    QsF 1, wWpnCur
    QsF 1, wHaveKeys
    QsF 1, wHavePack
    QsF 1, wPuKind
    QsF 2, wPuMs
    db 0

; Only when the map is the one the save was made on.
QsWld:
    QsF 1, wRoom
    QsF 7, wCamX                        ; wCamX, wCamY, wCamZ, wYaw
    QsF 8, wFloorY                      ; wFloorY .. wFallY0
    QsF 7, wKills                       ; level statistics: wKills .. wStSecrets
    QsF 32, wThTaken
    QsF 24, wEnX
    QsF 24, wEnY
    QsF 24, wEnZ
    QsF 24, wEnXL
    QsF 24, wEnZL
    QsF 24, wEnRoom
    QsF 24, wEnRot
    QsF 24, wEnDir
    QsF 24, wEnState
    QsF 24, wEnFrame
    QsF 24, wEnPainI
    QsF 24, wEnHp
    QsF 32, wElevY                      ; wElevY, wElevTgt, wElevAcc
    QsF 2, wOnElev                      ; wOnElev, wPrevElev
    QsF 17, wTrigInside                 ; wTrigInside .. wTrigHurtMs, the unhide timers
    db 0
ASSERT wYaw - wCamX == 6
ASSERT wFallY0 - wFloorY == 7
ASSERT wStSecrets - wKills == 6
ASSERT wElevAcc - wElevY == 16
ASSERT wPrevElev - wOnElev == 1
ASSERT wUhHi - wTrigInside == 13
ASSERT QS_FIELDS - QS_SRAM + QS_BYTES + QS_COLS_MAX <= QS_SIZE

; Header count, field: thing heights (cars carry them), trigger gates, door locks and hidden bits.
QsCols:
    db H_NTHINGS, F_TH_Y
    db H_NTRIGS, F_TR_PURPOSE
    db H_NDOORS, F_DOOR_KEY
    db H_NDOORS, F_DOOR_TYPE
    db $FF
