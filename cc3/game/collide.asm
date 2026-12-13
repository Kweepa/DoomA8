; Player collision, floor following and gravity against the room cache (gbc/collide.asm; spec
; tools/gbc_world.py). The cell under test is wColX / wColZ. Results in carry.
 SECTION "collide", res
PLAYER_R equ 1
FALL_ACCEL equ $10
FALL_TICK_MS equ 32

; A = feet.
FEET macro
 lda <wCamY
 suba #EYE_HEIGHT
 endm

; [feet, feet + PLAYER_H) against [wBoxY, wBoxY + wBoxSY). Clobbers D. Keeps X, Y, U.
PlayerOverlapsY
 FEET
 tfr a,b
 subb <wBoxY
 blo .below
 cmpb <wBoxSY                       ; feet - y < sy: overlap (carry)
 rts
.below
 adda #PLAYER_H                     ; head > y?
 pshs a
 lda <wBoxY
 cmpa ,s+                           ; carry = y < head
 rts

; wColX / wColZ in (wBoxX, wBoxZ, wBoxSX, wBoxSZ): exclusive max, Floor: inclusive. Clobbers A.
PointInBoxXZ
 lda <wColX
 suba <wBoxX
 blo .no
 cmpa <wBoxSX
 bhs .no
 lda <wColZ
 suba <wBoxZ
 blo .no
 cmpa <wBoxSZ
 rts                                ; carry = inside
.no
 CLC
 rts
; The same for entry \1..\4 (x, z, sx, sz arrays) indexed by U; leaves to \5 when outside. Exclusive.
INBOX macro
 lda <wColX
 suba \1,u
 blo \5
 cmpa \3,u
 bhs \5
 lda <wColZ
 suba \2,u
 blo \5
 cmpa \4,u
 bhs \5
 endm
INFLOOR macro
 lda <wColX
 suba \1,u
 blo \5
 cmpa \3,u
 bhi \5
 lda <wColZ
 suba \2,u
 blo \5
 cmpa \4,u
 bhi \5
 endm

; Carry = (wColX, wColZ) is inside a collider of the room, inset by PLAYER_R except on faces shared with
; a sibling that the player also overlaps in Y. Clobbers D, X, U, wJmask, wJk, wVal, wBoxY, wBoxSY.
InRoomInset
 ldu #2                             ; wJmask bit k = the player overlaps collider k in Y
.ov
 lda wRcY,u
 ldb wRcSY,u
 sta <wBoxY
 stb <wBoxSY
 bsr PlayerOverlapsY
 rol <wJmask
 leau -1,u
 cmpu #-1
 bne .ov
 lda #1
 sta <wJk                           ; this collider's bit
 ldx #wRcJ
 ldu #0
.k
 lda wRcSX,u
 beq .next
 lda <wJk
 bita <wJmask
 beq .next
 lda <wColX                         ; x min
 ldb ,x
 andb <wJmask
 bne .x0
 suba #PLAYER_R
 blo .next
.x0
 cmpa wRcX,u
 blo .next
 lda wRcX,u                         ; x max
 adda wRcSX,u
 ldb 1,x
 andb <wJmask
 bne .x1
 suba #PLAYER_R
.x1
 cmpa <wColX
 bls .next
 lda <wColZ                         ; z min
 ldb 2,x
 andb <wJmask
 bne .z0
 suba #PLAYER_R
 blo .next
.z0
 cmpa wRcZ,u
 blo .next
 lda wRcZ,u                         ; z max
 adda wRcSZ,u
 ldb 3,x
 andb <wJmask
 bne .z1
 suba #PLAYER_R
.z1
 cmpa <wColZ
 bls .next
 SEC
 rts
.next
 leau 1,u
 leax 4,x
 asl <wJk
 lda <wJk
 cmpa #8
 bne .k
 CLC
 rts

; Carry = a collider of the room contains the cell (exclusive max); wFloorTmp = the lowest rc_y.
; Clobbers A, U.
PeekRcFloor
 clr <wFound
 ldu #2
.l
 lda wRcSX,u
 beq .next
 INBOX wRcX,wRcZ,wRcSX,wRcSZ,.next
 lda wRcY,u
 tst <wFound
 beq .set
 cmpa <wFloorTmp
 bhs .next
.set
 sta <wFloorTmp
 inc <wFound
.next
 leau -1,u
 cmpu #-1
 bne .l
 lda #0
 cmpa <wFound                       ; carry = found
 rts

; Carry = the destination floor is at most STEP_UP above the feet, or there is none.
StepUpOk
 bsr PeekRcFloor
 bcc .yes
 FEET
 suba <wFloorTmp
 bhs .yes                           ; destination level or lower
 nega
 cmpa #STEP_UP+1
 rts
