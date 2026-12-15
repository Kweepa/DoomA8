; ZX Spectrum +3 platform layer: boot, paging, the 50 Hz IM2 interrupt (flip, clock, input, sound) and
; the game loop (cpc/game/platform.asm, same order).
;
; Memory (tools/zx_game.py): &4000 bank 5 = screen 0, then variables (GB ROMX bank 17); &8000 bank 2 =
; resident code (GB ROM0, relocated); &C000 the window (GB ROMX banks, relocated). Screen 1 is bank 7:
; ScreenIn maps it for every screen access, as the CPC maps its screen B, and the draw-time code and
; data above it (GB bank 16) are reachable only then.
;
; &7FFD is written from two places: SetBank / ScreenIn / ScreenOut (main) and the interrupt, which
; flips the shown screen at the frame start. Each writes wCur | wScr; main writes again if an interrupt
; ran while it was writing (OutPage).
INCLUDE "hw.inc"
INCLUDE "z80.inc"
INCLUDE "zx80.inc"

DEF ROM48 EQU $10                   ; &7FFD bit 4: 48K BASIC ROM (not used; keeps the +3 ROM quiet)

; IM2: I = HIGH(Im2Table), every vector byte HIGH(Im2Jump), and Im2Jump sits at that byte twice ($BDBD).
SECTION "im2table", ROM0[$3C00]
Im2Table:
    REPT 257
    db HIGH(Im2Jump)
    ENDR
SECTION "im2jump", ROM0[$3DBD]
Im2Jump:
    jp Isr

SECTION "entry", ROM0
Boot::
    di
    ld sp, StackTop
    ld a, HIGH(Im2Table)
    LD_I_A
    IM2_
    xor a
    ld [wScr], a
    ld [wFlipReq], a
    ld [wVsyncs], a
    ld a, 3                         ; GB bank 1's page
    ld [wBank], a
    ld [wCur], a
    call OutPage
    ld a, $04                       ; &1FFD: normal paging, disk motor off
    ld bc, $1FFD
    OUTC_A
    call VideoInit
    ld a, 1                         ; menu choices before the first menu
    ld [wDifficulty], a
    ld a, 15
    ld [wEffectsVol], a
    xor a
    ld [wJoyMode], a                ; Kempston
    ld [wGameDone], a
    ld [wMusOn], a
    ld [wMusIrq], a
    ld [wMusBusy], a
    ld [wPhase], a
    jp Reboot

SECTION "platform", ROM0

; Menu, then the game from scratch. Interrupts off on entry.
Reboot::
    di
    ld sp, StackTop
    xor a
    ld [wGod], a
    ldh [hFrame], a
    ld [wPadLive], a
    ld [wPadLatch], a
    call SndInit
    ei
    call MenuRun                    ; sets wDifficulty / wEffectsVol

    di
    call SndInit
    ei
    call ClearScreens
    xor a
    ld [wPoseI], a
    ld [wHaveKeys], a
    ldh [hSpeed], a
    call LoadLevel                  ; A = 0: E1M1
    call WpnInit
    call HudInit
    call HudUpdate
    call FaceInit
    ld a, $A5
    ldh [hRnd], a
    call InputReset

Demo::
    call ProjectScene
    call FlipWait                   ; from here the screen may be written
    call ClearView
    call DrawScene
    call DrawWorldObjects
    call WpnDraw
    ld a, [EntBank]                 ; (the code below reads banked data on that assumption)
    ld [rROMB0], a
    call FaceTick
    call HudBlit
    call Flip
    ; game logic and the room's projection run while the flip waits for the frame start: nothing from
    ; here to FlipWait (top of the loop) may write to the screen
    call CrackTick
IF DEF(DISK)
    call ZxQuickHook
ENDC
    call UpdateMove
    call LevelUpdate
    call WpnUpdate
    call PickupScan
    call CombatUpdate
    call HudUpdate
    call RoomTint
    jp Demo

; No input or time carried over from a menu or intermission.
InputReset::
    di
    ld hl, wAccF
    ld b, 6
    xor a
.acc:
    ld [hl+], a
    dec b
    jr nz, .acc
    ld [wPadLatch], a
    ld [wTurnFrac], a
    ldh a, [hFrame]
    ldh [hLastFrame], a
    ei
    ret

; After E1M8 (LevelUpdate): back to the menu, which shows the ending pages (wGameDone).
Restart::
    jp Reboot

