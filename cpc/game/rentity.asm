; Entity meshes in hand-written Z80. Replaces gbc/entity.asm, same
; inputs (wEnt*, objects.asm EntSetMesh); spec: tools/gbc_entity.py (bit-exact). The caller maps the
; ROM bank holding the mesh.
INCLUDE "hw.inc"
INCLUDE "z80.inc"

DEF CX      EQU VIEW_COLS * 4
DEF CY      EQU VIEW_ROWS * 4

; ---- enemy vertex multiplies. The constant operand is patched into the instructions once per object
; (cos / sin) or per vertex (the reciprocal): this "ROM0" is RAM.

; A = |l| (0..128) -> BC = (|l| * K) >> 3, K = |cos| or |sin| (0..127), patched at \1 + 1 and \2 + 1.
; |l| + K <= 255, so both squares are in the first page of SqLo / SqHi. Clobbers A, DE, HL.
MACRO EMUL
    ld e, a
\1:
    add 0
    ld l, a
    ld a, e
\2:
    sub 0
    jr nc, .em\@
    NEGA
.em\@:
    ld e, a
    ld h, HIGH(SqLo)
    ld d, h
    ld a, [de]
    ld c, a
    ld a, [hl]
    sub c
    ld c, a
    inc d
    inc d
    inc h
    inc h
    ld a, [de]
    ld b, a
    ld a, [hl]
    sbc b
    srl a
    rr c
    srl a
    rr c
    srl a
    rr c
    ld b, a
ENDM

; Add BC to the accumulator \2, or take it away: the sign of l (at \1) xor the constant's, patched at
; \3 + 1 ($00 or $80).
MACRO EACC
    ld a, [\1]
\3:
    xor 0
    LD_HL_MEM \2
    JP_M_ .es\@
    add hl, bc
    jr .ew\@
.es\@:
    and a
    SBC_HL_BC
.ew\@:
    LD_MEM_HL \2
ENDM

; A = x -> A:C = x * M (0..255 each), M patched at \1 + 1 and \2 + 1. Clobbers B, DE, HL.
MACRO PMUL
    ld e, a
\1:
    sub 0
    jr nc, .pm\@
    NEGA
.pm\@:
    ld d, a                         ; |x - M|
    ld a, e
\2:
    add 0
    ld l, a
    ld a, HIGH(SqLo)
    adc 0
    ld h, a                         ; HL -> sq[x + M]
    ld e, d
    ld d, HIGH(SqLo)
    ld a, [de]
    ld c, a
    ld a, [hl]
    sub c
    ld c, a
    inc d
    inc d
    inc h
    inc h
    ld a, [de]
    ld b, a
    ld a, [hl]
    sbc b
ENDM

; HL = v (s16) -> HL = (|v| * M) >> (8 + s), zSign = v's high byte. As ProjectMul without the sign:
; \5 is the jr that skips 7 - s of the seven shifts, patched at \5 + 1.
MACRO EPROJ
    ld a, h
    ld [zSign], a
    and a
    JP_P_ .ep\@
    xor a
    sub l
    ld l, a
    sbc a
    sub h
    ld h, a
.ep\@:
    LD_MEM_HL zAbs
    ld a, l
    PMUL \1, \2
    EXAF                            ; A' = (lo * M) >> 8
    ld c, 0
    ld a, [zAbs + 1]
    and a
    jr z, .eh\@                     ; |v| < 256
    PMUL \3, \4
.eh\@:
    ld h, a
    EXAF
    add c
    ld l, a
    adc h
    sub l
    ld h, a
\5:
    jr .e7\@
.e7\@:
    REPT 7
    srl h
    rr l
    ENDR
ENDM

SECTION "rentity", ROM0

; A = signed local coordinate, E = signed trig -> DE = sign * ((|a| * |e|) >> hSh). hSh = S - 1.
; Clobbers A, BC, HL.
MulSh8:
    ld b, a
    xor e
    ldh [hSign], a
    bit 7, e
    jr z, .tpos
    xor a
    sub e
    ld e, a
