; Sound effects on the AY-3-8912: gbc/sound.asm (port of src/playsound.asm) with the Game Boy APU
; swapped for the AY. Three channels: 0 player (A), 1 enemy (B), 2 world (C); a higher or equal
; priority preempts, one envelope byte per tick (60 Hz, from the interrupt). The data byte is a PC
; speaker divisor (1193181 / (byte * 60) Hz); the AY period for it is 62500 / Hz = byte * 3.14.
; The chainsaw / lift noise goes on channel C while no world effect holds it.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "a8const.inc"

IF DEF(ZX)                           ; the Spectrum's AY runs at 1.7734 MHz: periods x 1.77, 31 at most
DEF NOISE_BITE EQU 16
DEF NOISE_FIRE EQU 27
DEF NOISE_IDLE EQU 31
DEF NOISE_ELEV EQU 31
ELSE
DEF NOISE_BITE EQU 9                ; AY noise periods
DEF NOISE_FIRE EQU 15
DEF NOISE_IDLE EQU 31
DEF NOISE_ELEV EQU 28
ENDC
DEF MIXER_TONES EQU $38             ; all tones on, all noise off, port A an input (keyboard)
DEF MIXER_NOISEC EQU $1C            ; noise on C instead of its tone

SECTION "sndhram", HRAM
hSndReq::  ds 3                      ; staged id + 1 per channel (0 none)
hSndRP::   ds 3                      ; priority of the staged one
hSndPri::  ds 3                      ; priority of the running effect (0 idle)
hSndN::    ds 3                      ; ticks in the running effect (0 idle)
hSndIdx::  ds 3                      ; next tick
hSndPL::   ds 3                      ; tick data pointer
hSndPH::   ds 3
hSndTick:: ds 1                      ; tick count (A8 vbi_count): the noise gates
hSawBite:: ds 1                      ; A8 saw_bite: the last chainsaw swing hit (gbc/ai.asm MeleeShot)
hSawRng::  ds 1                      ; A8 saw_rng
hElevMov:: ds 1                      ; a car is moving (gbc/level.asm ElevTick; A8 elev_noise_n)
hNzOn::    ds 1                      ; channel C is on noise
hSndVol::  ds 1                      ; effects volume 0..15 (A8 effects_vol)

INCLUDE "sndids.inc"
INCLUDE "sound.inc"                  ; the effect data (its own section)

SECTION "sound", ROM0

; HL = &(array + C)
MACRO CHP
    ld hl, \1
    ld a, l
    add c
    ld l, a
    jr nc, .chp\@
    inc h
.chp\@:
ENDM

; E = register, D = value. Clobbers BC.
AyWrite::
IF DEF(ZX)                          ; Spectrum 128: &FFFD selects, &BFFD writes
    ld bc, $FFFD
    OUTC_A_E
    ld b, $BF
    OUTC_A_D
    ret
ENDC
    ld b, $F4
    OUTC_A_E
    OUTI_PORT $F6C0
    OUTI_PORT $F600
    ld b, $F4
    OUTC_A_D
    OUTI_PORT $F680
    OUTI_PORT $F600
    ret

; Silence the chip, clear the state, take the Options volume. Interrupts off.
SndInit::
    ld e, 7
    ld d, MIXER_TONES
    call AyWrite
    ld e, 8
.vol:
    ld d, 0
    call AyWrite
    inc e
    ld a, e
    cp 11
    jr nz, .vol
    ld hl, hSndReq
    ld b, 21 + 6
    xor a
.clr:
    ld [hl+], a
    dec b
    jr nz, .clr
    ld a, [wEffectsVol]
    and $0F
    ldh [hSndVol], a
    ret

; Level loads: stop the enemy channel only (A8 stop_streamed_sfx).
SndStopEnemy::
    di
    ld c, 1
    call SndChOff
    xor a
    ld [hSndReq + 1], a
    ld [hSndPri + 1], a
    ld [hSndN + 1], a
    ldh [hElevMov], a
    ei
    ret

; C = channel: volume off. Keeps C.
SndChOff:
    ld a, c
    add 8
    ld e, a
    ld d, 0
    push bc
    call AyWrite
    pop bc
    ret

; A = id -> HL = effect block (N, voice, priority, ticks...).
SndHdr:
    ld l, a
    ld h, 0
    add hl, hl
    ld de, SndTable
    add hl, de
    ld a, [hl+]
    ld h, [hl]
    ld l, a
    ret

; A = SND_* id. Stages it on the effect's channel unless a higher priority one is already staged.
PlaySound::
    push bc
    push de
    push hl
    ld b, a
    call SndHdr
    inc hl
    ld a, [hl+]
    ld c, a                          ; channel
    ld d, [hl]                       ; priority
    CHP hSndReq
    ld a, [hl]
    and a
    jr z, .set
    push hl
    CHP hSndRP
    ld a, [hl]
    pop hl
    cp d
    jr c, .set
    jr z, .set
    jr .out                          ; the staged one outranks this
.set:
    CHP hSndRP
    ld [hl], d
    CHP hSndReq
    ld a, b
    inc a
    ld [hl], a
.out:
    pop hl
    pop de
    pop bc
    ret

