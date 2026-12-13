; Enemy AI, second part: segment tests (line of sight), movement, states, the per-frame update. AI bank.
 SECTION "aiact", ai

; ==== A8 3D segment vs boxes (src/util.asm) ====
; wLnA / wLnB: segment ends (x, y, z), whole cells. wLBox: x, y, z, sx, sy, sz; wLnM: exclusive max. These
; follow each other, so X = wLnA + axis reaches all of one axis: end A at 0, B at 3, box min 6, size 9, max 12.
; t is Q7 (0..127 along A -> B).
LB      equ 3
LMIN    equ 6
LSIZ    equ 9
LMAX    equ 12

; A * B / wVal, all signed bytes -> A, magnitude capped at 127; 0 if any is 0. Keeps X, Y, U.
LerpDv
 tsta
 beq .zero
 tstb
 beq .zero
 std <zMv
 eora <zMv+1
 eora <wVal
 sta <wLdSign
 lda <wVal
 beq .zero
 ABSA
 sta <hT3
 lda <zMv
 ABSA
 tstb
 bpl .b
 negb
.b
 mul
 std <hT1
 clr <hT0
 jsr Div24x8
 tsta
 bne .sat
 tstb
 bpl .ok
.sat
 ldb #127
.ok
 tfr b,a
 tst <wLdSign
 bpl .r
 nega
.r
 rts
.zero
 clra
 rts

; Carry = the segment enters box wLBox through a face (nearest t in wLnBest). Clobbers X, U.
LineHitBox
 ldx #wLnA
.ax                                 ; the bounding boxes must meet
 lda LMIN,x
 adda LSIZ,x
 sta LMAX,x
 lda ,x
 ldb LB,x
 cmpa LB,x
 bls .ord
 exg a,b
.ord
 cmpb LMIN,x                        ; max < box min
 blo .no
 cmpa LMAX,x                        ; min >= box max
 bhs .no
 leax 1,x
 cmpx #wLnA+3
 bne .ax
 ldx #wLnA+2                        ; outcodes: 1 x < min, 2 x >= max, 4 / 8 y, $10 / $20 z
 clra
 clrb
.oc
 lsla
 lsla
 lslb
 lslb
 std <wLnOc0
 lda ,x
 cmpa LMIN,x
 bhs .a1
 inc <wLnOc0
.a1
 cmpa LMAX,x
 blo .a2
 ldb <wLnOc0
 orb #2
 stb <wLnOc0
.a2
 lda LB,x
 cmpa LMIN,x
 bhs .b1
 inc <wLnOc1
.b1
 cmpa LMAX,x
 blo .b2
 ldb <wLnOc1
 orb #2
 stb <wLnOc1
.b2
 ldd <wLnOc0
 leax -1,x
 cmpx #wLnA-1
 bne .oc
 anda <wLnOc1
 bne .no                            ; same side
 lda <wLnOc0
 eora <wLnOc1
 sta <wLnBit                        ; faces to test
 lda #$FF
 sta <wLnBest
 ldx #wLnA
.faces
 lsr <wLnBit
 bcc .nmin
 lda LMIN,x
 bsr .try
.nmin
 lsr <wLnBit
 bcc .nmax
 lda LMAX,x
 bsr .try
.nmax
 leax 1,x
 cmpx #wLnA+3
 bne .faces
 lda <wLnBest
 cmpa #$FF                          ; carry = some face hit
 rts
.no
 CLC
.ret
 rts
.try                                ; A = plane on axis X: t = (plane - a) * 127 / (b - a)
 ldb LB,x
 subb ,x
 beq .ret                           ; parallel
 stb <wVal
 suba ,x
 ldb #127
 bsr LerpDv
 tsta
 ble .ret
 cmpa <wLnBest
 bhs .ret                           ; not strictly nearer
 sta <wLnT
 ldu #wLnA                          ; the point at t on the other two axes inside the face?
.f
 stu <zMv
 cmpx <zMv
 beq .fn
 ldb LB,u
 subb ,u
 stb <hSign
 bpl .fp
 negb
.fp
 lda <wLnT
 mul
 addd #64                           ; (|d| * t + 64) >> 7
 lslb
 rola
 tst <hSign
 bpl .fq
 nega
.fq
 adda ,u
 cmpa LMIN,u
 blo .ret
 cmpa LMAX,u
 bhs .ret
