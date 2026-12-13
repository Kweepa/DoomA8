; Pickups, damage, per-frame combat (gbc/combat.asm).
 SECTION "combat", res
DEATH_HOLD_MS equ 2000              ; on the floor after the death drop, before the level reloads
; 8-bit Galois LFSR (taps $B8). A = next value; hRnd must never be 0. Keeps B, X, Y, U.
Rnd
 lda <hRnd
 lsra
 bcc .nx
 eora #$B8
.nx
 sta <hRnd
 rts

; A8 try_thing_pickup: walk-over things of the current room. After a grab nothing is taken for
; PICKUP_HOLD_MS, and the scan ends at the first item used up. Refused items stay on the floor.
PickupScan
 lda wHP
 beq .ret
 ldx #wPickupMs
 jsr TickDown
 bcs .go
 ldd ,x
 bne .ret
.go
 ldx L_OBJ
 ldb <wRoom
 abx
 abx
 ldu ,x
 ldb ,u+                            ; statics: 11 bytes each
 lda #11
 mul
 leau d,u
 lda ,u+                            ; things: index, type, x, y, z, room
 beq .ret
 sta wPkN
.loop
 lda 1,u
 cmpa #TH_LIGHTPOST
 bhs .next                          ; props are not pickups
 sta wPkType
 ldb ,u
 stb wPkIdx
 ldx #wThTaken
 abx
 lda ,x
 bne .next
 lda <wCamX
 ldb 2,u
 bsr NearAxis
 cmpa #TH_GRAB_R+1
 bhs .next
 lda <wCamZ
 ldb 4,u
 bsr NearAxis
 cmpa #TH_GRAB_R+1
 bhs .next
 ldb wPkIdx                         ; live height: a car carries it
 MAPF F_TH_Y
 sta <wBoxY
 lda #TH_FOOT_SX
 sta <wBoxSY
 jsr PlayerOverlapsY
 bcc .next
 pshs u
 ldb #BANK_LOGIC
 jsr SetBankB
 lda wPkType
 jsr ApplyPickupB
 puls u
 bcs .got
.next
 leau 6,u
 dec wPkN
 bne .loop
.ret
 rts
.got
 ldb wPkIdx
 ldx #wThTaken
 abx
 lda #1
 sta ,x
 inc wStItems
 ldd #PICKUP_HOLD_MS
 std wPickupMs
 ldb wPkType                        ; ammo WPNUP, the rest ITEMUP
 ldx #SndPick
 abx
 lda ,x
 jsr PlaySound
 lda wPkType
; A = TH_* type: "+<name>" on the message row.
HudGot
 FARC HudGotB,BANK_LOGIC
 rts
; A = door key: "Need a <key> keycard" / "Opened elsewhere".
HudKeyReq
 FARC HudKeyReqB,BANK_LOGIC
 rts

; A8 near_box_xz axis: A = player cell, B = box start (size TH_FOOT_SX) -> A = distance (0 inside; past the
; far end it is measured from start + size).
NearAxis
 stb <wVal
 suba <wVal
 bhs .in
 nega
 rts
.in
 suba #TH_FOOT_SX
 bhs .r
 clra
.r
 rts

; ---- enemy geometry helpers: enemy wObjI ----
LoadEnPos
 ldx <zObjI
 lda wEnX,x
 ldb wEnXL,x
 std wEx
 lda wEnZ,x
 ldb wEnZL,x
 std wEz
 rts
StoreEnPos
 ldx <zObjI
 ldd wEx
 sta wEnX,x
 stb wEnXL,x
 ldd wEz
 sta wEnZ,x
 stb wEnZL,x
 rts
; wDx / wDz = player - enemy (8.8, signed).
DeltaToPlayer
 ldd <wCamX
 subd wEx
 std <wDx
 ldd <wCamZ
 subd wEz
 std <wDz
 rts
; wDx / wDz = enemy - player, for shot tests.
DeltaFromPlayer
 ldd wEx
 subd <wCamX
 std <wDx
 ldd wEz
 subd <wCamZ
 std <wDz
 rts
; X = |wDx|, D = |wDz|.
AbsPair
 ldd <wDx
 bpl .x
 NEGD
.x
 tfr d,x
 ldd <wDz
 bpl .z
 NEGD
.z
 rts
; D = max(|dx|, |dz|) + min / 2. Keeps Y, U.
ApproxDist
 bsr AbsPair
 std <zMv
 cmpx <zMv
 bhs .ok                            ; X = max
 exg d,x
.ok
 lsra
 rorb
 stx <zMv
 addd <zMv
 rts

; A = heading (0 = +z, 64 = +x) of (wDx, wDz); spec: tools/gbc_game.angle_to. Keeps Y, U.
AngleTo
 bsr AbsPair
 std <hT1                           ; |dz|
 stx <zMv                           ; |dx|
 bne .nz
 ldd <hT1
 bne .nz
 clra
 rts
