; The unpacker for tools/cpc_pack.py (the format is described there). ZXUNPACK emits it with label
; prefix \1; each overlay that needs it has its own copy, so resident ROM pays nothing.
;   \1Unpack: HL = packed data, DE = destination.
MACRO ZXUNPACK
\1ZxBits: db 0                      ; the bits left, then a 1 below them
\1ZxByte: db 0
\1ZxOffL: db 0                      ; offset - 1
\1ZxOffH: db 0

; -> carry = the next bit.
\1Bit:
    ld a, [\1ZxBits]
    add a
    jr nz, .k
    ld a, [hl+]                     ; keeps the carry, which rla moves in as the new marker
    rla
.k:
    ld [\1ZxBits], a
    ret

; -> BC = a number. \1More: after a 0 stop bit, or with BC part read.
\1Number:
    ld bc, 1
\1More:
    call \1Bit
    ret c
\1Data:
    call \1Bit
    rl c
    rl b
    jr \1More

\1Unpack:
    ld a, $80
    ld [\1ZxBits], a
.token:
    call \1Bit
    jr c, .match
    call \1Number
.literal:
    ld a, [hl+]
    ld [de], a
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .literal
    jr .token
.match:
    call \1Number                   ; the offset's high part; 255 ends
    ld a, c
    cp 255
    ret z
    dec c
    ld a, [hl+]
    ld [\1ZxByte], a
    srl c                           ; carry = its low bit
    ld a, [\1ZxByte]
    rra                             ; A = (offset - 1) low; carry = the length's first stop bit
    ld [\1ZxOffL], a
    ld a, c
    ld [\1ZxOffH], a
    ld bc, 1
    call nc, \1Data
    inc bc                          ; the length
    push hl
    ld a, [\1ZxOffL]
    cpl
    ld l, a
    ld a, [\1ZxOffH]
    cpl
    ld h, a                         ; HL = -offset
    add hl, de
.copy:
    ld a, [hl+]
    ld [de], a
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .copy
    pop hl
    jr .token
ENDM