; combat.asm LevelUpdate: the level was finished, A = the next one.
CpcNextLevel::
    push af
    ld a, 1                         ; ImSnap is in bank 3 (LoadLevel maps its own)
    call SetBank
    call ImSnap                     ; name and counters of the finished level, before LoadLevel resets them
    pop af
IF !DEF(DISK)
    xor a                           ; snapshot build: only E1M1 is in memory
ENDC
    call LoadLevel
    call ImRun
    call ClearScreens
    call HudInit
    call FaceInit
    ld a, [wLevelBank]
    ld [rROMB0], a
    xor a
    ld [wStatusMs], a
    ld [wStatusMs + 1], a
    ld [wFireEvent], a
    jp InputReset

; world.asm LoadLevel, before the level bank is mapped: A = GB bank of the level. Keeps A.
CpcLevelLoad::
IF DEF(DISK)
    push af
    call DiskLevel
    pop af
ENDC
    ret

; ---- paging ------------------------------------------------------------------------------------
; A = GB ROM bank number -> map its ZX bank. Keeps all registers and flags (replaces `ld [rROMB0], a`).
SetBank::
    push af
    push bc
    push hl
    ld l, a
    ld h, HIGH(BankMap)
    ld a, [hl]
    ld [wBank], a
    ld [wCur], a
    call OutPage
    pop hl
    pop bc
    pop af
    ret

; Screen 1 (bank 7) and the draw-time code above it: map bank 7 for a screen access, and put the
; mapped bank back afterwards. Both keep all registers and flags.
ScreenIn::
    push af
    push bc
    ld a, 7
    ld [wCur], a
    call OutPage
    pop bc
    pop af
    ret
ScreenOut::
    push af
    push bc
    ld a, [wBank]
    ld [wCur], a
    call OutPage
    pop bc
    pop af
    ret

; &7FFD = wCur | wScr | ROM48, again if the interrupt ran in between (it writes the port too, and may
; have flipped wScr). Clobbers A, BC.
OutPage::
    ld a, [wVsyncs]
    ld c, a
    ld a, [wCur]
    ld b, a
    ld a, [wScr]
    or b
    or ROM48
    ld b, $7F
    push bc
    ld c, $FD
    OUTC_A
    pop bc
    ld a, [wVsyncs]
    cp c
    jr nz, OutPage
    ret

SECTION "bankmap", ROM0, ALIGN[8]
; GB bank -> ZX bank (tools/zx_game.py ZX_BANK)
BankMap:
    db 3, 3, 0, 0, 0, 0, 0, 0, 0, 0, 1, 4, 3, 6, 6, 3, 7

; ---- interrupt: 50 Hz, at the start of the frame -------------------------------------------------
; The game counts 60 Hz "VBlanks" (hFrame, the sound tick, 4 input units a tick): each interrupt runs
; one such tick and every fifth runs two. The interrupt can arrive while ClearView has SP inside the
; screen, so it moves to its own stack first: only the return address lands below the interrupted SP.
SECTION "isr", ROM0
Isr:
    LD_NN_SP wIsrSp
    ld sp, IsrStackTop
    push af
    push bc
    push de
    push hl
    ld a, [wFlipReq]
    and a
    jr z, .noflip
    xor a
    ld [wFlipReq], a
    ld a, [wScr]
    xor 8
    ld [wScr], a
    ld b, a
    ld a, [wCur]
    or b
    or ROM48
    ld bc, $7FFD
    OUTC_A
.noflip:
    ld hl, wVsyncs
    inc [hl]
    call Tick60
    ld hl, wPhase
    inc [hl]
    ld a, [hl]
    cp 5
    jr c, .done
    ld [hl], 0
    call Tick60
.done:
    pop hl
    pop de
    pop bc
    pop af
    LD_SP_MEM wIsrSp
    ei
    ret