.nz
 lda <zMv
 ora <hT1
 beq .shd
 lsr <zMv
 ror <zMv+1
 lsr <hT1
 ror <hT1+1
 bra .nz
.shd                                ; (8-bit now) numerator the smaller, divisor the larger
 clr wAngSw
 lda <zMv+1
 ldb <hT1+1
 cmpa <hT1+1
 bls .le
 inc wAngSw
 exg a,b
.le
 stb <hT3
 clrb                               ; (n << 6) / divisor
 lsra
 rorb
 lsra
 rorb
 sta <hT1
 stb <hT2
 clr <hT0
 jsr Div24x8
 ldx #AtanTab
 abx
 lda ,x
 ldb wAngSw
 beq .q
 nega
 adda #64
.q                                  ; A = angle within the quadrant
 tst <wDz
 bmi .zneg
 tst <wDx
 bpl .r
 nega
.r
 rts
.zneg
 tst <wDx
 bmi .both
 nega
.both
 adda #128
 rts
 INCLUDE "aitab.inc"

; A8 take_damage: A = damage, scaled by the skill (0: / 2, at least 1; 2: x 3/2, at most 255). Armour saves
; 5/16 (green: /4 + /16) or 1/2 (blue); wrapped past 200 it is used up. Starts the red border.
PlayerDamage
 ldb wHP
 beq .ret                           ; already dead
 tst wGod                           ; cheats.asm
 bne .ret
 sta wDmg
 lda wDifficulty
 deca
 beq .skill
 bmi .easy
 lda wDmg
 lsra
 adda wDmg
 bcc .st
 lda #255
 bra .st
.easy
 lda wDmg
 lsra
 bne .st
 inca
.st
 sta wDmg
.skill
 lda wArmor
 beq .hp
 lda wDmg
 lsra
 ldb wArmorKind
 bne .saved                         ; blue: dmg / 2
 lsra
 pshs a                             ; green: dmg / 4 + dmg / 16
 lsra
 lsra
 adda ,s+
.saved
 tsta
 beq .hp
 pshs a
 lda wDmg
 suba ,s
 sta wDmg
 lda wArmor
 suba ,s+
 sta wArmor
 cmpa #201
 blo .hp
 clr wArmor
 clr wArmorKind
.hp
 ldd #HURT_FLASH_MS
 std wHurtMs
 lda wHP
 suba wDmg
 bcc .sh
 clra
.sh
 sta wHP
 bne .pain
 lda wFalling                       ; death cam: in motion; airborne keeps its speed
 bne .cry
 inc wFalling
 clr wFallVL
 clr wFallVH
 clr wFallAcc
.cry
 lda #SND_PLDETH
 jmp PlaySound
.pain
 lda #SND_PLPAIN
 jmp PlaySound
.ret
 rts

; Enemy wObjI takes A damage (ai.asm). From any bank; leaves the AI bank mapped.
DamageEnemy
 ldb #BANK_AI
 jsr SetBankB
 jmp AiDamageEnemy

; Between the move and UpdateFloor: switch bumps, elevator motion.
ElevPre
 ldb #BANK_LOGIC
 jsr SetBankB
 jmp ElevPreB
; Dead: the eye drop, from UpdateMove.
DeathCamStep
 ldb #BANK_AI
 jsr SetBankB
 jmp DeathCamB
; Once per game frame after the player has moved. A level change asked for is done here: keys are per level,
; the loadout stays; after the last level the menu, with the ending pages.
LevelUpdate
 lda wHP
 beq .ret                           ; dead: frozen
 ldb #BANK_LOGIC
 jsr SetBankB
 jsr LevelUpdateB
 lda wNextLevelReq
 beq .ret
 clr wNextLevelReq
 clr wHaveKeys
 lda wLevel
 inca
 cmpa #MAP_NLEVELS
 lblo NextLevel
 lda #1
 sta wGameDone
 jmp Reboot
.ret
 rts

; Player shots, enemy AI, player death (the level reloads after a short freeze).
CombatUpdate
 lda wHP
 beq .dead
 bsr Rnd
 ldb #BANK_AI
 jsr SetBankB
 lda wFireEvent
 beq .ai
 clr wFireEvent
 jsr PlayerShotB
 ldb #BANK_AI
 jsr SetBankB
.ai
 jmp AiTick
.dead                               ; the eye drops, then DEATH_HOLD_MS on the floor
 lda wFalling
 bne .ret
 ldd wDeadMs
 addb <wDtMs
 adca #0
 std wDeadMs
 cmpd #DEATH_HOLD_MS
 blo .ret
 clr wHaveKeys
 lda wLevel
 jsr LoadLevel
 jmp WpnInit                        ; reset_loadout (also clears wDeadMs)
.ret
 rts