.fn
 leau 1,u
 cmpu #wLnA+3
 bne .f
 lda <wLnT
 sta <wLnBest
 rts

; A = t, X = wLnA + axis -> A = a + d * t / 127. Keeps X, U.
LinePtAt
 ldb #127
 stb <wVal
 ldb LB,x
 subb ,x
 bsr LerpDv
 adda ,x
 rts
; The same, clamped into [box, max).
LinePtClamp
 bsr LinePtAt
 cmpa LMIN,x
 bhs .hi
 lda LMIN,x
 rts
.hi
 cmpa LMAX,x
 blo .r
 lda LMAX,x
 beq .r
 deca
.r
 rts

; Clip the segment to the box's XZ rectangle -> wLnT0 / wLnT1. Carry = it meets it. Keeps U.
LineXzClip
 lda #127
 clr <wLnT0
 sta <wLnT1
 ldx #wLnA+2
 bsr .max
 ldx #wLnA
 bsr .max
 bsr .axis
 bcc .r
 ldx #wLnA+2
.axis
 lda LB,x
 suba ,x
 beq .par
 sta <wLnD
 lda LMIN,x
 bsr .t
 tst <wLnD
 bmi .neg
 bsr .raise
 lda LMAX,x
 bsr .t
 bsr .lower
 bra .span
.neg
 bsr .lower
 lda LMAX,x
 bsr .t
 bsr .raise
.span
 lda <wLnT1
 cmpa <wLnT0
 blo .out
 SEC
 rts
.par
 lda ,x
 cmpa LMIN,x
 blo .out
 cmpa LMAX,x                        ; carry = inside
 rts
.out
 CLC
.r
 rts
.max
 lda LMIN,x
 adda LSIZ,x
 sta LMAX,x
 rts
.t                                  ; A = plane -> signed t
 suba ,x
 ldb <wLnD
 stb <wVal
 ldb #127
 jmp LerpDv
.raise
 tsta
 bmi .r
 cmpa <wLnT0
 blo .r
 sta <wLnT0
 rts
.lower
 tsta
 bmi .empty
 cmpa <wLnT1
 bhs .r
 sta <wLnT1
 rts
.empty
 ldd #$0100
 sta <wLnT0
 stb <wLnT1
 rts

; A = t -> A = height of slope U at that point of the segment. Keeps U.
LineSlopeAt
 pshs a
 ldx <wCamX                         ; SlopeHeight reads the camera: park it on the point
 stx wLnCam
 ldx <wCamZ
 stx wLnCam+2
 ldx #wLnA
 bsr LinePtClamp
 clrb
 tfr d,y
 puls a
 ldx #wLnA+2
 bsr LinePtClamp
 clrb
 std <wCamZ
 sty <wCamX
 jsr SlopeHeight
 ldx wLnCam
 stx <wCamX
 ldx wLnCam+2
 stx <wCamZ
 lda <wSlYv
 rts

; Slope U of the room cache: carry = the segment crosses its face, t in wLnBest. Keeps U.
LineSlopeOne
 lda wSlSX,u
 beq LineXzClip.out
 sta <wLBox+3
 lda wSlX,u
 sta <wLBox
 lda wSlZ,u
 sta <wLBox+2
 lda wSlSZ,u
 sta <wLBox+5
 bsr LineXzClip
 bcc .ret
 lda <wLnT0                         ; y above the face at both ends of the clipped part
 bsr LineSlopeAt
 sta wLnH0
 lda <wLnT1
 bsr LineSlopeAt
 sta wLnH1
 ldx #wLnA+1
 lda <wLnT0
 jsr LinePtAt
 suba wLnH0
 sta wLnRel0
 lda <wLnT1
 jsr LinePtAt
 suba wLnH1
 sta wLnRel1
 lda wLnRel0
 beq .pick
 ldb wLnRel1
 beq .on1
 eora wLnRel1
 bpl .no                            ; same side of the face
 lda wLnRel0
 suba wLnRel1
 sta <wVal
 lda wLnRel0
 ldb #127
 jsr LerpDv                         ; s = rel0 * 127 / (rel0 - rel1)
 tsta
 bgt .pick
.no
 CLC
.ret
 rts
.on1
 lda #127
.pick
 tfr a,b
 lda #127
 sta <wVal
 lda <wLnT1
 suba <wLnT0
 jsr LerpDv                         ; (t1 - t0) * s / 127
 adda <wLnT0
 ble .no
 sta <wLnBest
 SEC
 rts

