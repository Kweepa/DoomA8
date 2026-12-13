; Sound effects on the 6-bit DAC (gbc/sound.asm, src/playsound.asm). Three channels: 0 player, 1 enemy,
; 2 world; a higher or equal priority preempts; one envelope byte a 60 Hz tick. A byte is a PC-speaker
; divisor (19886 / byte Hz). One voice is heard at a time: the running channel with the highest priority
; whose tick is not a gap; with none, the chainsaw / lift noise. The GIME timer interrupt (FIRQ) toggles the
; DAC every half period (byte * 90 ticks of 279 ns, split in 2 or 3 above the 12-bit timer's range).
 SECTION "sounddata", res
 INCLUDE "sound.inc"

 SECTION "sound", res
; Per channel, 8 bytes at wSnd: staged block (word, 0 none), its priority, the running priority (0 idle),
; ticks left, next byte (word).
SReq    equ 0
SRP     equ 2
SPri    equ 3
SLeft   equ 4
SPtr    equ 5

; A = SND_* id. Stages it on the effect's channel unless a higher priority one is staged. Keeps X, Y, U.
PlaySound
 pshs x,u
 tfr a,b
 ldx #SndTable
 abx
 abx
 ldx ,x                             ; block: ticks, channel, priority, bytes
 ldb 1,x
 lslb
 lslb
 lslb
 ldu #wSnd
 leau b,u
 lda 2,x
 ldb SReq,u
 beq .set
 cmpa SRP,u
 blo .out                           ; the staged one outranks this
.set
 sta SRP,u
 stx SReq,u
.out
 puls x,u,pc

; Silence, clear the state, take the Options volume.
SndInit
 clr FIRQEN
 ldx #wSnd
 ldb #wSndEnd-wSnd
 jsr Zero
 lda wEffectsVol
 sta hSndVol
 ldx #FirqTone
 stx $FEF5
 bra DacOff
; Level loads: stop the enemy channel only.
SndStopEnemy
 clr hElevMov
 orcc #$10
 ldx #wSnd+8
 ldb #8
 jsr Zero
 andcc #$EF
 rts

; Interrupt, 60 Hz: commit staged effects, one tick per channel, program the timer.
SndTick
 clr wSnBest
 clr wSnByte
 ldu #wSnd
.ch
 ldx SReq,u
 beq .step
 ldd #0
 std SReq,u
 lda 2,x
 cmpa SPri,u
 blo .step                          ; the running one outranks it
 sta SPri,u
 lda ,x
 sta SLeft,u
 leax 3,x
 stx SPtr,u
.step
 lda SLeft,u
 bne .run
 clr SPri,u
 bra .next
.run
 dec SLeft,u
 ldx SPtr,u
 ldb ,x+
 stx SPtr,u
 tstb
 beq .next                          ; a gap
 lda SPri,u
 cmpa wSnBest
 bls .next
 sta wSnBest
 stb wSnByte
.next
 leau 8,u
 cmpu #wSnd+24
 bne .ch
 inc hSndTick
 lda wSnByte
 lbeq SndNoise
 ldb #1                             ; tone: timer = byte * 90 / divider
 cmpa #46
 blo .d1
 incb
 cmpa #92
 blo .d2
 incb
 stb wSnDiv
 ldb #30
 bra .set
.d2
 stb wSnDiv
 ldb #45
 bra .set
.d1
 stb wSnDiv
 ldb #90
.set
 mul
 std wSnTim
 lda hSndVol                        ; amplitude: volume * 17, whole DAC steps
 ldb #17
 mul
 andb #$FC
 stb <wSndAmp
 ldx #FirqTone
; X = handler, wSnTim, wSnDiv set: run it. (GIME: the timer counts two more than it is given.)
SndStart
 ldb <wSndAmp
 beq SndOff
 ldd wSnTim
 subd #2
 cmpx $FEF5
 bne .go
 cmpd wSnOld
 beq .same                          ; same pitch: leave the phase alone
.go
 std wSnOld
 stx $FEF5
 stb TIMER+1
 sta TIMER
 lda wSnDiv
 sta <wSndCnt
.same
 lda wSnDiv                         ; (bytes 64 and 96 share a timer value)
 sta <wSndDiv
 lda #$20
 sta FIRQEN
 rts
SndOff
 clr FIRQEN
 ldd #$FFFF
 std wSnOld
DacOff
 clr <wSndDac
 clr PIA1
 rts

; Noise filler: chainsaw out: fire held = bite (a hit, pitch from the saw LFSR) or the rattle (every other
; tick); not held = idle (two on, two off). A moving lift overrides idle and rattle, only the bite the lift.
NOISE_BITE equ 9                    ; AY noise periods (16 us), as the CPC
NOISE_FIRE equ 15
NOISE_IDLE equ 31
NOISE_ELEV equ 28
SndNoise
 lda wWpnCur
 cmpa #WPN_SAW
 bne .elev
 lda wPadLive
 anda #JOY_A
 beq .sawq
 ldb hSawBite
 bne .bite
.sawq
 ldb hElevMov
 bne .elev
 tsta
 beq .idle
 lda hSndTick
 lsra
 bcc SndOff
 ldd #NOISE_FIRE*256+NZ_V_FIRE
 bra .on
.idle
 lda hSndTick
 bita #2
 beq SndOff
 ldd #NOISE_IDLE*256+NZ_V_IDLE
 bra .on
.bite
 lda hSawRng
 bne .rng
 lda #$7B
.rng
 lsla
 bcc .tap
 eora #NZ_RNG_TAP
.tap
 sta hSawRng
 anda #7
 adda #NOISE_BITE
 ldb #NZ_V_BITE
 bra .on
.elev
 lda hElevMov
 beq SndOff
 ldd #NOISE_ELEV*256+NZ_V_ELEV
.on                                 ; A = period, B = level of 15
 pshs b
 ldb #57
 mul
 std wSnTim
 puls a
 ldb hSndVol
 mul
 andb #$FC
 stb <wSndAmp
 ldx #FirqNoise
 bra SndStart

; GIME timer. DP is 0 throughout the game.
FirqTone
 pshs a
 lda FIRQEN                         ; acknowledge
 dec <wSndCnt
 bne .x
 lda <wSndDiv
 sta <wSndCnt
 lda <wSndDac
 beq .up
 clra
 bra FirqLow
.up
 lda <wSndAmp
 sta <wSndDac
 sta PIA1
.x
 puls a
 rti
FirqNoise
 pshs a
 lda FIRQEN
 lda <wSndRng                       ; 16-bit LFSR; its output bit gates the level
 lsra
 ror <wSndRng+1
 bcc .z
 eora #$B4
 sta <wSndRng
 lda <wSndAmp
 sta <wSndDac
 sta PIA1
 puls a
 rti
.z
 sta <wSndRng
 clra
FirqLow                             ; the DAC to 0: time for a joystick compare
 sta <wSndDac
 sta PIA1
 lda <wJoyN
 beq .r
 pshs b,x
 jsr JoyCmp
 puls b,x
.r
 puls a
 rti

 SECTION "soundvars", ram
wSnd    rmb 24
hSndTick rmb 1
hSawBite rmb 1                      ; the last chainsaw swing hit
hSawRng rmb 1
wSnBest rmb 1
wSnByte rmb 1
wSnDiv  rmb 1
wSnTim  rmb 2
wSnOld  rmb 2
wSndEnd equ *
hSndVol rmb 1                       ; effects volume 0..15
