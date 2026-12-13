; Level mechanics: switches, triggers, remote doors, elevators, level time (gbc/level.asm). Logic bank.
 SECTION "level", logic

; Before UpdateFloor, so the eye and the car it draws agree: bumped switches, then the cars move.
ElevPreB
 bsr TryProximity
 jmp ElevTick

LevelUpdateB
 bsr LevelTimeTick
 jsr CrackClearBorn
 jsr UpdateTriggers
 jmp DoorUnhideTick

; wStMs += dt; every 1000 ms one second (wStSec, at most 5999).
LevelTimeTick
 ldd wStMs
 addb <wDtMs
 adca #0
 cmpd #1000
 blo .keep
 subd #1000
 ldx wStSec
 cmpx #5999
 bhs .keep
 leax 1,x
 stx wStSec
.keep
 std wStMs
 rts

; ---- doors by tag ----
; A = tag: every remote door with that tag loses its lock and its hidden bit. Carry = at least one.
DoorUnlockTag
 sta wLvTag
 clr wLvCnt
 ldb wMapHdr+H_NDOORS
 beq .done
.l
 decb
 MAPF F_DOOR_TAG
 cmpa wLvTag
 bne .n
 MAPF F_DOOR_KEY
 cmpa #DOOR_KEY_REMOTE
 bne .n
 clr ,x
 MAPF F_DOOR_TYPE
 anda #$FF-DOOR_HIDDEN
 sta ,x
 inc wLvCnt
.n
 tstb
 bne .l
.done
 clra
 cmpa wLvCnt
 rts

; A = tag, wUhHide: set (1) or clear (0) DOOR_HIDDEN on every door of that tag; one open / close sound if a
; bit flipped.
DoorHideTag
 sta wLvTag
 clr wDhChg
 ldb wMapHdr+H_NDOORS
 beq .ret
.l
 decb
 MAPF F_DOOR_TAG
 cmpa wLvTag
 bne .n
 MAPF F_DOOR_TYPE
 anda #$FF-DOOR_HIDDEN
 tst wUhHide
 beq .st
 ora #DOOR_HIDDEN
.st
 cmpa ,x
 beq .n
 sta ,x
 inc wDhChg
.n
 tstb
 bne .l
 lda wDhChg
 beq .ret
 lda #SND_DOROPN
 tst wUhHide
 beq .snd
 lda #SND_DORCLS
.snd
 jmp PlaySound
.ret
 rts

; A = tag: show those doors for DOOR_UNHIDE_MS (entering again restarts the timer).
DoorUnhideTag
 sta wLvTag
 ldu #wUhTag
 ldb #UNHIDE_MAX
.find
 lda ,u+
 cmpa wLvTag
 beq .arm
 decb
 bne .find
 ldu #wUhTag
 ldb #UNHIDE_MAX
.free
 lda ,u+
 beq .take
 decb
 bne .free
 rts                                ; no free slot: leave them hidden
.take
 lda wLvTag
 sta -1,u
.arm
 lda #DOOR_UNHIDE_MS&255
 sta wUhLo-wUhTag-1,u
 lda #DOOR_UNHIDE_MS/256
 sta wUhHi-wUhTag-1,u
 clr wUhHide
 lda wLvTag
 bra DoorHideTag

; One frame off each live unhide timer; expired ones hide their doors again.
DoorUnhideTick
 ldu #wUhTag
.l
 lda ,u
 beq .n
 lda wUhHi-wUhTag,u
 ldb wUhLo-wUhTag,u
 subb <wDtMs
 sbca #0
 sta wUhHi-wUhTag,u
 stb wUhLo-wUhTag,u
 bcc .n
 lda ,u
 clr ,u
 ldb #1
 stb wUhHide
 pshs u
 bsr DoorHideTag
 puls u
.n
 leau 1,u
 cmpu #wUhTag+UNHIDE_MAX
 bne .l
 rts

