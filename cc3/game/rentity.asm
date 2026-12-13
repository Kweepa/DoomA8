; Entity meshes (spec: tools/gbc_entity.py, bit-exact with cpc/game/rentity.asm). The caller maps the
; bank holding the mesh.
 SECTION "rentity", res

; D = view-space accumulator term: A = |l|, B = |trig| -> D = (|l| * |trig|) >> 3
EMUL macro
 mul
 lsra
 rorb
 lsra
 rorb
 lsra
 rorb
 endm

; Draw one entity instance. Clobbers everything.
DrawEntity
 ldd <wEntOX
 subd <wCamX
 std <wEntAX
 ldd <wEntOZ
 subd <wCamZ
 std <wEntAZ
 lbsr CamTrig
 ldx #wCos
 ldd <wEntAX                        ; X0 = dx * cos - dz * sin
 lbsr SMul16
 std <wEntX0
 ldd <wEntAZ
 lbsr SMul16
 std <wEntZ0
 ldx #wSin
 ldd <wEntAX                        ; Z0 = dx * sin + dz * cos
 lbsr SMul16
 addd <wEntZ0
 std <wEntZ0
 ldd <wEntAZ
 lbsr SMul16
 std <zMv
 ldd <wEntX0
 subd <zMv
 std <wEntX0
 ldd <wEntOY
 subd <wCamY
 std <wEntY0
; cull: zt = Z0 + margin * 256; behind (zt < 256) or |X0| > zt * k -> skip. 112 wide, the view's edge is at
; 45 degrees: k = 1 and the margin is radius * sqrt 2 (here 1.5); the bare radius loses big crates near their
; corners. 160 wide, the edge is at 160 / 117 = 1.368: k = 1.375, and 1.5 * k is over the 1.694 it takes.
 lda <wEntRadius
.cone
 lsra
 adda <wEntRadius
 adda <wEntZ0
 bvc .zt
 lda #$7F
.zt
 ldb <wEntZ0+1
 tsta
 ble .ret
 std <zN
 ifgt VIEW_FAT-112
 lsra                               ; zN * 11 / 8, unsigned
 rorb
 lsra
 rorb
 std <zMv
 lsra
 rorb
 addd <zMv
 addd <zN
 std <zN
 endif
 ldd <wEntX0
 bpl .xp
 NEGD
.xp
 cmpd <zN
 bhi .ret
 lda #1
 sta <wEntDrawn                     ; wVerts is this object's from here
 lda <wYaw
 adda <wEntYaw
 ldx #wEntSin
 lbsr Trig
 lda <wEntNE
 sta <wEdgeN
 ldx <wEntEP
 stx <wEdgePtr
 ldu <wEntVP
 lda <wEntNUX
 lbne DrawShared
; ---- flat meshes (enemies): x, y, z per vertex, shift 4 ----
 ldy #wVerts
 lda <wEntNV
 sta <zCount
.vert
 ldd <wEntX0
 std <wEntX
 ldd <wEntZ0
 std <wEntZ
 lda ,u
 beq .noLX
 sta <wEntLX
 bpl .lxp
 nega
.lxp
 sta <zAbsL
 ldb <wEntCosA
 EMUL
 std <hT1
 lda <wEntLX                        ; X += lx * cos
 eora <wEntCos
 bmi .s1
 ldd <wEntX
 addd <hT1
 bra .w1
.s1
 ldd <wEntX
 subd <hT1
.w1
 std <wEntX
 lda <zAbsL
 ldb <wEntSinA
 EMUL
 std <hT1
 lda <wEntLX                        ; Z += lx * sin
 eora <wEntSin
 bmi .s2
 ldd <wEntZ
 addd <hT1
 bra .w2
.s2
 ldd <wEntZ
 subd <hT1
.w2
 std <wEntZ
.noLX
 lda 2,u
 beq .noLZ
 sta <wEntLZ
 bpl .lzp
 nega
