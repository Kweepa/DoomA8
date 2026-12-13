; Entity meshes: rotated local meshes (items, enemies, doors, world objects).
; Spec: tools/gbc_entity.py (bit-exact). The caller maps the ROM bank holding the mesh.
;
; Inputs (WRAM): wEntOX/OZ/OY (8.8 world origin), wEntYaw (object yaw), wEntVP (vertex array,
; signed bytes x,y,z), wEntEP (edge array), wEntNV, wEntNE, wEntShift (S: units of 2^-S),
; wEntRadius (world units, view cull). Uses the render pages and DrawEdges of render.asm.

INCLUDE "hw.inc"

MACRO NEG_DE
    xor a
    sub e
    ld e, a
    ld a, 0
    sbc d
    ld d, a
ENDM

SECTION "entity", ROM0

; A = signed byte l, C = signed byte t -> DE = sign * ((|l| * |t|) >> hSh). hSh = S - 1.
SMulSh8:
    ld b, a
    xor c
    ldh [hSign], a
    ld a, b
    bit 7, a
    jr z, .lp
    cpl
    inc a
.lp:
    ld b, a
    bit 7, c
    jr z, .tp
    xor a
    sub c
    ld c, a
.tp:
    ld a, c
    ; inline Mul8u: A * B -> HL (B = |l|, A = |t|)
    ld c, a
    add b
    ld l, a
    ld a, HIGH(SqLo)
    adc 0
    ld h, a
    ld e, [hl]
    inc h
    inc h
    ld d, [hl]
    ld a, c
    sub b
    jr nc, .mp
    cpl
    inc a
.mp:
    ld l, a
    ld h, HIGH(SqLo)
    ld a, e
    sub [hl]
    ld e, a
    inc h
    inc h
    ld a, d
    sbc [hl]
    ld h, a
    ld l, e                         ; HL = |t| * |l|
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
    ld d, h
    ld e, l
    ldh a, [hSign]
    bit 7, a
    ret z
    NEG_DE
    ret

