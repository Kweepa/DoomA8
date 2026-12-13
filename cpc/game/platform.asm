; CPC 6128 platform layer: boot, RAM banking, the 300 Hz interrupt (clock, input, sound) and the
; game loop (gbc/main.asm Demo, same order).
;
; Memory: &0000-&3FFF resident code (GB ROM0), &4000-&7FFF bank window (GB ROMX) and screen B,
; &8000-&BFFF variables and resident overflow, &C000-&FFFF screen A. GB bank numbers are kept: SetBank
; maps them to a CPC extended page. Screen B is reached by mapping configuration &C0 around the write.
INCLUDE "hw.inc"
INCLUDE "z80.inc"

SECTION "irq", ROM0[$0038]
    jp Isr

SECTION "entry", ROM0[$0100]
Boot::
    di
    IM1
    ld sp, STACK_TOP
    OUTI_PORT $7F8C                 ; mode 0, both ROMs off
    OUTI_PORT $7FC0
    call VideoInit
    ld a, 1                         ; menu choices before the first menu
    ld [wDifficulty], a
    ld a, 15
    ld [wEffectsVol], a
    xor a
    ld [wGameDone], a
    ld [wMusOn], a
    ld [wSplit], a
    ld [wMusIrq], a
    ld [wMusBusy], a
IF DEF(DISK)
    ld [wPage4], a
ENDC
    ld a, $C0
    ld [wCurCfg], a
    jp Reboot

SECTION "platform", ROM0

; Menu, then the game from scratch. Interrupts off on entry.
Reboot::
    di
    ld sp, STACK_TOP
    xor a
    ldh [hFrame], a
    ld [wPadLive], a
    ld [wPadLatch], a
    ld [wPhase], a
    ld [wGod], a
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
    call HudBlit
    call Flip
    ; game logic and the room's projection run while the flip waits for vsync: nothing from here to
    ; FlipWait (top of the loop) may write to the screen (the level change in LevelUpdate does, behind
    ; its own screens)
    call CrackTick
IF DEF(DISK)
    call QuickPoll
ENDC
    call UpdateMove
    call LevelUpdate
    call WpnUpdate
    call PickupScan
    call CombatUpdate
    call HudUpdate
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
    ld [wWpnKey], a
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
    call ImSnap                     ; name and counters of the finished level, before LoadLevel resets them
    pop af
IF !DEF(DISK)
    xor a                           ; snapshot build: only E1M1 is in memory
ENDC
    call LoadLevel
    call ImRun
    call ClearScreens
    call HudInit
    call WpnVideoInit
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

; ---- banking ---------------------------------------------------------------------------------
; A = GB ROM bank number -> map its page. Keeps all registers and flags (replaces `ld [rROMB0], a`).
SetBank::
    push af
    push bc
    push hl
    add LOW(BankMap)
    ld l, a
    ld h, HIGH(BankMap)
    ld a, [hl]
    ld [wCurCfg], a
    ld b, $7F
    OUTC_A
    pop hl
    pop bc
    pop af
    ret

; Screen B (&4000) hides behind the bank window: map configuration 0 for a screen access, and put the
; mapped bank back afterwards. Both keep all registers and flags.
ScreenIn::
    push bc
    OUTI_PORT $7FC0
    pop bc
    ret
ScreenOut::
    push af
    push bc
    ld a, [wCurCfg]
    ld b, $7F
    OUTC_A
    pop bc
    pop af
    ret

SECTION "bankmap", ROM0, ALIGN[8]
; GB bank -> RAM configuration: 1 (HUD, level mechanics, player, weapon art) page 6; 2..9 (levels)
; page 4; 10 (meshes) page 5; 11 (AI, menu music) page 7; 13 / 14 (menu / intermission overlays)
; screen B's page.
BankMap:
    db $C0, $C6, $C4, $C4, $C4, $C4, $C4, $C4, $C4, $C4, $C5, $C7, $C6, $C0, $C0, $C6

