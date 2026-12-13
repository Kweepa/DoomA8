; Weapons: ammo, timers, pose (gbc/wpn.asm). Logic bank, except the stubs; video.asm draws.
WPN_FIST equ 0
WPN_SHOT equ 1
WPN_CHAIN equ 2
WPN_ROCKET equ 3
WPN_PISTOL equ 4
WPN_SAW equ 5
NUM_WPN equ 6
AMMO_NONE equ 0
AMMO_BULLET equ 1
AMMO_SHELL equ 2
AMMO_ROCKET equ 3
FLASH_TICKS equ 7

 SECTION "wpnart", logic
 INCLUDE "wpnart.asm", logic
 SECTION "wpn", logic
 INCLUDE "cc3wpntab.inc", logic
; idle frame, alt frame, flash 0, flash 1 ($FF none), period, anim length, ammo type, cost
WpnDef
 fcb WF_FIST_HAND,WF_FIST_PUNCH,$FF,$FF,WPN_PERIOD_FIST,WPN_ANIM_FIST,AMMO_NONE,0
 fcb WF_SHOT,WF_SHOT_COCK,WF_MUZZLE,WF_MUZZLE_B,WPN_PERIOD_SHOT,WPN_ANIM_SHOT,AMMO_SHELL,1
 fcb WF_CHAIN_A,WF_CHAIN_B,WF_MUZZLE,WF_MUZZLE_B,WPN_PERIOD_CHAIN,WPN_ANIM_CHAIN,AMMO_BULLET,1
 fcb WF_ROCKET,WF_ROCKET,WF_MUZZLE,WF_MUZZLE_B,WPN_PERIOD_ROCKET,WPN_ANIM_ROCKET,AMMO_ROCKET,1
 fcb WF_PISTOL,WF_PISTOL,WF_MUZZLE,WF_MUZZLE_B,WPN_PERIOD_PISTOL,WPN_ANIM_PISTOL,AMMO_BULLET,1
 fcb WF_SAW,WF_SAW,$FF,$FF,WPN_PERIOD_SAW,WPN_ANIM_SAW,AMMO_NONE,0
WpnBits fcb 1,2,4,8,16,32
WpnCycle fcb WPN_SAW,WPN_CHAIN,WPN_ROCKET,WPN_FIST,WPN_SHOT,WPN_PISTOL
; keys 1-5: fist / chainsaw, pistol, shotgun, chaingun, rocket launcher
WpnKeys fcb WPN_FIST,WPN_PISTOL,WPN_SHOT,WPN_CHAIN,WPN_ROCKET

; U = &WpnDef[wWpnCur].
WpnDefPtr
 lda wWpnCur
 ldb #8
 mul
 addd #WpnDef
 tfr d,u
 rts

WpnInitB
 ldx #.clr
.c
 ldu ,x++
 beq .set
 clr ,u
 bra .c
.set
 lda #(1<<WPN_FIST)|(1<<WPN_PISTOL)
 sta wHaveWpn
 lda #WPN_PISTOL
 sta wWpnCur
 lda #A8_START_BUL
 sta wAmmoBul
 lda #A8_START_SHL
 sta wAmmoShl
 lda #A8_START_HP
 sta wHP
 lda #A8_START_ARMOUR
 sta wArmor
 lda #$FF
 sta wBodyFrame
 sta wFlashFrame
 rts
.clr
 fdb wAmmoRkt,wHavePack,wArmorKind,wPuKind,wPuMs,wPuMs+1,wPickupMs,wPickupMs+1,wDeadMs,wDeadMs+1
 fdb wAmmoNone,wKills,wWpnTimer,wWpnAnim,wFlashTimer,wFlashSel,wWpnSelPrev,wBobPhase,wWpnDy,wSawFlip
 fdb wFireEvent,wWpnKeyWas,0

; wMoveDt = 60 Hz ticks since the last frame.
WpnUpdateB
 lda wHP
 lbeq .ret
 lda wWpnKey                        ; 1-5: a direct choice, on a new press
 cmpa wWpnKeyWas
 beq .noKey
 sta wWpnKeyWas
 tsta
 beq .noKey
 ldx #WpnKeys-1
 ldb a,x
 bne .owned
 lda wWpnCur                        ; 1 again: the chainsaw, if there is one
 bne .owned
 lda wHaveWpn
 bita #1<<WPN_SAW
 beq .owned
 ldb #WPN_SAW
.owned
 ldx #WpnBits
 abx
 lda ,x
 bita wHaveWpn
 beq .noKey
 cmpb wWpnCur
 beq .noKey
 tfr b,a
 bra .picked
.noKey
 lda <hJoy
 anda #JOY_SELECT
 ldb wWpnSelPrev
 sta wWpnSelPrev
 beq .noSwitch
 tstb
 bne .noSwitch                      ; held, not a new press
 ldb wWpnCur