Tick60:
    ldh a, [hFrame]
    inc a
    ldh [hFrame], a
    ld a, [wMusOn]
    and a
    call z, SndTick
    ld a, [wMusIrq]                 ; menu music (the menu's bank is mapped while this is set)
    and a
    call nz, MusTickB
    call CheatScan
    call KeyScan                    ; C = pad, B = strafe keys (bit 0 left, 1 right)
    push bc
    call InputSample
    pop bc
    ld hl, wAccSR
    bit 1, b
    call nz, Add4
    ld hl, wAccSL
    bit 0, b
    ret z
    ; fall through
; [HL] += 4, saturating.
Add4:
    ld a, [hl]
    add 4
    jr nc, .ok
    ld a, 255
.ok:
    ld [hl], a
    ret

; Newly pressed keys -> the cheat queue (cpc/game/cheats.asm): code = half row (FE first) * 8 + bit.
CheatScan:
    ld hl, wCkPrev
    ld bc, $FEFE
    ld e, 0
.r:
    IN_A_C
    cpl
    and $1F
    ld d, a
    xor [hl]                        ; changed
    and d                           ; and down now
    ld [hl], d
    inc hl
    call nz, CkPush
    ld a, e
    add 8
    ld e, a
    rlc b
    jr c, .r                        ; after $7F the 0 comes round
    ret

; Keyboard + the joystick chosen in Options (wJoyMode) -> C = pad (hJoy layout: right, left, up, down,
; fire, strafe, next weapon, start), B = direct strafe keys; 1-5 latch a weapon / menu item in wWpnKey.
;   move: W / S     strafe: A / D     turn: O / P     fire: Space (Enter too, for the menus)
;   weapons: 1 fist / chainsaw, 2 pistol, 3 shotgun, 4 chaingun, 5 rocket launcher
;   back / menu: Symbol Shift
;   joystick (Options): 0 Kempston (port &1F), 1 Sinclair 1 (6 left, 7 right, 8 down, 9 up, 0 fire).
;   Sinclair 2 and Cursor are not offered: they use 1-5 / 5, the weapon and menu keys.
; The keyboard has no diodes: three keys on the corners of a rectangle of the matrix read as the fourth
; too. Of the keys used, only Symbol Shift can appear that way (Space with A + S, or with O + P), so it
; is ignored while Space is down.
KeyScan::
    ld de, 0                        ; D = pad, E = strafe keys
    ld hl, KeyMap
    call ScanMap
    ld bc, $7FFE
    IN_A_C
    and 1                           ; Space down: no Symbol Shift
    jr nz, .joy
    res 7, d
.joy:
    ld a, [wJoyMode]
    and a
    jr z, .kemp
    ld hl, JoySinclair1
    call ScanMap
    jr .wkeys
.kemp:
    ld bc, $001F
    IN_A_C
    ld c, a
    and $E0                         ; nothing there (bits 5-7 set): no Kempston
    jr nz, .wkeys
    ld hl, KempMap
    ld b, 5
.kb:
    srl c
    jr nc, .kn
    ld a, [hl]
    or d
    ld d, a
.kn:
    inc hl
    dec b
    jr nz, .kb
.wkeys:
    ld bc, $F7FE                    ; 1-5: the lowest key down, once per press
    IN_A_C
    cpl
    and $1F
    ld b, a
    ld a, [wWpnHeld]
    ld c, a
    ld a, b
    ld [wWpnHeld], a
    and a
    jr z, .done
    cp c
    jr z, .done                     ; still held
    ld c, 0
.wk:
    inc c
    rrca
    jr nc, .wk
    ld a, c
    ld [wWpnKey], a
.done:
    ld c, d
    ld b, e
    ret

; HL = map (half row, key bits, pad bits, strafe bits; 0 ends): OR the keys down into D (pad), E (strafe).
ScanMap:
    ld a, [hl+]                     ; half-row select
    and a
    ret z
    ld b, a
    ld c, $FE
    IN_A_C
    cpl
    and [hl]
    inc hl
    jr z, .up
    ld a, [hl+]
    or d
    ld d, a
    ld a, [hl+]
    or e
    ld e, a
    jr ScanMap
.up:
    inc hl
    inc hl
    jr ScanMap

KeyMap:
    db $FB, $02, $04, 0             ; W up
    db $FD, $02, $08, 0             ; S down
    db $FD, $01, 0, $01             ; A strafe left
    db $FD, $04, 0, $02             ; D strafe right
    db $DF, $02, $02, 0             ; O turn left
    db $DF, $01, $01, 0             ; P turn right
    db $7F, $01, $10, 0             ; Space fire
    db $BF, $01, $10, 0             ; Enter fire
    db $7F, $02, $80, 0             ; Symbol Shift: start / back
    db 0
JoySinclair1:
    db $EF, $10, $02, 0             ; 6 left
    db $EF, $08, $01, 0             ; 7 right
    db $EF, $04, $08, 0             ; 8 down
    db $EF, $02, $04, 0             ; 9 up
    db $EF, $01, $10, 0             ; 0 fire
    db 0
KempMap:                            ; Kempston bits 0..4 -> pad
    db $01, $02, $08, $04, $10

MACRO HoldTick                      ; \1 = hJoy bit in C; HL = counter, advances; +4 ticks, saturating
    bit \1, c
    jr z, .s\@
    call Add4
.s\@:
    inc hl
ENDM

; gbc/main.asm InputSample. C = pad: remember it, latch fire / select / start, count held directions.
InputSample::
    ld a, c
    ld [wPadLive], a
    and $D0
    ld b, a
    ld a, [wPadLatch]
    or b
    ld [wPadLatch], a
    ld hl, wAccF
    HoldTick 2
    HoldTick 3
    HoldTick 0                      ; turn (no strafe modifier: A / D strafe, through B)
    HoldTick 1
    ret

SECTION "platform5", ROMX, BANK[17]     ; cold: bank 5
; wpn.asm WpnUpdate, before its SELECT cycle: a weapon key from KeyScan. 1 is the chainsaw if held, and
; the fist when the chainsaw is already up (Doom's slot 1); 2-5 pistol, shotgun, chaingun, rocket
; launcher. Weapons not held are ignored.
DEF ZWPN_SAW EQU 5                  ; wpn.asm WPN_* ids
ZxWpnKey::
    ld a, [wWpnKey]
    and a
    ret z
    ld b, a
    xor a
    ld [wWpnKey], a
    dec b
    jr nz, .slot
    ld a, [wWpnCur]                 ; key 1
    cp ZWPN_SAW
    ld a, 0
    jr z, .try                      ; saw up: the fist
    ld a, [wHaveWpn]
    and 1 << ZWPN_SAW
    ld a, ZWPN_SAW
    jr nz, .try
    xor a
    jr .try
.slot:
    ld e, b
    ld d, 0
    ld hl, ZxWpnSlots - 1
    add hl, de
    ld a, [hl]
.try:
    ld c, a                         ; C = weapon id
    ld b, a
    inc b
    ld a, $80
.bit:
    rlca
    dec b
    jr nz, .bit                     ; A = 1 << id
    ld hl, wHaveWpn
    and [hl]
    ret z
    ld hl, wWpnCur
    ld a, c
    cp [hl]
    ret z
    ld [hl], a
    xor a
    ld [wWpnTimer], a
    ld [wWpnAnim], a
    ld [wFlashTimer], a
    ret
ZxWpnSlots:                         ; keys 2-5
    db 4, 1, 2, 3                   ; pistol, shotgun, chaingun, rocket launcher

IF DEF(DISK)
SECTION "platform5q", ROMX, BANK[17]
; Quicksave / quickload (cpc/game/qsave.asm) is in bank 3: map it for the poll, then put back what was there.
ZxQuickHook:
    ld a, [wBank]
    push af
    ld a, BANK(QuickPoll)
    call SetBank
    call QuickPoll
    pop af
    ld [wBank], a
    ld [wCur], a
    jp OutPage

; From qsave.asm: these two map the level bank, so call them here and map qsave's bank again.
ZxQsLoadLevel::
    call LoadLevel
    jr ZxQsBack
ZxQsEnterRoom::
    call EnterRoom
ZxQsBack:
    ld a, BANK(QuickPoll)
    jp SetBank
ENDC

SECTION "stack", ROM0
    ds $180
StackTop::
    ds $60                          ; (the menu music ticks on it)
IsrStackTop:

SECTION "platvars", WRAM0
wBank::     ds 1                    ; ZX bank of the mapped GB bank
wCur::      ds 1                    ; ZX bank in the window now (7 inside ScreenIn)
wScr::      ds 1                    ; &7FFD screen bit shown: 0 bank 5, 8 bank 7
wFlipReq::  ds 1                    ; Flip asks the interrupt to switch wScr
wVsyncs::   ds 1                    ; 50 Hz interrupts
wPhase::    ds 1                    ; 0..4: the fifth interrupt runs a second 60 Hz tick
wIsrSp:     ds 2
wWpnHeld:   ds 1                    ; 1-5 down at the last scan
wJoyMode::  ds 1                    ; Options: 0 Kempston, 1 Sinclair 1
wWpnKey::   ds 1                    ; key 1-5 pressed (weapon, or a menu item), 0 none
