; Typed cheats, CPC and Spectrum +3 (A8 src/cheats.asm): "id" then dqd (god mode on / off), kfa (keys, all
; weapons, full ammo and armour) or map + two digits (episode 1, map 1-8). Keys pressed in between are
; ignored, as on the A8.
; The platform's key scan (interrupt) hands each newly pressed key to CkPush as a code, row * 8 + bit of
; its own scan. CheatPoll, once a frame from qsave.asm, runs the matchers over the queued codes.
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "a8const.inc"
INCLUDE "cheats.inc"

DEF CK_RING EQU 4                   ; keys per game frame (a power of two)

SECTION "cheatvars", WRAM0
IF DEF(ZX)                          ; the half rows at the last scan
wCkPrev::   ds 8
ELSE                                ; the lines at the last scan (platform.asm wKeys)
wCkPrev::   ds 10
ENDC
wCkHead:    ds 1                    ; keys queued so far (mod 256)
wGod::      ds 1                    ; 1: PlayerDamage does nothing (tools/cpc_patches.py)

IF !DEF(ZX)
SECTION "cheatq", WRAM0
wCkQ:       ds CK_RING
ENDC

; Interrupt. A = the newly pressed bits of one row (not 0), E = its key code base. Clobbers A.
SECTION "cheatpush", ROM0
IF DEF(ZX)                          ; bank 5 is full: the queue sits with the code (resident RAM)
wCkQ:       ds CK_RING
ENDC
CkPush::
    push bc
    push hl
    ld b, e                         ; B = key code
.bit:
    srl a
    jr nc, .next
    push af
    ld hl, wCkHead
    ld a, [hl]
    inc [hl]
    and CK_RING - 1
    ld hl, wCkQ
    add l
    ld l, a
    jr nc, .put
    inc h
.put:
    ld [hl], b
    pop af
.next:
    inc b
    and a
    jr nz, .bit
    pop hl
    pop bc
    ret

IF DEF(ZX)
SECTION "cheats", ROMX              ; GB bank 1, with CheatRun (qsave.asm)
ELSE
SECTION "cheats", ROMX, BANK[11]    ; room in the AI's page on the disk; calls nothing outside it
ENDC

IF DEF(ZX)                          ; half rows FE FD FB F7 EF DF BF 7F
DEF CK_I EQU 5 * 8 + 2
DEF CK_D EQU 1 * 8 + 2
ELSE                                ; wKeys order: lines 0 1 2 5 7 8 9 6 3 4
DEF CK_I EQU 9 * 8 + 3
DEF CK_D EQU 4 * 8 + 5
ENDC

; -> A = 0 nothing, 1-8 warp to that level, CK_GODON / CK_GODOFF / CK_KFA done: the caller (qsave.asm
; CheatRun) says so, and loads the level.
CheatPoll::
.next:
    ld a, [wCkHead]
    ld hl, ckTail
    sub [hl]
    ret z                           ; nothing queued (A = 0)
    cp CK_RING + 1
    jr c, .get
    ld a, [wCkHead]                 ; overrun: keep the newest
    sub CK_RING
    ld [hl], a
.get:
    ld a, [hl]
    inc [hl]
    and CK_RING - 1
    ld hl, wCkQ
    add l
    ld l, a
    jr nc, .read
    inc h
.read:
    ld c, [hl]                      ; C = key code
    ld a, [wHP]
    and a
    jr z, .dead                     ; no typing while dead
    ld a, [ckPhase]
    and a
    jr nz, .gotI
    ld a, c
    cp CK_I
    jr nz, .next
.setI:
    ld a, 1
    ld [ckPhase], a
    jr .next
.gotI:
    dec a
    jr nz, .after
    ld a, c
    cp CK_D
    jr nz, .next
    call CkClearSuf
    ld a, 2
    ld [ckPhase], a
    jr .next
.after:
    ld a, c
    cp CK_I                         ; another I restarts the prefix
    jr nz, .suf
    call CkClearSuf
    jr .setI
.dead:
    xor a
    ld [ckPhase], a
    jr .next

