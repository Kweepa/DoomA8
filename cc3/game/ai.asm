; Enemy AI, projectiles, barrels, line of sight, player shots (gbc/ai.asm; the state machine is the A8's
; src/enemy.asm, ai_*.asm, rocket.asm, util.asm). AI bank.
;
; zObjI = the enemy, zAiI = the projectile slot. Helpers named En* take U = enemy and keep it, unless they
; say otherwise; X, D are free.
 SECTION "ai", ai
 INCLUDE "enmeta.inc", ai
 SECTION "aicode", ai
SHOT_HEAD_H equ ENEMY_CULL_H-1      ; head point for the second line of sight when the mid-body one is blocked

; D = |D| signed byte forms
ABSA macro
 tsta
 bpl a@
 nega
a@
 endm

; Carry = enemy wObjI may stand at cell (wColX, wColZ): inside its room's colliders, not blocked. The
; collision tests use the player's feet, so the eye height is swapped. Clobbers U.
EnemyCellOk
 ldu <zObjI
 lda wEnY,u
; A = floor y of whoever stands there.
CellOkY
 ldb <wCamY
 stb wLedgeSaveY
 adda #EYE_HEIGHT
 sta <wCamY
 jsr InRoomInset
 bcc .no
 jsr SolidAt
 bcs .no
 lda wLedgeSaveY
 sta <wCamY
 SEC
 rts
.no
 lda wLedgeSaveY
 sta <wCamY
 CLC
 rts

; wColX / wColZ, wFbProbe. Carry = found; wFloorTmp = the highest walkable surface at or below the probe: a
; collider floor (the lowest; not one above the probe), crate top, platform, elevator. Clobbers U.
FloorBelow
 jsr PeekRcFloor
 bcc .surf
 lda <wFloorTmp
 cmpa <wFbProbe
 bls .surf
 clr <wFound
.surf
 ldb wCrN
 beq .plats
 ldu #0
.cl
 INBOX wCrX,wCrZ,wCrSX,wCrSZ,.cn
 lda wCrY,u
 adda wCrSY,u
 bsr .cand
.cn
 leau 1,u
 decb
 bne .cl
.plats
 ldb wPlN
 beq .elevs
 ldu #0
.pl
 INBOX wPlX,wPlZ,wPlSX,wPlSZ,.pn
 lda wPlY,u
 bsr .cand
.pn
 leau 1,u
 decb
 bne .pl
.elevs
 ldb wMapHdr+H_NELEVS
 beq .done
 decb
.ev
 MAPF F_ELEV_ROOM
 cmpa <wRoom
 bne .evn
 lda #F_ELEV_X
 jsr LoadBox6
 bsr AiInFloor
 bcc .evn
 ldx #wElevY
 abx
 lda ,x
 adda <wBoxSY
 bsr .cand
.evn
 decb
 bpl .ev
.done
 clra
 cmpa <wFound
 rts
.cand                               ; A = surface y: keep the highest not above the probe. Keeps B, U
 cmpa <wFbProbe
 bhi .r
 tst <wFound
 beq .take
 cmpa <wFloorTmp
 bls .r
.take
 sta <wFloorTmp
 lda #1
 sta <wFound
.r
 rts
; wColX / wColZ in wBox*, inclusive max.
AiInFloor
 lda <wColX
 suba <wBoxX
 blo .no
 cmpa <wBoxSX
 bhi .no
 lda <wColZ
 suba <wBoxZ
 blo .no
 cmpa <wBoxSZ
 bhi .no
 SEC
 rts
.no
 CLC
 rts

; Carry = enemy wObjI may step to (wColX, wColZ): EnemyCellOk, and the floor there (-> wAiFloorY) is within
; STEP_UP of its feet. Clobbers U.
EnemyMoveOk
 bsr EnemyCellOk
 bcc .r
 ldu <zObjI
 lda wEnY,u
 sta wAiOldY
 adda #STEP_UP
 bcc .p
 lda #255
.p
 sta <wFbProbe
 bsr FloorBelow
 bcc .r
 lda <wFloorTmp
 sta wAiFloorY
 suba wAiOldY
 bhs .d
 nega
