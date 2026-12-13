; World objects: the room's static meshes, pickups and props, enemies, the crack mark, projectiles,
; explosion, splat and enemy muzzle (gbc/objects.asm; specs tools/gbc_entity.py, gbc_genobj.py). Runs in the
; mesh bank, next to the meshes and stamps; the level's static lists are always mapped.
 SECTION "objstub", res
DrawWorldObjects
 ldb #BANK_ENT
 jsr SetBankB
 jmp DrawObjectsB
LoadEnemies
 FARC ElevInitB,BANK_LOGIC
 ldb #BANK_ENT
 jsr SetBankB
 jmp LoadEnemiesB
; A = pose frame, B = enemy type, X = vertex -> wTa = lx, wTa + 1 = ly, wTb = lz (signed pose bytes). The
; caller's bank comes back.
EnVertLocal
 stx <wTb
 tfr d,y
 ldb <wBank
 pshs b
 ldb #BANK_ENT
 jsr SetBankB
 tfr y,d
 jsr EntSetEnemyMesh
 lda <wTb+1
 ldb #3
 mul
 addd <wEntVP
 tfr d,x
 ldd ,x
 std <wTa
 lda 2,x
 sta <wTb
 puls b
 jmp SetBankB

 SECTION "objects", mesh
; X = shared mesh header (nux, nuz, nc, nv, ne, shift, radius, ux[], uz[], cols[], verts[], edges[]).
EntSetMesh
 ldd ,x
 std <wEntNUX
 addb <wEntNUX
 addb 2,x
 addb 2,x
 addb 3,x
 addb 3,x
 lda 2,x
 sta <wEntNC
 lda 3,x
 sta <wEntNV
 lda 4,x
 sta <wEntNE
 lda 5,x
 sta <wEntShift
 lda 6,x
 sta <wEntRadius
 leax 7,x
 stx <wEntVP
 abx
 stx <wEntEP
 rts

; B = enemy type, A = frame.
EntSetEnemyMesh
 clr <wEntNUX                       ; flat format
 ldx #EnemyTab
 abx
 abx
 ldx ,x                             ; nv, ne, shift, radius, nframes, hp, block_r, weapon vertex, clips
 pshs a
 ldd ,x
 sta <wEntNV
 stb <wEntNE
 lda 2,x
 sta <wEntShift
 lda 3,x
 sta <wEntRadius
 leax 18,x
 stx <wEntEP
 abx
 abx
 lda <wEntNV                        ; + frame * 3 * nv
 ldb #3
 mul
 puls a
 mul
 pshs x
 addd ,s++
 std <wEntVP
 rts

DrawObjectsB
 ldx L_OBJ
 ldb <wRoom
 abx
 abx
 ldu ,x
 pulu a
 sta wObjN
 clr <wObjI
; ---- statics: mesh, x, y, z (words), yaw, kind, aux ----
.static
 lda <wObjI
 cmpa wObjN
 lbeq .things
 pulu d,x,y
 std wTmpMesh
 stx <wEntOX
 sty <wEntOY
 pulu d
 std <wEntOZ
 pulu a
 sta <wEntYaw
 pulu a,b                           ; kind, aux
 stu wObjPtr
 std wTmpKind
 cmpa #5
 bhi .drawS
 lsla
 ldx #.kind
 jmp [a,x]
.kind fdb .drawS,.door,.elev,.crate,.switch,.plat
.plat                               ; a small non-solid platform is not drawn from below
 MAPF F_PLAT_SOLID
 bne .drawS
 MAPF F_PLAT_SX
 cmpa #5
 bhs .drawS
 MAPF F_PLAT_SZ
 cmpa #5
 bhs .drawS
 MAPF F_PLAT_Y
 cmpa <wCamY
 bhi .nextS                         ; eye below the plane
 bra .drawS
.door
 MAPF F_DOOR_TYPE
 bmi .nextS                         ; hidden door
 lda #F_DOOR_X                      ; the mesh sits on the outward face: only seen from its air side
 jsr LoadBox6
 MAPF F_DOOR_FACE
 jsr FaceFront
 bcc .nextS
 bra .drawS
.switch                             ; the face id points at the wall: seen from the other side
 lda #F_SW_X
 jsr LoadBox6
 MAPF F_SW_FACE
 jsr FaceFront
 bcs .nextS
 bra .drawS