.yes
 SEC
 rts

; Carry = a crate (wBox* then) or a solid platform higher than STEP_UP blocks the cell.
CratesBlock
 ldb wCrN
 beq .no
 stb <wVal
 ldu #0
.l
 lda wCrY,u
 sta <wBoxY
 ldb wCrSY,u
 stb <wBoxSY
 bsr PlayerOverlapsY
 bcc .next
 FEET
 pshs a
 lda <wBoxY
 adda <wBoxSY
 suba ,s+                           ; rise
 cmpa #STEP_UP+1
 blo .next
 INBOX wCrX,wCrZ,wCrSX,wCrSZ,.next
 lda wCrX,u
 sta <wBoxX
 lda wCrZ,u
 sta <wBoxZ
 lda wCrSX,u
 sta <wBoxSX
 lda wCrSZ,u
 sta <wBoxSZ
 SEC
 rts
.next
 leau 1,u
 dec <wVal
 bne .l
.no
 CLC
 rts
PlatsBlock
 ldb wPlN
 beq .no
 stb <wVal
 ldu #0
.l
 lda wPlY,u
 sta <wBoxY
 clr <wBoxSY
 jsr PlayerOverlapsY
 bcc .next
 FEET
 pshs a
 lda <wBoxY
 suba ,s+                           ; rise
 cmpa #STEP_UP+1
 blo .next
 INBOX wPlX,wPlZ,wPlSX,wPlSZ,.next
 SEC
 rts
.next
 leau 1,u
 dec <wVal
 bne .l
.no
 CLC
.r
 rts

; Carry = blocked by a crate, a solid platform or a locked door.
SolidAt
 bsr CratesBlock
 bcs .r
 bsr PlatsBlock
 bcs .r
 jmp DoorBlocks
.r
 rts

; Carry = the player may stand at (wColX, wColZ).
PosOk
 jsr InRoomInset
 bcc .r
 FARC EnemiesBlockPlayer,BANK_AI    ; carry = free
 bcc .r
 bsr SolidAt
 bcs .no
 jmp StepUpOk
.no
 CLC
.r
 rts

; Slide on X then Z by the wish. No movement while falling.
ApplyWish
 clr wDoorBlk
 lda wFalling
 bne .ret
 lda <wCamX
 sta wPreX
 lda <wCamZ
 sta wPreZ
 sta <wColZ
 ldd wWishX
 beq .z
 ldx <wCamX
 stx wSaveX
 addd <wCamX
 std <wCamX
 sta <wColX
 bsr PosOk
 bcs .z
 clra
 bsr NoteBump
 ldd wSaveX
 std <wCamX
 lda #1
 sta wDoorBlk
.z
 lda <wCamX
 sta wPreX
 sta <wColX
 ldd wWishZ
 beq .ret
 ldx <wCamZ
 stx wSaveX
 addd <wCamZ
 std <wCamZ
 sta <wColZ
 bsr PosOk
 bcs .ret
 lda #1
 bsr NoteBump
 ldd wSaveX
 std <wCamZ
 lda wDoorBlk
 ora #2
 sta wDoorBlk
.ret
 rts

; A = axis (0 X, 1 Z) of the move PosOk just rejected; wSaveX the legal coordinate of that axis. Arms the
; crack mark on a wall (outside every collider) or a crate (A8 note_bump).
NoteBump
 sta wCrackAx
 ldd wCrackMs
 bne .ret
 lda wCrackFlags
 bita #CRACK_HOLD
 bne .ret
 clr wCrackCrate
 jsr InRoomInset
 bcc .pose                          ; wall
 FARC EnemiesBlockPlayer,BANK_AI
 bcc .ret                           ; an enemy blocks: no mark
 jsr CratesBlock
 bcc .ret
 inc wCrackCrate                    ; wBox* = the crate
.pose
 ldd <wCamX                         ; the legal pose on both axes
 sta wCrackX
 stb wCrackXL
 ldd <wCamZ
 sta wCrackX+1
 stb wCrackXL+1
 ldb wCrackAx
 clra
 tfr d,u                            ; U = axis
 ldd wSaveX
 sta wCrackX,u
 stb wCrackXL,u
 ldb wCrackAx                       ; FACE_*: ((axis eor 1) << 1) | positive wish
 ldx #wWishX
 abx
 abx
 eorb #1
 lslb
 lda ,x
 bmi .face
 orb #1
.face
 stb wCrackFace
 lda wCrackCrate
 bne .box
 lda wCrackX,u                      ; wall: PLAYER_R past the legal coordinate, saturating
 lsrb
 bcc .sub
 adda #PLAYER_R
 bcc .st
 lda #$FF
 bra .sat
.sub
 suba #PLAYER_R
 bcc .st
 clra
