; Room renderer (spec: tools/gbc_room.py, bit-exact with cpc/game/rrender.asm). Mesh indices are scaled
; by the data converter: columns hold wUniq offsets, vertices wCols offsets, edges wVerts offsets.
 SECTION "rrender", res

; X-major line, \1 = row step. zLM = M, zLm = m, X -> first byte. Two pixels a store where they share one.
LXMAJ macro
 lsr <zX0                           ; C = phase
 bcs o@
 lda <zLM                           ; even start: pairs, then a left pixel if the count (M + 1) is odd
 inca
 tfr a,b
 lsra
 sta <zLn
 andb #1
 stb <zMask
 lda <zLM
 lsra                               ; error
 bra p@
o@                                ; odd start: one right pixel, then M / 2 pairs, then maybe a left pixel
 lda <zLM
 tfr a,b
 andb #1
 stb <zMask
 lsra
 sta <zLn
 ldb ,x
 orb #$01
 stb ,x+
 suba <zLm
 bcc q@
 adda <zLM
 leax \1,x
q@
 tst <zLn
 beq t@
p@
 ldb ,x
 orb #$10
 suba <zLm
 bcs u@
 orb #$01
 stb ,x+
 suba <zLm
 bcs v@
d@
 dec <zLn
 bne p@
t@
 tst <zMask
 beq e@
 ldb ,x
 orb #$10
 stb ,x
e@
 lda #T0
 sta INIT1
 rts
u@
 stb ,x
 adda <zLM
 leax \1,x
 ldb ,x
 orb #$01
 stb ,x+
 suba <zLm
 bcc d@
v@
 adda <zLM
 leax \1,x
 dec <zLn
 bne p@
 bra t@
 endm

; Y-major line, \1 = row step. zLM = dx (minor), zLm = dy (major).
LYMAJ macro
 ldb <zLm
 incb
 stb <zLn
 lda <zLm
 lsra
 lsr <zX0
 bcs r@
l@                                ; left pixels
 ldb ,x
 orb #$10
 stb ,x
 leax \1,x
 suba <zLM
 bcs s@
m@
 dec <zLn
 bne l@
 bra e@
s@
 adda <zLm
 dec <zLn
 beq e@
r@
 ldb ,x
 orb #$01
 stb ,x
 leax \1,x
 suba <zLM
 bcs w@
 dec <zLn
 bne r@
e@
 lda #T0
 sta INIT1
 rts
w@
 adda <zLm
 leax 1,x
 dec <zLn
 bne l@
 bra e@
 endm

; A = yaw, X -> sin, |sin|, cos, |cos|. Clobbers D, Y.
Trig
 ldy #SinTab
 tfr a,b
 clra
 leay d,y
 lda ,y
 sta ,x
 bpl .s
 nega
.s
 sta 1,x
 addb #64
 ldy #SinTab
 clra
 leay d,y
 lda ,y
 sta 2,x
 bpl .c
 nega
.c
 sta 3,x
 rts
CamTrig
 lda <wYaw
 ldx #wSin
 bra Trig

; Camera and the room's mesh -> wUniq, wCols, wVerts; no screen access.
ProjectScene
 bsr CamTrig
 ldu wScenePtr
 ldd <wCamX
 std <zCam
 lda wSceneNUX
 ldy #wUniq
 bsr RotUniq
 ldd <wCamZ
 std <zCam
 lda wSceneNUZ
 ldy #wUniq+32
 bsr RotUniq
 lda wSceneNC
 sta <wColN
 lbsr ProjCols
 ldy #wVerts
 lda wSceneNV
 sta <zCount
.v
 ldb ,u+
 ldx #wCols
 abx
 lda ,u+
 clrb
 subd <wCamY
 lbsr FinishVert
 leay 16,y
 dec <zCount
 bne .v
 stu wEdgePtr
 rts

DrawScene                           ; ProjectScene left the edge list in wEdgePtr
 lda wSceneNE
 sta <wEdgeN
 jmp DrawEdges

; A = count, U -> world coordinates, Y -> wUniq records, zCam. Advances U.
RotUniq
 sta <zCount
.l
 lda ,u+
 clrb
 subd <zCam
 std <zN
 ldx #wCos
 lbsr SMul16
 std ,y++
 ldd <zN
 ldx #wSin
 lbsr SMul16
 std ,y++
 dec <zCount
 bne .l
 rts

; wColN columns at U (wUniq offsets of x, z) -> wCols. Advances U.
ProjCols
 ldy #wCols
