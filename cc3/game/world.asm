; World: level loading, room meshes, player movement (gbc/world.asm).
 SECTION "world", res

; X = src, U = dst, B = count (1..255).
CopyN
 lda ,x+
 sta ,u+
 decb
 bne CopyN
 rts

; X = mesh record in the level blocks.
LoadMesh
 ldd ,x++
 std wSceneNUX
 ldd ,x++
 std wSceneNC
 lda ,x+
 sta wSceneNE
 stx wScenePtr
 rts

; A = room: the current room's mesh and collision cache.
EnterRoom
 clr wTrigInside                    ; bits are room-local
 sta <wRoom
 ldx L_ROOMS
 ldb <wRoom
 abx
 abx
 ldx ,x
 bsr LoadMesh
 ldb <wRoom
; B = room: the cooker's 159-byte collision record -> wRoomCache.
LoadRoomCache
 ldx L_COLL
 abx
 abx
 ldx ,x
 ldu #wRoomCache
 ldb #wRoomCacheEnd-wRoomCache
 bra CopyN

; The level's blocks start with these words (tools/cc3_gamedata.py).
L_PAYLOAD equ W1
L_LEN   equ W1+2
L_FOFF  equ W1+4
L_ROOMS equ W1+6
L_COLL  equ W1+8
L_OBJ   equ W1+10

; A = level index: its blocks (from the disk unless they are there), the map payload, the player at the
; spawn, enemies, first room.
LoadLevel
 pshs a
 jsr SndStopEnemy
 puls a
 sta wLevel
 jsr LevelLoad
 ldx L_PAYLOAD
 ldu #wMapHdr
 ldb #23
 bsr CopyN
 ldx L_PAYLOAD
 ldu #wMap
 ldy L_LEN
.copy
 lda ,x+
 sta ,u+
 leay -1,y
 bne .copy
 ldx L_FOFF                         ; field pointers = wMap + offset
 ldu #wFieldPtr
 ldb #NUM_FIELDS
 stb <wVal
.bind
 ldd ,x++
 addd #wMap
 std ,u++
 dec <wVal
 bne .bind
; spawn: eye at (spawn_x + 1, spawn_y + EYE, spawn_z + 1), yaw = rot * 32
 clrb
 lda wMapHdr+H_SPAWN_X
 inca
 std <wCamX
 lda wMapHdr+H_SPAWN_Z
 inca
 std <wCamZ
 lda wMapHdr+H_SPAWN_Y
 sta wFloorY
 adda #EYE_HEIGHT
 std <wCamY
 lda wMapHdr+H_SPAWN_ROT
 ldb #32
 mul
 stb <wYaw
 clr wFloorYL
 clr wFloorSlope
 clr wFalling
 clr wFallVL
 clr wFallVH
 clr wFallAcc
 ldx #wThTaken
 ldb #32
 bsr Zero
 ldx #wKills                        ; level statistics: wKills .. wStSecrets are contiguous
 ldb #7
 bsr Zero
 jsr LoadEnemies
 lda wMapHdr+H_SPAWN_ROOM
 bra EnterRoom

; B bytes of 0 at X.
Zero
 clr ,x+
 decb
 bne Zero
 rts

; A = field id, B = index -> A = payload byte. Keeps B, Y, U. (MAPF is the fast form.)
MapGet
 pshs b
 tfr a,b
 ldx #wFieldPtr
 abx
 abx
 ldx ,x
 puls b
 abx
 lda ,x
 rts

; Carry set if 0 <= coordinate - position < size. B = room.
INAX macro
 lda \1
 ldx wFieldPtr+2*\2
 abx
 suba ,x
 ldx wFieldPtr+2*(\2+3)
 abx
 cmpa ,x
 bhs \3
 endm
; Switch to the room whose box holds the camera; keeps the current one when the camera is in none.
FindRoom
 clrb
.r
 INAX <wCamX,F_ROOM_X,.next
 INAX <wCamZ,F_ROOM_Z,.next
 INAX <wCamY,F_ROOM_Y,.next
 cmpb <wRoom
 beq .ret
 tfr b,a
 bra EnterRoom