.next
 ldx #WpnCycle                      ; (the fist is always owned: this ends)
 abx
 ldb ,x
 ldx #WpnBits
 abx
 lda ,x
 bita wHaveWpn
 beq .next
 tfr b,a
.picked
 sta wWpnCur
 clr wWpnTimer
 clr wWpnAnim
 clr wFlashTimer
.noSwitch
 lda wWpnTimer
 suba <wMoveDt
 bcc .t1
 clra
.t1
 sta wWpnTimer
 ldb wWpnAnim                       ; B = anim time before this frame
 tfr b,a
 suba <wMoveDt
 bcc .t2
 clra
.t2
 sta wWpnAnim
 lda wWpnCur                        ; SGCOCK as the shotgun's pump starts
 cmpa #WPN_SHOT
 bne .t2x
 tstb
 beq .t2x
 pshs b
 lda wWpnAnimLen
 suba ,s+
 cmpa #WPN_COCK_SHOT
 bhs .t2x
 lda wWpnAnimLen
 suba wWpnAnim
 cmpa #WPN_COCK_SHOT
 blo .t2x
 lda #SND_SGCOCK
 jsr PlaySound
.t2x
 lda wFlashTimer
 suba <wMoveDt
 bcc .t3
 clra
.t3
 sta wFlashTimer
 lda <hJoy                          ; fire?
 bita #JOY_A
 beq .noFire
 lda wWpnTimer
 bne .noFire
 bsr WpnDefPtr
 ldb 6,u                            ; ammo type
 beq .fire
 ldx #wAmmoNone
 abx
 lda ,x
 suba 7,u
 blo .noFire                        ; not enough
 sta ,x
.fire
 ldd 4,u
 sta wWpnTimer
 stb wWpnAnim
 stb wWpnAnimLen
 lda #1
 sta wFireEvent
 ldb wWpnCur                        ; (fist / chainsaw sound on a hit instead)
 ldx #SndWpn
 abx
 lda ,x
 cmpa #SND_NONE
 beq .noWake
 jsr PlaySound
 lda #1                             ; guns wake the room
 sta wGunshotWake
.noWake
 lda wFlashSel
 eora #1
 sta wFlashSel
 lda #FLASH_TICKS
 sta wFlashTimer
.noFire
 lda wWpnAnim                       ; walk bob: only at rest, moving and on the ground
 bne .noBob
 lda <hJoy
 bita #JOY_UP+JOY_DOWN
 beq .noBob
 lda wFalling
 bne .noBob
 lda <wMoveDt
 lsla
 lsla
 adda wBobPhase
 anda #$7F
 bra .bob
.noBob
 clra
.bob
 sta wBobPhase
; Body frame, vertical offset and flash frame for this state.
 jsr WpnDefPtr
 lda #$FF                           ; hT0 = ticks since the shot ($FF: none)
 ldb wWpnAnim
 beq .haveE
 lda wWpnAnimLen
 suba wWpnAnim
.haveE
 sta <hT0
 ldb wBobPhase                      ; hT1 = bob, 0..4 (down only)
 ldx #SinTab
 abx
 lda ,x
 adda #8
 lsra
 lsra
 lsra
 lsra
 lsra
 sta <hT1
 ldb wWpnCur
 cmpb #WPN_SAW
 beq .saw
 cmpb #WPN_CHAIN
 beq .chain
 ldx #WpnPoseTab
 abx
 abx
 ldx ,x
 lda ,x+
 sta <hT2                           ; overhang
.look
 lda ,x
 beq .rest
 leax 3,x
 cmpa <hT0
 bls .look                          ; until <= elapsed
 lda -2,x                           ; dy
 tst -1,x                           ; frame kind
 beq .idle
 ldb 1,u                            ; alt frame: dy absolute
 bra .pose
.rest
 clra
.idle
 adda <hT2
 adda <hT1
 ldb ,u
 bra .pose
.chain                              ; frames alternate by shot
 ldb ,u
 lda <hT0
 inca
 beq .cset
 lda wFlashSel
 beq .cset
 ldb 1,u
.cset
 lda <hT1
 bra .pose
.saw                                ; shake: drops 2 on alternate frames, slower when idle
 inc wSawFlip
 ldb wSawFlip
 lda <hJoy
 bita #JOY_A
 bne .sfire
 lsrb
.sfire
 andb #1
 lslb
 tfr b,a
 adda <hT1
 ldb ,u
.pose
 sta wWpnDy
 stb wBodyFrame
 lda #$FF
 ldb wFlashTimer
 beq .flash
 lda 2,u
 ldb wFlashSel
 beq .flash
 ldb 3,u
 cmpb #$FF
 beq .flash
 tfr b,a
.flash
 sta wFlashFrame
.ret
 rts

 SECTION "wpnstub", res
WpnInit
 FARC WpnInitB,BANK_LOGIC
 rts
WpnUpdate
 ldb #BANK_LOGIC
 jsr SetBankB
 jmp WpnUpdateB