.col
 ldb ,u+
 ldx #wUniq
 abx
 ldb ,u+
 pshs u
 ldu #wUniq
 leau b,u
 ldd ,x
 subd 2,u
 std ,y                             ; X' = XC - ZS
 ldd 2,x
 addd ,u
 std 2,y                            ; Z' = XS + ZC
 puls u
 tsta
 ble .rear                          ; front <=> Z' >= 256
 lbsr SetRecip
 ldd <zShJ
 std 6,y
 lda <hR
 sta 8,y
 ldd ,y
 lbsr ProjectMul
 addd #CX
 std 4,y
 lda #1
 sta 9,y
 leay 16,y
 dec <wColN
 bne .col
 rts
.rear
 clr 9,y
 leay 16,y
 dec <wColN
 bne .col
 rts

; X = column, Y = vertex record, D = view-space Y.
FinishVert
 std VY,y
 ldd ,x
 std VX,y
 ldd 2,x
 std VZ,y
 lda 9,x
 sta VF,y
 bne .front
 lda #$80                           ; behind the near plane
 sta VOC,y
 rts
.front
 ldd 6,x
 std <zShJ
 lda 8,x
 sta <hR
 ldd 4,x
 std VSX,y
 ldd VY,y
 lbsr ProjectMul
 NEGD
 addd #CY
 std VSY,y
; D = screen y, record Y: VOC and (on screen) the fat coordinates.
StoreVertScreen
 tsta
 bne .off
 cmpb #VIEW_H
 bhs .off
 stb VSY8,y
 ldd VSX,y
 cmpd #VIEW_W
 bhs .off
 lsra
 rorb
 stb VSX8,y
 clr VOC,y
 rts
.off
 leax VSX,y
 bsr Outcode
 stb VOC,y
 rts

; X -> x, y (words) -> B = 1 left, 2 right, 4 top, 8 bottom. Clobbers A.
Outcode
 ldd ,x
 bmi .left
 cmpd #VIEW_W
 blo .in
 ldb #2
 bra .y
.left
 ldb #1
 bra .y
.in
 clrb
.y
 lda 2,x
 bmi .top
 bne .bot
 lda 3,x
 cmpa #VIEW_H
 blo .ok
.bot
 orb #8
.ok
 rts
.top
 orb #4
 rts

; Near-clip, screen-clip and draw wEdgeN edges at wEdgePtr from wVerts.
DrawEdges
 lda <wEdgeN
 beq .none
 sta <zCount
 ldu <wEdgePtr
.edge
 lda #wVerts/256
 ldb ,u+
 tfr d,x
 ldb ,u+
 tfr d,y
 lda VOC,x
 ora VOC,y
 bne .slow
 ldd VSX8,x
 std <zX0
 ldd VSX8,y
 std <zX1
 pshs u
 lbsr DrawLine
 puls u
.next
 dec <zCount
 bne .edge
.none
 rts
.slow
 lda VOC,x
 anda VOC,y
.behind
 bmi .both
 bne .next                          ; same side outside
 pshs u
 stx <zVa
 sty <zVb
 ldu #wPts
 bsr PointFor
 ldx <zVb
 ldy <zVa
 ldu #wPts+4
 bsr PointFor
 lbsr ClipDraw
.drawn
 puls u
 bra .next
; Both ends behind the near plane. A vertical edge 1/8 to 1 unit ahead (a crate corner at the eye) still
; crosses the view: project it with everything times 8.
.both
 ldd VX,x
 cmpd VX,y
 bne .next
 ldd VZ,x
 cmpd VZ,y
 bne .next
 tsta
 bne .next                          ; Z' < 0
 cmpb #32
 blo .next
 pshs u
 ldu #wPts
 stx <zVa
 sty <zVb
 bsr Times8
 lbsr SetRecip
 ldx <zVa
 ldd VX,x
 bsr Near8
 addd #CX
 std ,u
 std 4,u
 ldx <zVa
 bsr .y8
 std 2,u
 ldx <zVb
 bsr .y8
 std 6,u
 lbsr ClipDraw
 bra .drawn
.y8
 ldd VY,x
 bsr Near8
 NEGD
 addd #CY
 rts