; ---- triggers ----
; A = enable tag (1..15): clear the gate bits of every trigger waiting on it.
TrigArmTag
 ldb #16
 mul
 stb wLvTag
 ldb wMapHdr+H_NTRIGS
 beq .ret
.l
 decb
 MAPF F_TR_PURPOSE
 anda #$F0
 cmpa wLvTag
 bne .n
 lda ,x
 anda #TRIG_PURPOSE_MASK
 sta ,x
.n
 tstb
 bne .l
.ret
 rts

; Every trigger of the player's room: entering fires once a visit, hurt triggers tick while inside.
; wTrigInside bit = the room-local trigger index.
UpdateTriggers
 clr wTrigSeen
 ldb <wRoom
 MAPF F_ROOM_TRIG_O
 sta wLvI
 lda 1,x
 sta wLvEnd
 lda #1
 sta wLvMask
 lda <wCamX
 sta <wColX
 lda <wCamZ
 sta <wColZ
.ut
 ldb wLvI
 cmpb wLvEnd
 bhs .ret
 MAPF F_TR_PURPOSE
 sta wLvPur
 bita #TRIG_GATED_MASK
 bne .out                           ; gated: no fire
 lda #F_TR_X
 jsr LoadBox6
 jsr PointInBoxXZ
 bcc .out
 jsr PlayerOverlapsY
 bcc .out
 lda wTrigInside
 bita wLvMask
 bne .hold
 ora wLvMask
 sta wTrigInside
 bsr TrigEnter
 bra .adv
.hold
 lda wLvPur
 cmpa #TRIG_HURT
 beq .hurt
 cmpa #TRIG_HURT_SM
 bne .adv
.hurt
 lda wTrigSeen                      ; one tick a frame for overlapping hurt volumes
 bne .adv
 inc wTrigSeen
 ldd wTrigHurtMs
 subb <wDtMs
 sbca #0
 std wTrigHurtMs
 bcc .adv
 ldd #HURT_MS
 std wTrigHurtMs
 bsr HurtDamage
 bra .adv
.out
 lda wLvMask
 coma
 anda wTrigInside
 sta wTrigInside
.adv
 asl wLvMask
 inc wLvI
 bra .ut
.ret
 rts

; HURT_LG_HP / HURT_SM_HP unless the radsuit runs.
HurtDamage
 lda wPuKind
 bne .ret
 lda #HURT_LG_HP
 ldb wLvPur
 cmpb #TRIG_HURT_SM
 bne .go
 lda #HURT_SM_HP
.go
 jmp PlayerDamage
.ret
 rts

; wLvI = trigger, wLvPur = its purpose: on-entry dispatch (A8 trig_enter).
TrigEnter
 ldb wLvI
 MAPF F_TR_ARG
 ldb wLvPur
 cmpb #TRIG_HURT
 beq .hurt
 cmpb #TRIG_HURT_SM
 beq .hurt
 cmpb #TRIG_END
 beq .end
 cmpb #TRIG_UNLOCK
 lbeq DoorUnlockTag
 cmpb #TRIG_UNHIDE
 lbeq DoorUnhideTag
 cmpb #TRIG_SPAWN
 beq .spawn
 cmpb #TRIG_SECRET
 beq .secret
 cmpb #TRIG_ELEV
 beq .elev
 cmpb #TRIG_SUMMON
 bne .ret                           ; message: no text in the payload
 tfr a,b
 jmp ElevSummon
.elev                               ; every car of the group; two or more is a stair: latch gate 15
 sta wLvTag
 clr wLvCnt
 ldb wMapHdr+H_NELEVS
 beq .ret
.el
 decb
 MAPF F_ELEV_GRP
 cmpa wLvTag
 bne .eln
 jsr ElevActivate
 bcs .eln
 inc wLvCnt
.eln
 tstb
 bne .el
 lda wLvCnt
 cmpa #2
 bhs .latch
.ret
 rts
.hurt
 ldd #HURT_MS
 std wTrigHurtMs
 bra HurtDamage
