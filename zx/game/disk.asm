; +3 disk loading (disk build): the uPD765 polled at &2FFD (status) / &3FFD (data), motor on &1FFD bit 3;
; the CPC's loader (cpc/game/fdc.inc, disk.asm) with those ports and +3 sector ids 1-9. LBA = track * 9 +
; id - 1. Interrupts are off while a sector transfers (~25 ms).
;
; The block "diskboot" (in bank 2) is also in the boot sector: the +3 Loader runs that sector at &FE10,
; which copies the block to its place and jumps to BootLoader. That fills banks 2, 5, 7, 1, 3, 4 from the
; disk (BootTable, written by tools/zx_dsk.py) and starts the game. Reading bank 2 writes the block over
; itself with the same bytes; FdTrack / FdSectorId, which differ, are in screen 0's top left byte column
; (black there, menu and game). Levels (bank 0) and the menu / intermission (bank 6) are read when needed
; (DiskDir).
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "zx80.inc"

DEF FD_MOTOR EQU $0C                ; &1FFD: normal paging, ROM high bit, motor on
DEF FD_IDLE EQU $04                 ;        motor off
DEF FdTrack EQU $4000
DEF FdSectorId EQU $4100

IF DEF(DISK)
SECTION "diskboot", ROM0
BootLoader::
    ld hl, $5800                    ; screen 0 black: whatever the loader writes into it does not show
    ld de, $5801
    ld bc, $2FF
    ld [hl], 0
    LDIR_
    xor a
    OUTN_A $FE
    call FdStart
    ld hl, BootTable
.entry:
    ld a, [hl+]
    and a
    jr z, .go
    ld bc, $7FFD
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
    pop hl
    push af
    push bc
    call FdRead
    pop bc
    pop af
    ld h, a
    ld l, c
    jr .entry
.go:
    call FdStop
    jp Boot

FdCmd::                              ; A = command / parameter byte
    ld e, a
    ld bc, $2FFD
.w:
    IN_A_C
    and $C0
    cp $80
    jr nz, .w
    ld b, $3F
    ld a, e
    OUTC_A
    ret

FdIn::                               ; -> A = next result byte
    ld bc, $2FFD
.w:
    IN_A_C
    and $C0
    cp $C0
    jr nz, .w
    ld b, $3F
    IN_A_C
    ret

FdDrain::                            ; the rest of a result phase
    ld bc, $2FFD
.w:
    IN_A_C
    bit 7, a
    jr z, .w
    bit 6, a
    ret z
    ld b, $3F
    IN_A_C
    jr FdDrain

FdDelay:                            ; A = tenths of a second, roughly
.o:
    ld bc, $2C00
.i:
    dec bc
    ld e, a
    ld a, b
    or c
    ld a, e
    jr nz, .i
    dec a
    jr nz, .o
    ret

FdSeekEnd::                          ; sense interrupt until the seek / recalibrate ends
    ld a, $08
    call FdCmd
    call FdIn
    ld d, a                         ; ST0
    cp $80
    jr z, FdSeekEnd
    call FdIn                       ; cylinder
    bit 5, d
    jr z, FdSeekEnd
    ret

; Motor on, spin up, recalibrate.
FdStart::
    ld bc, $1FFD
    ld a, FD_MOTOR
    OUTC_A
    ld a, 10
    call FdDelay
    ld a, $03                       ; specify: step rate, head times, no DMA
    call FdCmd
    ld a, $AF
    call FdCmd
    ld a, $03
    call FdCmd
    ; fall through
FdRecal::
    ld a, $07
    call FdCmd
    xor a
    call FdCmd
    jp FdSeekEnd

FdStop::
    ld bc, $1FFD
    ld a, FD_IDLE
    OUTC_A
    ret

; DE = LBA, B = sectors, HL = destination (advances). Retries until it succeeds.
FdRead::
    push bc
    push de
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
    inc a
    ld [FdSectorId], a
    ld a, c
    ld [FdTrack], a
.retry:
    ld a, $0F                       ; seek
    call FdCmd
    xor a
    call FdCmd
    ld a, [FdTrack]
    call FdCmd
    call FdSeekEnd
    ld a, $46                       ; read data, one sector
    call FdCmd
    xor a
    call FdCmd
    ld a, [FdTrack]
    call FdCmd
    xor a
    call FdCmd
    ld a, [FdSectorId]
    call FdCmd
    ld a, 2
    call FdCmd
    ld a, [FdSectorId]
    call FdCmd
    ld a, $2A
    call FdCmd
    pop hl
    push hl
    di
    ld a, $FF
    call FdCmd                      ; execution starts
    ld bc, $2FFD
.byte:
    IN_A_C
    db $F2                          ; jp p, .byte
    dw .byte
    and $20
    jr z, .done
    ld b, $3F
    IN_A_C
    ld [hl], a
    ld b, $2F
    inc hl
    jp .byte
.done:
    ld a, [FdEi]
    and a
    jr z, .di
    ei
.di:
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
    ld a, d
    and a
    jr z, .ok
    ld a, 2                         ; read error: red border, recalibrate, try again
    OUTN_A $FE
    call FdRecal
    jr .retry
.ok:
    pop bc                          ; (the old destination)
    pop de
    inc de
    pop bc
    dec b
    jp nz, FdRead
    ret

FdEi::      db 0                    ; nonzero: interrupts back on after each sector (the game)
BootTable:: ds 6 * 6 + 1, 0         ; db &7FFD, dw destination, dw first sector, db sectors; 0 ends it
BootEnd::

SECTION "disk", ROM0

; A = GB bank 2..9: load that level into bank 0, unless it is the one already there. Keeps nothing.
DiskLevel::
    ld hl, wLevelHeld
    cp [hl]
    ret z
    ld [hl], a
    ; fall through to the read

; A = GB bank 13 / 14 (menu, intermission): the overlay into bank 6. Always read.
OvLoad::
    ld [rROMB0], a                  ; maps the bank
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
    ld a, 1
    ld [FdEi], a
    call FdStart
    pop de
    pop af
    ld b, a
    ld hl, $C000                    ; the window (a number: not relocated)
    call FdRead
    call FdStop
    ld a, [wBorderC]
    OUTN_A $FE
    ret

DiskDir::   ds 15 * 3               ; per GB bank: dw first sector, db sectors
QsLba::     ds 2                    ; first sector of the quicksave slot (cpc/game/qsave.asm)

SECTION "diskvars", WRAM0
wLevelHeld:: ds 1                   ; GB level bank held by bank 0 (0 none)
ENDC
