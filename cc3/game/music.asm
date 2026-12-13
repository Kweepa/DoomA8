; Menu music: the A8 tune's stream (tools/cc3_genmusic.py) and envelopes (gbc/music.asm), mixed in software. The
; timer FIRQ adds three square waves and noise into the DAC once every two scan lines, and counts samples to
; switch the menu from 160 x 16 to 320 x 4 below the logo. MusTick runs from the 60 Hz interrupt.
 SECTION "musicdata", res
 INCLUDE "cc3music.inc"

 SECTION "music", res
MUS_BLK equ $33                     ; 4K ring: the hidden screen's second block, seen at $8000 (slot 4)
SAMPLE_T equ 456                    ; timer: two lines of 228 x 279 ns
SPLIT_N equ (262-192+MENU_SPLIT-1)/2
LAST_N  equ 256+SPLIT_N-262/2       ; wSplitN when the next frame's interrupt is due

DacTab                              ; sum of the voices' levels -> DAC
 fcb 0,4,8,12,16,20,24,28,32,36,40,44,48,52,56,60
 fcb 64,68,72,76,80,84,88,92,96,100,104,108,112,116,120,124
 fcb 128,132,136,140,144,148,152,156,160,164,168,172,176,180,184,188
 fcb 192,196,200,204,208,212,216,220,224,228,232,236,240,244,248,252

; The stream from its start, every voice silent.
MusStart
 orcc #$10
 jsr SndInit
 ldx #wMusCol
 ldb #wMusEnd-wMusCol
 jsr Zero
 lda #2
 sta wMusPh
 sta wMusPh+1
 sta wMusPh+2
 ldd #MusTokens
 std wMusFetch
 bsr MusReset
 lda #$80                           ; half a tick of slack either way
 sta wMusAc
 ldx #wM1P
 ldb #wMNV+1-wM1P
 jsr Zero
 lda #1
 sta wMusOn
 ldx #FirqMus
 stx $FEF5
 ldd #SAMPLE_T-2
 stb TIMER+1
 sta TIMER
 lda #$20
 sta FIRQEN
 andcc #$EF
 rts
MusStop
 clr wMusOn
 clr FIRQEN
 jmp DacOff

MusReset
 clr wMusFlags
 clr wMusMlen
 ldd #$8000
 std wMusWr
 rts

; One 60 Hz tick, interrupts off (FIRQ on).
MusTick
 lda #MUS_BLK
 sta MMU0+4
 ldd wMusAc
 addd #MUS_RATE
 std wMusAc
 bcc .hold
 bsr MusStep
.hold
 ldu #0
.env
 lbsr MusEnv
 leau 1,u
 cmpu #3
 bne .env
 lbsr MusOut
 lda <wBank
 inca
 sta MMU0+4
 rts

; One stream tick: mask + changed columns.
MusStep
 lbsr MusNext
 sta wMusMask
 ldx #wMusCol
.col
 lsr wMusMask
 bcc .skip
 lbsr MusNext
 cmpx #wMusCol+5
 bhs .ev
 sta ,x
 bra .skip
.ev
 tfr a,b
 anda #$7F
 sta ,x
 tstb
 bmi .att
 bitb #$40
 bne .skip                          ; gate held, no retrigger
 lda #2                             ; gate off: release
 sta wMusPh-wMusCol-5,x
 bra .skip
.att
 clr wMusPh-wMusCol-5,x
.skip
 leax 1,x
 cmpx #wMusCol+8
 bne .col
 rts

; U = voice: one frame of its envelope, level 0..15 into wMusV. Keeps U.
MusEnv
 lda wMusCol+5,u
 anda #$0F
 lsla
 ldx #MusInst
 ldd a,x
 std wMusAd
 lda wMusPh,u
 beq .atk
 deca
 beq .dec
 clr wMusTgt                        ; release to 0
 tfr b,a
 bra .down
.dec                                ; sustain = (sr >> 4) * 17
 tfr b,a
 lsra
 lsra
 lsra
 lsra
 ldb #17
 mul
 stb wMusTgt
 lda wMusAd
.down
 anda #$0F
 bsr MusDown
 bra .out
.atk
 lda wMusAd
 lsra
 lsra
 lsra
 lsra
 bsr MusSpfGet
 bsr MusAcc
 adda wMusLvl,u
 bcs .top
 sta wMusLvl,u
 cmpa #255
 bne .out
.top
 lda #255
 sta wMusLvl,u
 lda #1
 sta wMusPh,u
.out                                ; v * (volume + 1) >> 4
 lda wMusLvl,u
 lsra
 lsra
 lsra
 lsra
 ldb wEffectsVol
 incb
 mul
 lsrb
 lsrb
 lsrb
 lsrb
 stb wMusV,u
 rts

; A = rate, wMusTgt = floor: decay / release step, in the SID's exponential segments.
MusDown
 ldb wMusLvl,u
 cmpb wMusTgt
 bls .ret
 bsr MusSpfGet
 ldx #.seg
 lda wMusLvl,u
.sh
 cmpa ,x+
 bhs .go
 lsr wMusStp
 ror wMusStp+1
 bra .sh
.go
 bsr MusAcc
 sta wMusTmp
 lda wMusLvl,u
 suba wMusTmp
 bcs .floor
 cmpa wMusTgt
 bhi .set
.floor
 lda wMusTgt
.set
 sta wMusLvl,u
.ret
 rts
.seg fcb $5E,$37,$1B,$0F,$07,0
; A = rate 0..15 -> wMusStp = steps a frame (8.8).
MusSpfGet
 lsla
 ldx #MusSpf
 ldd a,x
 std wMusStp
 rts