.tpos:
    ld a, b
    bit 7, a
    jr z, .lpos
    NEGA
.lpos:
    MUL8I
    ldh a, [hSh]
    and a
    jr z, .ns
    ld b, a
.sh:
    srl h
    rr l
    dec b
    jr nz, .sh
.ns:
    EXDEHL
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE_
    ret

; A = signed local y -> DE = Y0 + (ly << (8 - S)). Clobbers A, B, HL.
LocalY:
    ld l, a
    add a
    sbc a
    ld h, a
    ld a, [wEntShift]
    ld b, a
    ld a, 8
    sub b
    jr z, .add
    ld b, a
.sh:
    add hl, hl
    dec b
    jr nz, .sh
.add:
    LD_DE_MEM wEntY0
    add hl, de
    EXDEHL
    ret

; Draw one entity instance. Clobbers everything.
DrawEntity::
    ld a, [wEntShift]
    dec a
    ldh [hSh], a
    call CamTrig
    LD_HL_MEM wEntOX
    LD_DE_MEM wCamX
    and a
    SBC_HL_DE
    LD_MEM_HL wEntAX                ; dx
    LD_HL_MEM wEntOZ
    LD_DE_MEM wCamZ
    and a
    SBC_HL_DE
    LD_MEM_HL wEntAZ                ; dz
    ; X0 = dx*cs - dz*sn
    LD_DE_MEM wEntAX
    ld a, [wCos]
    ld c, a
    call SMul16
    LD_MEM_DE wEntX0
    LD_DE_MEM wEntAZ
    ld a, [wSin]
    ld c, a
    call SMul16
    LD_HL_MEM wEntX0
    and a
    SBC_HL_DE
    LD_MEM_HL wEntX0
    ; Z0 = dx*sn + dz*cs
    LD_DE_MEM wEntAX
    ld a, [wSin]
    ld c, a
    call SMul16
    LD_MEM_DE wEntZ0
    LD_DE_MEM wEntAZ
    ld a, [wCos]
    ld c, a
    call SMul16
    LD_HL_MEM wEntZ0
    add hl, de
    LD_MEM_HL wEntZ0
    LD_HL_MEM wEntOY
    LD_DE_MEM wCamY
    and a
    SBC_HL_DE
    LD_MEM_HL wEntY0

    ; cull: zt = Z0 + margin * 256; behind (zt < 256) or |X0| > zt -> skip. Against a 45 degree edge the
    ; margin has to be radius * sqrt 2 (here 1.5), or big crates vanish near their corners.
    LD_HL_MEM wEntZ0
    ld a, [wEntRadius]
    ld b, a
    srl a
    add b
    add h
    ld h, a
    bit 7, h
    ret nz
    and a
    ret z
    LD_DE_MEM wEntX0
    bit 7, d
    jr z, .xpos
    NEG_DE_
.xpos:
    and a
    SBC_HL_DE
    ret c
    ld a, 1
    ld [wEntDrawn], a               ; survived the cull: wVerts is this object's

    ; object rotation: psi = camera yaw + object yaw
    ld a, [wYaw]
    ld hl, wEntYaw
    add [hl]
    ld l, a
    ld h, HIGH(SinTab)
    ld a, [hl]
    ld [wEntSin], a
    ld a, l
    add 64
    ld l, a
    ld a, [hl]
    ld [wEntCos], a
    ld a, [wEntNE]
    ld [wEdgeN], a
    LD_HL_MEM wEntEP
    LD_MEM_HL wEdgePtr
    LD_HL_MEM wEntVP
    LD_MEM_HL wEntCur
    ld a, [wEntNUX]
    and a
    jp nz, DrawShared

    ; ---- flat meshes (enemies): x, y, z per vertex -------------------------------------------
    ; Only enemies come here, all of them with shift 4 (tools/gbc_genent.py).
    ld a, [wEntCos]
    ld b, a
    and $80
    ld [.s1 + 1], a                 ; X += lx * cos
    ld [.s4 + 1], a                 ; Z += lz * cos
    ld a, b
    bit 7, a
    jr z, .cpos
    NEGA