.d
 cmpa #STEP_UP+1
.r
 rts

; Carry = a fireball is in flight.
FireballAlive
 ldx #RKT_MAX-1
.l
 lda wPrOn,x
 beq .n
 lda wPrFl,x
 bita #RKT_F_FIREBALL
 bne .yes
.n
 leax -1,x
 cmpx #-1
 bne .l
 CLC
 rts
.yes
 SEC
 rts

; Carry = free slot in wAiI.
RktAlloc
 ldx #0
.l
 lda wPrOn,x
 beq .got
 leax 1,x
 cmpx #RKT_MAX
 bne .l
 CLC
 rts
.got
 stx <zAiI
 SEC
 rts

; A = l (signed pose byte), B = t (signed trig) -> D = sign * ((|l| * |t|) >> 3).
MulSh3
 sta <hSign
 pshs b
 eorb <hSign
 stb <hSign
 puls b
 ABSA
 tstb
 bpl .b
 negb
.b
 mul
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 tst <hSign
 bpl .r
 NEGD
.r
 rts

; B = vertex -> wOrgX / Y / Z = world 8.8 of that bone in enemy wObjI's attack pose (en_frame of the attack
; clip). World offset R(-en_rot), as the meshes are drawn. U = enemy after.
EnVertWorld
 pshs b
 ldu <zObjI
 ldb #EM_ATK_S
 jsr EnMetaGet
 adda wEnFrame,u
 puls b
 ldx #0
 abx
 ldb wEnType,u
 jsr EnVertLocal                    ; wTa = lx, wTa + 1 = ly, wTb = lz
 lda <wTa+1                         ; y = en_y + ly << 4
 ldb #16
 mul
 tst <wTa+1
 bpl .yp
 suba #16
.yp
 adda wEnY,u
 std wOrgY
 ldb wEnRot,u                       ; psi = -en_rot
 negb
 ldx #SinTab
 abx
 lda ,x
 sta <zS0                           ; sin, cos
 addb #64
 ldx #SinTab
 abx
 lda ,x
 sta <zS0+1
 lda <wTb                           ; x = en_x + mulsh(lx, cos) - mulsh(lz, sin)
 ldb <zS0
 bsr MulSh3
 std <zS1
 lda <wTa
 ldb <zS0+1
 bsr MulSh3
 subd <zS1
 adda wEnX,u
 std wOrgX
 lda <wTa                           ; z = en_z + mulsh(lx, sin) + mulsh(lz, cos)
 ldb <zS0
 bsr MulSh3
 std <zS1
 lda <wTb
 ldb <zS0+1
 bsr MulSh3
 addd <zS1
 adda wEnZ,u
 std wOrgZ
 rts

; A fireball from the higher wrist of the attack pose, aimed in 3D at the player.
SpawnFireball
 bsr FireballAlive
 bcs .ret
 bsr RktAlloc
 bcc .ret
 ldb #RKT_WRIST_L
 bsr EnVertWorld
 lda wOrgY
 pshs a
 ldb #RKT_WRIST_R
 bsr EnVertWorld
 lda wOrgY
 cmpa ,s+
 bhs .hand                          ; right wrist at least as high
 ldb #RKT_WRIST_L
 bsr EnVertWorld
.hand
 lda #RKT_F_FIREBALL
 ldb wEnType,u
 cmpb #ENT_BARON
 bne .fl
 lda #RKT_F_FIREBALL|RKT_F_BARON
.fl
 ldb #RKT_OWN_EN
 bsr RktFill
 jmp ZAim
.ret
 rts
; A = flags, B = owner: slot wAiI at wOrg*. X = slot after.
RktFill
 ldx <zAiI
 sta wPrFl,x
 stb wPrOwn,x
 ldd wOrgX
 sta wPrX,x
 stb wPrXL,x
 ldd wOrgY
 sta wPrY,x
 stb wPrYL,x
 ldd wOrgZ
 sta wPrZ,x
 stb wPrZL,x
 clr wPrAcc,x
 ldd #RKT_LIFE_MS
 sta wPrLifeH,x
 stb wPrLifeL,x
 lda #1
 sta wPrOn,x
 rts