; D limited to +-512 (further out is off the screen at Z' < 256), times 8, projected. Keeps X, Y, U.
Near8
 cmpd #512
 ble .lo
 ldd #512
.lo
 cmpd #-512
 bge .ok
 ldd #-512
.ok
 bsr Times8
 lbra ProjectMul
Times8
 lslb
 rola
 lslb
 rola
 lslb
 rola
 rts

; X = vertex, Y = the other end, U -> x, y words.
PointFor
 lda VF,x
 beq NearClip
 ldd VSX,x
 std ,u
 ldd VSY,x
 std 2,u
 rts
; X behind, Y in front: clip to z = 256.
NearClip
 ldd #256
 subd VZ,x
 std <zN
 ldd VZ,y
 subd VZ,x
 std <zD
 lbsr LerpT
 ldd VX,y
 subd VX,x
 lbsr LerpMul
 addd VX,x
 pshs x
 ldx #FocalK
 lbsr SMul16
 addd #CX
 std ,u
 ldx ,s
 ldd VY,y
 subd VY,x
 lbsr LerpMul
 addd VY,x
 ldx #FocalK
 lbsr SMul16
 NEGD
 addd #CY
 std 2,u
 puls x,pc
FocalK fcb FOCAL_HALF,FOCAL_HALF

; wPts = x0 y0 x1 y1: 16-bit Cohen-Sutherland, then DrawLine.
ClipDraw
 lda #8
 sta <zGuard
.iter
 ldx #wPts
 bsr Outcode
 stb <zOc
 ldx #wPts+4
 lbsr Outcode
 bitb <zOc
 bne .ret
 lda <zOc
 bne .pout
 tstb
 beq .draw
 stb <zOc                           ; swap the ends
 ldd <wPts
 ldx <wPts+4
 stx <wPts
 std <wPts+4
 ldd <wPts+2
 ldx <wPts+6
 stx <wPts+2
 std <wPts+6
.pout
 lda <zOc
 lsra
 bcs .left
 lsra
 bcs .right
 lsra
 bcs .top
 ldd #VIEW_H-1
 bra .cy
.top
 ldd #0
.cy
 std <zBnd                          ; point 0 against y
 subd <wPts+2
 std <zN
 ldd <wPts+6
 subd <wPts+2
 std <zD
 lbsr LerpT
 ldd <wPts+4
 subd <wPts
 lbsr LerpMul
 addd <wPts
 std <wPts
 ldd <zBnd
 std <wPts+2
 bra .next
.left
 ldd #0
 bra .cx
.right
 ldd #VIEW_W-1
.cx
 std <zBnd
 subd <wPts
 std <zN
 ldd <wPts+4
 subd <wPts
 std <zD
 lbsr LerpT
 ldd <wPts+6
 subd <wPts+2
 lbsr LerpMul
 addd <wPts+2
 std <wPts+2
 ldd <zBnd
 std <wPts
.next
 dec <zGuard
 bne .iter
.ret
 rts
.draw
 ldd <wPts                          ; x / 2 fits a byte
 lsra
 rorb
 lda <wPts+3
 stb <zX0
 sta <zY0
 ldd <wPts+4
 lsra
 rorb
 lda <wPts+7
 stb <zX1
 sta <zY1
; fall through

; zX0 zY0 zX1 zY1 (fat pixels, inside the view), pen 1. Task 1 while it draws. Clobbers all.
; Bresenham: error = M / 2, M + 1 pixels, step the minor axis when error - m borrows.
DrawLine
 lda #T1
 sta INIT1
 lda <zX1
 suba <zX0
 bhs .ord
 nega
 ldx <zX0                           ; left end first
 ldu <zX1
 stu <zX0
 stx <zX1
.ord
 ldx #RowTab
 ldb <zY0
 abx
 abx
 ldx ,x                             ; row address of y0 in W1, at the view's first byte
 tsta
 lbeq VLine
 ldb <zX0                           ; + x0 / 2
 lsrb
 abx
 ldb <zY1
 subb <zY0
 bhs .down
 negb
 std <zLM                           ; M (dx), m (dy)
 cmpb <zLM
 bhi YUp
 LXMAJ -ROWB
.down
 std <zLM
 cmpb <zLM
 bhi YDown
 LXMAJ ROWB

; Y-major: zLM = dx, zLm = dy on entry.
YUp
 LYMAJ -ROWB
YDown
 LYMAJ ROWB

; Vertical: X = row of y0.
VLine
 ldb <zX0
 lda #$10
 lsrb
 bcc .m
 lda #$01
.m
 abx
 sta <zMask
 lda <zY1
 suba <zY0
 bhs .d
 nega
 ldb <zX0
 lsrb
 ldx #RowTab                        ; start at the upper end
 pshs b
 ldb <zY1
 abx
 abx
 ldx ,x
 puls b
 abx
.d
 inca
.three
 suba #3
 bcs .tail
 ldb ,x
 orb <zMask
 stb ,x
 ldb ROWB,x
 orb <zMask
 stb ROWB,x
 leax 2*ROWB,x
 ldb ,x
 orb <zMask
 stb ,x
 leax ROWB,x
 bra .three
.tail
 adda #3
 beq LineOut
.t
 ldb ,x
 orb <zMask
 stb ,x
 leax ROWB,x
 deca
 bne .t
LineOut
 lda #T0
 sta INIT1
 rts