.sat
 clr wCrackXL,u
.st
 sta wCrackX,u
 bra .feet
.box                                ; crate: the face the player ran into, fraction 0
 clr wCrackXL,u
 pshs b
 ldb wCrackAx
 ldx #wBoxX
 abx
 abx                                ; wBoxX / wBoxZ, the sizes three on
 puls b
 lda ,x
 lsrb
 bcs .st                            ; positive wish: the crate's min face
 adda 3,x
 bra .st
.feet
 FEET
 sta wCrackY
 lda wCrackCrate
 beq .arm
 lda <wBoxY                         ; a crate bottom above the feet lifts the mark
 cmpa wCrackY
 bls .arm
 sta wCrackY
.arm
 lda <wRoom
 sta wCrackRoom
 ldd #CRACK_MS
 std wCrackMs
 lda wCrackFlags
 ora #CRACK_BORN
 sta wCrackFlags
.ret
 rts

; Contact ended (released, or the door wish consumed the bump).
CrackClearHold
 lda wCrackFlags
 anda #$FF-CRACK_HOLD
 sta wCrackFlags
 rts
; Once per frame after the switch check.
CrackClearBorn
 lda wCrackFlags
 anda #$FF-CRACK_BORN
 sta wCrackFlags
 rts
; A switch / door transit used this bump: drop a same-frame mark and hold the contact.
CrackSuppressBorn
 lda wCrackFlags
 bita #CRACK_BORN
 beq .r
 ora #CRACK_HOLD
 sta wCrackFlags
 clr wCrackMs
 clr wCrackMs+1
.r
 rts
; wCrackMs down by the frame's ms; underflow clears the mark.
CrackTick
 ldx #wCrackMs
; X -> word: subtract wDtMs, stop at 0. Carry = it just ran out. Keeps X.
TickDown
 ldd ,x
 beq .z
 subb <wDtMs
 sbca #0
 bcs .out
 std ,x
 rts
.out
 clr ,x
 clr 1,x
 SEC
 rts
.z
 CLC
 rts

; ---- floor -----------------------------------------------------------------------------------------
; U = slope. wSlYv = surface height, wFrac its fraction. Keeps U.
SlopeHeight
 lda wSlAxis,u
 bne .z
 ldd <wCamX
 suba wSlX,u
 ldx #wSlSX
 bra .have
.z
 ldd <wCamZ
 suba wSlZ,u
 ldx #wSlSZ
.have
 exg d,u
 abx
 exg d,u
 pshs a
 lda ,x
 sta <wRun
 sta <hT3
 puls a
 tst wSlDir,u
 bne .nodir
 std <zMv                           ; run * 256 - pos
 lda <wRun
 clrb
 subd <zMv
.nodir
 std <zMv
 tst <wRun
 beq .flat
 lda wSlSY,u                        ; sy * pos / run
 mul
 std <hT1
 lda <zMv
 ldb wSlSY,u
 mul
 addb <hT1
 adca #0
 std <hT0
 jsr Div24x8
 stb <wFrac
 adda wSlY,u
 sta <wSlYv
 rts
.flat
 clr <wFrac
 lda wSlY,u
 sta <wSlYv
 rts

; Floor under the camera -> wFloorY / wFloorYL, wFloorSlope, wOnElev.
UpdateFloor
 lda wOnElev
 sta wPrevElev
 lda #$FF
 sta wOnElev
 clr wFloorYL
 clr wFloorSlope
 lda <wCamX
 sta <wColX
 lda <wCamZ
 sta <wColZ
 jsr PeekRcFloor
 bcc .noRc
 lda <wFloorTmp
 sta wFloorY
.noRc
 ldb wCrN
 beq .plats
 stb <wVal
 ldu #0
.cr
 INFLOOR wCrX,wCrZ,wCrSX,wCrSZ,.crn
 lda wCrY,u
 adda wCrSY,u
 bsr Adopt
.crn
 leau 1,u
 dec <wVal
 bne .cr
.plats
 ldb wPlN
 beq .slopes
 stb <wVal
 ldu #0
.pl
 INFLOOR wPlX,wPlZ,wPlSX,wPlSZ,.pln
 lda wPlY,u
 bsr Adopt
.pln
 leau 1,u
 dec <wVal
 bne .pl
.slopes
 FARC ElevFloorB,BANK_LOGIC
 ldb wSlN
 beq .ret
 stb <wVal
 ldu #0
.sl
 INFLOOR wSlX,wSlZ,wSlSX,wSlSZ,.sln
 bsr SlopeHeight
 lda <wSlYv
 cmpa wFloorY
 blo .sln
 FEET
 pshs a
 lda <wSlYv
 suba ,s+                           ; surface - feet
 bls .adopt
 cmpa #STEP_UP+1
 bhs .sln