; Straight line to the chest (cam_y - 1) at speed 16: per axis v = |d| << 12 / len, len = max + 3/8
; (sum - max), all 8-bit as on the 6502.
ZAim
 ldx <zAiI
 lda <wCamX
 suba wPrX,x
 sta wZcSg
 lda <wCamY
 suba wPrY,x
 deca
 sta wZcSg+1
 lda <wCamZ
 suba wPrZ,x
 sta wZcSg+2
 clr <wTa                           ; sum, max
 clr <wTa+1
 ldx #wZcSg
.s
 lda ,x+
 ABSA
 sta wZcAd-wZcSg-1,x
 cmpa <wTa+1
 bls .m
 sta <wTa+1
.m
 adda <wTa
 sta <wTa
 cmpx #wZcSg+3
 bne .s
 lda <wTa
 suba <wTa+1
 lsra
 lsra
 sta <wTb                           ; q = (sum - max) >> 2
 lsra
 adda <wTb
 adda <wTa+1                        ; len = max + q + q / 2
 bne .len
 inca
.len
 sta <hT3
 ldx #wZcSg
 ldu <zAiI
 leau wPrVXL,u
.ax
 lda wZcAd-wZcSg,x                  ; |d| << 12
 ldb #16
 mul
 std <hT0
 clr <hT2
 jsr Div24x8
 tst ,x+
 bpl .pos
 NEGD
.pos
 stb ,u
 sta RKT_MAX,u
 leau 2*RKT_MAX,u                   ; next axis: VxL -> VyL -> VzL
 cmpx #wZcSg+3
 bne .ax
 rts

; ---- projectiles ----
ProjUpdate
 clr <wAiI
.l
 ldx <zAiI
 lda wPrOn,x
 beq .n
 bsr RktTick
.n
 inc <wAiI
 lda <wAiI
 cmpa #RKT_MAX
 bne .l
 rts