; Interrupt: commit staged effects, then one tick per running channel. Clobbers everything.
SndTick::
    ld c, 0
.ch:
    CHP hSndReq
    ld a, [hl]
    and a
    jr z, .step
    ld [hl], 0
    dec a
    call SndHdr
    ld a, [hl+]                      ; N
    ld b, a
    inc hl
    ld a, [hl+]                      ; priority
    ld d, a
    push hl
    CHP hSndPri
    ld a, [hl]
    cp d
    jr c, .start
    jr z, .start
    pop de                           ; the running one outranks it
    jr .step
.start:
    CHP hSndPri
    ld [hl], d
    CHP hSndN
    ld [hl], b
    CHP hSndIdx
    ld [hl], 0
    pop de                           ; tick data
    CHP hSndPL
    ld [hl], e
    CHP hSndPH
    ld [hl], d
.step:
    CHP hSndN
    ld a, [hl]
    and a
    jp z, .next
    ld b, a
    CHP hSndIdx
    ld a, [hl]
    cp b
    jp nc, .stop
    inc [hl]
    ld d, a
    CHP hSndPH                       ; high byte first: CHP's own add would lose the low byte's carry
    ld b, [hl]
    CHP hSndPL
    ld a, [hl]
    add d
    ld e, a
    ld a, b
    adc 0
    ld d, a
    ld a, [de]                       ; PC-speaker byte
    and a
    jr z, .gap
    ld l, a
    ld h, 0
    ld e, a
    ld d, 0
IF DEF(ZX)
    add hl, hl
    add hl, hl
    add hl, de                       ; 5 b
    srl e
    add hl, de                       ; + b / 2
    srl e
    srl e
    srl e
    add hl, de                       ; + b / 16: 5.56 b (110837 / Hz)
ELSE
    add hl, hl
    add hl, de                       ; 3 b
    srl e
    srl e
    srl e
    add hl, de                       ; + b / 8
ENDC
    ld a, c                          ; period registers 2 ch, 2 ch + 1
    add a
    ld e, a
    ld d, l
    push bc
    call AyWrite
    inc e
    ld d, h
    call AyWrite
    pop bc
    ld a, c
    cp 2
    jr nz, .vol
    ldh a, [hNzOn]
    and a
    jr z, .vol
    xor a
    ldh [hNzOn], a
    ld e, 7
    ld d, MIXER_TONES
    push bc
    call AyWrite
    pop bc
.vol:
    ld a, c
    add 8
    ld e, a
    ldh a, [hSndVol]
    ld d, a
    push bc
    call AyWrite
    pop bc
    jr .next
.gap:
    call SndChOff
    jr .next
.stop:
    call SndChOff
    CHP hSndN
    ld [hl], 0
    CHP hSndPri
    ld [hl], 0
.next:
    inc c
    ld a, c
    cp 3
    jp nz, .ch
    ; fall through

; Noise filler (A8 a8_noise / a8_saw, as gbc/sound.asm SndNoise): chainsaw out: fire held = bite (a hit,
; pitch from the saw LFSR) or the rattle (every other tick); not held = idle (two on, two off). A moving
; lift overrides idle and rattle; only the bite overrides the lift.
SndNoise:
    ldh a, [hSndTick]
    ld b, a
    inc a
    ldh [hSndTick], a
    ld a, [wWpnCur]
    cp A8_WPN_SAW
    jr nz, .elev
    ld a, [wPadLive]
    and JOY_A
    jr z, .sawq
    ldh a, [hSawBite]
    and a
    jr nz, .bite
.sawq:
    ldh a, [hElevMov]
    and a
    jr nz, .elev
    ld a, [wPadLive]
    and JOY_A
    jr z, .idle
    ld a, b
    and 1
    jr z, .off
    ldh a, [hSndVol]
    srl a
    srl a
    ld b, a
    ld c, NOISE_FIRE
    jr .on
.idle:
    ld a, b
    and 2
    jr z, .off
    ldh a, [hSndVol]
    srl a
    srl a
    srl a
    ld b, a
    ld c, NOISE_IDLE
    jr .on
.bite:
    ldh a, [hSawRng]
    and a
    jr nz, .rng
    ld a, $7B
.rng:
    add a
    jr nc, .tap
    xor $1D
.tap:
    ldh [hSawRng], a
    and 7
    add NOISE_BITE
    ld c, a
    ldh a, [hSndVol]
    ld b, a
    jr .on
.elev:
    ldh a, [hElevMov]
    and a
    jr z, .off
    ldh a, [hSndVol]
    ld b, a
    ld c, NOISE_ELEV
.on:
    ld a, [hSndN + 2]               ; a world effect holds channel C
    and a
    ret nz
    ld a, 1
    ldh [hNzOn], a
    ld e, 6
    ld d, c
    push bc
    call AyWrite
    ld e, 7
    ld d, MIXER_NOISEC
    call AyWrite
    pop bc
    ld e, 10
    ld d, b
    jp AyWrite
.off:
    ldh a, [hNzOn]
    and a
    ret z
    xor a
    ldh [hNzOn], a
    ld e, 7
    ld d, MIXER_TONES
    call AyWrite
    ld a, [hSndN + 2]
    and a
    ret nz
    ld e, 10
    ld d, 0
    jp AyWrite