.end
 lda #1
 sta wNextLevelReq
 rts
.spawn                              ; one shot: wake every EN_GONE enemy with this tag
 sta wLvTag
 ldb wEnN
 beq .latch
.sp
 decb
 MAPF F_EN_TAG
 cmpa wLvTag
 bne .spn
 ldx #wEnState
 abx
 lda ,x
 cmpa #EN_GONE
 bne .spn
 lda #EN_IDLE
 sta ,x
.spn
 tstb
 bne .sp
 bra .latch
.secret                             ; one shot, counted for the intermission
 inc wStSecrets
.latch                              ; gate 15: never again
 ldb wLvI
 lda wLvPur
 ora #$F0
 ldx wFieldPtr+2*F_TR_PURPOSE
 abx
 sta ,x
 rts

; ---- switches ----
; A blocked move (wDoorBlk) into a use switch, one fire a press (A8 try_proximity).
TryProximity
 lda wDoorBlk
 bne .blocked
 sta wKeyUseWas
.ret
 rts
.blocked
 lda wKeyUseWas
 bne .ret                           ; still pressing
 inc wKeyUseWas
 lda wMapHdr+H_NSWITCHES
 beq .ret
 sta wLvN
 clr wLvI
.s
 ldb wLvI
 MAPF F_SW_ROOM
 cmpa <wRoom
 bne .sn
 bsr ProxSwitch
 bcc .sn
 ldb wLvI
 MAPF F_SW_KIND
 bpl .go
 anda #$7F
 cmpa #SW_DEST_END+1
 blo .sn                            ; shootable: a bump does not fire it
.go
 jsr SwPush
 bcc .sn
 ldb wLvI
 bsr FireSwitch
 jmp CrackSuppressBorn              ; one switch a press; a mark born this frame is dropped
.sn
 inc wLvI
 lda wLvI
 cmpa wLvN
 bne .s
 rts

; B = switch (A8 fire_switch). The low 7 bits of sw_kind are the destination.
FireSwitch
 MAPF F_SW_TAG
 pshs a
 MAPF F_SW_KIND
 puls b                             ; B = tag
 anda #$7F
 bne .nk
 tfr b,a
 jsr DoorUnlockTag
 bcc .sw
 bra .open                          ; DOROPN if a door unlocked, else the switch sound
.nk
 cmpa #SW_DEST_TRIG
 beq .trig
 cmpa #SW_DEST_ELEV
 beq .elev
 cmpa #SW_DEST_END
 bne .ret
 lda #1
 sta wNextLevelReq
.open
 lda #SND_DOROPN
 jmp PlaySound
.elev                               ; the tag is the car
 jsr ElevActivate
 bcs .ret                           ; refused: silent
.sw
 lda #SND_SWTCHN
 jmp PlaySound
.trig
 tfr b,a
 jsr TrigArmTag
 bra .sw
.ret
 rts

; \1 = point, \2 = box start, \3 = size: to \4 when more than SW_USE_RANGE from [box, box + size).
NEARAX macro
 lda \1
 suba \2
 bhs a@
 nega
 bra b@
a@
 suba \3
 bhs b@
 clra
b@
 cmpa #SW_USE_RANGE+1
 bhs \4
 endm
; Carry = within SW_USE_RANGE of switch wLvI in XZ, overlapping in Y, facing it. Leaves its box in wBox*.
ProxSwitch
 ldb wLvI
 lda #F_SW_X
 jsr LoadBox6
 NEARAX <wCamX,<wBoxX,<wBoxSX,.no
 NEARAX <wCamZ,<wBoxZ,<wBoxSZ,.no
 jsr PlayerOverlapsY
 bcc .no
 ldb wLvI
 MAPF F_SW_FACE
 ldb <wYaw
 cmpa #FACE_PX
 beq .px
 bhi .mx
 addb #64                           ; FACE_PZ: yaw < 64 or >= 192
 cmpa #FACE_MZ
 beq .mx