; RKT_TICK_MS steps (x, z, y, then the owner's contact test), life. A player rocket that would explode while
; another explosion shows waits (RKT_F_PEND) until it is over.
RktTick
 ldb wPrAcc,x
 clra
 addb <wDtMs
 adca #0
 std wRkAcc
.tick
 ldd wRkAcc
 subd #RKT_TICK_MS
 blo .tdone
 std wRkAcc
 jsr RktMoveX
 jsr RktDead
 bcs .tdone
 jsr RktMoveZ
 jsr RktDead
 bcs .tdone
 jsr RktMoveY
 jsr RktDead
 bcs .tdone
 bsr RktHit
 ldx <zAiI
 lda wPrOn,x
 beq .ret                           ; gone
 jsr RktDead
 bcc .tick
.tdone
 ldx <zAiI
 lda wRkAcc+1
 sta wPrAcc,x
 lda wPrOn,x
 beq .ret
 bsr RktHit
 ldx <zAiI
 lda wPrOn,x
 beq .ret
 lda wPrFl,x
 bita #RKT_F_PEND
 beq .life
 ldd wFxMs
 beq RktExplode                     ; the explosion in view is over
.life
 lda wPrLifeH,x
 ldb wPrLifeL,x
 subb <wDtMs
 sbca #0
 sta wPrLifeH,x
 stb wPrLifeL,x
 bcs RktExplode                     ; out of life: a fireball clears, a rocket explodes
.ret
 rts

; A wall, floor, ceiling or solid: a fireball clears, a rocket explodes.
RktImpact
; With an explosion already showing the rocket waits (PEND); else the blast is placed at the rocket,
; splashes, shows for EXPLODE_MS and the rocket is gone.
RktExplode
 ldx <zAiI
 lda wPrFl,x
 bita #RKT_F_FIREBALL
 bne RktClear
 ldd wFxMs
 beq .go
 lda wPrFl,x
 ora #RKT_F_PEND
 sta wPrFl,x
 rts
.go
 bsr RktPlace
 jsr RktSplash
 bsr StartExplosion
 lda #SND_RXPLOD
 jsr PlaySound
RktClear
 ldx <zAiI
 clr wPrOn,x
 rts

; The owner's targets.
RktHit
 ldx <zAiI
 lda wPrOwn,x
 lbne RktHitPlayer
; A barrel under the rocket goes off with it; a live enemy of the room within RKT_HIT_R cells in X / Z and
; 0 .. ENEMY_CULL_H in Y explodes it.
 jsr RktTouchBarrel
 ldx <zAiI
 lda wPrOn,x
 beq .ret
 ldb wEnN
 beq .ret
 ldu #0
.l
 lda wEnState,u
 cmpa #EN_DYING
 bhs .n
 lda wEnRoom,u
 cmpa <wRoom
 bne .n
 lda wPrX,x
 suba wEnX,u
 ABSA
 cmpa #RKT_HIT_R+1
 bhs .n
 lda wPrZ,x
 suba wEnZ,u
 ABSA
 cmpa #RKT_HIT_R+1
 bhs .n
 lda wEnY,u                         ; y in [en_y, en_y + ENEMY_CULL_H)
 cmpa wPrY,x
 bhi .n
 adda #ENEMY_CULL_H
 cmpa wPrY,x
 bls .n
 stu <zObjI
 bra RktExplode
.n
 leau 1,u
 decb
 bne .l
 stu <zObjI
.ret
 rts

; Blast origin = the rocket, in the player's room.
RktPlace
 lda <wRoom
 sta wBlastRoom
 ldx <zAiI
 lda wPrX,x
 sta wBlast
 lda wPrY,x
 sta wBlast+1
 lda wPrZ,x
 sta wBlast+2
 lda wPrXL,x
 sta wBlastFr
 lda wPrYL,x
 sta wBlastFr+1
 lda wPrZL,x
 sta wBlastFr+2
 rts
; One explosion at a time for EXPLODE_MS.
StartExplosion
 ldd #EXPLODE_MS-FX_START_MS        ; the countdown starts late: elapsed opens at FX_START_MS
 std wFxMs
 lda #1
 sta wFxNew
 lda wBlast
 ldb wBlastFr
 std wFxOrg
 lda wBlast+1
 ldb wBlastFr+1
 std wFxOrg+2
 lda wBlast+2
 ldb wBlastFr+2
 std wFxOrg+4
 rts

; A = max(|blast - target|) over x, y, z; target = zS2, zS2 + 1, zS3. Keeps X, Y, U.
RktCheb3
 lda wBlast
 suba <zS2
 ABSA
 tfr a,b
 lda wBlast+1
 suba <zS2+1
 ABSA
 sta <wVal
 cmpb <wVal
 bhs .y
 tfr a,b
.y
 lda wBlast+2
 suba <zS3
 ABSA
 sta <wVal
 cmpb <wVal
 blo .r
 tfr b,a
.r
 rts

; Every live enemy of the blast room within RKT_RAD (3D Chebyshev, feet height) takes RKT_DMG_BASE +
; rnd(32).
RktSplash
 lda wEnN
 beq .ret
 clr <wObjI
.l
 ldu <zObjI
 lda wEnState,u
 cmpa #EN_DYING
 bhs .n
 lda wEnRoom,u
 cmpa wBlastRoom
 bne .n
 lda wEnX,u
 ldb wEnY,u
 std <zS2
 lda wEnZ,u
 sta <zS3
 bsr RktCheb3
 cmpa #RKT_RAD
 bhs .n
 jsr Rnd
 anda #31
 adda #RKT_DMG_BASE
 jsr AiDamageEnemyBlast
.n
 inc <wObjI
 lda <wObjI
 cmpa wEnN
 bne .l
.ret
 rts

; Carry = thing B is a live barrel. Keeps B.
BarrelLive
 MAPF F_TH_TYPE
 cmpa #TH_BARREL
 bne .no
 ldx #wThTaken
 abx
 lda ,x
 bne .no
 SEC
 rts
.no
 CLC
 rts

; A live barrel of the room within RKT_HIT_R of the rocket (its TH_FOOT_SX square) and in Y: the rocket is
; consumed with its own splash, then the barrel goes off.
RktTouchBarrel
 ldb wMapHdr+H_NTHINGS
 beq .ret
 stb <zS0
 clrb
 ldu <zAiI
.l
 bsr BarrelLive
 bcc .n
 MAPF F_TH_ROOM
 cmpa <wRoom
 bne .n
 MAPF F_TH_X
 sta <wVal
 lda wPrX,u
 bsr NearBox
 cmpa #RKT_HIT_R+1
 bhs .n
 MAPF F_TH_Z
 sta <wVal
 lda wPrZ,u
 bsr NearBox
 cmpa #RKT_HIT_R+1
 bhs .n
 MAPF F_TH_Y
 cmpa wPrY,u
 bhi .n
 adda #TH_FOOT_SY
 cmpa wPrY,u
 bls .n
 pshs b
 bsr RktPlace
 jsr RktClear
 jsr RktSplash
 puls a
 bra BarrelExplode
.n
 incb
 cmpb <zS0
 bne .l
.ret
 rts
; A = point, wVal = box start (size TH_FOOT_SX) -> A = distance.
NearBox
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

; A = thing index. Splash now; neighbours within RKT_RAD wait BARREL_CHAIN_MS. A taken barrel only drops its
; pending bit.
BarrelExplode
 tfr a,b
 pshs b
 bsr BarrelBit
 comb
 andb ,x                            ; pending bit off
 stb ,x
 puls b
 ldx #wThTaken
 abx
 lda ,x
 bne BarrelArm
 inc ,x
 MAPF F_TH_ROOM                     ; blast origin and room
 sta wBlastRoom
 bsr BarrelPv
 ldd <zS2
 std wBlast
 lda <zS3
 sta wBlast+2
 clr wBlastFr
 clr wBlastFr+1
 clr wBlastFr+2
 bsr RktSplash
 bsr BarrelQueue
 jsr StartExplosion
 lda #SND_RXPLOD
 jsr PlaySound
BarrelArm
 ldd #BARREL_CHAIN_MS
 std wBarrelCh
 rts
; B = thing -> zS2, zS2 + 1, zS3 = centre (x + ITEM_BIAS, y + 1, z + ITEM_BIAS). Keeps B.
BarrelPv
 MAPF F_TH_X
 adda #ITEM_BIAS
 sta <zS2
 MAPF F_TH_Y
 inca
 sta <zS2+1
 MAPF F_TH_Z
 adda #ITEM_BIAS
 sta <zS3
 rts
; Live barrels whose centres are inside RKT_RAD of the blast.
BarrelQueue
 ldb wMapHdr+H_NTHINGS
 beq .ret
.l
 decb
 bsr BarrelLive
 bcc .n
 MAPF F_TH_ROOM
 cmpa wBlastRoom
 bne .n
 bsr BarrelPv
 pshs b
 jsr RktCheb3
 puls b
 cmpa #RKT_RAD
 bhs .n
 pshs b
 bsr BarrelBit
 orb ,x
 stb ,x
 puls b
.n
 tstb
 bne .l
.ret
 rts
; B = thing -> X = &wBarrelPend[B >> 3], B = 1 << (B & 7). Clobbers A.
BarrelBit
 pshs b
 lsrb
 lsrb
 lsrb
 ldx #wBarrelPend
 abx
 puls a
 anda #7
 ldb #1
.s
 deca
 bmi .r
 lslb
 bra .s
.r
 rts

; The splat's and the explosion's timers, then the barrel chain: when its delay runs out the lowest pending
; barrel goes off.
FxTick
 lda wSplatFresh
 beq .tick
 clr wSplatFresh                    ; spawned this frame: not yet
 bra .fx
.tick
 lda wSplatMs
 suba <wDtMs
 bcc .sp
 clra
.sp
 sta wSplatMs
.fx
 ldx #wFxMs
 jsr TickDown
 ldx #wBarrelCh
 jsr TickDown
 bcc .ret
 ldb wMapHdr+H_NTHINGS
 beq .ret
 clrb
.pop
 pshs b
 bsr BarrelBit
 bitb ,x
 puls b
 bne .got
 incb
 cmpb wMapHdr+H_NTHINGS
 bne .pop
.ret
 rts
.got
 tfr b,a
 jmp BarrelExplode

; Carry = slot wAiI is no longer flying.
RktDead
 ldx <zAiI
 lda wPrOn,x
 beq .stop
 lda wPrFl,x
 bita #RKT_F_PEND
 bne .stop
 CLC
 rts
.stop
 SEC
 rts

; U = position lo array, X = velocity lo array (the hi arrays follow): wRkNew = position + (v >> 5), wRkOld
; = position; U -> the slot.
RktAdd
 ldb <wAiI
 abx
 lda RKT_MAX,x
 ldb ,x
 asra
 rorb
 asra
 rorb
 asra
 rorb
 asra
 rorb
 asra
 rorb
 std <zMv
 ldd <zAiI
 leau d,u
 lda RKT_MAX,u
 ldb ,u
 std wRkOld
 addd <zMv
 std wRkNew
 rts
RktCommit
 ldd wRkNew
 sta RKT_MAX,u
 stb ,u
 rts
RktMoveX
 ldx #wPrVXL
 ldu #wPrXL
 bsr RktAdd
 ldx <zAiI
 lda wRkNew
 sta <wColX
 lda wPrZ,x
 sta <wColZ
 bra RktXzDone
RktMoveZ
 ldx #wPrVZL
 ldu #wPrZL
 bsr RktAdd
 ldx <zAiI
 lda wPrX,x
 sta <wColX
 lda wRkNew
 sta <wColZ
RktXzDone
 pshs u
 bsr RktPosOk
 puls u
 bcs RktCommit
 jmp RktImpact
; Carry = (wColX, wColZ) inside one of the room's colliders (points: no inset) and no solid at the
; projectile's height.
RktPosOk
 ldu #2
.l
 lda wRcSX,u
 beq .n
 INBOX wRcX,wRcZ,wRcSX,wRcSZ,.n
 bra RktSolidFree
.n
 leau -1,u
 cmpu #-1
 bne .l
 CLC
 rts
; Carry = no solid at (wColX, wColZ) for a point at the slot's height (tested as the player's box with its
; feet there).
RktSolidFree
 lda <wCamY
 sta wLedgeSaveY
 ldx <zAiI
 lda wPrY,x
 adda #EYE_HEIGHT
 sta <wCamY
 jsr SolidAt
 lda wLedgeSaveY                    ; (keeps the carry)
 sta <wCamY
 bcs .no
 SEC
 rts