.crate                              ; A8 draw_box: edges of faces the eye can see, all 12 with crate_flags
 MAPF F_CRATE_FLAGS
 bne .drawS
 lda #F_CRATE_X
 jsr LoadBox6
 jsr CrateFaceBits
 ldx wTmpMesh
 jsr EntSetMesh
 jsr CullCrateEdges
 beq .nextS                         ; no visible edge
 bra .draw
.elev                               ; the top plate at elev_y + sy
 MAPF F_ELEV_SY
 ldx #wElevY
 abx
 adda ,x
 clrb
 std <wEntOY
.drawS
 ldx wTmpMesh
 jsr EntSetMesh
.draw
 jsr DrawEntity
.nextS
 ldu wObjPtr
 inc <wObjI
 bra .static
; ---- things: index, type, x, y, z, room ----
.things
 pulu a
 sta wObjN
 clr <wObjI
.thing
 lda <wObjI
 cmpa wObjN
 beq .enemies
 pulu d,x,y
 stu wObjPtr
 stb wTmpKind
 exg a,b                            ; B = thing
 stx <wEntOX
 sty <wEntOZ
 ldx #wThTaken
 abx
 lda ,x
 bne .nextT
 MAPF F_TH_Y                        ; live height (a car carries it): the map field
 clrb
 std <wEntOY
 lda <wEntOX                        ; world centre = box + ITEM_BIAS on X and Z
 inca
 std <wEntOX
 lda <wEntOZ
 inca
 std <wEntOZ
 ldb wTmpKind                       ; props stay put, pickups spin
 clra
 cmpb #TH_LIGHTPOST
 beq .still
 cmpb #TH_BARREL
 beq .still
 lda wItemSpin
.still
 sta <wEntYaw
 ldx #ItemTab
 abx
 abx
 ldx ,x
 jsr EntSetMesh
 jsr DrawEntity
.nextT
 ldu wObjPtr
 inc <wObjI
 bra .thing
; ---- enemies ----
.enemies
 lda wEnN
 lbeq DrawCrack
 clr <wObjI
.enemy
 ldu <zObjI
 lda wEnRoom,u
 cmpa <wRoom
 lbne .nextE
 lda wEnState,u
 cmpa #EN_GONE
 lbeq .nextE                        ; tagged, not spawned yet
 sta wTmpKind
 lda wEnX,u
 ldb wEnXL,u
 std <wEntOX
 lda wEnZ,u
 ldb wEnZL,u
 std <wEntOZ
 lda wEnY,u
 clrb
 std <wEntOY
 lda wEnRot,u                       ; A8 draws bones with R(yaw - en_rot)
 nega
 sta <wEntYaw
 ldb wEnType,u
 ldx #EnMetaEPtr
 abx
 abx
 ldx ,x
 lda wTmpKind                       ; logical frame: the state's clip start (+ pain / death variant) + frame
 cmpa #EN_DYING
 beq .death
 cmpa #EN_DEAD
 beq .death
 cmpa #EN_PAIN
 beq .pain
 ldb #EM_ATK_S
 cmpa #EN_ATTACK
 beq .clip
 ldb #EM_ALERT_S
 cmpa #EN_ALERT
 beq .clip
 ldb #EM_RUN_S
 cmpa #EN_APPROACH
 beq .clip
 ldb #EM_STAND_S
 bra .clip
.death
 ldb #EM_DEATH_S
 bra .var
.pain
 ldb #EM_PAIN_S
.var
 addb wEnPainI,u
.clip
 abx
 lda ,x
 adda wEnFrame,u
 ldb wEnType,u
 jsr EntSetEnemyMesh
 clr <wEntDrawn
 jsr DrawEntity
 jsr MuzzleCheck
.nextE
 inc <wObjI
 lda <wObjI
 cmpa wEnN
 lbne .enemy
 bsr DrawCrack
 bsr DrawProjectiles
 jsr DrawExplosion
 jsr DrawSplat
 jmp DrawMuzzle

; The bump mark: the crack mesh on the stored face point, current room only, from the outward side.
DrawCrack
 ldd wCrackMs
 beq .ret
 lda wCrackRoom
 cmpa <wRoom
 bne .ret
 ldx #wCrackX                       ; plane and eye on the face's axis
 lda <wCamX
 ldb wCrackFace
 cmpb #2
 bhs .ax
 leax 1,x
 lda <wCamZ
.ax
 lsrb
 bcs .minus
 cmpa ,x                            ; PZ / PX: hidden when eye < plane
 blo .ret
 bra .vis
