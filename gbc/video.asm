; Video scenario runner (build-gbc.bat video, tools/video_build.py). Port of src/video.asm.
; Tables: gbc/build/video.inc (tools/video_gen.py, SoA, shared layout with the A8 / BBC).
;
; VideoStepB (bank 11, next to the AI so it can wake enemies) is a small state machine driven by
; VideoMain (main.asm, ROM0): LoadLevel / EnterRoom switch the ROM bank, so the trampoline runs
; them and calls back in.
;   phase 1  -> A = 1, B = level: trampoline runs LoadLevel + WpnInit, then calls back
;   phase 2  apply the scenario -> A = 2, B = room: trampoline runs EnterRoom, then calls back
;   phase 0  per frame (end of the Demo loop): wait for A / Start, run the step clock, the
;            attack hold-offs, the first-frame wake; next scenario -> phase 1
; Hooks (IF DEF(VIDEO)): ReadJoy takes wScriptJoy, AiTick returns while frozen, EnEnterAttack /
; EnEnterDemonAttack return while wVidAtk* runs, PlayerDamage returns with wVidGod, the thing
; draw reads type / x / z from the map (barrels moved per scenario).

IF DEF(VIDEO)

INCLUDE "hw.inc"
INCLUDE "map_fields.inc"
INCLUDE "en.inc"

DEF VID_ATK_NEVER EQU $FF
DEF NUM_EN EQU 24

; WRAMX bank 1 (mapped in play): WRAM0 past aivars is the stack ($CF00-$CFFF).
SECTION "video_vars", WRAMX, BANK[1]
wVidIdx::     ds 1                  ; current scenario
wVidPhase::   ds 1                  ; see above
wVidMode::    ds 1                  ; 0 script runs, 1 frozen until A / Start, 2 done (frozen)
wVidGod::     ds 1                  ; PlayerDamage returns
wVidStep::    ds 1                  ; current step (vp_*)
wVidMs::      ds 2                  ; ms left in the step
wVidWpend::   ds 1                  ; wake the marked enemies on the first run frame
wVidRoom::    ds 1
wVidEnd::     ds 1
wVidOam::     ds 1                  ; wOamUsed across LoadLevel + WpnInit (see .load)
; Two ms clocks per enemy ($FFFF = for good): lo bytes then hi bytes, 2 * NUM_EN each, so
; VidTick runs both down in one loop.
wVidAtkL::    ds NUM_EN             ; ms before the enemy may attack
wVidHoldL::   ds NUM_EN             ; ms it stands still (ai.asm EnemiesUpdate skips its think)
wVidAtkH::    ds NUM_EN
wVidHoldH::   ds NUM_EN
wVidWake::    ds NUM_EN
IF DEF(VIDEOCHECK)
wVidSeen::    ds NUM_EN             ; tools/video_check.py: bit n = the enemy was in state n while the script ran
ENDC

ASSERT wVidAtkH == wVidAtkL + 2 * NUM_EN && wVidHoldH == wVidHoldL + 2 * NUM_EN

SECTION "video", ROMX, BANK[11]

; A = \1[A]. Clobbers HL.
MACRO LDTAB
    add LOW(\1)
    ld l, a
    adc HIGH(\1)
    sub l
    ld h, a
    ld a, [hl]
ENDM

; A = \1[wVidIdx]. Clobbers HL.
MACRO VSGET
    ld a, [wVidIdx]
    LDTAB \1
ENDM

; [\1 + C] = A (B must be 0). Clobbers HL.
MACRO STSLOT
    ld hl, \1
    add hl, bc
    ld [hl], a
ENDM

; Called with ROM bank 11 mapped. Returns A = 0 done, 1 load level B, 2 enter room B.
VideoStepB::
    ld a, [wVidPhase]
    cp 1
    jr z, .load
    cp 2
    jp z, VidApply
    cp 3
    jr z, .entered
    jp VidTick
