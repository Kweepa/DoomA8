; Platform: start, banking, the 60 Hz border interrupt (flip, palette, clock, sound tick, keys), input, the
; game loop (gbc/main.asm Demo, same order).
;
; CPU map: $0000 variables and low tables (block $3C), $2000 W1: level (task 0) or draw buffer (task 1),
; $6000 W2: banked code and data, $A000 resident, $FE00 constant page. DP is 0 everywhere.
 SECTION "platform", res
MAX_HOLD equ 48                     ; ticks a frame, = the 12-tick dt clamp

; From the loader: MMU on with task 0 mapped, all RAM, interrupts masked.
Boot
 orcc #$50
 lds #wStackTop
 clra
 tfr a,dp
 ldx #0                             ; variables start at zero
.z
 clr ,x+
 cmpx #__ramend
 bne .z
 ldx #.mmu
 ldu #MMU0
.m
 ldd ,x++
 std ,u++
 cmpu #MMU0+16
 bne .m
 lda #BANK_LOGIC
 sta <wBank
 ldx #.io
.i
 ldu ,x++
 beq .id
 lda ,x+
 sta ,u
 bra .i
.id
 ldb #$7E                           ; constant page: JMP vectors
 stb $FEF4
 stb $FEF7
 ldx #Irq
 stx $FEF8
 ldx #.rti
 stb $FEEE
 stb $FEF1
 stb $FEFA
 stb $FEFD
 stx $FEEF
 stx $FEF2
 stx $FEFB
 ldx #GmNmi
 stx $FEFE
 lda #$FF                           ; no level or overlay yet
 sta wHeld
 ldd #$ACE1
 std <wSndRng
 lda #SCR_A
 sta wDrawBlk
 lda #1                             ; menu choices before the first menu
 sta wDifficulty
 lda #15
 sta wEffectsVol
 sta hSndVol
 jsr SndInit
 clr IRQEN
 lda #$08
 sta IRQEN                          ; vertical border
 lda #$7C                           ; GIME mode, MMU, IRQ, FIRQ, constant page, 32K RAM below ROM space
 sta INIT0
 lda IRQEN
 lda FIRQEN
 lbra Reboot
.rti
 rti
.mmu
 fcb $3C,$34,$35,$3A,$3B,$3D,$3E,$3F ; task 0
 fcb $3C,$30,$31,$3A,$3B,$3D,$3E,$3F ; task 1: draw buffer
.io                                 ; address, value
IOSET macro
 fdb \1
 fcb \2
 endm
 IOSET $FFD9,0                      ; 1.79 MHz
 IOSET $FFDF,0                      ; all RAM
 IOSET INIT1,T0
 IOSET VMODE,$80                    ; graphics, 60 Hz, 1 line a row
 IOSET VRES,$16                     ; 192 lines, 80 bytes, 16 colours
 IOSET VRES+3,0                     ; no vertical scroll
 IOSET VSTART,$C8
 IOSET VSTART+1,0
 IOSET VSTART+2,0
 IOSET PIA0+1,$30                   ; keyboard PIA: A in, B out, no interrupts
 IOSET PIA0,0
 IOSET PIA0+1,$34
 IOSET PIA0+3,$30
 IOSET PIA0+2,$FF
 IOSET PIA0+3,$34
 IOSET PIA1+1,$30                   ; DAC out
 IOSET PIA1,$FE
 IOSET PIA1+1,$34
 IOSET PIA1+3,$3C                   ; sound on
 fdb 0

; B = first block of a bank (BANK_*). Keeps carry, A, X, Y, U.
SetBankB
 stb <wBank
 stb MMU0+3
 stb MMU1+3
 incb
 stb MMU0+4
 stb MMU1+4
 rts

; Menu, then the game from scratch.
Reboot
 orcc #$50
 lds #wStackTop
 clr <hFrame
 clr wPadLive
 clr wPadLatch
 jsr SndInit
 andcc #$AF
 jsr MenuRun                        ; sets wDifficulty / wEffectsVol
 jsr SndInit
 clr wHaveKeys
 clra
 jsr LoadLevel                      ; E1M1
 jsr ClearScreens                   ; (the loader used screen B)
 jsr WpnInit
 jsr HudInit
 jsr HudUpdate
 lda #$A5
 sta <hRnd
 bsr InputReset

Demo
 jsr ProjectScene
 jsr FlipWait                       ; from here the draw buffer may be written
 jsr ClearView
 jsr DrawScene
 jsr DrawWorldObjects
 jsr WpnDraw
 jsr HudBlit
 jsr Flip