.no
 CLC
 rts

; The ceiling of the player's room going up, the floor below going down.
RktMoveY
 ldx #wPrVYL
 ldu #wPrYL
 bsr RktAdd
 pshs u
 ldx <zAiI
 lda wPrVYH,x
 bmi .down
 ldb <wRoom
 MAPF F_ROOM_Y
 sta <wVal
 MAPF F_ROOM_SY
 adda <wVal                         ; ceiling
 cmpa wRkNew
 bls .impact
 bra .try
.down
 bsr RktColXz
 lda wPrY,x
 sta <wFbProbe
 jsr FloorBelow
 bcc .try
 lda <wFloorTmp
 cmpa wRkNew
 bhs .impact                        ; floor >= y: landed
.try
 ldu ,s
 bsr RktCommit
 bsr RktColXz
 bsr RktSolidFree
 puls u
 bcs .ret
 ldd wRkOld                         ; restore, then impact
 sta RKT_MAX,u
 stb ,u
 jmp RktImpact
.impact
 leas 2,s
 jmp RktImpact
.ret
 rts
RktColXz
 ldx <zAiI
 lda wPrX,x
 sta <wColX
 lda wPrZ,x
 sta <wColZ
 rts

; X = slot. Chebyshev < RKT_HIT_R + 1 in XZ, y in [feet, feet + PLAYER_H): 10 + rnd(16) (baron 30 + rnd(16))
; and the fireball clears.
RktHitPlayer
 lda wPrX,x
 suba <wCamX
 ABSA
 cmpa #RKT_HIT_R+1
 bhs .ret
 lda wPrZ,x
 suba <wCamZ
 ABSA
 cmpa #RKT_HIT_R+1
 bhs .ret
 FEET
 cmpa wPrY,x
 bhi .ret
 adda #PLAYER_H
 cmpa wPrY,x
 bls .ret
 ldb #10
 lda wPrFl,x
 bita #RKT_F_BARON
 beq .dm
 ldb #30
