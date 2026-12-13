; da8m GBC port - phase 1 spike.
; CGB-only header, MBC5, double speed, 128x112 viewport (16x14 column-major
; tiles) drawn from a WRAM framebuffer into VRAM bank 0/1 (double buffered by
; flipping the tile-attribute bank bit).
;
; Build modes (build-gbc.bat): default = spinning room demo; `test` = static
; line pattern; `bench`; `pose`; `live` (demo that stops after 3 frames).

INCLUDE "hw.inc"

SECTION "vblank_vec", ROM0[$0040]
    jp VBlankISR

SECTION "stat_vec", ROM0[$0048]
    jp StatISR

SECTION "timer_vec", ROM0[$0050]
    jp TimerISR

SECTION "entry", ROM0[$0100]
    nop
    jp Start

SECTION "header", ROM0[$0104]
    ds $0150 - $0104, 0             ; rgbfix writes logo, title, checksums

SECTION "code", ROM0

Start:
    di
    ld sp, STACK_TOP                ; WRAM0 $CF00-$CFFF

.waitVBlank:
    ldh a, [rLY]
    cp 144
    jr c, .waitVBlank
    xor a
    ldh [rLCDC], a                  ; LCD off (only legal in VBlank)

    ; Double speed. IE/IF clear and joypad lines deselected, then STOP.
    xor a
    ldh [rIF], a
    ldh [rIE], a
    ld a, $30
    ldh [rP1], a
    ld a, 1
    ldh [rKEY1], a
    stop

    ld a, 1                         ; menu choices before the first menu (test builds keep these)
    ld [wDifficulty], a
    ld a, 15
    ld [wEffectsVol], a
    xor a
    ld [wGameDone], a

; LCD off, interrupts off. The menu (gbc/menu.asm) runs first, then the game is set up from scratch.
Reboot:
IF !DEF(TEST_EXIT) && !DEF(LIVETEST) && !DEF(INTERTEST) && !DEF(VIDEOCHECK)
    ld a, BANK(MenuRunB)
    ld [rROMB0], a
    call MenuRunB
ENDC

    ; VRAM: clear both banks, hex font, map.
    ld a, 1
    ldh [rVBK], a
    call ClearVRAMBank
    xor a
    ldh [rVBK], a
    call ClearVRAMBank
    call InstallFont
    call InitViewMap

    xor a
    ldh [rSCX], a
    ldh [rSCY], a
    ldh [hFrame], a
    ldh [hVBlank], a
    ldh [hShow], a
    ldh [hPlane], a

    ldh a, [rKEY1]
    and $80
    ldh [hSpeed], a

    call SndInit
    ; Level 0 (E1M1): map into WRAM bank 2, spawn camera, spawn room mesh.
    xor a
    ld [wPoseI], a
    ldh [hLastFrame], a
    ld [wHaveKeys], a
    ; ld a, 7 ; E1M8 ; TEMP!
    call LoadLevel
    call WpnInit
    call HudInit                    ; HUD font / attributes, room palettes (LCD still off)
    call HudUpdate                  ; real HUD numbers for the first HudBlit (else frame 2 rewrites them on top of the weapon upload)
    ld a, $A5
    ldh [hRnd], a

    ; Test builds: static line pattern into bank 0 (tools/gbc_check.py). The game starts on a blank frame, not the
    ; pattern, which would show until the first flip.
    call ClearFB
IF DEF(TEST_EXIT)
    call DrawTestSet
ENDC
    xor a
    call CopyFBGeneral

    ld a, 111
    ldh [rLYC], a
    ld a, $40                       ; STAT interrupt on LY = LYC
    ldh [rSTAT], a
    xor a                           ; input sampling: zero the counters, then TIMA 256 - 34 per tick
    ld [wAccF], a
    ld [wAccB], a
    ld [wAccTR], a
    ld [wAccTL], a
    ld [wAccSR], a
    ld [wAccSL], a
    ld [wPadLive], a
    ld [wPadLatch], a
    ld [wTurnFrac], a
    ld a, 256 - INPUT_DIV
    ldh [rTMA], a
    ldh [rTIMA], a
    ld a, %100                      ; timer on, 4096 Hz (doubled in double speed)
    ldh [rTAC], a
    ld a, IEF_VBLANK | IEF_STAT | IEF_TIMER
    ldh [rIE], a
    ld a, LCDCF_ON | LCDCF_BGON | LCDCF_BG8000 | LCDCF_OBJON | LCDCF_OBJ16
    ldh [rLCDC], a
    ei