; A = whole steps this frame (at most 255), the fraction kept.
MusAcc
 lda wMusFrac,u
 adda wMusStp+1
 sta wMusFrac,u
 lda wMusStp
 adca #0
 bcc .r
 lda #255
.r
 rts

; Phase steps and levels to the mixer.
MusOut
 clr wMusTmp
 ldy #wM1P
 ldu #0
.ch
 lda wMusCol+5,u
 anda #$30
 beq .tone
 cmpa #$20
 bne .off                           ; silent
 lda wMusTmp                        ; noise
 adda wMusV,u
 cmpa #16
 blo .nz
 lda #15
.nz
 sta wMusTmp
.off
 clr 4,y
 bra .next
.tone
 ldb wMusCol,u
 ldx #MusInc
 abx
 abx
 ldd ,x
 std 2,y
 lda wMusV,u
 sta 4,y
.next
 leay 5,y
 leau 1,u
 cmpu #3
 bne .ch
 lda wMusTmp
 sta <wMNV
 rts

; Next decoded stream byte in A. Keeps X, U.
MusNext
 pshs x
.again
 lda wMusMlen
 beq .tok
 dec wMusMlen
 ldx wMusRd                         ; copy from the ring
 ldb ,x+
 pshs b
 tfr x,d
 bsr .wrap
 std wMusRd
 puls a
 bra .put
.tok
 lsr wMusFlags
 bne .bit
 bsr .fetch                         ; flag byte, sentinel in bit 7
 SEC
 rora
 sta wMusFlags
.bit
 bcc .match
 bsr .fetch                         ; literal
.put
 ldx wMusWr
 sta ,x+
 pshs a
 tfr x,d
 bsr .wrap
 std wMusWr
 puls a,x,pc
.match
 bsr .fetch
 sta wMusDl                         ; distance low
 bsr .fetch
 sta wMusTmp
 anda #$0F
 beq .ctl
 adda #2
 cmpa #17
 bne .len
 bsr .fetch
 adda #17
.len
 sta wMusMlen
 lda wMusTmp                        ; read pointer = write pointer - distance
 lsra
 lsra
 lsra
 lsra
 ldb wMusDl
 pshs d
 ldd wMusWr
 subd ,s++
 bsr .wrap
 std wMusRd
 bra .again
.ctl
 lda wMusDl
 bne .end
 ldd wMusFetch                      ; LOOPMARK: the body starts here
 std wMusLoop
 bra .re
.end
 ldd wMusLoop                       ; END: back to the body
 std wMusFetch
.re
 lbsr MusReset
 bra .again
.fetch
 ldx wMusFetch
 lda ,x+
 stx wMusFetch
 rts
.wrap
 anda #$0F
 ora #$80
 rts

; The mixer.
FirqMus
 pshs d,x
 lda FIRQEN                         ; acknowledge
 ldx #DacTab
 ldd <wM1P
 addd <wM1I
 std <wM1P
 bpl .v2
 ldb <wM1V
 abx
.v2
 ldd <wM2P
 addd <wM2I
 std <wM2P
 bpl .v3
 ldb <wM2V
 abx
.v3
 ldd <wM3P
 addd <wM3I
 std <wM3P
 bpl .nz
 ldb <wM3V
 abx
.nz
 ldb <wMNV
 beq .out
 lda <wSndRng                       ; noise: one LFSR step a sample
 lsra
 ror <wSndRng+1
 bcc .q
 eora #$B4
 abx
.q
 sta <wSndRng
.out
 lda ,x
 sta PIA1
 beq .low
 dec <wSplitN
 bne .x
 lda #VRES_TEXT
 sta VRES
.x
 puls d,x
 rti
.low                                ; every voice low: the split as above, then time for a joystick compare
 dec <wSplitN
 bne .joy
 lda #VRES_TEXT
 sta VRES
.joy
 ldb <wMNV                          ; (no time for both that and the noise)
 bne .x
 lda <wJoyN
 beq .x
 lda <wSplitN                       ; nor just before the split or the 60 Hz interrupt: it would make them late
 cmpa #6
 blo .x
 suba #LAST_N-8
 cmpa #16
 blo .x
 jsr JoyCmp
 puls d,x
 rti
VRES_16   equ $16                   ; 192 lines, 80 bytes a row: 16 colours
VRES_TEXT equ $15                   ; and 4

 SECTION "musdp", dp
wM1P    rmb 2                       ; phase, step, level of each voice (this order)
wM1I    rmb 2
wM1V    rmb 1
wM2P    rmb 2
wM2I    rmb 2
wM2V    rmb 1
wM3P    rmb 2
wM3I    rmb 2
wM3V    rmb 1
wMNV    rmb 1                       ; noise level
wSplitN rmb 1                       ; samples to the split

 SECTION "musvars", ram
wMusCol rmb 8                       ; pitch V1-V3, (two unused), envelope byte V1-V3
wMusPh  rmb 3                       ; 0 attack, 1 decay / sustain, 2 release
wMusLvl rmb 3                       ; envelope 0..255
wMusFrac rmb 3
wMusV   rmb 3                       ; level 0..15 this frame
wMusEnd equ *
wMusAc  rmb 2
wMusMask rmb 1
wMusFlags rmb 1
wMusMlen rmb 1
wMusDl  rmb 1
wMusRd  rmb 2
wMusWr  rmb 2
wMusFetch rmb 2
wMusLoop rmb 2
wMusAd  rmb 2                       ; AD, SR
wMusTgt rmb 1
wMusStp rmb 2
wMusTmp rmb 1