.px                                 ; 0..127
 cmpb #128
 rts
.mx                                 ; 128..255
 comb
 cmpb #128
 rts
.no
 CLC
 rts

; Carry = the blocked move pushes into the face of switch wLvI from its air side. wBox* loaded.
SwPush
 ldb wLvI
 MAPF F_SW_FACE
 ldx #wWishX                        ; (wish, camera, box) by axis
 ldy #wCamX
 ldu #wBoxX
 ldb wDoorBlk
 bita #2
 bne .ax
 leax 2,x
 leay 4,y
 leau 2,u
 lsrb
.ax
 lsrb
 bcc .no                            ; that axis was not blocked
 tfr a,b
 lda ,x
 ora 1,x
 beq .no
 lda ,x
 bmi .neg
 lsrb
 bcs .no                            ; + wish into a min face
 lda ,u                             ; camera < box + size
 adda 3,u
 sta <wVal
 lda ,y
 cmpa <wVal
 rts
.neg
 lsrb
 bcc .no                            ; - wish into a max face
 lda ,u                             ; camera >= box
 cmpa ,y
 bls .yes
.no
 CLC
 rts
.yes
 SEC
 rts

; ---- elevators (A8 src/elevator.asm) ----
; wElevY (current height), wElevTgt ($FF idle, else the stop it moves to), wElevAcc (ms toward the next
; one-unit step). B = car; kept by these routines.
; Carry = refused (moving). One shot to the other stop (home <-> dest).
ElevActivate
 ldx #wElevTgt
 abx
 lda ,x
 inca
 bne ElevNo
 MAPF F_ELEV_HOME
 ldx #wElevY
 abx
 cmpa ,x
 bne ElevGo                         ; away: home
 MAPF F_ELEV_DEST
; A = the stop.
ElevGo
 ldx #wElevTgt
 abx
 sta ,x
 ldx #wElevAcc
 abx
 abx
 clr ,x
 clr 1,x
 CLC
 rts
ElevNo
 SEC
 rts
; To the stop nearer the player's feet (home unless dest is strictly nearer). Carry = nothing started.
ElevSummon
 ldx #wElevTgt
 abx
 lda ,x
 inca
 bne ElevNo
 FEET
 sta wLvTag
 MAPF F_ELEV_DEST
 sta <wTa
 bsr .diff
 sta <wTb
 MAPF F_ELEV_HOME
 sta <wTa+1
 bsr .diff
 cmpa <wTb
 bhi .dest
 lda <wTa+1
 bra .go
.dest
 lda <wTa
.go
 ldb <zS0                           ; the car
 ldx #wElevY
 abx
 cmpa ,x
 beq ElevNo
 bra ElevGo
.diff
 stb <zS0
 suba wLvTag
 bhs .p
 nega
.p
 rts

; Per frame: every moving car steps a unit per ELEV_STEP_MS (4x for a slow car).
ElevTick
 clr hElevMov
 lda wMapHdr+H_NELEVS
 beq .ret
 sta wLvN
 clrb
.car
 ldx #wElevTgt
 abx
 lda ,x
 inca
 beq .next
 inc hElevMov                       ; the rumble plays while a car moves
 ldu #ELEV_STEP_MS
 MAPF F_ELEV_FLAGS
 bita #ELEV_FLAG_SLOW
 beq .thr
 ldu #ELEV_STEP_MS*4
.thr
 stu wElThr
 stb <zS0
 ldx #wElevAcc
 abx
 abx
 stx <zS1
 ldd ,x
 addb <wDtMs
 adca #0
 std ,x
.step
 ldd [zS1]
 subd wElThr
 blo .nextb
 std [zS1]
 ldb <zS0
 bsr ElevOne
 ldx #wElevTgt
 abx
 lda ,x
 inca
 bne .step
.nextb
 ldb <zS0
.next
 incb
 cmpb wLvN
 bne .car
.ret
 rts