IF DEF(BENCH)
    call RunBench
ENDC

IF DEF(POSETEST)
    call RunPoseTest
ENDC

IF DEF(MAPTEST)
    call RunMapTest
ENDC

IF DEF(MOVETEST)
    call RunMoveTest
ENDC

IF DEF(WORLDTEST)
    call RunWorldTest
ENDC

IF DEF(ENTTEST)
    call RunEntTest
ENDC

IF DEF(SMOKE)
    call RunSmoke
ENDC

IF DEF(PICKUNIT)
    call RunPickUnit
ENDC

IF DEF(COMBUNIT)
    call RunCombUnit
ENDC

IF DEF(LOSUNIT)
    call RunLosUnit
ENDC

IF DEF(TEST_EXIT)
    ; Let a couple of frames reach the screen before MainLoop, where
    ; tools/gbc_check.py sets a breakpoint (headless BGB exits on it).
    ld b, 3
IF DEF(SMOKE) || DEF(ENTTEST)
.testWait:                          ; these ROMs never service VBlank waits (see tools/gbc_smoke.py)
    halt
    nop
    dec b
    jr nz, .testWait
ELSE
.testWait:
    call WaitVBlank                 ; halt alone also wakes on the input timer
    dec b
    jr nz, .testWait
ENDC
ENDC

IF DEF(INTERTEST)
    ; build-gbc.bat inter (tools/gbc_intercheck.py): fake an exit from the third level with some statistics.
    ld a, 2
    ld [wLevel], a
    ld a, 7
    ld [wKills], a
    ld a, 12
    ld [wStItems], a
    ld a, 1
    ld [wStSecrets], a              ; 1 of the 3 secret triggers of the loaded map (E1M1)
    ld a, LOW(95)
    ld [wStSec], a
    ld a, 1
    ld [wNextLevelReq], a
ENDC

IF DEF(VIDEO)
    xor a                           ; gbc/video.asm: load and set up scenario 0
    ld [wVidIdx], a
    inc a
    ld [wVidPhase], a
    call VideoMain
ENDC

MainLoop:
IF DEF(TEST_EXIT)
    ; Test builds stop here; park instead of running the demo.
.park:
    halt
    nop
    jr .park
ENDC

; ---- demo: spinning room, double buffered ---------------------------------
Demo:
IF DEF(INTERTEST)
    ld a, [wImDone]                 ; screenshot the game 30 frames after the intermission
    and a
    jr z, .imd
    inc a
    ld [wImDone], a
    cp 30
    call z, ImDbgGame
.imd:
ENDC
    call ClearFBLive                ; interrupts stay on (VBlank / STAT must not run late)
    ei
    call RenderScene
IF !DEF(NOOBJ)
    call DrawWorldObjects
ENDC
    ldh a, [hShow]
    xor 1
    call CopyFBHBlank               ; into the hidden bank
    call WaitVBlank
    ldh a, [hShow]
    xor 1
    ldh [hShow], a
    call ShowBank                   ; flip
    call WpnVBlank
    call HudBlit
IF DEF(LIVETEST)
    ; Record the VBlank counter per iteration under a "LIVE" magic.
    ld hl, wPoseMagic
    ld a, 'L'
    ld [hl+], a
    ld a, 'I'
    ld [hl+], a
    ld a, 'V'
    ld [hl+], a
    ld a, 'E'
    ld [hl], a
    ld a, [wPoseI]
    ld c, a
    ld b, 0
    ld hl, wPoseOut
    add hl, bc
    ldh a, [hFrame]
    ld [hl], a
    ld a, c
    inc a
    ld [wPoseI], a
    cp 6
    jr nz, .noStop
    ld a, [wItemSpin + 1]           ; pickups' yaw at the last draw
    ld [wPoseOut + 8], a
    ld hl, wEnFrame                 ; enemies' clip frames at the last draw
    ld de, wPoseOut + 16
    ld b, 24
