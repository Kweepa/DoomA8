; Memory reservations.
INCLUDE "hw.inc"
INCLUDE "z80.inc"

; Screens 0 and 1 (pixels + attributes) below the variables and the bank 7 code.
SECTION "screen0", ROMX[$4000], BANK[17]
    ds $1B00
SECTION "screen1", ROMX[$4000], BANK[16]
    ds $1B00
