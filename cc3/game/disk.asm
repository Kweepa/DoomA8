; Disk: sectors straight from the WD1773 (no Disk BASIC after the boot track) and the unpacker. The code is a
; macro because the boot track needs its own copy (boot.asm). tools/cc3_dsk.py lays out the disk, packs the
; images and fills in DiskDir.
DSKREG  equ $FF40                   ; 7 halt enable, 5 double density, 3 motor, 0 drive 0
FDCMD   equ $FF48                   ; command / status
FDTRK   equ $FF49
FDSEC   equ $FF4A
FDDATA  equ $FF4B
DSK_ON  equ $29

; \1 = label prefix. Interrupts masked throughout; the 1773 is only touched at 0.89 MHz.
FDCODE macro
; D = first sector (18 a track, track 17 left out), \1Cnt = sectors, X = destination. The motor stays on.
; \1Wr set: writes instead. \1Try = 0: tries for ever; else that often, carry = it failed.
\1Rd
 std \1Lsn
 stx \1Dst
 sta $FFD8
 lda #DSK_ON
 sta DSKREG
 tst \1On
 bne sec@
 inc \1On
 ldx #0                             ; spin up: 0.6 s
spin@ leax -1,x
 bne spin@
home@ lda #3                        ; restore
 bsr \1Cmd
sec@ ldd \1Lsn
 ldx #0
div@ subd #18
 blo rem@
 leax 1,x
 bra div@
rem@ addb #19
 stb FDSEC
 tfr x,d
 cmpb #17                           ; the directory track
 blo trk@
 incb
trk@ cmpb FDTRK
 beq on@
 stb FDDATA
 lda #$17                           ; seek, verify
 bsr \1Cmd
on@ lda FDCMD                       ; clears a pending interrupt
 ldx \1Dst
 ldy #0
 inc \1Nf
 tst \1Wr
 bne wr@
 lda #$80                           ; read sector
 sta FDCMD
 exg a,a
 exg a,a
 lda #DSK_ON+$80
 ldb #2
drq@ bitb FDCMD
 bne byte@
 leay -1,y
 bne drq@
none@ clr \1Nf                      ; nothing at all: give up on the command
 lda #$D0
 sta FDCMD
 exg a,a
 exg a,a
 bra err@
wr@ lda #$A0                        ; write sector
 sta FDCMD
 exg a,a
 exg a,a
 lda #DSK_ON+$80
 ldb FDTRK
 cmpb #22
 blo pre@
 ora #$10                           ; precompensation on the inner tracks
pre@ ldb #2
wdrq@ bitb FDCMD
 bne wbyte@
 leay -1,y
 bne wdrq@
 bra none@
wbyte@ ldb ,x+
 stb FDDATA
 sta DSKREG
 bra wbyte@
byte@ ldb FDDATA                    ; halted until each byte is there; the NMI at the end breaks out
 stb ,x+
 sta DSKREG
 bra byte@
\1Nmi
 tst \1Nf
 beq rti@
 clr \1Nf
 leas 12,s
 lda #DSK_ON
 sta DSKREG
 lda FDCMD
 tst \1Wr
 beq rd@
 bita #$40                          ; write protected
 bne err@
rd@ anda #$1C                          ; not found, CRC, lost data
 bne err@
 stx \1Dst
 ldx \1Lsn
 leax 1,x
 stx \1Lsn
 dec \1Cnt
 bne sec@
 clrb
out@ sta $FFD9
 lsrb
 rts
err@ lda \1Try
 beq home@
 dec \1Try
 bne home@
 ldb #1
 bra out@
rti@ rti
\1Cmd
 sta FDCMD
 lda #20
dly@ deca
 bne dly@
 ldy #0
busy@ lda FDCMD
 lsra
 bcc idle@
 leay -1,y                          ; over a second: no disk
 bne busy@
 lda #$D0
 sta FDCMD
idle@ rts

; X = packed, U = destination. Flag bits, first in bit 7: 1 = a byte; 0 = a word, distance * 16 + length - 3
; (15: one more byte to add); distance 0 ends.
\1Unpack
 clr \1Fl
next@ lsl \1Fl
 bne bit@
 lda ,x+
 orcc #1
 rola
 sta \1Fl
bit@ bcc match@
 lda ,x+
 sta ,u+
 bra next@
match@ ldd ,x++
 pshs b
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 std \1Lsn
 beq end@
 tfr u,d
 subd \1Lsn
 tfr d,y
 puls b
 andb #15
 cmpb #15
 bne len@
 addb ,x+
len@ addb #3
copy@ lda ,y+
 sta ,u+
 decb
 bne copy@
 bra next@
end@ puls b,pc
 endm

FDVARS macro
\1Lsn rmb 2
\1Dst rmb 2
\1Cnt rmb 1
\1On rmb 1                          ; motor up to speed, head position known
\1Nf rmb 1                          ; NMI expected
\1Fl rmb 1
\1Wr rmb 1                          ; write
\1Try rmb 1
 endm

 SECTION "disk", res
 FDCODE Gm

; A = level 0..7 or an overlay (OV_*): into W1's blocks, unless it is what they hold. Screen B takes the packed
; data and is blank afterwards, so the screen must be black or showing A.
LevelLoad
 cmpa wHeld
 beq .ret
 sta wHeld
.q
 ldb wSnBest                        ; let the last sounds end
 beq .go
 jsr WaitVSync
 bra .q
.go
 orcc #$50
 jsr SndInit
 ldb <wBank
 pshs b
 ldb #SCR_B
 jsr SetBankB
 ldb wHeld
 bsr DskGet
 ldu #W1
 jsr GmUnpack
 ldx #OV_SCR
 jsr OvClear
 puls b
 jsr SetBankB
 andcc #$AF
.ret
 rts

; B = DiskDir entry: its packed data to W2. -> X = it. Interrupts masked.
DskGet
 ldx #DiskDir
 abx
 abx
 abx
 lda 2,x
 sta GmCnt
 ldd ,x
 ldx #W2
 jsr GmRd
 clr DSKREG
 clr GmOn
 ldx #W2
 rts

; The intermission's map into screen B, through screen A (shown, at W2, left blank): everything must be black.
MapLoad
 orcc #$50
 jsr SndInit
 ldb #OV_MAP
 bsr DskGet
 lda #T1                            ; screen B is the draw buffer
 sta INIT1
 ldu #W1
 jsr GmUnpack
 lda #T0
 sta INIT1
 ldx #OV_SCR
 jsr OvClear
 andcc #$AF
 rts

DiskDir rmb 11*3                    ; first sector, sectors

 SECTION "diskvars", ram
 FDVARS Gm
wHeld   rmb 1