.cpFr:
    ld a, [hl+]
    ld [de], a
    inc de
    dec b
    jr nz, .cpFr
    ldh a, [hOver]                  ; input timer ticks and VBlanks since boot (tick rate check)
    ld [wPoseOut + 9], a
    ldh a, [hFrame]
    ld [wPoseOut + 10], a
    call WaitVBlank
    call WaitVBlank
    jp LiveStop
.noStop:
ENDC
    call CrackTick                  ; A8 tick_crack: after the frame time, before the move
    call UpdateMove
    call LevelUpdate
    call QuickKeys                  ; Start + A / B: quicksave / quickload (before WpnUpdate: A must not fire)
    call WpnUpdate
    call PickupScan
    call CombatUpdate
    call HudUpdate
IF DEF(VIDEO)
    call VideoMain
ENDC
    jp Demo

IF DEF(VIDEO)
; gbc/video.asm VideoStepB (bank 11) asks for LoadLevel / EnterRoom, which map their own banks.
VideoMain::
    ld a, BANK(VideoStepB)
    ld [rROMB0], a
    call VideoStepB                 ; A = 0 done, 1 load level B, 2 enter room B
    dec a
    jr z, .load
    dec a
    jr z, .room
    ld a, [wLevelBank]
    ld [rROMB0], a
    ret
.load:
    ld a, b
    call LoadLevel
    call WpnInit
    jr VideoMain
.room:
    ld a, b
    call EnterRoom
    jr VideoMain
ENDC

IF !DEF(TEST_EXIT) && !DEF(LIVETEST)
; After E1M8 (LevelUpdate): back to the menu, which shows the ending pages (A8 episode_done -> game_complete).
Restart::
    di
    ld sp, STACK_TOP
.w:
    ldh a, [rLY]
    cp 144
    jr c, .w
    xor a
    ldh [rLCDC], a
    ldh [rIE], a
    ldh [rIF], a
    ldh [rSTAT], a
    jp Reboot

; Menu music (gbc/music.asm, own ROM bank), called from the menu bank.
MusStart::
    ld a, BANK(MusStartB)
    ld [rROMB0], a
    call MusStartB
    jr MenuBank
MusStop::
    ld a, BANK(MusStopB)
    ld [rROMB0], a
    call MusStopB
    jr MenuBank
MusTick::
    ld a, BANK(MusTickB)
    ld [rROMB0], a
    call MusTickB
MenuBank:
    ld a, BANK(MenuRunB)
    ld [rROMB0], a
    ret
ENDC

IF DEF(INTERTEST)
ImDbgGame::
    nop
    ret
ENDC

IF DEF(LIVETEST)
LiveStop::                           ; headless test breakpoint (tools/gbc_check.py --live)
    nop
    jr LiveStop
ENDC

IF DEF(TEST_EXIT)
; Draw every line in TestLines. Clobbers all.
DrawTestSet::
    ld hl, TestLines
.next:
    ld a, [hl+]
    cp $FF
    ret z
    ld b, a
    ld a, [hl+]
    ld c, a
    ld a, [hl+]
    ld d, a
    ld a, [hl+]
    ld e, a
    push hl
    call DrawLine
    pop hl
    jr .next
ENDC

; a = value, hl = dest. Writes two hex-digit tiles (digit d = tile FONT_TILE0 + d).
PutHex:
    ld b, a
    swap a
    and $0F
    add FONT_TILE0
    ld [hl+], a
    ld a, b
    and $0F
    add FONT_TILE0
    ld [hl], a
    ret

MACRO HoldTick                      ; \1 = hJoy bit in C; HL = counter, advances; saturates at 255
    bit \1, c
    jr z, .s\@
    inc [hl]
    jr nz, .s\@
    dec [hl]