.dm
 stb <wVal
 jsr Rnd
 anda #15
 adda <wVal
 jsr PlayerDamage
 jmp RktClear
.ret
 rts

; octant 0 = +z, 2 = +x, 4 = -z, 6 = -x
DirDX fcb 0,1,1,1,0,-1,-1,-1
DirDZ fcb 1,1,0,-1,-1,-1,0,1

; ==== A8 enemy state machine. Positions are whole cells; wEnXL / wEnZL stay 0. Time is wDtMs. ====
; B = EM_* offset -> A = meta byte of U's type.
EnMetaGet
 pshs b
 ldb wEnType,u
 ldx #EnMetaPtr
 abx
 abx
 ldx ,x
 puls b
 abx
 lda ,x
 rts
; B = EM_PAIN_* / EM_DEATH_* base -> A = that field for this enemy's variant.
EnMetaVar
 addb wEnPainI,u
 bra EnMetaGet
; Z = en_timer is 0.
TIMERZ macro
 lda wEnTimer,u
 ora wEnTimerH,u
 endm
; en_timer -= dt. Carry = still running; clear = elapsed (timer zeroed).
EnTimerSub
 lda wEnTimerH,u
 ldb wEnTimer,u
 subb <wDtMs
 sbca #0
 bcs EnTimerClear
 sta wEnTimerH,u
 stb wEnTimer,u
 SEC
 rts