; Draw one entity instance. Clobbers everything.
DrawEntity::
    ld a, [wEntShift]
    dec a
    ldh [hSh], a                    ; product shift S - 1
    ; camera sin / cos
    ld a, [wYaw]
    ld l, a
    ld h, HIGH(SinTab)
    ld a, [hl]
    ld [wSin], a
    ld a, [wYaw]
    add 64
    ld l, a
    ld a, [hl]
    ld [wCos], a
    ; dx = ox - camX, dz = oz - camZ (8.8)
    ld a, [wEntOX]
    ld b, a
    ld a, [wCamX]
    ld c, a
    ld a, b
    sub c
    ld e, a
    ld a, [wEntOX + 1]
    ld b, a
    ld a, [wCamX + 1]
    ld c, a
    ld a, b
    sbc c
    ld d, a
    ld [wEntAX + 1], a
    ld a, e
    ld [wEntAX], a                  ; dx
    ld a, [wEntOZ]
    ld b, a
    ld a, [wCamZ]
    ld c, a
    ld a, b
    sub c
    ld e, a
    ld a, [wEntOZ + 1]
    ld b, a
    ld a, [wCamZ + 1]
    ld c, a
    ld a, b
    sbc c
    ld d, a
    ld a, e
    ld [wEntAZ], a
    ld a, d
    ld [wEntAZ + 1], a              ; dz
    ; X0 = dx*cs - dz*sn
    ld a, [wEntAX]
    ld e, a
    ld a, [wEntAX + 1]
    ld d, a
    ld a, [wCos]
    ld c, a
    call SMul16
    ld a, e
    ld [wEntX0], a
    ld a, d
    ld [wEntX0 + 1], a
    ld a, [wEntAZ]
    ld e, a
    ld a, [wEntAZ + 1]
    ld d, a
    ld a, [wSin]
    ld c, a
    call SMul16
    ld a, [wEntX0]
    sub e
    ld [wEntX0], a
    ld a, [wEntX0 + 1]
    sbc d
    ld [wEntX0 + 1], a
    ; Z0 = dx*sn + dz*cs
    ld a, [wEntAX]
    ld e, a
    ld a, [wEntAX + 1]
    ld d, a
    ld a, [wSin]
    ld c, a
    call SMul16
    ld a, e
    ld [wEntZ0], a
    ld a, d
    ld [wEntZ0 + 1], a
    ld a, [wEntAZ]
    ld e, a
    ld a, [wEntAZ + 1]
    ld d, a
    ld a, [wCos]
    ld c, a
    call SMul16
    ld a, [wEntZ0]
    add e
    ld [wEntZ0], a
    ld a, [wEntZ0 + 1]
    adc d
    ld [wEntZ0 + 1], a
    ; Y0 = oy - camY
    ld a, [wEntOY]
    ld b, a
    ld a, [wCamY]
    ld c, a
    ld a, b
    sub c
    ld [wEntY0], a
    ld a, [wEntOY + 1]
    ld b, a
    ld a, [wCamY + 1]
    ld c, a
    ld a, b
    sbc c
    ld [wEntY0 + 1], a

    ; cull: zt = Z0 + margin*256; behind (zt < 256) or |X0| > zt -> skip. Against a 45 degree edge the
    ; margin has to be radius * sqrt 2 (here 1.5), or big crates vanish near their corners.
    ld a, [wEntRadius]
    ld b, a
    srl a
    add b
    ld b, a
    ld a, [wEntZ0 + 1]
    add b
    ld d, a                         ; zt high
    ld a, [wEntZ0]
    ld e, a                         ; zt low
    bit 7, d
    ret nz                          ; negative
    ld a, d
    and a
    ret z                           ; zt < 256
    ld a, [wEntX0]
    ld c, a
    ld a, [wEntX0 + 1]
    ld b, a
    bit 7, b
    jr z, .xpos
    xor a
    sub c
    ld c, a
    ld a, 0
    sbc b
    ld b, a
.xpos:
    ld a, e
    sub c
    ld a, d
    sbc b
    ret c                           ; zt < |X0|
    ld a, 1
    ld [wEntDrawn], a               ; survived the cull: wVerts is this object's

    ; object-yaw rotation: psi = camYaw + objYaw
    ld a, [wYaw]
    ld b, a
    ld a, [wEntYaw]
    add b
    ld l, a
    ld h, HIGH(SinTab)
    ld a, [hl]
    ld [wEntSin], a
    ld a, l
    add 64
    ld l, a
    ld a, [hl]
    ld [wEntCos], a
    ; edges are read straight from the mesh (ROM, bank mapped by the caller)
    ld a, [wEntNE]
    ld [wEdgeN], a
    ld a, [wEntEP]
    ld [wEdgePtr], a
    ld a, [wEntEP + 1]
    ld [wEdgePtr + 1], a
    ld a, [wEntVP]
    ld [wEntCur], a
    ld a, [wEntVP + 1]
    ld [wEntCur + 1], a
    ld a, [wEntNUX]
    and a
    jp nz, DrawEntityShared
    xor a
    ld [wEntI], a