; A hit with the walk's mode: wLnMode 0 = the first hit ends the walk (carry), 1 = keep the nearest t in
; wLnNear and never stop.
LineHitBoxM
 pshs u
 jsr LineHitBox
 puls u
 bcc LnNote.r
LnNote
 lda wLnMode
 beq .first
 lda <wLnBest
 cmpa wLnNear
 bhs .keep
 sta wLnNear
.keep
 CLC
.r
 rts
.first
 SEC
 rts

; A = first of six map fields (x, y, z, sx, sy, sz), B = index -> wLBox. Keeps B, U.
LoadBoxMap
 pshs b
 tfr a,b
 ldx #wFieldPtr
 abx
 abx
 puls b
 clra
 pshs d
 ldy ,x++
 ldd ,s
 lda d,y
 sta <wLBox
 ldy ,x++
 ldd ,s
 lda d,y
 sta <wLBox+1
 ldy ,x++
 ldd ,s
 lda d,y
 sta <wLBox+2
 ldy ,x++
 ldd ,s
 lda d,y
 sta <wLBox+3
 ldy ,x++
 ldd ,s
 lda d,y
 sta <wLBox+4
 ldy ,x
 ldd ,s
 lda d,y
 sta <wLBox+5
 puls d,pc

; For the player's room: carry = something solid is on the segment: room cutouts, crates, solid platforms,
; elevators, slopes, then the room shell. Clobbers X, Y, U.
LineSolidsBlocked
 ldb <wRoom                         ; cutouts rb[room * 2 + 0 / 1]
 lslb
 jsr .rb
 bcs .ret
 incb
 jsr .rb
 bcs .ret
 ldb wCrN
 beq .plats
 clra
 tfr d,u
.cr
 leau -1,u
 lda wCrSX,u
 beq .crn
 sta <wLBox+3
 lda wCrX,u
 sta <wLBox
 lda wCrY,u
 sta <wLBox+1
 lda wCrZ,u
 sta <wLBox+2
 lda wCrSY,u
 sta <wLBox+4
 lda wCrSZ,u
 sta <wLBox+5
 bsr LineHitBoxM
 bcs .ret
.crn
 cmpu #0
 bne .cr
.plats                              ; the cache holds only solid ones; sy = 0
 ldb wPlN
 beq .elevs
 clra
 tfr d,u
.pl
 leau -1,u
 lda wPlX,u
 sta <wLBox
 lda wPlY,u
 sta <wLBox+1
 lda wPlZ,u
 sta <wLBox+2
 lda wPlSX,u
 sta <wLBox+3
 clr <wLBox+4
 lda wPlSZ,u
 sta <wLBox+5
 bsr LineHitBoxM
 bcs .ret
 cmpu #0
 bne .pl
.elevs
 ldb wMapHdr+H_NELEVS
 beq .slopes
 decb
.ev
 MAPF F_ELEV_ROOM
 cmpa <wRoom
 bne .evn
 lda #F_ELEV_X
 bsr LoadBoxMap
 ldx #wElevY                        ; the car's current height
 abx
 lda ,x
 sta <wLBox+1
 pshs b
 jsr LineHitBoxM
 puls b
 bcs .ret
.evn
 decb
 bpl .ev
.slopes
 ldb wSlN
 beq .shell
 clra
 tfr d,u
.sl
 leau -1,u
 jsr LineSlopeOne
 bcc .sln
 bsr LnNote
 bcs .ret
.sln
 cmpu #0
 bne .sl
.shell
 ldb <wRoom
 lda #F_ROOM_X
 jsr LoadBoxMap
 jmp LineHitBoxM
.rb
 MAPF F_RB_SX
 beq .clr
 lda #F_RB_X
 jsr LoadBoxMap
 pshs b
 jsr LineHitBoxM
 puls b,pc
.clr
 CLC
.ret
 rts

; ---- movement ----
; A = x, B = z, wVal = limit: carry = Chebyshev(cam, (A, B)) < limit.
BodyVsCam
 suba <wCamX
 bhs .x
 nega
.x
 cmpa <wVal
 bhs .r                             ; (carry clear)
 subb <wCamZ
 bhs .z
 negb
.z
 cmpb <wVal
.r
 rts