.lzp
 sta <zAbsL
 ldb <wEntSinA
 EMUL
 std <hT1
 lda <wEntLZ                        ; X -= lz * sin
 eora <wEntSin
 bmi .s3
 ldd <wEntX
 subd <hT1
 bra .w3
.s3
 ldd <wEntX
 addd <hT1
.w3
 std <wEntX
 lda <zAbsL
 ldb <wEntCosA
 EMUL
 std <hT1
 lda <wEntLZ                        ; Z += lz * cos
 eora <wEntCos
 bmi .s4
 ldd <wEntZ
 addd <hT1
 bra .w4
.s4
 ldd <wEntZ
 subd <hT1
.w4
 std <wEntZ
.noLZ
 ldb 1,u                            ; Y = Y0 + ly * 16
 leau 3,u
 lda #16
 mul                                ; (ly & 255) * 16
 tst -2,u
 bpl .lyp
 suba #16
.lyp
 addd <wEntY0
 std VY,y
 ldd <wEntX
 std VX,y
 ldd <wEntZ
 std VZ,y
 ble .rear                          ; Z <= 0
 tsta
 beq .rear                          ; Z < 256
 lbsr SetRecip
 lda #1
 sta VF,y
 ldd VX,y
 lbsr ProjectMul
 addd #CX
 std VSX,y
 ldd VY,y
 lbsr ProjectMul
 NEGD
 addd #CY
 std VSY,y
 lbsr StoreVertScreen
.next
 leay 16,y
 dec <zCount
 lbne .vert
 jmp DrawEdges
.rear
 clr VF,y
 lda #$80
 sta VOC,y
 bra .next
.ret
 rts

; ---- shared-coordinate meshes (items, doors, statics) ----
; U -> ux, uz, cols, verts (column, ly)
DrawShared
 ldb #8                             ; shift of local Y: 8 - S; product shift: S - 1
 subb <wEntShift
 stb <zT
 lda <wEntNUX
 ldy #wUniq
 bsr EntUniq                        ; biased by the origin (X0, Z0)
 ldd #0
 std <wEntX0
 std <wEntZ0
 lda <wEntNUZ
 ldy #wUniq+32
 bsr EntUniq                        ; no bias
 lda <wEntNC
 sta <wColN
 lbsr ProjCols
 ldy #wVerts
 lda <wEntNV
 sta <zCount
.v
 ldb ,u+
 ldx #wCols
 abx
 lda <zT                            ; Y' = Y0 + ly * 2^(8 - S)
 sta <zAbsL
 beq .ns
 ldb ,u+
 sex
.sh
 lslb
 rola
 dec <zAbsL
 bne .sh
 bra .y
.ns
 ldb ,u+
 sex
.y
 addd <wEntY0
 lbsr FinishVert
 leay 16,y
 dec <zCount
 bne .v
 jmp DrawEdges

; A = count, U -> signed coordinates, Y -> wUniq records: (X0 + u * cos, Z0 + u * sin), product
; >> (S - 1) on the magnitude.
EntUniq
 sta <zCount
.l
 lda ,u
 bpl .p
 nega
.p
 ldb <wEntCosA
 bsr .mul
 lda ,u
 eora <wEntCos
 bmi .n1
 ldd <wEntX0
 addd <hT1
 bra .s1
.n1
 ldd <wEntX0
 subd <hT1
.s1
 std ,y++
 lda ,u
 bpl .q
 nega
.q
 ldb <wEntSinA
 bsr .mul
 lda ,u+
 eora <wEntSin
 bmi .n2
 ldd <wEntZ0
 addd <hT1
 bra .s2
.n2
 ldd <wEntZ0
 subd <hT1
.s2
 std ,y++
 dec <zCount
 bne .l
 rts
.mul
 mul
 pshs b
 ldb <wEntShift
 decb
 beq .m0
 stb <zAbsL
 puls b
.m
 lsra
 rorb
 dec <zAbsL
 bne .m
 std <hT1
 rts
.m0
 puls b
 std <hT1
 rts