.minus
 cmpa ,x                            ; MZ / MX: hidden when plane < eye
 bhi .ret
.vis
 lda wCrackX
 ldb wCrackXL
 std <wEntOX
 lda wCrackX+1
 ldb wCrackXL+1
 std <wEntOZ
 lda wCrackY
 clrb
 std <wEntOY
 ldb wCrackFace
 ldx #.yaw
 abx
 lda ,x
 sta <wEntYaw
 ldx ItemTab+2*ITEM_CRACK
 jsr EntSetMesh
 jmp DrawEntity
.ret
 rts
.yaw fcb 0,128,192,64               ; local +Z points out of the face (PZ, MZ, PX, MX)

; Every rocket and fireball in flight as a red circle of world radius RKT_R.
DrawProjectiles
 clr <wObjI
.p
 ldx <zObjI
 lda wPrOn,x
 beq .np
 jsr DrawCircle
.np
 inc <wObjI
 lda <wObjI
 cmpa #RKT_MAX
 bne .p
 rts

; A = FACE_*, wBoxX / Z / SX / SZ -> carry = the eye is on the outward side of its plane. Keeps B, U.
FaceFront
 pshs b
 ldx #wBoxX
 ldb <wCamX
 cmpa #FACE_PX
 bhs .h
 leax 2,x
 ldb <wCamZ
.h
 lsra
 bcs .minus
 lda ,x                             ; + face: eye >= min + size
 adda 3,x
 sta <wVal
 cmpb <wVal
 blo .no
.yes
 SEC
 puls b,pc
.minus
 cmpb ,x                            ; - face: eye <= min
 bls .yes
.no
 CLC
 puls b,pc

; wBox* = the crate -> wTmpFrame = visible face bits (0 -X, 1 +X, 2 -Y, 3 +Y, 4 -Z, 5 +Z).
CrateFaceBits
 clr wTmpFrame
 ldx #wBoxX
 lda #1
 ldb <wCamX
 bsr .axis
 lda #4
 ldb <wCamY
 bsr .axis
 lda #$10
 ldb <wCamZ
.axis
 subb ,x+
 blo .set                           ; eye < min: the - face
 cmpb 2,x
 blo .r                             ; inside
 lsla
.set
 ora wTmpFrame
 sta wTmpFrame
.r
 rts

; Keeps the edges of the crate mesh just set that touch a visible face, in wCullEdges. Z = none left.
CullCrateEdges
 ldu <wEntEP
 ldy #wCullEdges
 ldx #.faces
 clrb
.l
 lda ,x+
 anda wTmpFrame
 beq .skip
 lda ,u
 sta ,y+
 lda 1,u
 sta ,y+
 incb
.skip
 leau 2,u
 cmpx #.faces+12
 bne .l
 ldy #wCullEdges
 sty <wEntEP
 stb <wEntNE
 rts
.faces fcb $14,$06,$24,$05,$18,$0A,$28,$09,$11,$12,$22,$21

; A8 init_enemies, and the per-level state that starts with them. (wUhTag..wUhHi, wPrOn..: see vars.)
LoadEnemiesB
 ldx #.zero
.z
 ldu ,x++
 beq .arr
 clr ,u
 bra .z
.arr
 ldx #wUhTag
 ldb #12
 jsr Zero
 ldx #wBarrelPend
 ldb #8                             ; and wPrOn: no projectiles in flight
 jsr Zero
 ldb wMapHdr+H_NENEMIES
 stb wEnN
 beq .ret
 clra
 tfr d,u
.l
 leau -1,u
 tfr u,d
 MAPF F_EN_X
 sta wEnX,u
 MAPF F_EN_Y
 sta wEnY,u
 MAPF F_EN_Z
 sta wEnZ,u
 MAPF F_EN_ROOM
 sta wEnRoom,u
 MAPF F_EN_ROT
 anda #7
 sta wEnDir,u
 lda ,x
 lsla
 lsla
 lsla
 lsla
 lsla
 sta wEnRot,u                       ; rot * 32
 MAPF F_EN_TAG
 beq .idle
 lda #EN_GONE                       ; tagged: until a spawn trigger
 bra .st
.idle
 lda #EN_IDLE