; game logic while the flip waits for the border: nothing from here to FlipWait may write to the screen (the
; level change does, behind its own screens)
 jsr CrackTick
 jsr QuickPoll
 jsr UpdateMove
 jsr LevelUpdate
 jsr WpnUpdate
 jsr PickupScan
 jsr CombatUpdate
 jsr HudUpdate
 bra Demo

; No input or time carried over from a menu or intermission.
InputReset
 orcc #$10
 ldx #wAccF
 ldb #6
 jsr Zero
 clr wPadLatch
 clr wWpnLatch
 clr wTurnFrac
 lda <hFrame
 sta <hLastFrame
 andcc #$EF
 rts

; LevelUpdate: the level was finished, A = the next one. The intermission shares the level's blocks, so it runs
; before the next level is read.
NextLevel
 pshs a
 jsr SndStopEnemy
 lda ,s
 jsr InterRun
 puls a
 jsr LoadLevel
 jsr ClearScreens
 jsr HudInit
 clr wFireEvent
 bra InputReset

; ---- interrupt: start of the bottom border, 60 Hz ----
Irq
 lda IRQEN                          ; acknowledge
 ldb #SPLIT_N                       ; menu: the samples until the text's mode. At once: the next is close
 stb <wSplitN
 lda wFlipTo
 beq .nf
 sta VSTART
 clr wFlipTo
.nf
 lda wPalGo
 beq .np
 clr wPalGo
 ldx #wPal
 ldu #PAL
.p
 ldd ,x++
 std ,u++
 cmpu #PAL+16
 bne .p
 lda wPalBord
 sta BORDER
.np
 inc <hFrame
 lda wMusOn
 beq .snd
 lda #VRES_16                       ; menu: the logo's mode
 sta VRES
 jsr MusTick
 bra .keys
.snd
 jsr SndTick
.keys
 bsr KeyScan
 bsr InputSample
 rti

; Keyboard matrix (and the right joystick when it is on) -> wKsPad = pad (JOY_* bits), wKsStr = direct
; strafe keys (bit 6 right, 7 left); digits 1-5 latch in wWpnLatch. The joystick buttons pull keyboard rows
; whatever the column, so they are read first and their rows ignored.
KeyScan
 clr wKsPad
 clr wKsStr
 lda #$FF
 sta PIA0+2
 lda PIA0
 tfr a,b
 orb #$70
 stb wKsMask                        ; rows 0-3 that no button holds
 coma
 anda #$0F
 sta wKsBtn
 clr PIA0+2                         ; any key at all?
 lda PIA0
 coma
 anda wKsMask
 anda #$7F
 sta wKsRow
 jsr CkScan                         ; new presses, for the cheats
 tst wKsRow
 beq .joy
 ldu #KeyTab
.k
 lda ,u+
 beq .joy
 sta PIA0+2
 lda PIA0
 coma
 anda wKsMask
 sta wKsRow
.m
 lda ,u+                            ; row; 0: next column
 beq .k
 ldx ,u++
 bita wKsRow
 beq .m
 tfr x,d
 ora wKsPad
 sta wKsPad
 tstb
 beq .m
 bitb #$C0
 bne .str
 stb wWpnLatch
 bra .m
.str
 orb wKsStr
 stb wKsStr
 bra .m
.joy
 lda wJoyOn
 bne .on
 sta <wJoyN
 sta JoyTab+7                       ; nothing left over for when it is turned on again
 sta JoyTab+15
 lda #$80
 sta JoyTab+3
 sta JoyTab+11
 rts
.on
 lda wKsBtn
 lsra
 bcc .nb1
 ldb #JOY_A
 bsr .bit
.nb1
 lsra
 lsra
 bcc .nb2
 ldb #JOY_B
 bsr .bit
.nb2
 lda #$FF
 sta PIA0+2
 lda <hFrame                        ; the stick: four compares every other tick
 lsra
 bcc .now
 lda #16
 sta <wJoyN
.now                                ; here if the DAC is at 0, else the sound's FIRQ does them when it gets there
 lda wMusOn
 bne .old
.z
 lda <wJoyN
 beq .old
 orcc #$40
 lda <wSndDac
 bne .busy
 bsr JoyCmp
 andcc #$BF
 bra .z
.busy
 andcc #$BF
.old
 ldx #JoyTab
 clrb
.f
 lda 3,x
 bmi .nlo
 orb 2,x