.load:
    ld a, [wOamUsed]                ; WpnInit (WpnVideoInit) zeroes it, but the outgoing weapon is still in
    ld [wVidOam], a                 ; OAM: VidApply puts it back so the next WpnVBlank hides the leftovers
    ld a, 2
    ld [wVidPhase], a
    VSGET vs_glevel
    ld b, a
    ld a, 1
    ret
.entered:
    xor a
    ld [wVidPhase], a
    ret

; ---- apply the scenario (after LoadLevel + WpnInit) ------------------------------------
VidApply:
    ld a, [wVidOam]
    ld [wOamUsed], a
    ld a, 3
    ld [wVidPhase], a
    VSGET vs_xl
    ld [wCamX], a
    VSGET vs_xh
    ld [wCamX + 1], a
    VSGET vs_zl
    ld [wCamZ], a
    VSGET vs_zh
    ld [wCamZ + 1], a
    xor a
    ld [wCamY], a
    ld [wFloorYL], a
    ld [wTurnFrac], a
    VSGET vs_floor
    ld [wFloorY], a
    add EYE_HEIGHT
    ld [wCamY + 1], a
    VSGET vs_yaw
    ld [wYaw], a
    VSGET vs_hp
    ld [wHP], a
    VSGET vs_arm
    ld [wArmor], a
    VSGET vs_armk
    ld [wArmorKind], a
    VSGET vs_keys
    ld [wHaveKeys], a
    VSGET vs_have
    or 1                            ; GBC: the fist has bit 0
    ld [wHaveWpn], a
    VSGET vs_bul
    ld [wAmmoBul], a
    VSGET vs_shl
    ld [wAmmoShl], a
    VSGET vs_rkt
    ld [wAmmoRkt], a
    VSGET vs_pack
    ld [wHavePack], a
    VSGET vs_god
    ld [wVidGod], a
    VSGET vs_wait
    ld [wVidMode], a
    VSGET vs_cur
    call VidSetWpn
    VSGET vs_room
    ld [wVidRoom], a
    ld a, 1
    ld [wVidWpend], a
IF DEF(VIDEOCHECK)
    ld hl, wVidSeen
    ld b, NUM_EN
    xor a
.clrSeen:
    ld [hl+], a
    dec b
    jr nz, .clrSeen
ENDC

    ; every enemy gone, then the kept ones
    ld bc, 0
.gone:
    ld a, [wEnN]
    cp c
    jr z, .en
    ld a, EN_GONE
    STSLOT wEnState
    xor a
    STSLOT wVidAtkL
    STSLOT wVidAtkH
    STSLOT wVidHoldL
    STSLOT wVidHoldH
    STSLOT wVidWake
    inc c
    jr .gone
.en:
    ld a, [wVidIdx]
    inc a
    LDTAB vs_en_o
    ld [wVidEnd], a
    VSGET vs_en_o
    ld e, a                         ; E = record
.enl:
    ld a, [wVidEnd]
    cp e
    jp z, .th
    ld a, e
    LDTAB ve_slot
    ld c, a
    ld b, 0
    ld a, e
    LDTAB ve_x
    STSLOT wEnX
    ld a, e
    LDTAB ve_y
    STSLOT wEnY
    ld a, e
    LDTAB ve_z
    STSLOT wEnZ
    ld a, e
    LDTAB ve_rot
    STSLOT wEnRot
    ld a, e
    LDTAB ve_dir
    STSLOT wEnDir
    ld a, e
    LDTAB ve_atk_l
    STSLOT wVidAtkL
    ld a, e
    LDTAB ve_atk_h
    STSLOT wVidAtkH
    ld a, e
    LDTAB ve_hold_l
    STSLOT wVidHoldL
    ld a, e
    LDTAB ve_hold_h
    STSLOT wVidHoldH
    ld a, e
    LDTAB ve_wake
    STSLOT wVidWake
    ld a, [wVidRoom]
    STSLOT wEnRoom
    ld a, EN_IDLE
    STSLOT wEnState
    xor a
    STSLOT wEnXL
    STSLOT wEnZL
    STSLOT wEnFrame
    STSLOT wEnTimer
    STSLOT wEnTimerH
    STSLOT wEnStep
    STSLOT wEnStepH
    STSLOT wEnPainI
    STSLOT wEnAtk                   ; (HP: LoadEnemies set it from the type, which stays)
    inc e
    jp .enl

    ; barrels: thing slots of this room, re-typed and moved in the map