; wColX / wColZ proposed for enemy U. Carry = ok; clear = newly overlapping the player. Keeps U.
PlayerBlocksEnemy
 lda wEnState,u
 cmpa #EN_DYING
 bhs .ok
 lda wEnY,u
 sta <wBoxY
 lda #ENEMY_CULL_H
 sta <wBoxSY
 jsr PlayerOverlapsY
 bcc .ok
 ldb #EM_BLOCK_R
 jsr EnMetaGet
 inca
 sta <wVal
 lda <wColX
 ldb <wColZ
 bsr BodyVsCam
 bcc .ok
 lda wEnX,u
 ldb wEnZ,u
 bsr BodyVsCam
 bcs .ok                            ; already overlapping: allow
 rts
.ok
 SEC
 rts
; A = octant. Carry = walkable; wAiProbe = octant, wColX / wColZ = the cell, wAiFloorY = the floor there.
; U = enemy before and after.
EnProbeDir
 sta wAiProbe
 tfr a,b
 ldx #DirDX
 abx
 lda ,x
 adda wEnX,u
 sta <wColX
 lda DirDZ-DirDX,x
 adda wEnZ,u
 sta <wColZ
 bsr PlayerBlocksEnemy
 bcc .r
 jsr EnemyMoveOk
 ldu <zObjI
.r
 rts
; Enemy U to the probed cell.
EnTakeCell
 lda <wColX
 sta wEnX,u
 lda <wColZ
 sta wEnZ,u
 lda wAiFloorY
 sta wEnY,u
 rts
; Step one cell along en_dir; repath once when blocked.
EnTryStep
 lda wEnDir,u
 bsr EnProbeDir
 bcs .ok
 bsr SelectDodgeDir
 lda wEnDir,u
 bsr EnProbeDir
 bcc EnProbeDir.r
.ok
 bsr EnTakeCell
 lda wEnDir,u
 jmp EnSetGeom

; Swap wAiTry[0] <-> [1] and [2] <-> [3] (axis order).
DodgeSwapAxes
 ldd wAiTry
 exg a,b
 std wAiTry
 ldd wAiTry+2
 exg a,b
 std wAiTry+2
 rts
; wAiTry[4] = diag4[((try0 & 4) >> 1) | (try1 >> 2)].
DodgeSetDiag
 ldb wAiTry
 andb #4
 lsrb
 lda wAiTry+1
 lsra
 lsra
 pshs a
 orb ,s+
 ldx #.diag4
 abx
 lda ,x
 sta wAiTry+4
 rts
.diag4 fcb 1,3,7,5
; Wolf-style: the diagonal toward the player, then the axes (major first, randomly swapped), never straight
; back unless nothing else works. All but the baron inside GRUNT_BACKOFF prefer away. U = enemy.
SelectDodgeDir
 lda wEnDir,u
 adda #4
 anda #7
 sta wAiTurn                        ; opposite of en_dir
 ldd #$0206                         ; try 0 toward, 2 away on x
 sta wAiTry
 stb wAiTry+2
 lda <wCamX
 suba wEnX,u
 tsta
 bgt .x
 stb wAiTry
 ldb #2
 stb wAiTry+2
.x
 ABSA
 sta wDodgeDx
 clr wAiTry+1                       ; 1 toward, 3 away on z
 ldb #4
 stb wAiTry+3
 lda <wCamZ
 suba wEnZ,u
 tsta
 bgt .z
 stb wAiTry+1
 clr wAiTry+3
.z
 ABSA
 sta wDodgeDz
 bsr DodgeSetDiag
 lda wDodgeDz
 cmpa wDodgeDx
 blo .ord                           ; |dz| < |dx|: X already major
 bsr DodgeSwapAxes
.ord
 lda wEnType,u
 cmpa #ENT_BARON
 beq .zig                           ; the baron closes, never backs off
 jsr EnCheb
 cmpa #GRUNT_BACKOFF+1
 bhs .zig
 ldd wAiTry                         ; prefer away: swap toward <-> away, rebuild the diagonal
 ldx wAiTry+2
 stx wAiTry
 std wAiTry+2
 bsr DodgeSetDiag
.zig
 jsr Rnd
 tsta
 bmi .try
 bsr DodgeSwapAxes
.try
 ldb #4                             ; diagonal first
.lp
 stb wDodgeI
 ldx #wAiTry
 abx
 lda ,x
 cmpa wAiTurn
 beq .n
 bsr EnProbeDir
 bcs .take