.next
 incb
 cmpb wMapHdr+H_NROOMS
 bne .r
.ret
 rts

; Frame time, then input, movement, floor, gravity.
UpdateMove
 lda <hFrame
 tfr a,b
 suba <hLastFrame
 stb <hLastFrame
 sta wRawDt
 cmpa #13
 blo .ok
 lda #12
.ok
 tsta
 bne .nz
 inca
.nz
 sta <wMoveDt
 ldb #17                            ; A8 dt_ms (60 Hz ticks * 17)
 mul
 stb <wDtMs
 lda #16                            ; A8 item_spin += dt_ms << 4 (8.8)
 mul
 addd wItemSpin
 std wItemSpin
 lda wHP
 lbeq DeathCamStep                  ; dead: no input, the eye drops
 jsr ReadJoy
; hold times and wMoveDt set: turn / wish -> collide -> floor -> gravity
ApplyMove
 bsr ApplyInput
 jsr ApplyWish
 jsr TryDoorWish
 bcc .walk
 jsr CrackSuppressBorn              ; transit ate the bump: drop a mark born this frame
 jsr CrackClearHold
 bra .moved
.walk
 lda wDoorBlk
 bne .moved
 jsr CrackClearHold                 ; contact ended
.moved
 jsr ElevPre
 jsr UpdateFloor
 jmp UpdateFall

; wHold*: turn, then the movement wish from the time each direction was held. No collision.
ApplyInput
 ldd #0
 std wWishX
 std wWishZ
 lda wHoldTR                        ; turn: net ticks * 67 / 256
 suba wHoldTL
 bmi .neg
 ldb #67
 mul
 bra .turn
.neg
 nega
 ldb #67
 mul
 NEGD
.turn
 addb wTurnFrac
 stb wTurnFrac
 adca <wYaw
 sta <wYaw
 jsr CamTrig
 lda wHoldF                         ; forward = (sin, cos)
 beq .notF
 bsr HoldDist
 std <wTb
 ldx #wSin
 bsr MoveAlong
.notF
 lda wHoldB
 beq .notB
 bsr HoldDist
 NEGD
 std <wTa
 std <wTb
 ldx #wSin
 bsr MoveAlong
.notB
 lda wHoldSR                        ; strafe right = (cos, -sin)
 beq .notSR
 bsr HoldDist
 NEGD
 std <wTb
 ldx #wCos
 bsr MoveAlong
.notSR
 lda wHoldSL                        ; strafe left = (-cos, sin)
 beq .ret
 bsr HoldDist
 std <wTb
 NEGD
 std <wTa
 ldx #wCos
 bra MoveAlong
.ret
 rts

; wWishX += wTa * [X], wWishZ += wTb * the other of sin / cos.
MoveAlong
 ldd <wTa
 jsr SMul16
 addd wWishX
 std wWishX
 cmpx #wSin
 beq .c
 ldx #wSin-2
.c
 leax 2,x
 ldd <wTb
 jsr SMul16
 addd wWishZ
 std wWishZ
 rts

; A = ticks held -> D = wTa = A * 8.25 (8.8 world units).
HoldDist
 tfr a,b
 lsrb
 lsrb
 stb <wTa
 ldb #8
 mul
 addb <wTa
 adca #0
 std <wTa
 rts

; A = first of six map fields (x, y, z, sx, sy, sz), B = index -> wBoxX .. wBoxSZ. Keeps B, U.
LoadBox6
 pshs b
 tfr a,b
 ldx #wFieldPtr
 abx
 abx
 puls b
 ldy ,x++
 lda b,y
 sta <wBoxX
 ldy ,x++
 lda b,y
 sta <wBoxY
 ldy ,x++
 lda b,y
 sta <wBoxZ
 ldy ,x++
 lda b,y
 sta <wBoxSX
 ldy ,x++
 lda b,y
 sta <wBoxSY
 ldy ,x
 lda b,y
 sta <wBoxSZ
 rts
