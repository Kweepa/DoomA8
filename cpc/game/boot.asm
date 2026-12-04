; DOOM.BIN: AMSDOS loads it at &4000 (RUN"DOOM). The stub moves the loader to &C800, which stays put
; while every RAM page is filled from the disk, then the game starts. BootTable is filled in by
; tools/cpc_dsk.py: db RAM configuration, dw destination, dw first sector, db sectors; 0 ends it.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "fdc.inc"

IF DEF(DISK)
SECTION "bootstub", ROMX, BANK[31]
BootStub::
    di
    OUTI_PORT $7F8C                 ; mode 0, both ROMs off
    OUTI_PORT $7FC0
    ld e, 16                        ; all pens and the border black
.ink:
    ld b, $7F
    ld a, e
    OUTC_A
    ld a, $54
    OUTC_A
    dec e
    bit 7, e
    jr z, .ink
    ld hl, $4000 + (BootImage - BootStub)
    ld de, $C800
    ld bc, BootImageEnd - BootImage
    LDIR_
    jp $C800
BootImage::

LOAD "bootstage", WRAM0[$C800]
BootStage:
    ld sp, $C800
    ld hl, $8000                    ; variables start at zero: only the code in this page is loaded
    ld bc, $4000
.zero:
    ld [hl], 0
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .zero
    call BtStart
    ld hl, BootTable
.entry:
    ld a, [hl+]
    and a
    jr z, .go
    ld b, $7F
    OUTC_A
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a                         ; DE = destination
    push de
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a                         ; DE = first sector
    ld a, [hl+]
    ld b, a
    ld c, l
    ld a, h                         ; C / A = table position
    pop hl                          ; HL = destination
    push af
    push bc
    call BtRead
    pop bc
    pop af
    ld h, a
    ld l, c
    jr .entry
.go:
    call BtStop
    OUTI_PORT $7FC0
    jp Boot

    FDC_CODE Bt, 0
BtTrack:    db 0
BtSectorId: db 0
BootTable::  ds 10 * 6 + 1, 0
ENDL
BootImageEnd::
ENDC