.n
 ldb wDodgeI
 incb
 cmpb #5
 bne .n4
 clrb
.n4
 cmpb #4
 bne .lp
 lda wAiTurn
 jsr EnProbeDir
 bcc .r
.take
 lda wAiProbe
 jmp EnSetGeom
.r
 rts

; ---- state entries (U = enemy, kept) ----
; Approach with a jittered step phase and run frame; the type sets the attack hold and the first direction;
; a non-zero hold gets 0..255 ms more.
EnEnterApproach
 lda #EN_APPROACH
 sta wEnState,u
 clr wEnStepH,u
 jsr Rnd
 anda #ENEMY_STEP_JIT
 sta wEnStep,u
 ldb #EM_RUN_L
 jsr EnMetaGet
 tsta
 beq .fr
 sta <wVal
 jsr Rnd
.mod
 cmpa <wVal
 blo .fr
 suba <wVal
 bra .mod
.fr
 sta wEnFrame,u
 lda wEnType,u                      ; imp: no hold; others 0..1023 ms; all pick a direction
 cmpa #ENT_IMP
 bne .hold
 jsr EnTimerClear
 bra .dir
.hold
 jsr Rnd
 sta wEnTimer,u
 jsr Rnd
 anda #3
 sta wEnTimerH,u
.dir
 jsr SelectDodgeDir
 TIMERZ
 beq .r
 jsr Rnd
 adda wEnTimer,u
 sta wEnTimer,u
 bcc .r
 inc wEnTimerH,u
.r
 rts
; The sight bark, then straight to approach.
EnEnterAlert
 ldx #SndSight
 bsr EnCue
 bra EnEnterApproach
; X = SndSight / SndWince / SndDeath: the enemy's cue.
EnCue
 ldb wEnType,u
 abx
 lda ,x
 cmpa #SND_NONE
 beq .r
 jmp PlaySound
.r
 rts
; The attack clip's sound as the frame steps onto its sound frame (old < frame <= new).
EnAtkSound
 ldb wEnType,u
 ldx #SndAtkFrame
 abx
 lda ,x
 cmpa #SND_NONE
 beq EnCue.r
 cmpa wEnSfxOld
 bls EnCue.r
 cmpa wEnNewFrame
 bhi EnCue.r
 bra EnAtkPlay
; A sound on frame 0 plays as the attack starts.
EnAtkEnterSound
 ldb wEnType,u
 ldx #SndAtkFrame
 abx
 lda ,x
 bne EnCue.r
EnAtkPlay
 ldx #SndAtkId
 abx
 lda ,x
 jmp PlaySound
; Attack clip from frame 0, face the player; the demons' step accumulator restarts too.
EnEnterDemonAttack
 clr wEnStep,u
 clr wEnStepH,u
EnEnterAttack
 lda #EN_ATTACK
 sta wEnState,u
 clr wEnFrame,u
 bsr EnAtkEnterSound
 jmp EnFacePlayer

; ---- per-type AI (U = enemy, kept) ----
; One cell per DOOM_STEP_MS. The imp drops its post-throw pause when the player is in claw reach.
AiApproachMove
 lda wEnType,u
 cmpa #ENT_IMP
 bne .mv
 TIMERZ
 beq .mv
 lda wEnAtk,u
 beq .mv                            ; claw recovery keeps the pause
 jsr EnShotClear
 bcc .mv
 jsr EnCheb
 cmpa #DEMON_MELEE_R
 bhs .mv
 jsr EnSameFloor
 bcc .mv
 jsr EnTimerClear
.mv
 lda wEnStepH,u
 ldb wEnStep,u
 addb <wDtMs
 adca #0
.slp
 sta wEnStepH,u
 stb wEnStep,u
 subd #DOOM_STEP_MS
 blo .r
 sta wEnStepH,u
 stb wEnStep,u
 jsr EnTryStep
 lda wEnStepH,u
 ldb wEnStep,u
 bra .slp
.r
 rts
; d = min(dist, 12); always at d < 4, else when rnd8 >= d * 16 - 64. Carry = throw.
MissileOk
 jsr EnCheb
 cmpa #13
 blo .c
 lda #12
.c
 ldb #16
 mul
 subb #64
 blo .yes                           ; d < 4
 stb <wVal
 jsr Rnd
 cmpa <wVal
 blo .no