.vert:
    ld a, [wEntCur]
    ld l, a
    ld a, [wEntCur + 1]
    ld h, a
    ld a, [hl+]
    ld [wEntLX], a
    ld a, [hl+]
    ld [wEntLY], a
    ld a, [hl+]
    ld [wEntLZ], a
    ld a, l
    ld [wEntCur], a
    ld a, h
    ld [wEntCur + 1], a
    ; X = X0 + lx*cs2 - lz*sn2
    ld a, [wEntLX]
    ld c, a
    ld a, [wEntCos]
    ld b, a
    ld a, c
    ld c, b
    call SMulSh8
    ld a, [wEntX0]
    add e
    ld [wEntX], a
    ld a, [wEntX0 + 1]
    adc d
    ld [wEntX + 1], a
    ld a, [wEntLZ]
    ld b, a
    ld a, [wEntSin]
    ld c, a
    ld a, b
    call SMulSh8
    ld a, [wEntX]
    sub e
    ld [wEntX], a
    ld a, [wEntX + 1]
    sbc d
    ld [wEntX + 1], a
    ; Z = Z0 + lx*sn2 + lz*cs2
    ld a, [wEntSin]
    ld c, a
    ld a, [wEntLX]
    call SMulSh8
    ld a, [wEntZ0]
    add e
    ld [wEntZ], a
    ld a, [wEntZ0 + 1]
    adc d
    ld [wEntZ + 1], a
    ld a, [wEntCos]
    ld c, a
    ld a, [wEntLZ]
    call SMulSh8
    ld a, [wEntZ]
    add e
    ld [wEntZ], a
    ld a, [wEntZ + 1]
    adc d
    ld [wEntZ + 1], a
    ; Y = Y0 + (ly << (8 - S))
    ld a, [wEntLY]
    ld l, a
    ld h, 0
    bit 7, a
    jr z, .ypos
    ld h, $FF
.ypos:
    ld a, [wEntShift]
    ld b, a
    ld a, 8
    sub b
    jr z, .yadd
    ld b, a
.ysh:
    add hl, hl
    dec b
    jr nz, .ysh
.yadd:
    ld a, [wEntY0]
    add l
    ld [wEntY], a
    ld a, [wEntY0 + 1]
    adc h
    ld [wEntY + 1], a
    ; store VX / VY / VZ
    ld a, [wEntI]
    add a
    ld e, a
    ld d, HIGH(wVerts)              ; VX @ 0
    ld a, [wEntX]
    ld [de], a
    inc e
    ld a, [wEntX + 1]
    ld [de], a
    ld a, e
    add 31                          ; VY @ 32: (2i+1) + 31 = 2i + 32
    ld e, a
    ld a, [wEntY]
    ld [de], a
    inc e
    ld a, [wEntY + 1]
    ld [de], a
    ld a, e
    add 31                          ; VZ @ 64
    ld e, a
    ld a, [wEntZ]
    ld [de], a
    inc e
    ld a, [wEntZ + 1]
    ld [de], a
    ; front?  Z >= 256  <=>  1 <= hi <= 127
    ld a, [wEntZ + 1]
    dec a
    cp 127
    jr nc, .rear
    ld a, [wEntI]
    add 160
    ld e, a
    ld a, 1
    ld [de], a                      ; VF
    ld a, [wEntZ]
    ld e, a
    ld a, [wEntZ + 1]
    ld d, a
    call SetRecip
    ld a, [wEntX]
    ld e, a
    ld a, [wEntX + 1]
    ld d, a
    call ProjectMul
    ld hl, 64
    add hl, de                      ; sx
    push hl
    ld a, [wEntY]
    ld e, a
    ld a, [wEntY + 1]
    ld d, a
    call ProjectMul
    ld a, 56
    sub e
    ld e, a
    ld a, 0
    sbc d
    ld d, a                         ; DE = sy = 56 - py
    pop bc                          ; BC = sx
    ld a, [wEntI]
    call StoreVertScreen
    jr .next
.rear:
    ld a, [wEntI]
    add 160
    ld e, a
    ld d, HIGH(wVerts)
    xor a
    ld [de], a
    ld a, e
    add 16
    ld e, a
    ld a, $80
    ld [de], a                      ; VOC = $80 (behind near plane)
.next:
    ld a, [wEntI]
    inc a
    ld [wEntI], a
    ld b, a
    ld a, [wEntNV]
    cp b
    jp nz, .vert
    jp DrawEdges