.st
 sta wEnState,u
 clr wEnFrame,u
 clr wEnTimer,u
 clr wEnTimerH,u
 clr wEnStep,u
 clr wEnStepH,u
 clr wEnPainI,u
 clr wEnXL,u
 clr wEnZL,u
 clr wEnAtk,u
 MAPF F_EN_TYPE
 sta wEnType,u
 tfr a,b
 ldx #EnMetaEPtr
 abx
 abx
 ldx ,x
 lda EM_HP,x
 sta wEnHp,u
 cmpu #0
 bne .l
.ret
 rts
.zero
 fdb wAnimAcc,wAnimAcc+1,wDoomAnimPh,wGunshotWake,wSplatMs,wEmuzMs,wLnMode,wSplatFresh,wSgAbs
 fdb wFxMs,wFxMs+1,wFxNew,wBarrelCh,wBarrelCh+1,wTrigInside,wKeyUseWas,wCrackMs,wCrackMs+1,wCrackFlags
 fdb wTrigHurtMs,wTrigHurtMs+1,wUhHide,wNextLevelReq,0
 INCLUDE "enmetae.inc"

; A8 try_enemy_muzzle, after enemy wObjI is drawn (its projected vertices in wVerts): a possessed shooting,
; or an imp / baron throwing, on its fire frame starts the muzzle at the projected weapon vertex.
MuzzleCheck
 lda <wEntDrawn
 lbeq .ret                          ; culled: wVerts is stale
 ldu <zObjI
 lda wEnState,u
 cmpa #EN_ATTACK
 bne .ret
 ldb wEnType,u
 cmpb #ENT_PINKY
 beq .ret                           ; bite
 cmpb #ENT_POSS
 beq .ff
 lda wEnAtk,u
 beq .ret                           ; claw
.ff
 ldx #EnMetaEPtr
 abx
 abx
 ldx ,x
 lda EM_FIRE_FRAME,x
 bmi .ret
 cmpa wEnFrame,u
 bne .ret
 ldx #EnemyTab
 abx
 abx
 ldx ,x
 ldb 7,x                            ; weapon vertex
 ldy #wVerts
 leay b,y
 tstb
 bpl .pos
 leay 256,y
.pos
 lda VF,y
 beq .ret                           ; behind the camera
 ldd VSX,y                          ; the tip must be inside the viewport
 cmpd #VIEW_W
 bhs .ret
 ldd VSY,y
 cmpd #VIEW_H
 bhs .ret
 lda VZ,y
 bsr DepthLod
 stb wEmuzLod
 ldx #EmuzPtr
 abx
 abx
 ldx ,x                             ; bytes a row, rows, origin x, y
 ldd VSX,y                          ; left = tip - ox to the nearest 8-pixel column, in the viewport
 subb 2,x
 sbca #0
 addd #4
 bsr .clip0
 lsra
 rorb
 lsrb
 lsrb
 lda ,x
 lsra
 nega
 adda #VIEW_COLS
 sta <wVal
 cmpb <wVal
 blo .col
 tfr a,b
.col
 stb wEmuzCol
 ldb VSY+1,y
 clra
 subb 3,x
 sbca #0
 bsr .clip0
 lda #VIEW_H
 suba 1,x
 sta <wVal
 cmpb <wVal
 blo .row
 tfr a,b
.row
 stb wEmuzY
 ldb wEmuzMs                        ; SOUND_RLAUNC_E as the muzzle starts (not while it runs)
 lda #EMUZ_MS
 sta wEmuzMs
 tstb
 bne .ret
 lda #SND_RLAUNC_E
 jmp PlaySound
.clip0
 tsta
 bpl .ret
 clra
 clrb
.ret
 rts
; A = depth, whole units -> B = 0..2 (EMUZ_Z0 / EMUZ_Z1).
DepthLod
 clrb
 cmpa #EMUZ_Z0
 blo .r
 incb
 cmpa #EMUZ_Z1
 blo .r
 incb
.r
 rts

; While the muzzle timer runs: its image in yellow at the anchored column / row.
DrawMuzzle
 lda wEmuzMs
 beq .ret
 lda wEmuzCol
 sta wStampCol
 lda wEmuzY
 sta wStampY
 lda #2
 sta wStampPlane
 ldb wEmuzLod
 ldx #EmuzPtr
 abx
 abx
 ldu ,x
 jmp StampImage
.ret
 rts

; wTa = view X, wTb = view Y, wTc = depth (8.8) -> wTa = screen x + 0, wTb = screen y (words). Carry = in
; front by a cell.
FxProject
 lda <wTc
 deca
 cmpa #127
 bhs .r
 ldd <wTc
 jsr SetRecip
 ldd <wTa
 jsr ProjectMul
 addd #CX
 std <wTa
 ldd <wTb
 jsr ProjectMul
 NEGD
 addd #CY
 std <wTb
 SEC