; Car B one unit toward its target, carrying what stands on it; idle at the target.
ElevOne
 ldx #wElevTgt
 abx
 lda ,x
 ldx #wElevY
 abx
 cmpa ,x
 beq .arrive
 lda #1
 bhs .dy
 lda #$FF
.dy
 sta wLvMask
 bsr ElevCarry
 ldx #wElevY
 abx
 lda wLvMask
 adda ,x
 sta ,x
 ldx #wElevTgt
 abx
 cmpa ,x
 bne .ret
.arrive
 ldx #wElevTgt
 abx
 lda #$FF
 sta ,x
.ret
 rts

; B = car, wLvMask = dy: things and live enemies of its room standing on its top inside its footprint move
; with it. Keeps B.
ElevCarry
 pshs b
 MAPF F_ELEV_ROOM
 sta wLvEnd
 MAPF F_ELEV_SY
 ldx #wElevY
 abx
 adda ,x
 sta wLvPur                         ; the top
 lda #F_ELEV_X
 jsr LoadBox6
 ldb wMapHdr+H_NTHINGS              ; their live height is the map field
 beq .enemies
.th
 decb
 ldx #wThTaken
 abx
 lda ,x
 bne .thn
 MAPF F_TH_ROOM
 cmpa wLvEnd
 bne .thn
 MAPF F_TH_Y
 cmpa wLvPur
 bne .thn
 MAPF F_TH_X
 sta <wColX
 MAPF F_TH_Z
 sta <wColZ
 bsr PointInFloorXZ
 bcc .thn
 MAPF F_TH_Y
 adda wLvMask
 sta ,x
.thn
 tstb
 bne .th
.enemies
 ldb wEnN
 beq .ret
 clra
 tfr d,u
.en
 leau -1,u
 lda wEnState,u
 cmpa #EN_GONE
 beq .nx
 lda wEnRoom,u
 cmpa wLvEnd
 bne .nx
 lda wEnY,u
 cmpa wLvPur
 bne .nx
 lda wEnX,u
 sta <wColX
 lda wEnZ,u
 sta <wColZ
 bsr PointInFloorXZ
 bcc .nx
 lda wEnY,u
 adda wLvMask
 sta wEnY,u
.nx
 cmpu #0
 bne .en
.ret
 puls b,pc

; wColX / wColZ in wBox*, inclusive max. Clobbers A.
PointInFloorXZ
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

; Board the car under the player: after the crate / platform floors, wFloorY the floor so far.
ElevFloorB
 lda wMapHdr+H_NELEVS
 beq .ret
 sta wLvN
 clrb
.car
 MAPF F_ELEV_ROOM
 cmpa <wRoom
 bne .next
 lda #F_ELEV_X
 jsr LoadBox6
 bsr PointInFloorXZ                 ; wCol* is the camera's cell
 bcc .next
 ldx #wElevY
 abx
 lda ,x
 adda <wBoxSY
 cmpa wFloorY
 blo .next                          ; below the current floor
 cmpb wPrevElev
 beq .on                            ; already riding: the feet lag while it moves
 pshs a
 FEET
 cmpa ,x
 puls a
 blo .next                          ; feet below the car: walking under it
.on
 sta wFloorY
 stb wOnElev
.next
 incb
 cmpb wLvN
 bne .car
.ret
 rts

; Level start: every car at its start height, idle; no knockback pending.
ElevInitB
 ldd #$FFFF
 ldx #wElevTgt
.t
 std ,x++
 cmpx #wElevTgt+8
 bne .t
 sta wOnElev
 sta wPrevElev
 ldx #wElevAcc
 ldb #16
 jsr Zero
 ldx #wKbDp                         ; wKbDp, wKbAny, wKbAcc, wDmgMode, wDmgSX, wDmgSZ
 ldb #30
 jsr Zero
 ldb wMapHdr+H_NELEVS
 beq .ret
.y
 decb
 MAPF F_ELEV_Y0
 ldx #wElevY
 abx
 sta ,x
 tstb
 bne .y
.ret
 rts
