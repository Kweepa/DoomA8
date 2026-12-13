; Level intermission (cpc/game/inter.asm, itself Doom wi_stuff.c), after E1M1..E1M7:
; Every card is drawn over Doom's map, which screen B holds throughout.
;   1 stats    : name / "Finished"; Kills, Items, Secret count up (+2 % a tick, pistol every 4th tick, barrel at
;                the end of each, a second between), then Time and Par (+3 s a tick). Fire skips to the final
;                numbers, again goes on.
;   2 map      : the map with a splat on every finished level.
;   3 entering : "Entering" / next name, the "you are here" arrow blinking on the next level.
; A tick is 2 frames of 60 Hz. An overlay in the level's blocks, so it runs before the next level is read: the
; finished level's counters are still in place. Draws in screen A, mapped at W2 (menu.asm OvStart).
 SECTION "interstub", res
; A = the next level.
InterRun
 sta wImNext
 lda #OV_INTER
 jsr OvStart
 jsr MapLoad
 jsr ImRunB
 jmp AllBlack
 SECTION "interres", ram
wImNext rmb 1

 SECTION "inter", inter
 INCLUDE "cc3inter.inc"
TICK_FR equ 2
PAUSE_TICKS equ 30
HIDDEN  equ $FF
ROW_K   equ 6                       ; text is double height
ROW_I   equ 10
ROW_S   equ 14
ROW_T   equ 18
ROW_P   equ 22
COL_LABEL equ 3
COL_PCT equ 17
ST_PAUSE_K equ 1
ST_KILLS equ 2
ST_ITEMS equ 4
ST_SECRET equ 6
ST_WAIT equ 10
IM_WHITE equ $11
IM_RED  equ $33

ImRunB
 lbsr ImTargets
 ; ---- 1: stats
 lbsr ImDrawMap
 lbsr ImStatsText
 ldu #InterPal
 jsr OvPal
 lbsr ImResetCounts
 lbsr ImPadSync
 lbsr ImStatsLoop
 bsr ImCock
 ; ---- 2: the map with the splats
 lbsr ImDrawMap
 lbsr ImSplats
 lda wImNext
 deca
 lbsr ImName
 ldx #ImTxtFinished
 lbsr ImCaption
 lbsr ImPadSync
.w2
 lbsr ImFrame
 bcc .w2
 bsr ImCock
 ; ---- 3: entering
 lbsr ImDrawMap
 lbsr ImSplats
 clra
 ldb wImNext                        ; E1M8 is under the top lines
 cmpb #7
 bne .top
 lda #20
.top
 sta wImCapR
 ldb #IM_RED
 stb wOvCol
 ldu #ImTxtEntering
 lbsr ImCentre
 lda #IM_WHITE
 sta wOvCol
 lda wImNext
 lbsr ImName
 lda wImCapR
 adda #2
 lbsr ImCentre
 lbsr ImArrowSave
 clr wImTick
 clr wImFr
 clr wImShown
 lda #1
 sta wImBlinkOn
 lbsr ImPadSync
.w3
 lbsr ImFrame
 bcc .w3
ImCock
 lda #SND_SGCOCK
 jmp PlaySound

; ---- the numbers ----
ImTargets
 lda wImNext
 deca
 ldb #3
 mul
 ldu #InterStats
 leau d,u
 ldb ,u+
 lda wKills
 bsr ImPercent
 sta wImTgtK
 ldb ,u+
 lda wStItems
 bsr ImPercent
 sta wImTgtI
 bsr ImCountSecrets
 lda wStSecrets
 bsr ImPercent
 sta wImTgtS
 ldd wStSec
 std wImTgtT
 ldb ,u
 clra
 std wImTgtP
 rts
; A = found, B = total -> A = percent (100 when the total is 0, at most 100). Keeps U.
ImPercent
 tstb
 beq .full
 stb <hT3
 cmpa <hT3
 bhs .full
 ldb #100
 mul
 std <hT1
 clr <hT0
 jsr Div24x8
 tfr b,a
 rts
.full
 lda #100
 rts
; -> B = secret triggers in the map (the latch ORs $F0 into entered ones). Keeps U.
ImCountSecrets
 clr wImTmp
 ldb wMapHdr+H_NTRIGS
 beq .r
