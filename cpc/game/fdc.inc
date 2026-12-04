; uPD765A floppy controller, polled, no firmware. 3" data format: 40 tracks of 9 x 512 byte sectors,
; ids &C1-&C9. LBA = track * 9 + id - &C1. FDC_CODE emits the routines with label prefix \1 (the boot
; stage and the game each carry a copy). Interrupts are off while a sector transfers (~25 ms).
;   \1Start: motor on, spin up, recalibrate.   \1Stop: motor off.
;   \1Read:  DE = LBA, B = sectors, HL = destination (advances). Retries until it succeeds.
MACRO FDC_CODE
\1Cmd:                              ; A = command / parameter byte
    ld e, a
    ld bc, $FB7E
.w:
    IN_A_C
    and $C0
    cp $80
    jr nz, .w
    inc c
    ld a, e
    OUTC_A
    ret

\1In:                               ; -> A = next result byte
    ld bc, $FB7E
.w:
    IN_A_C
    and $C0
    cp $C0
    jr nz, .w
    inc c
    IN_A_C
    ret

\1Drain:                            ; the rest of a result phase
    ld bc, $FB7E
.w:
    IN_A_C
    bit 7, a
    jr z, .w
    bit 6, a
    ret z
    inc c
    IN_A_C
    jr \1Drain

\1Delay:                            ; A = tenths of a second, roughly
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

\1SeekEnd:                          ; sense interrupt until the seek / recalibrate ends
    ld a, $08
    call \1Cmd
    call \1In
    ld d, a                         ; ST0
    cp $80
    jr z, \1SeekEnd
    call \1In                       ; cylinder
    bit 5, d
    jr z, \1SeekEnd
    ret

\1Start:
    ld bc, $FA7E
    ld a, 1
    OUTC_A
    ld a, 10
    call \1Delay
    ld a, $03                       ; specify: step rate, head times, no DMA
    call \1Cmd
    ld a, $AF
    call \1Cmd
    ld a, $03
    call \1Cmd
    ; fall through
\1Recal:
    ld a, $07
    call \1Cmd
    xor a
    call \1Cmd
    jp \1SeekEnd

\1Stop:
    ld bc, $FA7E
    xor a
    OUTC_A
    ret

\1Read:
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
    add $C1
    ld [\1SectorId], a
    ld a, c
    ld [\1Track], a
.retry:
    ld a, $0F                       ; seek
    call \1Cmd
    xor a
    call \1Cmd
    ld a, [\1Track]
    call \1Cmd
    call \1SeekEnd
    ld a, $46                       ; read data, one sector
    call \1Cmd
    xor a
    call \1Cmd
    ld a, [\1Track]
    call \1Cmd
    xor a
    call \1Cmd
    ld a, [\1SectorId]
    call \1Cmd
    ld a, 2
    call \1Cmd
    ld a, [\1SectorId]
    call \1Cmd
    ld a, $2A
    call \1Cmd
    pop hl
    push hl
    di
    ld a, $FF
    call \1Cmd                      ; execution starts
    ld bc, $FB7E
.byte:
    IN_A_C
    db $F2                          ; jp p, .byte
    dw .byte
    and $20
    jr z, .done
    inc c
    IN_A_C
    ld [hl], a
    dec c
    inc hl
    jp .byte
.done:
IF \2
    ei
ENDC
    call \1In                       ; ST0
    call \1In                       ; ST1: bit 7 (end of cylinder) is normal without TC
    and $7F
    ld d, a
    call \1In                       ; ST2
    or d
    ld d, a
    push de
    call \1Drain
    pop de
    ld a, d
    and a
    jr z, .ok
    OUTI_PORT $7F10                 ; read error: red border, recalibrate, try again
    OUTI_PORT $7F4C
    call \1Recal
    jr .retry
.ok:
    pop bc                          ; (the old destination)
    pop de
    inc de
    pop bc
    dec b
    jp nz, \1Read
    ret
ENDM