EnTimerClear
 clr wEnTimer,u
 clr wEnTimerH,u                    ; (carry clear)
 rts

; A = max(|en_x - cam|, |en_z - cam|).
EnCheb
 lda <wCamX
 suba wEnX,u
 bhs .x
 nega
.x
 sta <wVal
 lda <wCamZ
 suba wEnZ,u
 bhs .z
 nega
.z
 cmpa <wVal
 bhs .r
 lda <wVal
.r
 rts
; Carry = |floor_y - en_y| <= FALL_LEDGE.
EnSameFloor
 lda wFloorY
 suba wEnY,u
 bhs .p
 nega
.p
 cmpa #FALL_LEDGE+1
 rts
; Carry = the player is in the en_dir half-plane (quadrant for a diagonal), or within one cell.
EnFacingOk
 bsr EnCheb
 cmpa #2
 blo .yes
 ldx #DirDX
 lda <wCamX
 suba wEnX,u
 bsr .axis
 bcc .ret
 ldx #DirDZ
 lda <wCamZ
 suba wEnZ,u
.axis                               ; A = d toward the player, X = needs: carry = ok
 ldb wEnDir,u
 ldb b,x
 beq .yes
 bmi .neg
 tsta                               ; need +: fail on d < 0
 bpl .yes
 bra .no
.neg
 tsta                               ; need -: fail on d > 0
 ble .yes
.no
 CLC
.ret
 rts
.yes
 SEC
 rts
; A = octant -> en_dir, en_rot = octant * 32.
EnSetGeom
 sta wEnDir,u
 ldb #32
 mul
 stb wEnRot,u
 rts
; en_rot = heading of the player (en_dir unchanged).
EnFacePlayer
 clrb
 lda <wCamX
 suba wEnX,u
 std <wDx
 lda <wCamZ
 suba wEnZ,u
 std <wDz
 jsr AngleTo
 sta wEnRot,u
 rts
; Carry = clear line from mid-body (feet + SHOT_MID_H) to the eye against the room's solids; if blocked, the
; same from the head: a body poking through a ramp face can still shoot. U = enemy after.
EnShotClear
 lda #SHOT_MID_H
 bsr .try
 bcs .ret
 lda #SHOT_HEAD_H
.try
 ldu <zObjI
 ldb wEnX,u
 stb <wLnA
 adda wEnY,u
 sta <wLnA+1
 lda wEnZ,u
 sta <wLnA+2
 lda <wCamX
 sta <wLnB
 lda <wCamY
 sta <wLnB+1
 lda <wCamZ
 sta <wLnB+2
 jsr LineSolidsBlocked              ; carry = blocked
 ldu <zObjI
 bcs .no
 SEC
 rts
.no
 CLC
.ret
 rts