.l
 decb
 MAPF F_TR_PURPOSE
 anda #TRIG_PURPOSE_MASK
 cmpa #TRIG_SECRET
 bne .n
 inc wImTmp
.n
 tstb
 bne .l
.r
 ldb wImTmp
 rts

ImStatsLoop
 lbsr ImFrame                       ; carry: fire pressed
 bcc .noA
 lda wImState
 cmpa #ST_WAIT
 beq .ret
 ldu #wImTgtK                       ; the final numbers
 ldx #wImCntK
 ldb #7
 jsr CopyUX
 lda #ST_WAIT
 sta wImState
 lda #SND_RXPLOD
 jsr PlaySound
 bra .dirty
.noA
 lda wImFr
 cmpa #TICK_FR
 blo ImStatsLoop
 clr wImFr
 inc wImTick
 bsr ImStatsTick
.dirty
 inc wImDirty
 bra ImStatsLoop
.ret
 rts
CopyUX                              ; B bytes U -> X
 lda ,u+
 sta ,x+
 decb
 bne CopyUX
 rts

ImResetCounts
 lda #HIDDEN
 sta wImCntK
 sta wImCntI
 sta wImCntS
 sta wImCntT
 sta wImCntP
 ldx #wImSeen
 ldb #7
.s
 sta ,x+
 decb
 bne .s
 lda #ST_PAUSE_K
 sta wImState
 lda #PAUSE_TICKS
 sta wImPause
 clr wImTick
 clr wImBlinkOn
 rts

; One tick of the state machine (odd states are pauses).
ImStatsTick
 lda wImState
 cmpa #ST_WAIT
 beq .ret
 lsra
 bcc .count
 dec wImPause
 bne .ret
.next
 inc wImState
 lda #PAUSE_TICKS
 sta wImPause
.ret
 rts
.count
 lda wImTick
 anda #3
 bne .nosnd
 lda #SND_PISTOL
 jsr PlaySound
.nosnd
 ldx #wImCntK
 lda wImState
 cmpa #ST_KILLS
 beq .pct
 leax 1,x
 cmpa #ST_ITEMS
 beq .pct
 leax 1,x
 cmpa #ST_SECRET
 bne .time
.pct                                ; Doom: -1, then +2 a tick
 lda ,x
 adda #2                            ; (HIDDEN + 2 = 1)
 cmpa wImTgtK-wImCntK,x
 blo .store
 lda wImTgtK-wImCntK,x
 sta ,x
.end
 lda #SND_RXPLOD
 jsr PlaySound
 bra .next
.store
 sta ,x
 rts
.time                               ; time and par together, +3 s each
 ldx #wImCntT
 lda ,x
 cmpa #HIDDEN
 bne .tinc
 clr ,x
 clr 1,x
 clr 2,x
 clr 3,x
 bra .tcheck
.tinc
 bsr .add3
 leax 2,x
 bsr .add3
.tcheck
 ldd wImCntT
 cmpd wImTgtT
 bne .ret
 ldd wImCntP
 cmpd wImTgtP
 bne .ret
 bra .end
.add3
 ldd ,x
 addd #3
 cmpd wImTgtT-wImCntT,x
 bls .a
 ldd wImTgtT-wImCntT,x
.a
 std ,x
 rts

ImStatsText
 lda wImNext
 deca
 bsr ImName
 ldx #ImTxtFinished
 bsr ImCaption                      ; (leaves red ink)
 ldu #.labels
.l
 lda ,u+
 beq .r
 ldb #COL_LABEL*4
 jsr OvAt
 lbsr ImTextO
 bra .l
.r
 rts
.labels
 fcb ROW_K
 fcn "Kills"
 fcb ROW_I
 fcn "Items"
 fcb ROW_S
 fcn "Secret"
 fcb ROW_T
 fcn "Time"
 fcb ROW_P
 fcn "Par"
 fcb 0
ImTxtFinished fcn "Finished"
ImTxtEntering fcn "Entering"
; A = level -> U = its name.
ImName
 ldb #20
 mul
 addd #InterNames
 tfr d,u
 rts
; U = name (white, rows 0-1), X = second line (red, rows 2-3).
ImCaption
 pshs x
 lda #IM_WHITE
 sta wOvCol
 clra
 lbsr ImCentre
 lda #IM_RED
 sta wOvCol
 puls u
 lda #2
 lbra ImCentre