.cpos:
    ld [.c1a + 1], a
    ld [.c1b + 1], a
    ld [.c4a + 1], a
    ld [.c4b + 1], a
    ld a, [wEntSin]
    ld b, a
    and $80
    ld [.s2 + 1], a                 ; Z += lx * sin
    xor $80
    ld [.s3 + 1], a                 ; X -= lz * sin
    ld a, b
    bit 7, a
    jr z, .spos
    NEGA
.spos:
    ld [.c2a + 1], a
    ld [.c2b + 1], a
    ld [.c3a + 1], a
    ld [.c3b + 1], a
    xor a
    ld [zVi], a
    ld a, [wEntNV]
    ld [zCount], a
.vert:
    LD_HL_MEM wEntCur
    ld a, [hl]
    ld [wEntLX], a
    inc hl
    ld a, [hl]
    ld [wEntLY], a
    inc hl
    ld a, [hl]
    ld [wEntLZ], a
    inc hl
    LD_MEM_HL wEntCur
    LD_HL_MEM wEntX0
    LD_MEM_HL wEntX
    LD_HL_MEM wEntZ0
    LD_MEM_HL wEntZ
    ld a, [wEntLX]
    and a
    jp z, .noLX
    JP_P_ .lxpos
    NEGA
.lxpos:
    ld [zAbsL], a
    EMUL .c1a, .c1b
    EACC wEntLX, wEntX, .s1
    ld a, [zAbsL]
    EMUL .c2a, .c2b
    EACC wEntLX, wEntZ, .s2
.noLX:
    ld a, [wEntLZ]
    and a
    jp z, .noLZ
    JP_P_ .lzpos
    NEGA
.lzpos:
    ld [zAbsL], a
    EMUL .c3a, .c3b
    EACC wEntLZ, wEntX, .s3
    ld a, [zAbsL]
    EMUL .c4a, .c4b
    EACC wEntLZ, wEntZ, .s4
.noLZ:
    ld a, [wEntLY]                  ; Y = Y0 + ly * 16
    ld l, a
    add a
    sbc a
    ld h, a
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    LD_DE_MEM wEntY0
    add hl, de
    LD_MEM_HL wEntY
    ; VX, VY, VZ
    EXDEHL                          ; DE = Y
    ld a, [zVi]
    ld l, a
    ld h, HIGH(wVerts)
    ld a, [wEntX]
    ld [hl], a
    inc l
    ld a, [wEntX + 1]
    ld [hl], a
    set 5, l                        ; VY + 1
    ld [hl], d
    dec l
    ld [hl], e
    res 5, l
    set 6, l                        ; VZ
    LD_DE_MEM wEntZ
    ld [hl], e
    inc l
    ld [hl], d
    ld a, d                         ; front <=> 1 <= hi <= 127
    dec a
    cp 127
    jp nc, .rear
    ld a, [zVi]
    rrca
    add 160
    ld l, a
    ld [hl], 1                      ; VF
    ld c, 0                         ; s = shifts until Z < 256, M = RecipTab[Z >> s]
.recip:
    srl d
    rr e
    inc c
    ld a, d
    and a
    jr nz, .recip
    ld l, e
    ld h, HIGH(RecipTab)
    ld a, [hl]
    ld [.m1a + 1], a
    ld [.m1b + 1], a
    ld [.m2a + 1], a
    ld [.m2b + 1], a
    ld [.m3a + 1], a
    ld [.m3b + 1], a
    ld [.m4a + 1], a
    ld [.m4b + 1], a
    ld a, 7
    sub c
    add a
    add a                           ; 4 bytes a shift
    ld [.j1 + 1], a
    ld [.j2 + 1], a
    LD_HL_MEM wEntX
    EPROJ .m1a, .m1b, .m2a, .m2b, .j1
    EXDEHL
    ld hl, CX
    ld a, [zSign]
    and a
    JP_M_ .xneg
    add hl, de
    jr .xdone