.r
 rts

; Point U -> x, y, z (8.8 words): view space in wTa X, wTb Y, wTc Z.
FxView
 jsr CamTrig
 ldd ,u
 subd <wCamX
 std <wDx
 ldd 4,u
 subd <wCamZ
 std <wDz
 ldx #wSin                          ; Z = dx * sin + dz * cos
 ldd <wDx
 jsr SMul16
 std <wTc
 ldd <wDz
 jsr SMul16
 std <wTb
 ldx #wCos
 ldd <wDz
 jsr SMul16
 addd <wTc
 std <wTc
 ldd <wDx                           ; X = dx * cos - dz * sin
 jsr SMul16
 subd <wTb
 std <wTa
 ldd 2,u
 subd <wCamY
 std <wTb
 rts

; The hit point re-projected for this frame's camera, the splat image stamped at it plus the jitter: red for
; a hit, ink for a wall spark.
DrawSplat
 lda wSplatMs
 beq .ret
 ldu #wSplatOrg
 bsr FxView
 bsr FxProject
 bcc .ret
 ldb wSplatJx
 sex
 addd <wTa
 cmpd #VIEW_W
 bhs .ret
 subd #SPLAT_OX-4                   ; box anchor: nearest 8-pixel column, clamped
 bpl .x0
 ldd #0
.x0
 lsra
 rorb
 lsrb
 lsrb
 cmpb #VIEW_COLS-SPLAT_WB
 blo .x1
 ldb #VIEW_COLS-SPLAT_WB
.x1
 stb wStampCol
 ldb wSplatJy
 sex
 addd <wTb
 cmpd #VIEW_H
 bhs .ret
 subd #SPLAT_OY
 bpl .y0
 clrb
.y0
 cmpb #VIEW_H-SPLAT_H
 blo .y1
 ldb #VIEW_H-SPLAT_H
.y1
 stb wStampY
 clra
 ldb wSplatCol
 cmpb #COL_SPLAT_HIT
 bne .pl
 inca
.pl
 sta wStampPlane
 lda <wTc
 bsr DepthLod
 ldx #SplatPtr
 abx
 abx
 ldu ,x
 jmp StampImage
.ret
 rts

; ---- explosion particles: FX_N red pixels fly out of the blast origin: pixel = the origin's projection +
; projected offset (velocity * t8, t8 = elapsed >> 4) at the origin's depth. The velocities are picked at the
; first draw, from a random direction on a quarter sphere, flattened by how close and how far above the eye
; the blast is.
; A, B signed -> A = sign * ((|A| * |B|) >> 7).
Smul7E
 sta <hSign
 eorb <hSign                        ; (sign)
 pshs b
 eorb <hSign
 tsta
 bpl .a
 nega
.a
 tstb
 bpl .b
 negb
.b
 mul
 lslb
 rola
 tst ,s+
 bpl .r
 nega
.r
 rts

; zS0 = flattening, zS1 = sin, cos (theta), zS2 = sin, cos (phi), zS3 = e0x, e1xh.
FxPick
 ldu #wFxOrg
 bsr FxView
 clrb                               ; below the eye adds |y| / 2
 lda <wTb
 bpl .yp
 nega
 lsra
 tfr a,b
.yp
 lda <wTc                           ; the nearer the blast, the flatter
 bmi .bias
 cmpa #32
 blo .z
 lda #32
.z
 nega
 adda #32
 pshs a
 addb ,s+
.bias
 cmpb #65
 blo .e1
 ldb #64
.e1
 stb <zS0
 ldu #0
.p
 jsr Rnd
 anda #$3F                          ; polar angle 0 .. 63
 ldx #zS1
 bsr .trig
 jsr Rnd
 ldx #zS2
 bsr .trig
 lda <zS1
 ldb <zS2+1
 bsr Smul7E
 sta <zS3                           ; e0x = sin(theta) * cos(phi)
 lda <zS1
 ldb <zS2
 bsr Smul7E                         ; e0z = sin(theta) * sin(phi)
 bpl .za
 nega
.za
 clrb
 tst <zS0
 beq .nob
 ldb <zS0
 bsr Smul7E                         ; rot2 = |e0z| * e1x
 tfr a,b