; The counters that changed.
ImValues
 lda #ROW_K
 ldb wImCntK
 ldx #wImSeen
 bsr .pct
 lda #ROW_I
 ldb wImCntI
 ldx #wImSeen+1
 bsr .pct
 lda #ROW_S
 ldb wImCntS
 ldx #wImSeen+2
 bsr .pct
 lda wImCntT
 cmpa #HIDDEN
 beq ImPutPct.r
 ldx wImCntT
 cmpx wImSeen+3
 beq .par
 stx wImSeen+3
 lda #ROW_T
 lbsr ImPutTime
.par
 ldx wImCntP
 cmpx wImSeen+5
 beq ImPutPct.r
 stx wImSeen+5
 lda #ROW_P
 lbra ImPutTime
.pct
 cmpb ,x
 beq ImPutPct.r
 stb ,x
; The value field is built right to left in wImDigits (6 characters), then drawn up to column COL_PCT.
; A = row, B = percentage.
ImPutPct
 pshs a
 bsr ImFieldClear
 lda #'%
 sta ,-x
 tfr b,a
 cmpa #100
 bne .two
 ldd #'0*256+'0
 std ,--x
 lda #'1
 sta ,-x
 bra ImFieldDraw
.two
 bsr ImDigits
 cmpa #'0
 bne ImFieldDraw
 lda #$20
 sta ,x
 bra ImFieldDraw
.r
 rts
; A = 0..99 -> two digits before X; A = the tens.
ImDigits
 ldb #'0
.t
 suba #10
 blo .d
 incb
 bra .t
.d
 adda #10+'0
 sta ,-x
 stb ,-x
 tfr b,a
 rts
; A = row, X = seconds: "m:ss" / "mm:ss".
ImPutTime
 pshs a
 tfr x,d
 clr wImTmp                         ; minutes
.m
 subd #60
 blo .md
 inc wImTmp
 bra .m
.md
 addb #60
 tfr b,a
 bsr ImFieldClear
 bsr ImDigits
 lda #':
 sta ,-x
 lda wImTmp
 bsr ImDigits
 cmpa #'0
 bne ImFieldDraw
 lda #$20
 sta ,x
; The map under the field and the digits over it are put together in wImWork, so that nothing flickers.
IM_NUM_X equ (COL_PCT-5)*4-1        ; the field with its outline
; (26 bytes wide)
IM_NUM_H equ 19
ImFieldDraw
 puls b
 lslb
 lslb
 lslb
 decb
 lda #IM_NUM_X
 lbsr ImPos
 pshs x
 ldb #SCR_B
 jsr SetBankB
 ldu #wImWork
 bsr .copy
 ldb #SCR_A
 jsr SetBankB
 ldy #wImDigits
 ldx #wImWork
.c
 lda ,y+
 beq .show
 cmpa #$20
 beq .n
 suba #'0
 bpl .d                             ; 0-9, then the colon
 lda #11                            ; %
.d
 ldb #2+IM_NUM_H*12
 mul
 addd #ImDigitArt+2                 ; (its size is known)
 tfr d,u
 pshs x
 ldb #IM_NUM_H
.g                                  ; as ImSprite, 6 bytes a line
 lda 0,x
 anda ,u+
 ora ,u+
 sta 0,x
 lda 1,x
 anda ,u+
 ora ,u+
 sta 1,x
 lda 2,x
 anda ,u+
 ora ,u+
 sta 2,x
 lda 3,x
 anda ,u+
 ora ,u+
 sta 3,x
 lda 4,x
 anda ,u+
 ora ,u+
 sta 4,x
 lda 5,x
 anda ,u+
 ora ,u+
 sta 5,x
 leax ROWB,x
 decb
 bne .g
 puls x
.n
 leax 4,x
 bra .c
.show
 puls u
 ldx #wImWork
.copy                               ; X -> U, the field's size, both a screen row apart
 lda #IM_NUM_H
 sta <hT0