.yes
 SEC
 rts
.no
 CLC
 rts
; Range and hold already checked.
AiApproachAttack
 lda wEnType,u
 cmpa #ENT_POSS
 bne .notPoss
 jsr EnShotClear                    ; possessed: line of sight, shoot
 bcs EnEnterAttack
 rts
.notPoss
 cmpa #ENT_PINKY
 bne .notPinky
 bsr MeleeReach                     ; pinky: bite
 bcs EnEnterDemonAttack
.r
 rts
.notPinky
 cmpa #ENT_BARON
 bne .imp
 jsr FireballAlive                  ; baron: nothing while its fireball flies
 bcs .r
.imp
 jsr EnShotClear
 bcc .r
 jsr EnCheb
 cmpa #DEMON_MELEE_R
 bhs .miss
 jsr EnSameFloor
 bcc .miss
 clra                               ; claw
 bra .go
.miss
 jsr FireballAlive
 bcs .r
 bsr MissileOk
 bcc .r
 lda #1                             ; fireball
.go
 sta wEnAtk,u
 bra EnEnterDemonAttack
; Carry = same floor, inside DEMON_MELEE_R, clear line.
MeleeReach
 jsr EnSameFloor
 bcc .r
 jsr EnCheb
 cmpa #DEMON_MELEE_R
 bhs .r                             ; (carry clear)
 jmp EnShotClear
.r
 rts
; Claw / bite: (rnd & 7) + 1, times 3.
MeleeHit
 bsr MeleeReach
 bcc .r
 jsr Rnd
 anda #7
 inca
 bra TripleHit
.r
 rts
; On the attack clip's fire frame.
AiFire
 lda wEnType,u
 cmpa #ENT_POSS
 bne .notPoss
 jsr EnShotClear                    ; possessed: hit when (rnd & 31) > min(dist, 28); 6, 9, 12 or 15
 bcc MeleeHit.r
 jsr EnCheb
 cmpa #29
 blo .d
 lda #28
.d
 sta <wVal
 jsr Rnd
 anda #31
 cmpa <wVal
 bls MeleeHit.r
 jsr Rnd
 anda #3
 adda #2
 bra TripleHit
.notPoss
 cmpa #ENT_PINKY
 beq MeleeHit
 lda wEnAtk,u
 beq MeleeHit
 jmp SpawnFireball                  ; imp / baron throw
TripleHit
 ldb #3
 mul
 tfr b,a
 jmp PlayerDamage
; Back to approach, then the type's reattack pause.
AiAttackEnd
 jsr EnEnterApproach
 lda wEnType,u
 cmpa #ENT_IMP
 bne .doom
 jsr Rnd                            ; IMP_ATK_MS + 0..511
 anda #1
 adda #IMP_ATK_MS/256
 sta wEnTimerH,u
 jsr Rnd
 adda #IMP_ATK_MS&255
 sta wEnTimer,u
 bcc .r
 inc wEnTimerH,u
.r
 rts
.doom                               ; DOOM_ATK_MS (= GRUNT_ATK_MS) + 0..255
 jsr Rnd
 tfr a,b
 clra
 addd #DOOM_ATK_MS
 sta wEnTimerH,u
 stb wEnTimer,u
 rts
; Baron only: while any baron is still up every door is hidden; once all are dying or dead every door shows.
AiDyingStep
 lda wEnType,u
 cmpa #ENT_BARON
 bne .r
 clr <wVal
 ldx #0
 ldb wEnN
.scan
 lda wEnType,x
 cmpa #ENT_BARON
 bne .sn
 lda wEnState,x
 cmpa #EN_DYING
 bhs .sn
 lda #DOOR_HIDDEN
 sta <wVal
.sn
 leax 1,x
 decb
 bne .scan
 ldb wMapHdr+H_NDOORS
 beq .r
.dl
 decb
 MAPF F_DOOR_TYPE
 anda #$FF-DOOR_HIDDEN
 ora <wVal
 sta ,x
 tstb
 bne .dl
.r
 rts

; ---- the per-frame update ----
AiTick
 bsr EnemiesUpdate
 jmp ProjUpdate
; Tick the anim clock (EnemyAnimStep per ANIM_MS), then think for every enemy of the player's room.
EnemiesUpdate
 jsr FxTick                         ; explosion and barrel chain timers
 lda wEmuzMs
 suba <wDtMs
 bcc .emuz
 clra