.nob
 lda <zS1+1                         ; e1xh = cos(theta) - rot2
 pshs b
 suba ,s+
 ldb #FX_VEL_SPEED
 bsr Smul7E
 sta wFxVy,u
 lda <zS3
 ldb #FX_VEL_SPEED
 bsr Smul7E
 sta wFxVx,u
 leau 1,u
 cmpu #FX_N
 bne .p
 rts
.trig                               ; X -> sin, cos of A
 tfr a,b
 ldy #SinTab
 clra
 lda d,y
 sta ,x
 clra
 addb #64
 lda d,y
 sta 1,x
 rts

DrawExplosion
 ldd wFxMs
 lbeq .ret
 lda wFxNew
 beq .have
 clr wFxNew
 bsr FxPick
.have
 ldu #wFxOrg
 jsr FxView
 jsr FxProject
 bcc .ret
 ldd #EXPLODE_MS                    ; t8 = (EXPLODE_MS - time left) >> 4
 subd wFxMs
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 stb <zS0
 ldu #0
.dp
 lda wFxVx,u
 bsr .vel
 addd <wTa
 cmpd #VIEW_W
 bhs .next
 lsra
 rorb
 stb <zS0+1
 lda wFxVy,u
 bsr .vel
 NEGD
 addd <wTb
 cmpd #VIEW_H
 bhs .next
 lda <zS0+1
 jsr PlotInk
.next
 leau 1,u
 cmpu #FX_N
 bne .dp
.ret
 rts
.vel                                ; A = velocity -> D = projected (v * t8)
 sta <wVal
 bpl .p
 nega
.p
 ldb <zS0
 mul
 tst <wVal
 bpl .q
 NEGD
.q
 jmp ProjectMul

; ---- projectile circle: slot wObjI of wPr* as a red circle of world radius RKT_R. A far one stays a 1 px
; ring.
DrawCircle
 ldu <zObjI
 lda wPrX,u
 ldb wPrXL,u
 std wOrgX
 lda wPrY,u
 ldb wPrYL,u
 std wOrgY
 lda wPrZ,u
 ldb wPrZL,u
 std wOrgZ
 ldu #wOrgX
 jsr FxView
 jsr FxProject
 bcc .ret
 ldd #RKT_R
 jsr ProjectMul
 tstb
 bne .r
 incb
.r
 stb wCirR
 clra                               ; bounding box: no part of the circle in the view: skip
 addd <wTa
 cmpd #VIEW_W+32
 bhs .ret                           ; cx + R < 0 or far right
 ldb wCirR
 clra
 NEGD
 addd <wTa
 bmi .xok
 cmpd #VIEW_W
 bhs .ret
.xok
 ldb wCirR
 clra
 addd <wTb
 tsta
 bne .ret
 ldb wCirR
 clra
 NEGD
 addd <wTb
 bmi .yok
 cmpd #VIEW_H
 bhs .ret
.yok
 ldb wCirR                          ; midpoint circle: x = R, y = 0, d = 1 - R
 clra
 std <zS0
 clr <zS1
 clr <zS1+1
 NEGD
 addd #1
 std wCirD
.loop
 bsr CirPlot8
 inc <zS1+1                         ; y++
 ldd <zS1
 tst wCirD
 bmi .in
 dec <zS0+1                         ; d >= 0: x--, d += 2 (y - x) + 1
 subd <zS0
.in                                 ; d < 0: d += 2 y + 1
 lslb
 rola
 addd #1
 addd wCirD
 std wCirD
 lda <zS0+1
 cmpa <zS1+1
 bhs .loop                          ; while x >= y
.ret
 rts

; The 8 mirrors of (zS0, zS1) about the centre (wTa, wTb).
CirPlot8
 ldx <zS0
 ldy <zS1
 bsr .four
 ldx <zS1
 ldy <zS0
.four
 stx <zS2
 sty <zS3
 ldd <wTb
 addd <zS3
 cmpd #VIEW_H
 bhs .lower
 bsr .two
.lower
 ldd <wTb
 subd <zS3
 cmpd #VIEW_H
 bhs .r
.two                                ; B = y
 stb <wVal
 ldd <wTa
 addd <zS2
 cmpd #VIEW_W
 bhs .left
 lsra
 rorb
 tfr b,a
 ldb <wVal
 jsr PlotInk
.left
 ldd <wTa
 subd <zS2
 cmpd #VIEW_W
 bhs .r
 lsra
 rorb
 tfr b,a
 ldb <wVal
 jmp PlotInk
.r
 rts
