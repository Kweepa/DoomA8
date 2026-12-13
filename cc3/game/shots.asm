; Damage, knockback, player shots, splats, the death camera (gbc/ai.asm, last part). AI bank.
 SECTION "shots", ai

; zObjI = enemy, A = damage (x 3/2, at most 255, on I'm too young to die). Idle / alert enemies wake into
; approach; survivors flinch on rnd8 < pain_chance; at 0 hp the dying clip starts.
AiDamageEnemy
 ldb wDifficulty
 bne .dmg
 tfr a,b
 lsra
 pshs b
 adda ,s+
 bcc .dmg
 lda #255
.dmg
 sta wDmg
 ldu <zObjI
 lda wEnState,u
 cmpa #EN_DYING
 bhs .r
 bsr KbHit
 lda wEnHp,u
 suba wDmg
 sta wEnHp,u
 bls .kill                          ; (carry or zero)
 lda wEnState,u
 cmpa #EN_APPROACH
 bhs .flinch
 jsr EnEnterApproach                ; wake idle / alert into combat
.flinch
 jsr Rnd
 pshs a
 ldb #EM_PAIN_CHANCE
 jsr EnMetaGet
 cmpa ,s+
 bls .r                             ; rnd >= chance
 lda #EN_PAIN
 sta wEnState,u
 clr wEnFrame,u
 clr wEnPainI,u
 ldx #SndWince
 jmp EnCue
.r
 rts
.kill
 jsr KbFace
 lda #EN_DYING
 sta wEnState,u
 clr wEnFrame,u
 clr wEnPainI,u
 jsr EnTimerClear
 inc wKills
 ldx #SndDeath
 jmp EnCue

; ---- knockback: 7 push units = 1 cell, 1 cell per 125 ms (max 31 units) ----
KB_TICK_MS equ 125
KB_COST equ 7
; A = damage: a shotgun pellet, the source is the player, pushes.
AiDamageEnemyPush
 ldb #1
 bra KbDmg
; A = damage: a blast at wBlast, pushes.
AiDamageEnemyBlast
 ldb wBlast
 stb wDmgSX
 ldb wBlast+2
 stb wDmgSZ
 ldb #$81
KbDmg
 stb wDmgMode
 bsr AiDamageEnemy
 clr wDmgMode
 rts
; U = enemy, wDmg = scaled damage. Resolves wDmgSX / SZ and queues a push when wDmgMode bit 0 is set.
KbHit
 ldb wDmgMode
 bmi .src
 lda <wCamX
 sta wDmgSX
 lda <wCamZ
 sta wDmgSZ
.src
 lsrb
 bcc .r
 clrb
 lda wEnX,u
 suba wDmgSX
 std <wDx
 lda wEnZ,u
 suba wDmgSZ
 std <wDz
 ora <wDx
 beq .r                             ; on top of the source
 jsr AngleTo                        ; heading away from it
 adda #16
 anda #$E0                          ; nearest octant in bits 7..5
 pshs a
 lda wKbDp,u
 anda #$1F
 ldb wDmg
 lsrb
 pshs b
 adda ,s+
 cmpa #32
 blo .cap
 lda #31
.cap
 ora ,s+
 sta wKbDp,u
 lda wKbAny
 bne .r
 clr wKbAcc
 clr wKbAcc+1
 inc wKbAny
.r
 rts
; Killed: turn to face the damage source.
KbFace
 clrb
 lda wDmgSX
 suba wEnX,u
 std <wDx
 lda wDmgSZ
 suba wEnZ,u
 std <wDz
 ora <wDx
 beq KbHit.r
 jsr AngleTo
 sta wEnRot,u
 rts
; Advance pending knockbacks by wDtMs.
EnemyPushTick
 lda wKbAny
 beq .r
 ldd wKbAcc
 addb <wDtMs
 adca #0
 std wKbAcc
.lp
 ldd wKbAcc
 subd #KB_TICK_MS
 blo .r
 std wKbAcc
 bsr EnemyPushPass
 lda wKbAny
 bne .lp
 clr wKbAcc
 clr wKbAcc+1
.r
 rts
; Every enemy with >= KB_COST pending push units steps one cell.
EnemyPushPass
 clr wKbAny
 lda wEnN
 beq .r
 clr <wObjI
.lp
 ldu <zObjI
 lda wKbDp,u
 anda #$1F
 beq .next
 cmpa #KB_COST
 bhs .try
 lda wKbDp,u                        ; remainder under one cell: drop it
 anda #$E0
 sta wKbDp,u
 bra .next
.try
 lda wEnState,u
 cmpa #EN_GONE
 beq .zero
 lda wEnRoom,u
 cmpa <wRoom
 bne .next                          ; not in play: keep pending
 lda wKbDp,u
 suba #KB_COST
 sta wKbDp,u
 ldb #8                             ; octant 0..7
 mul
 jsr EnProbeDir
 bcc .zero                          ; blocked: stop pushing
 jsr EnTakeCell
 lda wKbDp,u
 anda #$1F
 cmpa #KB_COST
 blo .next
 lda #1
 sta wKbAny
 bra .next
.zero
 clr wKbDp,u
.next
 inc <wObjI
 lda <wObjI
 cmpa wEnN
 bne .lp
.r
 rts

; wColX / wColZ proposed. Carry = ok; clear = the player would newly overlap a live enemy of this room. A body
; already overlapped at wPreX / wPreZ does not block. Clobbers U.
EnemiesBlockPlayer
 ldb wEnN
 beq .ok
 clra
 tfr d,u
.l
 leau -1,u
 lda wEnState,u
 cmpa #EN_DYING
 bhs .n
 lda wEnRoom,u
 cmpa <wRoom
 bne .n
 lda wEnY,u
 sta <wBoxY
 lda #ENEMY_CULL_H
 sta <wBoxSY
 jsr PlayerOverlapsY
 bcc .n
 ldb #EM_BLOCK_R
 jsr EnMetaGet
 inca
 sta <wVal
 lda <wColX
 ldb <wColZ
 bsr .near
 bcc .n
 lda wPreX
 ldb wPreZ
 bsr .near
 bcs .n                             ; already overlapping: allow
 rts
.n
 cmpu #0
 bne .l
.ok
 SEC
 rts
.near                               ; carry = |en_x - A| < wVal and |en_z - B| < wVal
 suba wEnX,u
 bhs .x
 nega
.x
 cmpa <wVal
 bhs .r
 subb wEnZ,u
 bhs .z
 negb
.z
 cmpb <wVal
.r
 rts

; ==== Player shots (A8 src/enemy.asm gun_hitscan / shotgun_hitscan / punch_try_kill) ====
; The A8's screen-pixel cone on the view-space tangent r = lateral / forward (8.8): pistol +-PISTOL_HIT_X px,
; chaingun +-CHAIN_HIT_X px (widened to the enemy's body half-width when that is larger), each pellet a
; random column -SHOT_SPREAD_HALF .. +SHOT_SPREAD_HALF - 1 and the body half-width block_r units.
PISTOL_TAN equ (PISTOL_HIT_X*2+1)*256/200
CHAIN_TAN equ (CHAIN_HIT_X*2+1)*256/200
PlayerShotB
 lda wWpnCur
 cmpa #WPN_FIST
 beq MeleeShot
 cmpa #WPN_SAW
 beq MeleeShot
 cmpa #WPN_ROCKET
 beq RocketShot
 cmpa #WPN_SHOT
 beq .shotgun
 ldx #PISTOL_TAN                    ; one bullet, nearest body in the centre band
 cmpa #WPN_CHAIN
 bne .flat
 ldx #CHAIN_TAN
.flat
 stx wScanLim
 clr wScanAim
 clr wScanPel
 jsr GunScan
 lda wScanBest
 cmpa #$FF
 beq SplatMiss                      ; a spark on the wall
 cmpa #$40
 bhs ShotBarrel
 sta <wObjI
 jsr SplatHit
 lda #PISTOL_DMG_MAX
 bsr RollUpto                       ; 1..16
 jmp AiDamageEnemy
.shotgun
 lda #SHOT_PELLETS
 sta wScanCnt
 lda #1
 sta wScanPel
 lda #$FF
 sta wSgHit
 clr wSgAbs
.pellet
 jsr Rnd
 anda #SHOT_SPREAD_MASK
 suba #SHOT_SPREAD_HALF             ; uniform -32 .. +31 px
 sta wScanAim
 jsr GunScan
 lda wScanBest
 cmpa #$FF
 beq .next
 cmpa #$40
 blo .enemy
 ldb #1
 stb wSgAbs
 bsr ShotBarrel                     ; a pellet that reaches a barrel first sets it off
 bra .next
.enemy
 sta wSgHit
 sta <wObjI
 lda #SHOT_DMG_ROLL
 bsr RollUpto
 adda #SHOT_DMG_BASE                ; 2..6 per pellet
 jsr AiDamageEnemyPush
.next
 dec wScanCnt
 bne .pellet
 lda wSgHit                         ; one splat for the volley: blood on the last body hit, else a spark
 cmpa #$FF
 beq .nohit
 sta <wObjI
 jmp SplatHit
.nohit
 lda wSgAbs
 beq SplatMiss
 rts                                ; a barrel took the shot
; A = $40 + thing index.
ShotBarrel
 anda #$3F
 jmp BarrelExplode
; A = ceiling (>= 1) -> A uniform in 1..ceiling.
RollUpto
 cmpa #2
 blo .r
 sta <wVal
 jsr Rnd
.m
 cmpa <wVal
 blo .d
 suba <wVal
 bra .m
.d
 inca
.r
 rts

; Fist, chainsaw: the first live enemy of the room within PUNCH_HIT_R cells (overlapping the player in Y)
; takes 1..16.
MeleeShot
 clr hSawBite                       ; a miss clears the bite
 ldb wEnN
 beq .r
 ldu #0
.l
 stb <zS0
 lda wEnState,u
 cmpa #EN_DYING
 bhs .n
 lda wEnRoom,u
 cmpa <wRoom
 bne .n
 lda wEnX,u
 suba <wCamX
 ABSA
 cmpa #PUNCH_HIT_R+1
 bhs .n
 lda wEnZ,u
 suba <wCamZ
 ABSA
 cmpa #PUNCH_HIT_R+1
 bhs .n
 lda wEnY,u
 sta <wBoxY
 lda #ENEMY_CULL_H
 sta <wBoxSY
 jsr PlayerOverlapsY
 bcc .n
 stu <zObjI
 lda #1
 sta hSawBite
 lda #SND_PUNCH
 jsr PlaySound
 jsr Rnd                            ; (rnd >> 4) + 1 (the GBC and CPC builds lose this roll and do 1)
 lsra
 lsra
 lsra
 lsra
 inca
 jmp AiDamageEnemy
.n
 leau 1,u
 ldb <zS0
 decb
 bne .l
.r
 rts

; The nearest target (enemy or barrel; smallest whole-cell depth, the first on a tie, enemies before
; barrels) in the cone, with a clear line from the eye. -> wScanBest = enemy, $40 + thing for a barrel, $FF.
GunScan
 lda #$FF
 sta wScanBest
 sta wScanBestZ
 jsr CamTrig
 lda wEnN
 beq .barrels
 clr <wObjI
.el
 ldu <zObjI
 lda wEnState,u
 cmpa #EN_DYING
 bhs .en
 lda wEnRoom,u
 cmpa <wRoom
 bne .en
 lda wEnX,u
 sta wTgt
 lda wEnY,u
 adda #SHOT_MID_H
 sta wTgt+1
 lda wEnZ,u
 sta wTgt+2
 ldb #EM_BLOCK_R
 jsr EnMetaGet
 sta wTgtR
 lda <wObjI
 sta wScanId
 bsr ScanCand
.en
 inc <wObjI
 lda <wObjI
 cmpa wEnN
 bne .el
.barrels
 ldb wMapHdr+H_NTHINGS
 beq .r
 clrb
.bl
 jsr BarrelLive
 bcc .bn
 MAPF F_TH_ROOM
 cmpa <wRoom
 bne .bn
 jsr BarrelPv
 lda <zS2
 sta wTgt
 lda <zS2+1
 sta wTgt+1
 lda <zS3
 sta wTgt+2
 lda #1                             ; pellets test the barrel's body: a 1-unit radius
 sta wTgtR
 tfr b,a
 ora #$40
 sta wScanId
 pshs b
 bsr ScanCand
 puls b
.bn
 incb
 cmpb wMapHdr+H_NTHINGS
 bne .bl
.r
 rts

; One candidate at wTgt with body radius wTgtR, id wScanId: nearer than the best so far, in front within
; SHOT_Z_MAX cells, inside the cone, a clear line from the eye -> the best. (The cone is tested before the
; line here: the order does not change the result and the line costs more.)
ScanCand
 lda wTgt
 clrb
 subd <wCamX
 std <wDx
 lda wTgt+2
 clrb
 subd <wCamZ
 std <wDz
 ldx #wSin                          ; f = dx * sin + dz * cos
 ldd <wDx
 jsr SMul16
 std <wTa
 ldd <wDz
 jsr SMul16
 std <wTb                           ; dz * sin
 ldx #wCos
 ldd <wDz
 jsr SMul16
 addd <wTa
 std wShF
 tsta
 bmi GunScan.r                      ; behind
 cmpa #SHOT_Z_MAX
 bhs GunScan.r
 ldx wShF
 beq GunScan.r                      ; exactly at the camera
 ldb wScanPel
 bne .zcmp                          ; pellet: strictly nearer
 ldb wScanId
 cmpb #$40
 blo .zcmp                          ; enemy: strictly nearer
 ldb wScanBest
 cmpb #$40
 bhs .zcmp                          ; no hit yet or another barrel: strictly nearer
 suba #BARREL_PREF_Z                ; barrel against enemy: it wins unless the enemy is this much nearer
 blo .zwin
 cmpa wScanBestZ
 bls .zwin
 rts
.zcmp
 cmpa wScanBestZ
 bhs .ret
.zwin
 ldx #wCos                          ; l = dx * cos - dz * sin
 ldd <wDx
 jsr SMul16
 subd <wTb
 std wShL
 bpl .lp
 NEGD
.lp
 std <hT0                           ; |r| = |l| * 256 / f, at most $7FFF
 clr <hT2
 jsr Div24x16
 lda <hT0
 bne .sat
 ldd <hT1
 bpl .r
.sat
 ldd #$7FFF
.r
 tst wShL
 bpl .rp
 NEGD
.rp
 std <wTa                           ; r
 lda wScanPel
 bne .pellet
 ldx wScanLim                       ; T = lim; enemies: at least the body half-width
 lda wScanId
 cmpa #$40
 bhs .cmp
 bsr .body
 cmpx wScanLim
 bhs .cmp
 ldx wScanLim
 bra .cmp
.pellet                             ; r -= tan(aim) = aim * 2.5625
 ldb wScanAim
 asrb
 stb <wVal
 asrb
 asrb
 asrb
 addb <wVal
 addb wScanAim
 addb wScanAim
 sex
 std <wTb
 ldd <wTa
 subd <wTb
 std <wTa
 bsr .body
.cmp                                ; |r| <= T
 stx <wTb
 ldd <wTa
 bpl .abs
 NEGD
.abs
 cmpd <wTb
 bhi .ret
 bsr .line                          ; clear line from the eye to the target
 bcc .seen
 lda wScanId                        ; blocked at mid-body: an enemy whose head clears a ramp face is still hit
 cmpa #$40
 bhs .ret
 lda wTgt+1
 adda #SHOT_HEAD_H-SHOT_MID_H
 bsr .lineY
 bcs .ret
.seen
 lda wShF
 sta wScanBestZ
 lda wScanId
 sta wScanBest
.ret
 rts
.line
 lda wTgt+1
.lineY
 sta <wLnB+1
 lda <wCamX
 sta <wLnA
 lda <wCamY
 sta <wLnA+1
 lda <wCamZ
 sta <wLnA+2
 lda wTgt
 sta <wLnB
 lda wTgt+2
 sta <wLnB+2
 jmp LineSolidsBlocked
.body                               ; X = body half-width as a tan: radius * 65536 / f, at most $FFFF
 lda wTgtR
 clrb
 std <hT0
 clr <hT2
 bsr Div24x16
 ldx <hT1
 lda <hT0
 beq .ret
 ldx #$FFFF
 rts

; hT0:hT1:hT2 / wShF (non-zero, < $4000) -> the quotient in hT0:hT1:hT2.
Div24x16
 lda #24
 sta <hT3
 clra
 clrb
.l
 lsl <hT2
 rol <hT1
 rol <hT0
 rolb
 rola
 cmpd wShF
 blo .n
 subd wShF
 inc <hT2
.n
 dec <hT3
 bne .l
 rts

; From the camera, feet + 2 high, along the view at RKT_SPEED_PL.
RocketShot
 jsr RktAlloc
 bcc .r
 ldd <wCamX
 std wOrgX
 ldd <wCamY
 suba #EYE_HEIGHT-2
 std wOrgY
 ldd <wCamZ
 std wOrgZ
 clra
 ldb #RKT_OWN_PL
 jsr RktFill
 clr wPrVXL,x
 clr wPrVYL,x
 clr wPrVYH,x
 clr wPrVZL,x
 pshs x
 jsr CamTrig
 puls x
 lda <wSinA
 ldb <wSin
 bsr .speed
 sta wPrVXH,x
 lda <wCosA
 ldb <wCos
 bsr .speed
 sta wPrVZH,x
.r
 rts
.speed                              ; sign * ((|t| * RKT_SPEED_PL) >> 7)
 stb <hSign
 ldb #RKT_SPEED_PL
 mul
 lslb
 rola
 tst <hSign
 bpl .r
 nega
 rts

; ==== Splats ====
; wTgt = hit point (cells), A = COL_SPLAT_*: anchor it in the world, jitter it, start the timer.
SplatSet
 sta wSplatCol
 clrb
 lda wTgt
 std wSplatOrg
 lda wTgt+1
 std wSplatOrg+2
 lda wTgt+2
 std wSplatOrg+4
 jsr Rnd
 anda #7
 suba #4                            ; -4 .. +3 px
 sta wSplatJx
 jsr Rnd
 anda #3
 suba #2                            ; -2 .. +1 px
 sta wSplatJy
 lda #SPLAT_MS
 sta wSplatMs
 lda #1
 sta wSplatFresh                    ; a frame can outlast SPLAT_MS: draw it at least once
 rts
; wObjI = enemy: blood at its mid-body.
SplatHit
 ldu <zObjI
 lda wEnX,u
 sta wTgt
 lda wEnY,u
 adda #SHOT_MID_H
 sta wTgt+1
 lda wEnZ,u
 sta wTgt+2
 lda #COL_SPLAT_HIT
 bra SplatSet
; The view ray hit the nearest solid of the room: a spark there.
SplatMiss
 bsr WallHit
 bcc .r
 lda #COL_SPLAT_MISS
 bsr SplatSet
; WallHit's point is whole cells, up to ~1.4 cells off the view ray: slide it along the view's X axis back
; onto it.
 ldd wSplatOrg
 subd <wCamX
 std <wDx
 ldd wSplatOrg+4
 subd <wCamZ
 std <wDz
 ldx #wSin                          ; X = dx * cos - dz * sin
 ldd <wDz
 jsr SMul16
 std <wTa
 ldx #wCos
 ldd <wDx
 jsr SMul16
 subd <wTa
 std <wTa
 jsr SMul16                         ; org.x -= X * cos
 std <wTb
 ldd wSplatOrg
 subd <wTb
 std wSplatOrg
 ldx #wSin
 ldd <wTa
 jsr SMul16                         ; org.z += X * sin
 addd wSplatOrg+4
 std wSplatOrg+4
.r
 rts

; From the eye along the view to the room boundary, the nearest solid -> wTgt (cells). Carry = found.
WallHit
 jsr CamTrig
 lda <wCamX
 sta <wLnA
 lda <wCamY
 sta <wLnA+1
 sta <wLnB+1                        ; level
 lda <wCamZ
 sta <wLnA+2
 ldb <wRoom
 lda #F_ROOM_X
 jsr LoadBoxMap
 ldx #wLnA                          ; X = the dominant axis, U = its trig, Y = the other axis
 ldu #wSin
 ldy #wLnA+2
 lda <wCosA
 cmpa <wSinA
 blo .dom
 exg x,y
 ldu #wCos
.dom
 lda ,u                             ; B on the room's boundary
 bmi .min
 lda LMIN,x
 adda LSIZ,x                        ; exclusive max
 bra .set
.min
 lda LMIN,x
 beq .set
 deca
.set
 sta LB,x
 suba ,x                            ; R = |B - A| capped at 127
 ABSA
 tsta
 bpl .cap
 lda #127
.cap
 ldb 1,u                            ; M
 stb <wVal
 tfr a,b
 lda <wCos
 cmpu #wSin
 beq .o
 lda <wSin
.o
 jsr LerpDv                         ; the other axis: trig * R / M, saturating
 tsta
 bmi .neg
 adda ,y
 bcc .fit
 lda #255
 bra .fit
.neg
 adda ,y
 bcs .fit
 clra
.fit
 sta LB,y
 lda #$FF
 sta wLnNear
 lda #1
 sta wLnMode
 jsr LineSolidsBlocked
 clr wLnMode
 lda wLnNear
 cmpa #$FF
 beq .r                             ; (carry clear)
 ldx #wLnA
.pt
 lda wLnNear
 jsr LinePtAt
 sta wTgt-wLnA,x
 leax 1,x
 cmpx #wLnA+3
 bne .pt
 SEC
.r
 rts

; Dead: the eye drops to wFloorY + 1 and bounces, FALL_ACCEL per FALL_TICK_MS, each landing keeps half the
; speed; settled below DEATH_V_MIN (wFalling = 0). wDtMs was set by UpdateMove.
DEATH_V_MIN equ $18
DeathCamB
 lda wFalling
 beq .r
 lda wFallAcc
 adda <wDtMs
 sta wAcc
.tick
 lda wAcc
 suba #FALL_TICK_MS
 blo .done
 sta wAcc
 lda wFallVH
 ldb wFallVL
 addd #FALL_ACCEL
 sta wFallVH
 stb wFallVL
 std <zMv
 ldd <wCamY                         ; eye -= velocity (+ = down)
 subd <zMv
 std <wCamY
 tst wFallVH
 bmi .tick                          ; rising
 cmpa wFloorY
 bhi .tick                          ; eye still above floor + 1
 lda wFloorY
 inca
 clrb
 std <wCamY                         ; land at floor + 1.0
 ldd <zMv
 lsra
 rorb
 cmpd #DEATH_V_MIN
 blo .settled
 NEGD
 sta wFallVH
 stb wFallVL
 bra .tick
.settled
 clr wFalling
 clr wFallVL
 clr wFallVH
 clr wFallAcc
 rts
.done
 lda wAcc
 sta wFallAcc
.r
 rts