; ---- interrupt: 300 Hz. Phase 0 of 5 is a "VBlank" (hFrame, 60 Hz, and the sound tick), phase 2
; samples the input (60 Hz, counted as 4 of the GB's 240 Hz ticks). Every interrupt looks at vsync: the
; Gate Array always raises one while it is on, and the flip waits on the count (a long interrupt could
; hide the whole pulse from a polling loop).
SECTION "isr", ROM0
Isr:
    push af
    push bc
    push de
    push hl
    ld b, $F5
    IN_A_C
    rra
    jr nc, .nv
    ld hl, wVsyncs
    inc [hl]
.nv:
    ld a, [wSplit]
    and a
    call nz, MenuSplit              ; first: it is timed from the interrupt
    ld hl, wTicks
    inc [hl]
    ld hl, wPhase
    inc [hl]
    ld a, [hl]
    cp 5
    jr c, .mid
    ld [hl], 0
    ldh a, [hFrame]
    inc a
    ldh [hFrame], a
    ld a, [wMusOn]
    and a
    call z, SndTick
IF DEF(DISK) || DEF(SNAMENU)
    ld a, [wMusIrq]                 ; menu music
    and a
    jr z, .done
    ld hl, wMusBusy
    ld a, [hl]
    and a
    jr nz, .done
    inc [hl]
    ei                              ; a tick is long: the screen split and the keys must get in
    call MusTickB
    di
    xor a
    ld [wMusBusy], a
ENDC
    jr .done
.mid:
    cp 2
    jr nz, .done
    call KeyScan                    ; C = pad, B = strafe keys (bit 0 left, 1 right)
    push bc
    call InputSample
    pop bc
    ld hl, wAccSR
    bit 1, b
    call nz, Add4
    ld hl, wAccSL
    bit 0, b
    call nz, Add4
.done:
    pop hl
    pop de
    pop bc
    pop af
    ei
    ret

; The menu's screen split. Six interrupts a frame, 52 lines apart, one of them 2 lines into vsync
; (display line 242): there, mode 0 and the logo's inks; at the third after it (line 86), wait until
; about line 94 and switch to mode 1 and the text inks. The logo ends at line 89 and nothing is drawn
; before line 99, so a few lines either way do not show.
MenuSplit:
    ld b, $F5
    IN_A_C
    rra
    jr nc, .count
    xor a
    ld [wSplitN], a
    ld hl, wSplitInks
    ld e, $8C                       ; mode 0, both ROMs off
    jr .set
.count:
    ld hl, wSplitN
    inc [hl]
    ld a, [hl]
    cp 3
    ret nz
    ld b, 110                       ; 4 us a turn
.wait:
    dec b
    jr nz, .wait
    ld hl, wSplitInks + 3
    ld e, $8D                       ; mode 1
.set:
    ld d, 1                         ; pens 1..3
.pen:
    ld b, $7F
    ld a, d
    OUTC_A
    ld a, [hl+]
    OUTC_A
    inc d
    ld a, d
    cp 4
    jr nz, .pen
    ld a, e
    OUTC_A
    ret

; [HL] += 4, saturating.
Add4:
    ld a, [hl]
    add 4
    jr nc, .ok
    ld a, 255
.ok:
    ld [hl], a
    ret

; Keyboard matrix + joystick through the PPI and AY port A -> C = pad (hJoy layout: right, left, up,
; down, fire, strafe, next weapon, start), B = direct strafe keys.
;   up: cursor up, W, joy up       down: cursor down, S, joy down
;   turn: cursor left / right, joy left / right        strafe: A / D, or Shift (fire 2) + turn
;   fire: Space, Control, joy fire 1     next weapon: Tab, Q, E     start: Esc
KeyScan::
    OUTI_PORT $F40E                 ; AY register 14 (keyboard port)
    OUTI_PORT $F6C0
    OUTI_PORT $F600
    OUTI_PORT $F792                 ; PPI port A input
    ld hl, wKeys
    ld de, KeyLines
    ld c, 10
.line:
    ld a, [de]
    inc de
    ld b, $F6
    OUTC_A
    ld b, $F4
    IN_A_C
    cpl
    ld [hl+], a
    dec c
    jr nz, .line
    OUTI_PORT $F782                 ; port A output again
    OUTI_PORT $F600
    ; 1-5 -> wWpnKey, once per press (the lowest one down): wpn.asm picks the weapon
    ld a, [wKeys + 5]               ; line 8: 1 bit 0, 2 bit 1
    and $03
    ld b, a
    ld a, [wKeys + 4]               ; line 7: 4 bit 0, 3 bit 1
    bit 1, a
    jr z, .no3
    set 2, b
.no3:
    bit 0, a
    jr z, .no4
    set 3, b
.no4:
    ld a, [wKeys + 7]               ; line 6: 5 bit 1
    bit 1, a
    jr z, .no5
    set 4, b
.no5:
    ld a, [wWpnHeld]
    ld c, a
    ld a, b
    ld [wWpnHeld], a
    and a
    jr z, .wdone
    cp c
    jr z, .wdone                    ; still held
    ld c, 0
.wk:
    inc c
    rrca
    jr nc, .wk
    ld a, c
    ld [wWpnKey], a
.wdone:
    ; newly pressed keys -> the cheat queue (cheats.asm): code = wKeys index * 8 + bit
    ld hl, wKeys
    ld bc, wCkPrev
    ld e, 0
.ck:
    ld a, [bc]
    ld d, a
    ld a, [hl]
    ld [bc], a
    ld a, d
    cpl
    and [hl]
    call nz, CkPush
    inc hl
    inc bc
    ld a, e
    add 8
    ld e, a
    cp 10 * 8
    jr c, .ck
    ld bc, 0
    ld hl, wKeys
    ld a, [hl+]
    REPT 8
    or [hl]
    inc hl
    ENDR
    or [hl]
    ret z                           ; nothing down
    ld hl, wKeys                    ; line 0: cursor up 0, right 1, down 2, enter 6
    bit 0, [hl]
    jr z, .a0
    set 2, c
.a0:
    bit 1, [hl]
    jr z, .a1
    set 0, c
.a1:
    bit 2, [hl]
    jr z, .a2
    set 3, c
.a2:
    bit 6, [hl]
    jr z, .a3
    set 4, c
.a3:
    inc hl                          ; line 1: cursor left 0
    bit 0, [hl]
    jr z, .b0
    set 1, c
.b0:
    inc hl                          ; line 2: return 2, shift 5, control 7
    bit 2, [hl]
    jr z, .c0
    set 4, c
.c0:
    bit 5, [hl]
    jr z, .c1
    set 5, c
.c1:
    bit 7, [hl]
    jr z, .c2
    set 4, c
.c2:
    inc hl                          ; line 5: space 7
    bit 7, [hl]
    jr z, .d0
    set 4, c
.d0:
    inc hl                          ; line 7: W 3, S 4, D 5
    bit 3, [hl]
    jr z, .e0
    set 2, c
.e0:
    bit 4, [hl]
    jr z, .e2
    set 3, c
.e2:
    bit 5, [hl]
    jr z, .e3
    set 1, b                        ; strafe right
.e3:
    inc hl                          ; line 8: esc 2, A 5
    bit 2, [hl]
    jr z, .f0
    set 7, c
.f0:
    bit 5, [hl]
    jr z, .f3
    set 0, b                        ; strafe left
.f3:
    inc hl                          ; line 9: joystick up 0, down 1, left 2, right 3, fire2 4, fire1 5
    bit 0, [hl]
    jr z, .g0
    set 2, c
.g0:
    bit 1, [hl]
    jr z, .g1
    set 3, c
.g1:
    bit 2, [hl]
    jr z, .g2
    set 1, c
.g2:
    bit 3, [hl]
    jr z, .g3
    set 0, c
.g3:
    bit 4, [hl]
    jr z, .g4
    set 5, c
.g4:
    bit 5, [hl]
    ret z
    set 4, c
    ret

KeyLines:
    db $40, $41, $42, $45, $47, $48, $49, $46, $43, $44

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
    bit 5, c
    jr z, .turn
    inc hl
    inc hl
.turn:
    HoldTick 0
    HoldTick 1
    ret

SECTION "platvars", WRAM0
wCurCfg::   ds 1                    ; RAM configuration of the mapped bank
wTicks::    ds 1                    ; 300 Hz interrupts
wPhase::    ds 1
wKeys::     ds 10                   ; keyboard lines 0 1 2 5 7 8 9 6 3 4, 1 = down
wWpnHeld:   ds 1                    ; 1-5 down at the last scan
wWpnKey::   ds 1                    ; key 1-5 pressed, 0 none
wVsyncs::   ds 1                    ; interrupts that saw vsync (video.asm Flip)

SECTION "stack", WRAM0
wStackMem:: ds $180
