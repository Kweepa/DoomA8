; Doors: locks, blocking and room transit (gbc/doors.asm; spec tools/gbc_world.py). An unlocked door is a
; passage; key and type come from the payload, so switches and triggers can change them.
 SECTION "doors", res
DOOR_Y_SLACK equ 1
DOOR_AIM equ 32

; B = door. Carry = unlocked (no key needed, or the player holds it; key 3 opens only remotely). Keeps B.
DoorUnlocked
 MAPF F_DOOR_KEY
 beq .yes
 cmpa #3
 beq .no
 ldx #.bits-1
 lda a,x
 bita wHaveKeys
 bne .yes
.no
 CLC
 rts
.yes
 SEC
 rts
.bits fcb HAVE_YELLOW,HAVE_BLUE,0,HAVE_RED

; Carry = (wColX, wColZ) inside a locked door slab of this room.
DoorBlocks
 lda wDrN
 beq .no
 sta <wVal
 ldu #0
.l
 INBOX wDrX,wDrZ,wDrSX,wDrSZ,.next
 ldb wDrIdx,u
 bsr DoorUnlocked
 bcs .next
 SEC
 rts
.next
 leau 1,u
 dec <wVal
 bne .l
.no
 CLC
 rts

; U = door of the room. Carry = forward held, yaw within DOOR_AIM of the through heading, wish through it.
ThruYaw fcb 128,0,192,64            ; PZ, MZ, PX, MX
DoorThru
 lda <hJoy
 bita #JOY_UP
 beq .no
 ldb wDrFace,u
 andb #3
 ldx #ThruYaw
 abx
 lda <wYaw
 suba ,x
 bpl .aim
 nega
.aim
 cmpa #DOOR_AIM+1
 bhs .no
 bitb #2
 bne .xax
 ldx wWishZ
 bra .have
.xax
 ldx wWishX
.have
 cmpx #0
 beq .no
 tfr x,d
 ldb wDrFace,u
 lsrb
 bcs .minus
 rola                               ; plus face: the wish points to -axis
 rts
.minus
 coma
 rola
 rts
.no
 CLC
 rts

; Put the player just past the slab of door U on its through axis (fraction 0).
DoorSnap
 clrb
 lda wDrFace,u
 bita #2
 bne .x
 bita #1
 bne .zm
 lda wDrZ,u
 suba #2
 bcc .zs
 clra
 bra .zs
.zm
 lda wDrZ,u
 adda wDrSZ,u
 inca
.zs
 std <wCamZ
 rts
.x
 bita #1
 bne .xm
 lda wDrX,u
 suba #2
 bcc .xs
 clra
 bra .xs
.xm
 lda wDrX,u
 adda wDrSX,u
 inca
.xs
 std <wCamX
 rts

; A blocked wish may pass through an unlocked, visible door. Carry = transited (room switched).
TryDoorWish
 lda wDoorBlk
 beq .r
 ldd wWishX
 bne .go
 ldd wWishZ
 bne .go
 CLC
.r
 rts
.go
 ldd <wCamX
 std wTdwSave
 ldd <wCamZ
 std wTdwSave+2
 ldb wDoorBlk
 lsrb
 bcc .noX
 ldd <wCamX
 addd wWishX
 std <wCamX
.noX
 ldb wDoorBlk
 bitb #2
 beq .scan
 ldd <wCamZ
 addd wWishZ
 std <wCamZ
.scan
 lda wDrN
 lbeq .miss
 sta <wVal
 lda <wCamX
 sta <wColX
 lda <wCamZ
 sta <wColZ
 ldu #0
.l
 ldb wDrIdx,u
 MAPF F_DOOR_TYPE
 bmi .next                          ; hidden: not a candidate
 ldb wDrX,u                         ; the slab grown by one all round
 beq .x0
 decb
.x0
 lda <wColX
 pshs b
 suba ,s+
 blo .next
 suba #2
 blo .xok
 cmpa wDrSX,u
 bhs .next
.xok
 ldb wDrZ,u
 beq .z0
 decb
.z0
 lda <wColZ
 pshs b
 suba ,s+
 blo .next
 suba #2
 blo .zok
 cmpa wDrSZ,u
 bhs .next
.zok
 FEET
 suba wDrY,u
 adda #DOOR_Y_SLACK                 ; |feet - door_y| <= DOOR_Y_SLACK
 cmpa #2*DOOR_Y_SLACK+1
 bhs .next
 bsr DoorThru
 bcc .next
 ldb wDrIdx,u
 lbsr DoorUnlocked
 bcc .locked
 lda wDrOther,u
 cmpa #$FF
 beq .next
 pshs a
 lbsr DoorSnap
 puls a
 jsr EnterRoom
 lda #SND_DOROPN                    ; walking through a door (not in the A8, by request)
 jsr PlaySound
 clr wDoorBlk
 SEC
 rts
.next
 leau 1,u
 dec <wVal
 lbne .l
.miss
 ldd wTdwSave
 std <wCamX
 ldd wTdwSave+2
 std <wCamZ
 CLC
 rts
.locked
 ldb wDrIdx,u
 MAPF F_DOOR_KEY
 jsr HudKeyReq
 bra .miss
