; Entity meshes in hand-written Z80, from the spike (cpc/entity.asm). Replaces gbc/entity.asm, same
; inputs (wEnt*, objects.asm EntSetMesh); spec: tools/gbc_entity.py (bit-exact). The caller maps the
; ROM bank holding the mesh.
INCLUDE "hw.inc"
INCLUDE "z80.inc"

DEF CX      EQU VIEW_COLS * 4
DEF CY      EQU VIEW_ROWS * 4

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

    ; cull: zt = Z0 + radius * 256; behind (zt < 256) or |X0| > zt -> skip
    LD_HL_MEM wEntZ0
    ld a, [wEntRadius]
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
    ; X = X0 + lx*cs2 - lz*sn2
    ld a, [wEntCos]
    ld e, a
    ld a, [wEntLX]
    call MulSh8
    LD_HL_MEM wEntX0
    add hl, de
    LD_MEM_HL wEntX
    ld a, [wEntSin]
    ld e, a
    ld a, [wEntLZ]
    call MulSh8
    LD_HL_MEM wEntX
    and a
    SBC_HL_DE
    LD_MEM_HL wEntX
    ; Z = Z0 + lx*sn2 + lz*cs2
    ld a, [wEntSin]
    ld e, a
    ld a, [wEntLX]
    call MulSh8
    LD_HL_MEM wEntZ0
    add hl, de
    LD_MEM_HL wEntZ
    ld a, [wEntCos]
    ld e, a
    ld a, [wEntLZ]
    call MulSh8
    LD_HL_MEM wEntZ
    add hl, de
    LD_MEM_HL wEntZ
    ld a, [wEntLY]
    call LocalY
    LD_MEM_DE wEntY
    ; VX, VY, VZ
    ld a, [zVi]
    ld l, a
    ld h, HIGH(wVerts)
    LD_DE_MEM wEntX
    ld [hl], e
    inc l
    ld [hl], d
    set 5, l                        ; VY + 1
    LD_DE_MEM wEntY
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
    jr nc, .rear
    ld a, [zVi]
    rrca
    add 160
    ld l, a
    ld [hl], 1                      ; VF
    call SetRecip                   ; DE = Z
    LD_DE_MEM wEntX
    call ProjectMul
    ld hl, CX
    add hl, de
    push hl
    LD_DE_MEM wEntY
    call ProjectMul
    ld hl, CY
    and a
    SBC_HL_DE
    EXDEHL                          ; DE = sy
    pop bc                          ; BC = sx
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
