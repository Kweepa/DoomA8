; Typed cheats: cpc/game/cheats.asm (A8 src/cheats.asm). "id" then dqd (god mode on / off), kfa (keys, all weapons,
; full ammo and armour) or map + two digits (episode 1, map 1-8). Keys pressed in between are ignored.
; The key scan (interrupt, platform.asm) queues each newly pressed key as column * 8 + row of the matrix;
; CheatRun, once a game frame from QuickPoll (qsave.asm), runs the matchers over the queued codes.
CK_RING equ 8                       ; keys per game frame (a power of two)
CK_I    equ 1*8+1
CK_D    equ 4*8+0
CK_KFA  equ 9                       ; CheatPoll's results past the levels 1-8
CK_GODON equ 10                     ; (>= CK_GODON: said, no level change)
CK_GODOFF equ 11

 SECTION "cheats", res
; Kept with the code (resident RAM): 27 more bytes of variables would push the low tables up a page.
wCkPrev fcb 0,0,0,0,0,0,0,0         ; rows down at the last scan, a byte a column
wCkQ    fcb 0,0,0,0,0,0,0,0         ; CK_RING
wCkHead fcb 0                       ; keys queued so far (mod 256)
wCkTail fcb 0                       ; and taken
wCkCode fcb 0
wCkPhase fcb 0                      ; 0 idle, 1 got "i", 2 got "id"
wCkGod  fcb 0                       ; each suffix's next letter in CkLetters
wCkKfa  fcb 0
wCkMap  fcb 0                       ; 9: episode digit next, 10: map digit
wCkEp   fcb 0
wGod    fcb 0                       ; 1: PlayerDamage does nothing

; Interrupt, from KeyScan. wKsRow = 0: no key is down. A key a joystick button hides (wKsMask) keeps its state.
CkScan
 ldx #wCkPrev
 clr wCkCode
 ldb #$FE                           ; column, active low
.col
 clra
 tst wKsRow
 beq .new
 stb PIA0+2
 lda PIA0
 coma
 anda wKsMask
 anda #$7F
.new
 pshs b
 pshs a
 eora ,x
 anda ,s                            ; down now, not before
 beq .keep
 ldb wCkCode
.bit
 lsra
 bcc .next
 pshs a,b
 lda wCkHead
 inc wCkHead
 anda #CK_RING-1
 ldu #wCkQ
 stb a,u
 puls a,b
.next
 incb
 tsta
 bne .bit
.keep
 lda wKsMask
 coma
 anda ,x
 ora ,s+
 sta ,x+
 lda wCkCode
 adda #8
 sta wCkCode
 puls b
 orcc #1
 rolb
 cmpx #wCkPrev+8
 bne .col
 rts

; Once a game frame: the matchers, then what they asked for.
CheatRun
 bsr CheatPoll
 tsta
 beq .ret
 cmpa #CK_KFA
 bhs .said
 deca                               ; a level: the loadout and the keys stay
 pshs a
 jsr AllBlack
 jsr SndStopEnemy
 puls a
 jsr LoadLevel
 jsr ClearScreens
 jsr HudInit
 clr wFireEvent
 jsr HudUpdate
 ldu #CkMsgMap
 jmp QsDone
.said
 ldu #CkMsgKfa
 ldb #SND_WPNUP
 cmpa #CK_KFA
 beq .play
 ldu #CkMsgGodOn
 ldb #SND_ITEMUP
 cmpa #CK_GODON
 beq .play
 ldu #CkMsgGodOff
.play
 pshs b
 FARC MsgShow,BANK_LOGIC
 puls a
 jmp PlaySound
.ret
 rts

; -> A = 0 nothing, 1-8 warp to that level, CK_KFA / CK_GODON / CK_GODOFF done.
CheatPoll
.next
 lda wCkHead
 suba wCkTail
 beq .ret                           ; nothing queued
 cmpa #CK_RING
 bls .get
 lda wCkHead                        ; overrun: keep the newest
 suba #CK_RING
 sta wCkTail
.get
 lda wCkTail
 inc wCkTail
 anda #CK_RING-1
 ldx #wCkQ
 ldb a,x                            ; B = key code
 lda wHP
 beq .dead                          ; no typing while dead
 lda wCkPhase
 bne .gotI
 cmpb #CK_I
 bne .next
.setI
 lda #1
 sta wCkPhase
 bra .next
.gotI
 deca
 bne .after
 cmpb #CK_D
 bne .next
 bsr CkClearSuf
 lda #2
 sta wCkPhase
 bra .next
.after
 cmpb #CK_I                         ; another I restarts the prefix
 bne .suf
 bsr CkClearSuf
 bra .setI
.dead
 clr wCkPhase
 bra .next
.suf                                ; the three suffixes run side by side; a miss does not reset one
 ldy #wCkGod
 lda #3                             ; its end: wCkGod < 3, wCkKfa < 6, wCkMap < 9 + 2 digits
 bsr CkStep
 beq CkGod
 ldy #wCkKfa
 lda #6
 bsr CkStep
 beq CkKfa
 lda wCkMap
 cmpa #9
 bhs .digit
 ldy #wCkMap
 lda #9
 bsr CkStep
 bra .next
.digit
 ldx #CkDigits
 lda #1
.find
 cmpb ,x+
 beq .found
 inca
 cmpa #10
 blo .find
 bra .next
.found
 ldb wCkMap
 cmpb #9
 bne .second
 sta wCkEp
 inc wCkMap
 bra .next
.second
 clr wCkPhase
 ldb wCkEp
 decb
 bne .next                          ; episode 1 only
 cmpa #MAP_NLEVELS
 bhi .next
.ret
 rts

; Y = a suffix's index into CkLetters, A = its end, B = key: advance on a match. Z = it just completed.
CkStep
 pshs a
 lda ,y
 ldx #CkLetters
 cmpb a,x
 bne .no
 inc ,y
 lda ,y
 cmpa ,s+
 rts
.no
 leas 1,s
 andcc #$FB
 rts

CkClearSuf
 clr wCkGod
 lda #3
 sta wCkKfa
 lda #6
 sta wCkMap
 rts

CkGod
 clr wCkPhase
 lda wGod
 eora #1
 sta wGod
 beq .off
 lda #CK_GODON
 rts
.off
 lda #CK_GODOFF
 rts

CkKfa
 clr wCkPhase
 lda #HAVE_SHOT+HAVE_CHAIN+HAVE_ROCKET+HAVE_PIST+HAVE_SAW+1 ; and the fist
 sta wHaveWpn
 lda #200                           ; A8 AMMO_BULLETS_MAX / _SHELLS_ / _GRENADES_, PLAYER_ARMOUR_MAX
 sta wAmmoBul
 sta wArmor
 lda #100
 sta wAmmoShl
 sta wAmmoRkt
 lda #1
 sta wArmorKind
 lda #HAVE_YELLOW+HAVE_BLUE+HAVE_RED
 sta wHaveKeys
 lda #CK_KFA
 rts

CkLetters
 fcb CK_D,1*8+2,CK_D                ; D Q D
 fcb 3*8+1,6*8+0,1*8+0              ; K F A
 fcb 5*8+1,1*8+0,0*8+2              ; M A P
CkDigits                            ; 1..9
 fcb 1*8+4,2*8+4,3*8+4,4*8+4,5*8+4,6*8+4,7*8+4,0*8+5,1*8+5
CkMsgMap fcn "change map"
CkMsgGodOn fcn "godmode on"
CkMsgGodOff fcn "godmode off"
CkMsgKfa fcn "keys, full ammo"