.row
 ldd 0,x
 std 0,u
 ldd 2,x
 std 2,u
 ldd 4,x
 std 4,u
 ldd 6,x
 std 6,u
 ldd 8,x
 std 8,u
 ldd 10,x
 std 10,u
 ldd 12,x
 std 12,u
 ldd 14,x
 std 14,u
 ldd 16,x
 std 16,u
 ldd 18,x
 std 18,u
 ldd 20,x
 std 20,u
 ldd 22,x
 std 22,u
 ldd 24,x
 std 24,u
 leax ROWB,x
 leau ROWB,u
 dec <hT0
 bne .row
 rts
; X -> past the last character. Keeps D.
ImFieldClear
 ldx #wImDigits
 pshs d
 ldd #$2020
 std ,x++
 std ,x++
 std ,x++
 clr ,x
 puls d,pc

; ---- text: 20 columns of 8 fat pixels, double height ----
; U = string, A = row: centred.
ImCentre
 tfr u,x
 ldb #40                            ; byte column = (20 - length) * 2, whole columns
.len
 tst ,x+
 beq .got
 subb #2
 bra .len
.got
 jsr OvAt
; U = string, X = screen address: outlined, in wOvCol. Returns U past the 0.
ImTextO
 bsr ImOutline
ImText
 lda ,u+
 beq ImPutPct.r
 bsr ImChar
 bra ImText
ImChar
 pshs u
 suba #32
 ldb #8
 mul
 addd #OvFont
 tfr d,u
 lda #8
 sta wImTmp
 ldy #.exp
.row
 lda ,u+
 ldb #4
 pshs b,x
.p                                  ; two font pixels a byte
 clrb
 lsla
 rolb
 lsla
 rolb
 ldb b,y
 andb wOvCol
 pshs b                             ; its pixels are black already
 orb ROWB,x
 stb ROWB,x
 puls b
 orb ,x
 stb ,x+
 dec ,s
 bne .p
 puls b,x
 leax 2*ROWB,x
 dec wImTmp
 bne .row
 leax 4-16*ROWB,x
 puls u,pc
.exp fcb $00,$0F,$F0,$FF

; U = string, X = screen address: black where the letters go, a pixel round them and a shadow below right.
; Keeps U, X. Line y of a letter is wImRows[y + 3].
ImOutline
 pshs x,u
 ldx #wImRows
 ldb #22
 jsr Zero
 ldx ,s
.c
 lda ,u+
 beq .d
 pshs x,u
 suba #32
 ldb #8
 mul
 addd #OvFont
 tfr d,u
 ldy #wImRows+3
.f
 lda ,u+
 sta ,y+                            ; double height
 sta ,y+
 cmpy #wImRows+19
 bne .f
 leax -ROWB-1,x                     ; from the line above, two pixels to the left
 ldy #wImRows+2
.l
 cmpx #OV_SCR
 blo .n
 lda ,y
 ora -1,y
 sta <hT3
 ora 1,y
 sta <hT0                           ; this line, above, below
 lda <hT3
 ora -2,y                           ; a pixel to the right: this line and the two above
 clrb
 lsra
 rorb
 ora <hT0
 lsra
 rorb
 ora ,y                             ; a pixel to the left: this line
 lsra
 rorb
 std <hT1                           ; 12 pixels from bit 15
 lda #6
 sta <hT3
 pshs x
.b
 clrb
 asl <hT2
 rol <hT1
 rolb
 asl <hT2
 rol <hT1
 rolb
 ldu #.keep
 lda b,u
 anda ,x
 sta ,x+
 dec <hT3
 bne .b
 puls x
.n
 leax ROWB,x
 leay 1,y
 cmpy #wImRows+21
 bne .l
 puls x,u
 leax 4,x
 bra .c
.d
 puls x,u,pc
.keep fcb $FF,$F0,$0F,$00

; ---- per frame: values, blink. Carry = fire newly pressed ----
ImFrame
 jsr WaitVSync
 lda wImDirty
 beq .clean
 clr wImDirty
 lbsr ImValues
.clean
 inc wImFr
 lda wImBlinkOn
 beq .pad
 lda wImFr
 cmpa #TICK_FR
 blo .blink
 clr wImFr
 inc wImTick
.blink
 lbsr ImBlink
.pad
 orcc #$10
 lda wPadLatch                      ; (taps shorter than a frame)
 clr wPadLatch
 ldb wPadLive
 andcc #$EF
 stb wImTmp
 ora wImTmp
 bita #JOY_A
 beq .no
 lda wImPadPrev
 bita #JOY_A
 bne .no                            ; held from before
 stb wImPadPrev
 SEC
 rts