.th:
    ld a, [wVidIdx]
    inc a
    LDTAB vs_th_o
    ld [wVidEnd], a
    VSGET vs_th_o
    ld e, a
.thl:
    ld a, [wVidEnd]
    cp e
    jr z, .hd
    ld a, e
    LDTAB vt_slot
    ld c, a
    ld b, 0
    xor a
    STSLOT wThTaken
    ld a, e
    LDTAB vt_type
    ld d, F_TH_TYPE
    call VidMapPut
    ld a, e
    LDTAB vt_x
    ld d, F_TH_X
    call VidMapPut
    ld a, e
    LDTAB vt_y
    ld d, F_TH_Y
    call VidMapPut
    ld a, e
    LDTAB vt_z
    ld d, F_TH_Z
    call VidMapPut
    inc e
    jr .thl

.hd:
    ld a, [wVidIdx]
    inc a
    LDTAB vs_hd_o
    ld [wVidEnd], a
    VSGET vs_hd_o
    ld e, a
.hdl:
    ld a, [wVidEnd]
    cp e
    jr z, .st
    ld a, e
    LDTAB vh_slot
    ld c, a
    ld b, 0
    ld a, 1
    STSLOT wThTaken
    inc e
    jr .hdl

.st:
    ld a, VID_SEED
    ldh [hRnd], a
    VSGET vs_st_o
    ld [wVidStep], a
    call VidLoadStep
    ld a, [wVidMode]
    and a
    jr z, .room
    xor a                           ; waiting: nothing held
    ld [wScriptJoy], a
.room:
    VSGET vs_room
    ld b, a
    ld a, 2
    ret

; A = value, D = field id, C = thing index: payload byte (WRAM bank 2) = A. Keeps BC, E.
VidMapPut:
    push af
    ld a, d
    add a
    ld l, a
    ld h, HIGH(wFieldPtr)
    ld a, [hl+]
    ld h, [hl]
    add c
    ld l, a
    adc h
    sub l
    ld h, a
    ld a, 2
    ldh [rSVBK], a
    pop af
    ld [hl], a
    ld a, 1
    ldh [rSVBK], a
    ret

; A = weapon id (owned: video_gen.py checked). As WpnUpdate's SELECT switch.
VidSetWpn:
    ld [wWpnCur], a
    xor a
    ld [wWpnTimer], a
    ld [wWpnAnim], a
    ld [wFlashTimer], a
    ret

; wVidStep -> wVidMs, wScriptJoy; a step that names a weapon switches now.
VidLoadStep:
    ld a, [wVidStep]
    LDTAB vp_ms_l
    ld [wVidMs], a
    ld a, [wVidStep]
    LDTAB vp_ms_h
    ld [wVidMs + 1], a
    ld a, [wVidStep]
    LDTAB vp_pad
    ld [wScriptJoy], a
    ld a, [wVidStep]
    LDTAB vp_wpn
    cp $FF
    ret z
    jr VidSetWpn

; ---- per frame ------------------------------------------------------------------------
VidTick:
    ld a, [wVidMode]
    and a
    jr z, .run
    dec a
    jr nz, .hold                    ; done
    ld a, [wPadLive]                ; waiting: A or Start begins the script
    ld b, a
    ld a, [wPadLatch]
    or b
    and JOY_A | JOY_START
    jr z, .hold
    xor a
    ld [wVidMode], a
    ld [wPadLatch], a
    ld a, [wVidStep]                ; the step's pad from the next frame
    LDTAB vp_pad
    ld [wScriptJoy], a
    xor a
    ret