.nlo
 lda 7,x
 bpl .nhi
 orb 6,x
.nhi
 leax 8,x
 cmpx #JoyTab+16
 bne .f
.bit
 orb wKsPad
 stb wKsPad
.ret
 rts

; FIRQ off, the DAC at 0, wJoyN not 0: one of the compares still to do (4 a piece), its result into JoyTab. The stick is compared with the sound
; DAC, and its axis lines also pick what the speaker hears: so the sound is off meanwhile. That is a click at any
; level but 0. Changes A, B, X.
JoyCmp
 ldb <wJoyN
 subb #4
 stb <wJoyN
 ldx #JoyTab
 abx
 lda #$34                           ; sound off
 sta PIA1+3
 ldd ,x
 sta PIA0+1                         ; axis
 stb PIA1                           ; threshold
 mul                                ; settle
 lda PIA0                           ; bit 7: the stick is at or above it
 sta 3,x
 ldb #$34
 stb PIA0+1
 clr PIA1
 ldb #$3C
 stb PIA1+3
 rts
JoyTab                              ; axis, threshold, pad bit, last result: pressed below the first, above the second
 fcb $34,16*4,JOY_LEFT,$80,$34,47*4,JOY_RIGHT,0
 fcb $3C,16*4,JOY_UP,$80,$3C,47*4,JOY_DOWN,0

; column (active low), then row, pad bits, strafe / digit; 0 ends a column, 0 the table
KeyTab
 fcb $FE,$04,JOY_RIGHT,0,$40,JOY_A,0,0                          ; P, Enter
 fcb $FD,$01,0,$80,$10,0,1,0                                    ; A, 1
 fcb $FB,$10,0,2,$40,JOY_START,0,0                              ; 2, Break
 fcb $F7,$04,JOY_DOWN,0,$08,JOY_UP,0,$10,0,3,0                  ; S, up, 3
 fcb $EF,$01,0,$40,$08,JOY_DOWN,0,$10,0,4,0                     ; D, down, 4
 fcb $DF,$08,JOY_LEFT,0,$10,0,5,0                               ; left, 5
 fcb $BF,$08,JOY_RIGHT,0,0                                      ; right
 fcb $7F,$02,JOY_LEFT,0,$04,JOY_UP,0,$08,JOY_A,0,0              ; O, W, space
 fcb 0

; The pad: latch fire / select / start, count held directions (+4 of the GB's 240 Hz ticks).
InputSample
 lda wKsPad
 sta wPadLive
 anda #$D0
 ora wPadLatch
 sta wPadLatch
 lda wKsPad
 ldx #wAccF
 bita #JOY_UP
 beq .u
 bsr Add4
.u
 leax 1,x
 bita #JOY_DOWN
 beq .d
 ldb wQsHeld                        ; the S of Shift+S is not a step backwards
 decb
 beq .d
 bsr Add4
.d
 leax 1,x
 bita #JOY_B                        ; button 2: turns strafe
 beq .turn
 leax 2,x
.turn
 bita #JOY_RIGHT
 beq .r
 bsr Add4
.r
 leax 1,x
 bita #JOY_LEFT
 beq .l
 bsr Add4
.l
 ldx #wAccSR
 lda wKsStr
 bita #$40
 beq .sr
 bsr Add4
.sr
 bita #$80
 beq Add4.ret
 ldx #wAccSL
Add4
 ldb ,x                             ; saturating
 addb #4
 bcc .ok
 ldb #255
.ok
 stb ,x
.ret
 rts

; Once a game frame: hJoy = the pad now plus buttons tapped since the last one; the hold counters move to
; wHold* (clamped) and restart.
ReadJoy
 orcc #$10
 lda wPadLatch
 ora wPadLive
 sta <hJoy
 clr wPadLatch
 lda wWpnLatch
 sta wWpnKey
 clr wWpnLatch
 ldx #wAccF
.c
 lda ,x
 clr ,x+
 cmpa #MAX_HOLD
 bls .ok
 lda #MAX_HOLD
.ok
 sta wHoldF-wAccF-1,x
 cmpx #wAccF+6
 bne .c
 andcc #$EF
 rts

 SECTION "platvars", ram
wKsPad  rmb 1
wKsStr  rmb 1
wKsMask rmb 1
wKsBtn  rmb 1
wKsRow  rmb 1
wJoyOn  rmb 1                       ; Options: read the right joystick
wWpnLatch rmb 1                     ; digit seen since the last frame
wMusOn  rmb 1                       ; the menu's music owns the DAC