.no
 stb wImPadPrev
 CLC
 rts
ImPadSync
 lda wPadLive
 sta wImPadPrev
 clr wPadLatch
 clr wImFr
 clr wImDirty
 rts

; ---- map, splats, arrow ----
; Screen B's picture to screen A, both at W2 half and half.
ImDrawMap
 ldd #SCR_A*256+SCR_B
 bsr .half
 ldd #(SCR_A+1)*256+SCR_B+1
 bsr .half
 ldb #SCR_A
 jmp SetBankB
.half
 std MMU0+3
 ldu #W2
 ldx #W2+$2000
.l
 ldd ,x
 std ,u
 ldd 2,x
 std 2,u
 ldd 4,x
 std 4,u
 ldd 6,x
 std 6,u
 leau 8,u
 leax 8,x
 cmpx #W2+$4000
 bne .l
 rts

; A = byte column, B = line -> X = screen address. Keeps U.
ImPos
 pshs a
 lda #ROWB
 mul
 addd #OV_SCR
 tfr d,x
 puls b
 abx
 rts

; U = sprite (bytes wide, lines, then a byte to keep by and a byte to add for each), A = byte column, B = line.
ImSprite
 bsr ImPos
 ldd ,u++
 pshs d
.row
 pshs x
 lda 2,s
 sta <hT0
.x
 lda ,x
 anda ,u+
 ora ,u+
 sta ,x+
 dec <hT0
 bne .x
 puls x
 leax ROWB,x
 dec 1,s
 bne .row
 puls d,pc

; A = level -> X = its 5-byte node.
ImNodeAt
 ldb #5
 mul
 addd #InterNodes
 tfr d,x
 rts

; Every finished level.
ImSplats
 clr wImTmp
.n
 lda wImTmp
 bsr ImNodeAt
 ldd ,x
 ldu #ImSplat
 bsr ImSprite
 inc wImTmp
 lda wImTmp
 cmpa wImNext
 bne .n
 rts

; The map under the next level's arrow.
ImArrowSave
 lda wImNext
 bsr ImNodeAt
 leax 2,x
 stx wImNode
 bsr ImArrowRect
 ldu #wImUnder
 pshs d
.row
 pshs x
 lda 2,s
.x
 ldb ,x+
 stb ,u+
 deca
 bne .x
 puls x
 leax ROWB,x
 dec 1,s
 bne .row
 puls d,pc
; -> X, A = bytes, B = lines. Keeps U.
ImArrowRect
 ldx wImNode                        ; arrow left or right, x, y
 ldd 1,x
 bsr ImPos
 ldd #IM_HERE_B*256+IM_HERE_H
 rts

; Shown while tick & 31 < 20.
ImBlink
 clrb
 lda wImTick
 anda #31
 cmpa #20
 bhs .off
 incb
.off
 cmpb wImShown
 beq .r
 stb wImShown
 tstb
 beq .hide
 ldx wImNode
 ldu #ImHere0
 lda ,x
 beq .arrow
 ldu #ImHere1
.arrow
 ldd 1,x
 bra ImSprite
.hide
 ldu #wImUnder
 bsr ImArrowRect
 jmp OvBlit
.r
 rts

wImState rmb 1
wImPause rmb 1
wImTick rmb 1
wImFr   rmb 1                       ; frames this tick
wImDirty rmb 1
wImPadPrev rmb 1
wImBlinkOn rmb 1
wImShown rmb 1
wImTmp  rmb 1
wImNode rmb 2
wImTgtK rmb 1                       ; targets, then counters in the same order
wImTgtI rmb 1
wImTgtS rmb 1
wImTgtT rmb 2
wImTgtP rmb 2
wImCntK rmb 1
wImCntI rmb 1
wImCntS rmb 1
wImCntT rmb 2
wImCntP rmb 2
wImDigits rmb 7
wImSeen rmb 7                       ; the counters as drawn
wImWork rmb IM_NUM_H*ROWB           ; ImFieldDraw
wImCapR rmb 1                       ; "Entering" at this row, the name two below
wImRows rmb 22                      ; ImOutline: a glyph's lines between blank ones
wImUnder rmb IM_HERE_B*IM_HERE_H