.adopt
 tfr a,b
 lda <wSlYv
 sta wFloorY
 lda <wFrac
 sta wFloorYL
 clr wFloorSlope
 negb                               ; gap under the feet
 bmi .sln                           ; step-up: not a ramp ride
 cmpb #FALL_LEDGE+1
 bhs .sln
 inc wFloorSlope
.sln
 leau 1,u
 dec <wVal
 bne .sl
.ret
 rts

; A = a surface under the camera: the new floor if above the current one and feet >= it or rise <= STEP_UP.
Adopt
 cmpa wFloorY
 bls .r
 sta <wTmpY
 FEET
 suba <wTmpY
 bhs .yes
 nega
 cmpa #STEP_UP+1
 bhs .r
.yes
 lda <wTmpY
 sta wFloorY
.r
 rts

SyncEye
 lda wFloorY
 adda #EYE_HEIGHT
 ldb wFloorYL
 std <wCamY
 rts

; The landed eye is in the room box but outside the PLAYER_R inset: step to the first neighbouring cell
; (cardinals, then diagonals) that is walkable at floor_y.
LedgeUnstick
 lda <wCamY
 sta wLedgeSaveY
 lda wFloorY
 adda #EYE_HEIGHT
 sta <wCamY
 lda <wCamX
 sta <wColX
 lda <wCamZ
 sta <wColZ
 jsr InRoomInset
 bcs .out
 clr wLedgeI
.n
 ldb wLedgeI
 ldx #LedgeD
 abx
 abx
 lda <wCamX
 adda ,x
 ldb ,x
 bsr .wrap
 bcs .skip
 sta <wColX
 lda <wCamZ
 adda 1,x
 ldb 1,x
 bsr .wrap
 bcs .skip
 sta <wColZ
 jsr InRoomInset
 bcc .skip
 jsr StepUpOk
 bcc .skip
 jsr SolidAt
 bcc .take
.skip
 inc wLedgeI
 lda wLedgeI
 cmpa #8
 bne .n
.out
 lda wLedgeSaveY
 sta <wCamY
 rts
.take
 lda <wColX
 cmpa <wCamX
 beq .tz
 sta <wCamX
 ldb #0
 bhs .fx
 ldb #$FF                           ; moved down: park on the near edge
.fx
 stb <wCamX+1
.tz
 lda <wColZ
 cmpa <wCamZ
 beq .out
 sta <wCamZ
 ldb #0
 bhs .fz
 ldb #$FF
.fz
 stb <wCamZ+1
 bra .out
; A = coordinate + delta (sum in hand), B = delta: carry = it wrapped. Keeps A.
.wrap
 tstb
 beq .ok
 bmi .down
 cmpa #0                            ; + 1 wrapped to 0?
 beq .bad
 bra .ok
.down
 cmpa #$FF
 beq .bad
.ok
 CLC
 rts
.bad
 SEC
 rts
LedgeD
 fcb $FF,0,1,0,0,$FF,0,1,$FF,$FF,1,$FF,$FF,1,1,1

; Snap to the floor, step up, or fall (FALL_ACCEL every FALL_TICK_MS).
UpdateFall
 lda <wMoveDt
 ldb #17
 mul
 stb <wDtMs
 lda wFalling
 bne .air
 lda wFloorSlope
 bne .sync
 FEET
 suba wFloorY
 beq .sync
 blo .up
 cmpa #FALL_LEDGE+1
 blo .sync
 bsr LedgeUnstick
 lda #1
 sta wFalling
 clr wFallVL
 clr wFallVH
 clr wFallAcc
 lda <wCamY
 sta wFallY0
 bra .air
.up
 ldb wOnElev
 incb
 bne .sync                          ; riding an elevator: always snap
 nega                               ; rise
 cmpa #STEP_UP+1
 bhs .ret
 cmpa #STEP_UP                      ; a rise of exactly STEP_UP plays SOUND_OOF
 bne .sync
 lda #SND_OOF
 jsr PlaySound
.sync
 jsr LedgeUnstick
 jmp SyncEye
.air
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
 NEGD
 addd <wCamY
 std <wCamY
 suba #EYE_HEIGHT
 cmpa wFloorY
 bls .land
 bra .tick
.done
 lda wAcc
 sta wFallAcc
 FEET
 cmpa wFloorY
 bhi .ret
.land
 jsr SyncEye
 clr wFalling
 clr wFallVL
 clr wFallVH
 clr wFallAcc
 lda wFallY0                        ; A8: an eye drop over FALL_SAFE hurts
 suba <wCamY
 cmpa #FALL_SAFE+1
 blo .ret
 lda #FALL_DAMAGE
 jmp PlayerDamage
.ret
 rts
