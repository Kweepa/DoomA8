; Level and overlay loading from disk (disk builds). DiskDir is filled in by tools/cpc_dsk.py.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "fdc.inc"

SECTION "disk", ROM0

IF DEF(DISK)
    FDC_CODE Fd, 1

; A = GB bank 2..9: load that level into page 4, unless it is the one already there. Keeps nothing.
DiskLevel::
    ld hl, wPage4
    cp [hl]
    ret z
    ld [hl], a
    ; fall through to the read

; A = GB bank 13 / 14 (menu, intermission): the overlay into screen B's page. Always read.
OvLoad::
DiskRead:
    ld [rROMB0], a                  ; maps the page
    ld e, a
    ld d, 0
    ld hl, DiskDir
    add hl, de
    add hl, de
    add hl, de
    ld a, [hl+]
    ld e, a
    ld a, [hl+]
    ld d, a                         ; DE = first sector
    ld a, [hl]                      ; count
    push af
    push de
    call FdStart
    pop de
    pop af
    ld b, a
    ld hl, $4000
    call FdRead
    jp FdStop

DiskDir::   ds 16 * 3               ; per GB bank: dw first sector, db sectors

SECTION "diskvars", WRAM0
wPage4::    ds 1                    ; GB bank held by page 4 (0 none)
FdTrack:    ds 1
FdSectorId: ds 1
ENDC