.suf:                               ; the three suffixes run side by side; a miss does not reset one
    ld hl, ckGod
    ld b, 3                         ; its length is 3: ckGod < 3, ckKfa < 6, ckMap < 9 + 2 digits
    call CkStep
    jp z, CkGod
    ld hl, ckKfa
    ld b, 6
    call CkStep
    jp z, CkKfa
    ld a, [ckMap]
    cp 9
    jr nc, .digit
    ld hl, ckMap
    ld b, 9
    call CkStep
    jr .next
.digit:
    ld hl, CkDigits
    ld b, 1
.find:
    ld a, [hl+]
    cp c
    jr z, .found
    inc b
    ld a, b
    cp 10
    jr nz, .find
    jp .next
.found:
    ld a, [ckMap]
    cp 9
    jr nz, .second
    ld a, b
    ld [ckEp], a
    ld a, 10
    ld [ckMap], a
    jp .next
.second:
    call CkReset
    ld a, [ckEp]
    dec a
    jp nz, CheatPoll                ; episode 1 only
    ld a, b
    cp MAP_NLEVELS + 1
    jp nc, CheatPoll
    ret

; HL = a suffix's index into CkLetters, B = its end, C = key: advance on a match. Z = it just completed.
CkStep:
    ld e, [hl]
    ld d, 0
    push hl
    ld hl, CkLetters
    add hl, de
    ld a, [hl]
    pop hl
    cp c
    jr nz, .no
    inc [hl]
    ld a, [hl]
    cp b
    ret
.no:
    or 1
    ret

CkClearSuf:
    xor a
    ld [ckGod], a
    ld a, 3
    ld [ckKfa], a
    ld a, 6
    ld [ckMap], a
    ret

CkReset:
    xor a
    ld [ckPhase], a
    ret

CkGod:
    call CkReset
    ld hl, wGod
    ld a, [hl]
    xor 1
    ld [hl], a
    ld a, CK_GODON
    ret nz
    ld a, CK_GODOFF
    ret

CkKfa:
    call CkReset
    ld a, HAVE_SHOT | HAVE_CHAIN | HAVE_ROCKET | HAVE_PIST | HAVE_SAW | 1       ; and the fist
    ld [wHaveWpn], a
    ld a, 200                       ; A8 AMMO_BULLETS_MAX / _SHELLS_ / _GRENADES_, PLAYER_ARMOUR_MAX
    ld [wAmmoBul], a
    ld [wArmor], a
    ld a, 100
    ld [wAmmoShl], a
    ld [wAmmoRkt], a
    ld a, 1
    ld [wArmorKind], a
    ld a, HAVE_YELLOW | HAVE_BLUE | HAVE_RED
    ld [wHaveKeys], a
    ld a, CK_KFA
    ret

IF DEF(ZX)
CkLetters:
    db CK_D, 2 * 8 + 0, CK_D                        ; D Q D
    db 6 * 8 + 2, 1 * 8 + 3, 1 * 8 + 0              ; K F A
    db 7 * 8 + 2, 1 * 8 + 0, 5 * 8 + 0              ; M A P
CkDigits:                                           ; 1..9
    db 3 * 8 + 0, 3 * 8 + 1, 3 * 8 + 2, 3 * 8 + 3, 3 * 8 + 4
    db 4 * 8 + 4, 4 * 8 + 3, 4 * 8 + 2, 4 * 8 + 1
ELSE
CkLetters:
    db CK_D, 5 * 8 + 3, CK_D                        ; D Q D
    db 9 * 8 + 5, 7 * 8 + 5, 5 * 8 + 5              ; K F A
    db 9 * 8 + 6, 5 * 8 + 5, 8 * 8 + 3              ; M A P
CkDigits:                                           ; 1..9
    db 5 * 8 + 0, 5 * 8 + 1, 4 * 8 + 1, 4 * 8 + 0, 7 * 8 + 1
    db 7 * 8 + 0, 3 * 8 + 1, 3 * 8 + 0, 9 * 8 + 1
ENDC

ckTail:  db 0
ckPhase: db 0                       ; 0 idle, 1 got "i", 2 got "id"
ckGod:   db 0                       ; each suffix's next letter in CkLetters
ckKfa:   db 3
ckMap:   db 6                       ; 9: episode digit next, 10: map digit
ckEp:    db 0