.emuz
 sta wEmuzMs
 ldd wAnimAcc
 addb <wDtMs
 adca #0
.anim
 std wAnimAcc
 subd #ANIM_MS
 blo .think
 std wAnimAcc
 jsr EnemyAnimStep
 ldd wAnimAcc
 bra .anim
.think
 clr <wObjI
.lp
 ldu <zObjI
 lda <wObjI
 cmpa wEnN
 bhs .done
 lda wEnRoom,u
 cmpa <wRoom
 bne .next
 lda wEnState,u
 cmpa #EN_ALERT
 blo .idle
 cmpa #EN_APPROACH
 bne .next                          ; alert / attack / pain / dying / dead / gone: nothing per think
 bsr EuApproach
 bra .next
.idle
 bsr EuIdle
.next
 inc <wObjI
 bra .lp
.done
 clr wGunshotWake
 jmp EnemyPushTick
EuIdle
 TIMERZ
 beq .sight
 jsr EnTimerSub
 bcc .retry
 lda wGunshotWake
 beq .r
.retry
 jsr EnTimerClear
 jsr EnCheb
 cmpa #ENEMY_DETECT+1
 bhs .r
 jmp EnEnterApproach
.sight
 lda wGunshotWake
 bne .wake
 jsr EnCheb
 cmpa #ENEMY_DETECT+1
 bhs .r
 jsr EnFacingOk
 bcc .r
.wake
 jmp EnEnterAlert
.r
 rts
; The type steps; in range with the hold over it may attack.
EuApproach
 TIMERZ
 beq .m
 jsr EnTimerSub
.m
 jsr AiApproachMove
 ldb #EM_RANGE
 jsr EnMetaGet
 pshs a
 jsr EnCheb
 cmpa ,s+
 bhi .r                             ; dist > range
 TIMERZ
 bne .r
 jmp AiApproachAttack
.r
 rts
; Every ANIM_MS; all four are Doom types, so frames advance on every other step. Loops for idle / approach,
; one-shot ends for alert / attack / pain, the dying clip ends in EN_DEAD on its last frame.
EnemyAnimStep
 lda wDoomAnimPh
 eora #1
 sta wDoomAnimPh
 beq .r
 clr <wObjI
.lp
 ldu <zObjI
 lda <wObjI
 cmpa wEnN
 bhs .r
 lda wEnRoom,u
 cmpa <wRoom
 bne .next
 ldb wEnState,u
 cmpb #EN_DEAD
 bhs .next                          ; dead or gone
 lda wEnFrame,u
 sta wEnSfxOld
 ldx #.state
 lslb
 jsr [b,x]
.next
 inc <wObjI
 bra .lp
.r
 rts
.state fdb .stand,.r,.alert,.run,.attack,.pain,.die
.stand
 ldb #EM_STAND_L
 bra .loop
.run
 ldb #EM_RUN_L
.loop
 jsr EnMetaGet
 inc wEnFrame,u
 cmpa wEnFrame,u
 bhi .r
 clr wEnFrame,u
 rts
.alert
 inc wEnFrame,u
 ldb #EM_ALERT_L
 jsr EnMetaGet
 bra .end
.pain
 inc wEnFrame,u
 ldb #EM_PAIN_L
 jsr EnMetaVar
.end
 cmpa wEnFrame,u
 bhi .r
 jmp EnEnterApproach
.attack
 inc wEnFrame,u
 lda wEnFrame,u
 sta wEnNewFrame
 jsr EnAtkSound
 ldb #EM_FIRE_FRAME
 jsr EnMetaGet
 tsta
 bmi .len                           ; none
 cmpa wEnSfxOld
 bls .len                           ; already on or past it
 cmpa wEnNewFrame
 bhi .len                           ; not yet
 jsr AiFire
 ldu <zObjI
.len
 ldb #EM_ATK_L
 jsr EnMetaGet
 cmpa wEnNewFrame
 bhi .r
 jmp AiAttackEnd
.die
 inc wEnFrame,u
 jsr AiDyingStep
 ldb #EM_DEATH_L
 jsr EnMetaVar
 cmpa wEnFrame,u
 bhi .r
 deca                               ; past the end: hold the last frame as EN_DEAD
 sta wEnFrame,u
 lda #EN_DEAD
 sta wEnState,u
 rts