.s\@:
    inc hl
ENDM

; C = pad (hJoy layout): remember it, latch the buttons, count the held directions.
; Clobbers A, B, HL.
InputSample::
    ld a, c
    ld [wPadLive], a
    and $F0                         ; A, B, Select, Start: latched until the next frame reads them
    ld b, a
    ld a, [wPadLatch]
    or b
    ld [wPadLatch], a
    ld hl, wAccF
    HoldTick 2                      ; up: forward
    HoldTick 3                      ; down: back
    bit 5, c                        ; B held: left / right strafe instead of turn
    jr z, .turn
    inc hl
    inc hl
.turn:
    HoldTick 0
    HoldTick 1
    ret

; Input tick: read the pad and sample it (see input.asm).
; The bench / pose builds reprogram the timer and only use hOver.
TimerISR:
    push af
    push bc
    push hl
    ldh a, [hOver]
    inc a
    ldh [hOver], a
    ld a, $20                       ; d-pad
    ldh [rP1], a
    ldh a, [rP1]
    ldh a, [rP1]
    ldh a, [rP1]
    cpl
    and $0F
    ld b, a
    ld a, $10                       ; buttons
    ldh [rP1], a
    ldh a, [rP1]
    ldh a, [rP1]
    ldh a, [rP1]
    cpl
    and $0F
    swap a
    or b
    ld c, a
    ld a, $30
    ldh [rP1], a
    call InputSample
    pop hl
    pop bc
    pop af
    reti

; LY = 111 (LYC): at the end of that line switch sprites off, so the weapon is clipped at the
; viewport bottom like the A8 build (rows >= 128 are never drawn). VBlankISR switches them back on.
StatISR:
    push af
.hblank:
    ldh a, [rSTAT]
    and 3
    jr nz, .hblank
    ldh a, [rLCDC]
    and $FF - LCDCF_OBJON - LCDCF_BG8000    ; HUD rows: no sprites, $8800 tiles (HUD font at $9000)
    ldh [rLCDC], a
    push bc                                 ; sound effects, one envelope step per frame (gbc/sound.asm).
    push de                                 ; Here and not in VBlankISR: the VBlank budget is spent on the
    push hl                                 ; flip, weapon OAM and HudBlit (the palette upload is last).
    ldh a, [rSVBK]                          ; the interrupted code may be inside a MapGet / MapPut / LoadLevel
    push af                                 ; window (SVBK = 2): ISR code reads WRAMX variables, so bank 1
    ld a, 1                                 ; for the duration and the interrupted bank back after
    ldh [rSVBK], a
    call SndTick
    pop af
    ldh [rSVBK], a
    pop hl
    pop de
    pop bc
    pop af
    reti

VBlankISR:
    push af
    ldh a, [rLCDC]
    or LCDCF_OBJON | LCDCF_BG8000           ; viewport: sprites on, $8000 tiles
    ldh [rLCDC], a
    ldh a, [hFrame]
    inc a
    ldh [hFrame], a
    ldh a, [hVBlank]
    and a
    jr z, .flip                             ; the main loop waits on this VBlank and runs WpnVBlank itself
    push bc
    push de
    push hl
    ldh a, [rSVBK]                          ; WpnTick reads / writes WRAMX variables (wApFlashN is a loop
    push af                                 ; bound into OAM): with SVBK = 2 from an interrupted MapGet it
    ld a, 1                                 ; read map bytes and ran off the end of OAM into the IO registers
    ldh [rSVBK], a                          ; (LCDC = $63: LCD off, HDMA never finishes, white screen)
    call WpnTick                            ; weapon recoil / flash at VBlank rate (gbc/wpn.asm)
    pop af
    ldh [rSVBK], a
    pop hl
    pop de
    pop bc
.flip:
    ld a, 1
    ldh [hVBlank], a
    pop af
    reti

INCLUDE "font.inc"
IF DEF(TEST_EXIT)                       ; release: ROM0 is nearly full
INCLUDE "test_lines.inc"
ENDC