.xneg:
    and a
    SBC_HL_DE
.xdone:
    LD_MEM_HL zSX
    LD_HL_MEM wEntY
    EPROJ .m3a, .m3b, .m4a, .m4b, .j2
    EXDEHL
    ld hl, CY
    ld a, [zSign]
    and a
    JP_M_ .yneg
    and a                           ; sy = CY - projected y
    SBC_HL_DE
    jr .ydone
.yneg:
    add hl, de
.ydone:
    EXDEHL                          ; DE = sy
    LD_BC_MEM zSX                   ; BC = sx
    call StoreVertScreen
    jr .next
.rear:
    ld a, [zVi]
    rrca
    add 160
    ld l, a
    ld [hl], 0
    set 4, l
    ld [hl], $80                    ; VOC: behind the near plane
.next:
    ld hl, zVi
    inc [hl]
    inc [hl]
    ld hl, zCount
    dec [hl]
    jp nz, .vert
    jp DrawEdges

    ; ---- shared-coordinate meshes (items, doors, statics) ------------------------------------
    ; wEntCur -> ux[NUX], uz[NUZ], cols[NC * 2], verts[NV * 2] (column, ly)
DrawShared:
    LD_HL_MEM wEntX0                ; ux: biased by the origin
    LD_MEM_HL wEntAX
    LD_HL_MEM wEntZ0
    LD_MEM_HL wEntAZ
    ld a, [wEntNUX]
    ld b, a
    ld de, wUniq
    call EntUniq
    ld hl, 0                        ; uz: no bias
    LD_MEM_HL wEntAX
    LD_MEM_HL wEntAZ
    ld a, [wEntNUZ]
    ld b, a
    ld de, wUniq + 32
    call EntUniq
    LD_HL_MEM wEntCur
    LD_MEM_HL wColPtr
    ld a, [wEntNC]
    ld [wColN], a
    call ProjCols
    xor a
    ld [zVi], a
    ld a, [wEntNV]
    ld [zCount], a
    LD_HL_MEM wColPtr
    LD_MEM_HL zPtr
.vert:
    LD_HL_MEM zPtr
    ld a, [hl]                      ; column
    ld [zCol], a
    inc hl
    ld a, [hl]                      ; ly
    inc hl
    LD_MEM_HL zPtr
    call LocalY
    ld a, [zCol]
    call FinishVert
    ld hl, zVi
    inc [hl]
    inc [hl]
    ld hl, zCount
    dec [hl]
    jr nz, .vert
    jp DrawEdges

; B = count, DE -> wUniq records, wEntCur -> coordinates, wEntAX / wEntAZ = bias:
; record = (AX + u * cos, AZ + u * sin).
EntUniq:
.l:
    LD_HL_MEM wEntCur
    ld a, [hl]
    ld [wEntLX], a
    inc hl
    LD_MEM_HL wEntCur
    push bc
    push de
    ld a, [wEntCos]
    ld e, a
    ld a, [wEntLX]
    call MulSh8
    LD_HL_MEM wEntAX
    add hl, de
    LD_MEM_HL zTc
    ld a, [wEntSin]
    ld e, a
    ld a, [wEntLX]
    call MulSh8
    LD_HL_MEM wEntAZ
    add hl, de
    LD_MEM_HL zTs
    pop de
    ld hl, zTc
    LDI_
    LDI_
    LDI_
    LDI_
    pop bc
    dec b
    jr nz, .l
    ret

SECTION "zentvars", WRAM0
zAbsL: ds 1                         ; |lx| or |lz|
zAbs:  ds 2                         ; |v| being projected
zSign: ds 1
zSX:   ds 2