; Shared-coordinate entity path (items, doors, statics):
; wEntCur -> ux[wEntNUX], uz[wEntNUZ], cols[wEntNC*2], verts[wEntNV*2].
DrawEntityShared:
    ; ux[] with bias (wEntX0, wEntZ0) -> wUniq UXC@0, UXS@16
    ld a, [wEntX0]
    ld [wEntAX], a
    ld a, [wEntX0 + 1]
    ld [wEntAX + 1], a
    ld a, [wEntZ0]
    ld [wEntAZ], a
    ld a, [wEntZ0 + 1]
    ld [wEntAZ + 1], a
    ld a, [wEntNUX]
    ld b, a
    ld c, 0
    call EntRotUniq
    ; uz[] with bias (0, 0) -> wUniq UZC@32, UZS@48
    xor a
    ld [wEntAX], a
    ld [wEntAX + 1], a
    ld [wEntAZ], a
    ld [wEntAZ + 1], a
    ld a, [wEntNUZ]
    ld b, a
    ld c, 32
    call EntRotUniq
    ; columns -> wCols (advances wColPtr to verts[])
    ld a, [wEntCur]
    ld [wColPtr], a
    ld a, [wEntCur + 1]
    ld [wColPtr + 1], a
    ld a, [wEntNC]
    ld [wColN], a
    call ProjCols
    ; vertices (col, ly) -> wVerts
    xor a
    ld [wI], a
.svert:
    ld a, [wColPtr]
    ld l, a
    ld a, [wColPtr + 1]
    ld h, a
    ld a, [hl+]
    ld [wXid], a                    ; column
    ld a, [hl+]                     ; ly (signed byte)
    ld e, a
    ld a, l
    ld [wColPtr], a
    ld a, h
    ld [wColPtr + 1], a
    ld l, e
    ld h, 0
    bit 7, l
    jr z, .sypos
    ld h, $FF
.sypos:
    ld a, [wEntShift]
    ld b, a
    ld a, 8
    sub b
    jr z, .syadd
    ld b, a
.sysh:
    add hl, hl
    dec b
    jr nz, .sysh
.syadd:
    ld a, [wEntY0]
    add l
    ld e, a
    ld a, [wEntY0 + 1]
    adc h
    ld d, a                         ; DE = Y'
    call FinishVert
    ld a, [wI]
    inc a
    ld [wI], a
    ld hl, wEntNV
    cp [hl]
    jp nz, .svert
    jp DrawEdges

; B = count, C = wUniq base offset (0 for ux, 32 for uz), wEntCur -> bytes, wEntAX/AZ = bias.
EntRotUniq:
    ld a, b
    ld [wEntLY], a
    ld a, c
    ld [wEntSh], a
    xor a
    ld [wEntI], a
.l:
    ld a, [wEntCur]
    ld l, a
    ld a, [wEntCur + 1]
    ld h, a
    ld a, [hl+]
    ld [wEntLX], a
    ld a, l
    ld [wEntCur], a
    ld a, h
    ld [wEntCur + 1], a
    ld a, [wEntCos]
    ld c, a
    ld a, [wEntLX]
    call SMulSh8
    ld a, [wEntAX]
    add e
    ld e, a
    ld a, [wEntAX + 1]
    adc d
    ld d, a
    ld a, [wEntI]
    add a
    ld b, a
    ld a, [wEntSh]
    add b
    ld l, a
    ld h, HIGH(wUniq)
    ld [hl], e
    inc l
    ld [hl], d
    ld a, [wEntSin]
    ld c, a
    ld a, [wEntLX]
    call SMulSh8
    ld a, [wEntAZ]
    add e
    ld e, a
    ld a, [wEntAZ + 1]
    adc d
    ld d, a
    ld a, [wEntI]
    add a
    ld b, a
    ld a, [wEntSh]
    add 16
    add b
    ld l, a
    ld h, HIGH(wUniq)
    ld [hl], e
    inc l
    ld [hl], d
    ld a, [wEntI]
    inc a
    ld [wEntI], a
    ld b, a
    ld a, [wEntLY]
    cp b
    jr nz, .l
    ret
