; Quicksave (Shift+S) and quickload (Shift+L): cpc/game/qsave.asm, itself the A8's src/a8qsave.asm.
;
; Slot: QSAVE.DAT, four sectors (tools/cc3_dsk.py fills in QsLsn and checks that every level's state fits).
;   0 magic  1 version  2 checksum (all bytes add up to 0)  3 level
;   4 the map's counts (QsCnt order: doors, triggers, things, enemies)
;   then QsInv, QsWld, the map columns that change in play (QsCols) and wTrigInside.
; A save whose counts do not match the reloaded map (the disk was rebuilt) restores the inventory only.
QS_MAGIC equ $A5
QS_VER  equ 1
QS_SECTORS equ 4
QS_BYTES equ QS_SECTORS*256
QS_HDR  equ 8
QS_TRIES equ 3

 SECTION "qsave", res
; Once a game frame. Looks at Shift, S and L itself: one action per press.
QuickPoll
 jsr CheatRun
 clrb                               ; B = 1 save, 2 load
 orcc #$50                          ; (KeyScan uses the same port)
 lda #$7F
 bsr .col
 bita #$40                          ; Shift
 beq .keys
 lda #$F7
 bsr .col
 bita #$04                          ; S
 beq .noS
 incb
 bra .keys
.noS
 lda #$EF
 bsr .col
 bita #$02                          ; L
 beq .keys
 ldb #2
.keys
 andcc #$AF
 tstb
 bne .down
 clr wQsHeld
 rts
.col                                ; -> A = rows down in that column, less those a joystick button holds
 sta PIA0+2
 lda PIA0
 coma
 anda wKsMask
 rts
.down
 lda wQsHeld
 bne .ret
 stb wQsHeld
 decb
 bne QsLoad
 lda wHP                            ; no saving a corpse
 bne QsSave
.ret
 rts

; ---- save ----
QsSave
 ldx #wQsBuf
.z
 clr ,x+
 cmpx #wQsBuf+QS_BYTES
 bne .z
 ldd #QS_MAGIC*256+QS_VER
 std wQsBuf
 lda wLevel
 sta wQsBuf+3
 bsr QsCounts
 ldd wQsCnt
 std wQsBuf+4
 ldd wQsCnt+2
 std wQsBuf+6
 clr wQsDir
 ldu #wQsBuf+QS_HDR
 ldy #QsInv
 bsr QsTab
 ldy #QsWld
 bsr QsTab
 lbsr QsColumns
 ldx #wTrigInside
 ldb #1
 bsr QsCopy
 lbsr QsSum
 nega
 sta wQsBuf+2
 lda #1
 lbsr QsDisk
 ldu #QsMsgSaved
 bcc QsDone
 ldu #QsMsgFail
; U = message.
QsDone
 pshs u
 jsr InputReset                     ; Shift+S is not a step backwards
 puls u
 FARC MsgShow,BANK_LOGIC
 rts

; ---- packing ----
; Y = table of fdb address, fcb length (0: 256); fdb 0 ends it. U = slot cursor.
QsTab
 ldx ,y++
 beq QsCopy.r
 ldb ,y+
 bsr QsCopy
 bra QsTab
; B bytes between the variable at X and the slot at U (wQsDir 0 = into the slot). Both advance.
QsCopy
 tst wQsDir
 bne .out
.in
 lda ,x+
 sta ,u+
 decb
 bne .in
.r
 rts
.out
 lda ,u+
 sta ,x+
 decb
 bne .out
 rts
QsCounts
 lda wMapHdr+H_NDOORS
 ldb wMapHdr+H_NTRIGS
 std wQsCnt
 lda wMapHdr+H_NTHINGS
 ldb wMapHdr+H_NENEMIES
 std wQsCnt+2
 rts

; ---- load ----
QsLoad
 clra
 lbsr QsDisk
 bcs .none
 ldd wQsBuf
 cmpd #QS_MAGIC*256+QS_VER
 bne .none
 lda wQsBuf+3
 cmpa #MAP_NLEVELS
 bhs .none
 lbsr QsSum
 tsta
 beq .good
.none
 ldu #QsMsgNone
 bra QsDone
.good
 jsr AllBlack
 jsr WpnInit                        ; a fresh loadout (and no death in progress), then the level
 lda wQsBuf+3
 jsr LoadLevel
 jsr ClearScreens
 jsr HudInit
 clr wFireEvent
 lda #1
 sta wQsDir
 ldu #wQsBuf+QS_HDR
 ldy #QsInv
 bsr QsTab
 bsr QsCounts                       ; is this the map the save was made on?
 ldd wQsCnt
 cmpd wQsBuf+4
 bne .refresh
 ldd wQsCnt+2
 cmpd wQsBuf+6
 bne .refresh
 ldy #QsWld
 bsr QsTab
 bsr QsColumns
 pshs u
 lda <wRoom
 jsr EnterRoom                      ; mesh and collision cache (clears wTrigInside)
 puls u
 ldx #wTrigInside
 ldb #1
 bsr QsCopy
 ldb wEnN                           ; living enemies wake up idle at frame 0, hp kept
 beq .floor
.en
 decb
 ldx #wEnState
 abx
 lda ,x
 cmpa #EN_DYING
 bhs .enn
 lda #EN_IDLE
 sta ,x
 clr wEnFrame-wEnState,x
 clr wEnPainI-wEnState,x
.enn
 tstb
 bne .en
.floor
 lda <wCamY
 suba #EYE_HEIGHT
 sta wFloorY
 clr wFloorYL
 clr wFloorSlope
 clr wFalling
 clr wFallVL
 clr wFallVH
 clr wFallAcc
 lda #$FF
 sta wOnElev
 sta wPrevElev
.refresh
 lda #$FF
 sta wPalRoom
 jsr HudUpdate
 ldu #QsMsgLoaded
 lbra QsDone

QsColumns
 ldy #QsCols
.c
 ldx ,y++
 beq .r
 lda ,y+                            ; which count
 pshs y
 ldy #wQsCnt
 ldb a,y
 puls y
 tstb
 beq .c
 ldx ,x
 lbsr QsCopy
 bra .c
.r
 rts

; -> A = 8-bit sum of the slot.
QsSum
 ldx #wQsBuf
 clra
.s
 adda ,x+
 cmpx #wQsBuf+QS_BYTES
 bne .s
 rts

; A = 0 read the slot, 1 write it. Carry = failed (write protected, no disk): a few tries, then give up.
QsDisk
 orcc #$50
 sta GmWr
 lda #QS_TRIES
 sta GmTry
 lda #QS_SECTORS
 sta GmCnt
 ldd QsLsn
 ldx #wQsBuf
 jsr GmRd
 ldb #0
 rolb
 clr DSKREG
 clr GmOn
 clr GmWr
 clr GmTry
 andcc #$AF
 lsrb
 rts

; ---- data ----
QSF macro
 fdb \1
 fcb \2
QSN set QSN+\2
 endm
QSN set QS_HDR+1
; Always restored: health .. rockets (with the level's statistics), backpack / armour kind / powerup, key cards.
QsInv
 QSF wHP,wAmmoRkt+1-wHP
 QSF wHavePack,wPuMs+2-wHavePack
 QSF wHaveKeys,1
 fdb 0
; Restored onto the same map: view, room, triggers, pickups and enemies, lifts, unhide timers.
QsWld
 QSF wCamX,wYaw+1-wCamX
 QSF zRoom,2
 QSF wTrigSeen,1
 QSF wKeyUseWas,1
 QSF wThTaken,wEnRot+24-wThTaken
 QSF wEnState,wEnPainI+24-wEnState
 QSF wEnDir,3*24
 QSF wElevY,32
 QSF wUhTag,13
 fdb 0
QS_TABLES equ QSN
; Map columns the game writes: field pointer, count (wQsCnt).
QsCols
 fdb wFieldPtr+2*F_DOOR_KEY
 fcb 0
 fdb wFieldPtr+2*F_DOOR_TYPE
 fcb 0
 fdb wFieldPtr+2*F_TR_PURPOSE
 fcb 1
 fdb wFieldPtr+2*F_TH_Y
 fcb 2
 fdb 0
QsMsgSaved fcn "quicksaved"
QsMsgLoaded fcn "quickloaded"
QsMsgNone fcn "no quicksave"
QsMsgFail fcn "save failed"
QsLsn   fdb 0                       ; first sector of QSAVE.DAT (tools/cc3_dsk.py)
wQsHeld fcb 0                       ; the action whose keys are still down (InputSample reads it)
wQsDir  fcb 0
wQsCnt  fdb 0,0
wQsBuf  rmb QS_BYTES