.hold:
    xor a
    ld [wScriptJoy], a
    ret

.run:
    ld a, [wVidWpend]
    and a
    jr z, .atk
    xor a
    ld [wVidWpend], a
    ld c, a
.wake:
    ld a, [wEnN]
    cp c
    jr z, .atk
    ld b, 0
    ld hl, wVidWake
    add hl, bc
    ld a, [hl]
    and a
    jr z, .wn
    ld hl, wEnState
    add hl, bc
    ld a, [hl]
    cp EN_IDLE
    jr nz, .wn
    ld a, c
    ld [wObjI], a
    push bc
    call EnEnterAlert
    pop bc
.wn:
    inc c
    jr .wake

    ; VIDEOCHECK: log the states each enemy reaches (tools/video_check.py)
.atk:
IF DEF(VIDEOCHECK)
    ld c, 0
.sl:
    ld a, [wEnN]
    cp c
    jr z, .clk
    ld b, 0
    ld hl, wEnState
    add hl, bc
    ld a, [hl]
    cp 8
    jr nc, .sn
    ld e, a
    ld a, 1
.sh:
    dec e
    bit 7, e
    jr nz, .shd
    add a
    jr .sh
.shd:
    ld hl, wVidSeen
    add hl, bc
    or [hl]
    ld [hl], a
.sn:
    inc c
    jr .sl
.clk:
ENDC
    ; attack hold-offs and stand-still clocks count down by wDtMs; $FFFF never does
    ld c, 0
.al:
    ld a, c
    cp 2 * NUM_EN
    jr z, .step
    ld b, 0
    ld hl, wVidAtkL
    add hl, bc
    ld d, h
    ld e, l                         ; DE = &lo
    ld hl, wVidAtkH
    add hl, bc                      ; HL = &hi
    ld a, [de]
    and [hl]
    inc a
    jr z, .an                       ; $FFFF
    ld a, [de]
    or [hl]
    jr z, .an
    ld a, [wDtMs]
    ld b, a
    ld a, [de]
    sub b
    ld [de], a
    ld a, [hl]
    sbc 0
    ld [hl], a
    jr nc, .an
    xor a
    ld [de], a
    ld [hl], a
.an:
    inc c
    jr .al

.step:
    ld a, [wDtMs]
    ld b, a
    ld a, [wVidMs]
    sub b
    ld [wVidMs], a
    ld a, [wVidMs + 1]
    sbc 0
    ld [wVidMs + 1], a
    jr c, .next                     ; ran past the end
    ld b, a
    ld a, [wVidMs]
    or b
    jr z, .next
    xor a
    ret
.next:
    ld a, [wVidStep]
    inc a
    ld [wVidStep], a
    ld b, a
    ld a, [wVidIdx]
    inc a
    LDTAB vs_st_o
    cp b
    jr z, .scen
    call VidLoadStep
    xor a
    ret
.scen:
    ld a, [wVidIdx]
    inc a
    cp VID_N
    jr nc, .done
    ld [wVidIdx], a
    ld a, 1
    ld [wVidPhase], a
    xor a
    ld [wScriptJoy], a
    jp VideoStepB
.done:
    ld a, 2
    ld [wVidMode], a
    xor a
    ld [wScriptJoy], a
    ret

; C = enemy (wObjI): Z = it may enter its attack (no hold-off). Clobbers A, HL, D, E.
VidAtkHeld::
    ld a, [wObjI]
    ld e, a
    ld d, 0
    ld hl, wVidAtkL
    add hl, de
    ld a, [hl]
    ld hl, wVidAtkH
    add hl, de
    or [hl]
    ret

INCLUDE "video.inc"

ENDC
