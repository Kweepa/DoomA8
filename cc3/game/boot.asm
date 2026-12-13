; Boot track (34): Disk BASIC's DOS command loads it at $2600 and jumps to $2602 if it starts with "OS". Moves
; itself to block $33, reads and unpacks the fixed banks, then jumps to Boot in the resident code.
 SECTION "boot", boot
LD_BLK  equ $33
LD_SRC  equ $A000                   ; packed data: blocks $30, $31 at slots 5, 6
 fcb 'O,'S
 orcc #$50
 lds #$2600
 sta $FFD8
 clra
 tfr a,dp
 ldx #MMU0                          ; as BASIC leaves it
 lda #$38
.m
 sta 8,x
 sta ,x+
 inca
 cmpa #$40
 bne .m
 ldx #.io
.i
 ldu ,x++
 beq .text
 lda ,x+
 sta ,u
 bra .i
.text                               ; 32-column screen: a line while it loads
 lda PIA1+2                         ; GM0: real lower case, not inverse capitals
 ora #$10
 sta PIA1+2
 ldx #$0400
 lda #$60
.c
 sta ,x+
 cmpx #$0600
 bne .c
 ldx #.msg
 ldu #$0400+7*32+2
.t
 lda ,x+
 beq .move
 sta ,u+
 bra .t
.move
 lda #LD_BLK
 sta MMU0+2
 ldx #$2000
 ldu #$4000
.v
 ldd ,x++
 std ,u++
 cmpx #$4000
 bne .v
 lda #LD_BLK
 sta MMU0+1                         ; from here on this is the copy
 ldd #SCR_A*256+SCR_A+1
 std MMU0+5
 lda #$7E
 sta $FEFD
 ldx #LdNmi
 stx $FEFE
 ldy #LdDir
.next
 ldb ,y                             ; blocks
 beq .run
 cmpb #$38
 bne .show
 ldx #PAL                           ; the text screen goes: black
.b
 clr ,x+
 cmpx #PAL+16
 bne .b
.show
 ldd ,y++
 std MMU0+3
 lda 4,y                            ; sectors, first
 sta LdCnt
 ldd 2,y
 ldx #LD_SRC
 pshs y
 jsr LdRd
 puls y
 ldu ,y
 leay 5,y
 pshs y
 ldx #LD_SRC
 jsr LdUnpack
 puls y
 bra .next
.run
 clr DSKREG
 ldd #$3D3E
 std MMU0+5
 lda #$3C
 sta MMU0
 jmp Boot
.io
 IOSET INIT1,T0
 IOSET VMODE,0
 IOSET VRES,0
 IOSET VRES+3,$0F
 IOSET VSTART,$E0
 IOSET VSTART+1,0
 IOSET INIT0,$CC
 fdb 0
.msg                                ; VDG codes: Init DOOM refresh daemon...
 fcb 'I,'n-$60,'i-$60,'t-$60,$60
 fcb 'D,'O,'O,'M,$60
 fcb 'r-$60,'e-$60,'f-$60,'r-$60,'e-$60,'s-$60,'h-$60,$60
 fcb 'd-$60,'a-$60,'e-$60,'m-$60,'o-$60,'n-$60,$6E,$6E,$6E
 fcb 0
; blocks at W2, address there, first sector, sectors (tools/cc3_dsk.py fills in the last two)
LDENT macro
 fcb \1,\2
 fdb \3,0
 fcb 0
 endm
LdDir
 LDENT $36,$37,W2
 LDENT $3A,$3B,W2
 LDENT $3C,$3C,W2+__lowstart
 LDENT $3D,$3E,W2
 LDENT $3F,$3F,W2
 LDENT $38,$39,W2
 fcb 0
 FDCODE Ld
 FDVARS Ld
