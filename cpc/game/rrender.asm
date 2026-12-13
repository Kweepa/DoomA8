; Room renderer in hand-written Z80, on the game's data layouts.
; Replaces gbc/render.asm; spec: tools/gbc_room.py (bit-exact).
;   wUniq : 4-byte records, X uniques at +0, Z uniques at +32 (cos part, sin part)
;   wCols : 16-byte records: 0 X, 2 Z, 4 SX, 6 M, 7 shift, 8 front
;   wVerts: as gbc/render.asm (objects.asm reads it): VX@0 VY@32 VZ@64 VSX@96 VSY@128 (words),
;           VF@160 VOC@176 VSX8@192 VSY8@208 (bytes)
INCLUDE "hw.inc"
INCLUDE "z80.inc"

DEF VIEW_W  EQU VIEW_COLS * 8
DEF VIEW_H  EQU VIEW_ROWS * 8
DEF CX      EQU VIEW_W / 2
DEF CY      EQU VIEW_H / 2

SECTION "rrender", ROM0

; sin / cos of the camera yaw -> wSin / wCos.
CamTrig::
    ld a, [wYaw]
    ld l, a
    ld h, HIGH(SinTab)
    ld a, [hl]
    ld [wSin], a
    ld a, l
    add 64
    ld l, a
    ld a, [hl]
    ld [wCos], a
    ret

; The room is two steps, so the main loop can wait for the flip between them. ProjectScene: camera
; (wCamX, wCamY, wCamZ 8.8, wYaw) and scene (wScene*) -> wUniq, wCols, wVerts; no screen access.
; DrawScene: the edges, into the draw buffer.
ProjectScene::
    call CamTrig
    LD_DE_MEM wCamX
    LD_MEM_DE zCam
    ld a, [wSceneNUX]
    ld b, a
    ld hl, wSceneUX
    ld de, wUniq
    call RotUniq
    LD_DE_MEM wCamZ
    LD_MEM_DE zCam
    ld a, [wSceneNUZ]
    ld b, a
    ld hl, wSceneUZ
    ld de, wUniq + 32
    call RotUniq

    ld hl, wSceneCols
    LD_MEM_HL wColPtr
    ld a, [wSceneNC]
    ld [wColN], a
    call ProjCols

    xor a
    ld [zVi], a
    ld a, [wSceneNV]
    ld [zCount], a
    ld hl, wSceneVerts
    LD_MEM_HL zPtr
.vert:
    LD_HL_MEM zPtr
    ld a, [hl]                      ; column
    ld [zCol], a
    inc hl
    ld a, [hl]                      ; y (world)
    inc hl
    LD_MEM_HL zPtr
    ld h, a
    ld l, 0
    LD_DE_MEM wCamY
    and a
    SBC_HL_DE
    EXDEHL                          ; DE = y * 256 - camY
    ld a, [zCol]
    call FinishVert
    ld hl, zVi
    inc [hl]
    inc [hl]
    ld hl, zCount
    dec [hl]
    jr nz, .vert
    ret

DrawScene::
    ld a, [wSceneNE]
    ld [wEdgeN], a
    ld hl, wSceneEdges
    LD_MEM_HL wEdgePtr
    jp DrawEdges

; B = count, HL -> unique world coordinates, DE -> wUniq records, zCam = camera coordinate.
RotUniq:
.l:
    push bc
    push de
    ld a, [hl]
    inc hl
    push hl
    ld h, a
    ld l, 0
    LD_DE_MEM zCam
    and a
    SBC_HL_DE                       ; d = u * 256 - cam
    push hl
    EXDEHL
    ld a, [wCos]
    ld c, a
    call SMul16
    LD_MEM_DE zTc
    pop de
    ld a, [wSin]
    ld c, a
    call SMul16
    LD_MEM_DE zTs
    pop hl                          ; source
    pop de                          ; record
    push hl
    ld hl, zTc
    LDI_
    LDI_
    LDI_
    LDI_
    pop hl
    pop bc
    dec b
    jr nz, .l
    ret

; Project wColN columns from [wColPtr] (xid, zid pairs): wUniq -> wCols. Advances wColPtr.
ProjCols::
    ld a, [wColN]
    ld [zCount], a
    xor a
    ld [zRec], a
.col:
    LD_HL_MEM wColPtr
    ld a, [hl]                      ; xid
    inc hl
    add a
    add a
    ld e, a
    ld a, [hl]                      ; zid
    inc hl
    add a
    add a
    add 32
    ld c, a
    LD_MEM_HL wColPtr
    ld d, HIGH(wUniq)               ; DE -> X record
    ld b, d                         ; BC -> Z record
    ; X' = XC - ZS
    ld a, [de]
    ld l, a
    inc e
    ld a, [de]
    ld h, a
    inc e
    push de                         ; -> XS
    inc c
    inc c                           ; -> ZS
    ld a, [bc]
    ld e, a
    inc c
    ld a, [bc]
    ld d, a
    and a
    SBC_HL_DE
    LD_MEM_HL zX
    ; Z' = XS + ZC
    pop de
    ld a, [de]
    ld l, a
    inc e
    ld a, [de]
    ld h, a
    dec c
    dec c
    dec c                           ; -> ZC
    ld a, [bc]
    ld e, a
    inc c
    ld a, [bc]
    ld d, a
    add hl, de
    ld a, [zRec]
    ld e, a
    ld d, HIGH(wCols)
    ld a, [zX]
    ld [de], a
    inc e
    ld a, [zX + 1]
    ld [de], a
    inc e
    ld a, l
    ld [de], a
    inc e
    ld a, h
    ld [de], a
    inc e                           ; -> SX
    ld a, h                         ; front <=> Z' >= 256 <=> 1 <= hi <= 127
    dec a
    cp 127
    jr nc, .rear
    push de
    EXDEHL
    call SetRecip
    LD_DE_MEM zX
    call ProjectMul
    ld hl, CX
    add hl, de
    pop de
    ld a, l
    ld [de], a
    inc e
    ld a, h
    ld [de], a
    inc e
    ldh a, [hR]
    ld [de], a
    inc e
    ldh a, [hS]
    ld [de], a
    inc e
    ld a, 1
    ld [de], a
    jr .next
.rear:
    ld a, e
    add 4                           ; -> front flag
    ld e, a
    xor a
    ld [de], a
.next:
    ld a, [zRec]
    add 16
    ld [zRec], a
    ld hl, zCount
    dec [hl]
    jr nz, .col
    ret

; A = column, DE = Y' (view space), zVi = 2 * vertex index.
FinishVert::
    add a
    add a
    add a
    add a
    ld c, a
    ld b, HIGH(wCols)               ; BC -> column
    ld a, [zVi]
    ld l, a
    ld h, HIGH(wVerts)
    ld a, [bc]                      ; VX
    ld [hl], a
    inc c
    inc l
    ld a, [bc]
    ld [hl], a
    inc c
    set 5, l                        ; VY + 1
    ld [hl], d
    dec l
    ld [hl], e
    res 5, l
    set 6, l                        ; VZ
    ld a, [bc]
    ld [hl], a
    inc c
    inc l
    ld a, [bc]
    ld [hl], a
    ld a, c
    add 5                           ; column + 3 -> + 8
    ld c, a
    ld a, [zVi]
    rrca
    add 160
    ld l, a                         ; VF
    ld a, [bc]
    ld [hl], a
    and a
    jr nz, .front
    set 4, l                        ; VOC (176 + i)
    ld [hl], $80                    ; behind the near plane
    ret
.front:
    dec c
    ld a, [bc]
    ldh [hS], a
    dec c
    ld a, [bc]
    ldh [hR], a
    push bc
    call ProjectMul
    pop bc
    ld hl, CY
    and a
    SBC_HL_DE
    EXDEHL                          ; DE = sy
    dec c
    ld a, [bc]
    ld h, a
    dec c
    ld a, [bc]
    ld c, a
    ld b, h                         ; BC = sx
    ; fall through

; BC = sx, DE = sy (s16) of front vertex zVi / 2: VSX, VSY, VOC and (on screen) VSX8, VSY8.
StoreVertScreen::
    ld a, [zVi]
    or 96
    ld l, a
    ld h, HIGH(wVerts)
    ld [hl], c
    inc l
    ld [hl], b
    ld a, l
    add 31                          ; VSY
    ld l, a
    ld [hl], e
    inc l
    ld [hl], d
    ld a, [zVi]
    rrca
    add 176
    ld l, a                         ; VOC
    ld a, b
    or d
    jr nz, .off
    ld a, c
    cp VIEW_W
    jr nc, .off
    ld a, e
    cp VIEW_H
    jr nc, .off
    ld [hl], 0
    ld a, l
    add 16
    ld l, a
    ld [hl], c
    add 16
    ld l, a
    ld [hl], e
    ret
.off:
    push hl
    ld h, b
    ld l, c
    call Outcode
    pop hl
    ld [hl], a
    ret

; Near-clip, screen-clip and plot wEdgeN edges at [wEdgePtr] (vertex index pairs) from wVerts.
DrawEdges::
    ld a, [wEdgeN]
    and a
    ret z
    ld [zCount], a
    LD_HL_MEM wEdgePtr
    LD_MEM_HL zPtr
.edge:
    LD_HL_MEM zPtr
    ld e, [hl]                      ; va
    inc hl
    ld c, [hl]                      ; vb
    inc hl
    LD_MEM_HL zPtr
    ld h, HIGH(wVerts)
    ld d, h
    ld a, e
    add 176
    ld e, a                         ; DE -> VOC a
    ld a, c
    add 176
    ld l, a                         ; HL -> VOC b
    ld a, [de]
    or [hl]
    jr nz, .slow
    ld a, e
    add 16
    ld e, a
    ld a, [de]
    ld b, a                         ; x0
    ld a, e
    add 16
    ld e, a
    ld a, [de]
    ld c, a                         ; y0
    ld a, l
    add 16
    ld l, a
    ld d, [hl]                      ; x1
    add 16
    ld l, a
    ld e, [hl]                      ; y1
    call DrawLine
.next:
    ld hl, zCount
    dec [hl]
    jr nz, .edge
    ret
.slow:
    ld a, [de]
    and [hl]
    jr z, .clip
    add a
    call c, NearVert                ; both behind
    jr .next                        ; or the same side outside
.clip:
    ld a, e
    sub 176
    ld [zVa], a
    ld [zMe], a
    ld a, l
    sub 176
    ld [zVb], a
    ld [zOth], a
    ld de, wPts
    call PointFor
    ld a, [zVb]
    ld [zMe], a
    ld a, [zVa]
    ld [zOth], a
    ld de, wPts + 4
    call PointFor
    call ClipDraw
    jr .next

; zMe = vertex, zOth = the other end, DE = destination (x, y words).
PointFor:
    ld a, [zMe]
    add 160
    ld l, a
    ld h, HIGH(wVerts)
    ld a, [hl]
    and a
    jr z, NearClip
    ld a, [zMe]
    add a
    add 96
    ld l, a
    LDI_
    LDI_
    ld a, l
    add 30
    ld l, a                         ; VSY
    LDI_
    LDI_
    ret

; A = vertex, DE -> 6 bytes: VX, VY, VZ.
LoadV3:
    add a
    ld l, a
    ld h, HIGH(wVerts)
    LDI_
    LDI_
    ld a, l
    add 30
    ld l, a
    LDI_
    LDI_
    ld a, l
    add 30
    ld l, a
    LDI_
    LDI_
    ret

; zMe behind, zOth in front: clip to z = 256. DE = destination.
NearClip:
    LD_MEM_DE zDst
    ld a, [zMe]
    ld de, zMeV
    call LoadV3
    ld a, [zOth]
    ld de, zOtV
    call LoadV3
    ld hl, 256
    LD_DE_MEM zMeV + 4
    and a
    SBC_HL_DE
    LD_MEM_HL zN                    ; n = 256 - Z[me]
    LD_HL_MEM zOtV + 4
    and a
    SBC_HL_DE
    LD_MEM_HL zD                    ; d = Z[oth] - Z[me]
    ; X
    LD_HL_MEM zOtV
    LD_DE_MEM zMeV
    and a
    SBC_HL_DE
    EXDEHL
    LD_BC_MEM zN
    LD_HL_MEM zD
    call Lerp16
    LD_HL_MEM zMeV
    add hl, de
    EXDEHL
    ld c, FOCAL_HALF
    call SMul16
    ld hl, CX
    add hl, de
    LD_MEM_HL zSx
    ; Y
    LD_HL_MEM zOtV + 2
    LD_DE_MEM zMeV + 2
    and a
    SBC_HL_DE
    EXDEHL
    LD_BC_MEM zN
    LD_HL_MEM zD
    call Lerp16
    LD_HL_MEM zMeV + 2
    add hl, de
    EXDEHL
    ld c, FOCAL_HALF
    call SMul16
    ld hl, CY
    and a
    SBC_HL_DE
    EXDEHL                          ; DE = sy
    LD_HL_MEM zDst
    LD_BC_MEM zSx
    ld [hl], c
    inc hl
    ld [hl], b
    inc hl
    ld [hl], e
    inc hl
    ld [hl], d
    ret

; DE, HL -> VOC of two vertices behind the near plane. A vertical edge 1/8 to 1 unit ahead (a crate corner
; at the eye) still crosses the view: project it with everything times 8.
NearVert:
    push hl
    ld a, e
    sub 176
    ld de, zMeV
    call LoadV3
    pop hl
    ld a, l
    sub 176
    ld de, zOtV
    call LoadV3
    LD_HL_MEM zMeV
    LD_DE_MEM zOtV
    and a
    SBC_HL_DE
    ret nz
    LD_HL_MEM zMeV + 4
    LD_DE_MEM zOtV + 4
    and a
    SBC_HL_DE
    ret nz
    ld a, d
    and a
    ret nz                          ; Z' < 0
    ld a, e
    cp 32
    ret c
    call .times8
    call SetRecip
    LD_DE_MEM zMeV
    call .proj
    ld hl, CX
    add hl, de
    LD_MEM_HL wPts
    LD_MEM_HL wPts + 4
    LD_DE_MEM zMeV + 2
    call .sy
    LD_MEM_HL wPts + 2
    LD_DE_MEM zOtV + 2
    call .sy
    LD_MEM_HL wPts + 6
    jp ClipDraw
.sy:
    call .proj
    ld hl, CY
    and a
    SBC_HL_DE
    ret
; DE -> DE projected. Limited to +-256 first: further out is off the screen at Z' < 256.
.proj:
    ld a, d
    and a
    jr z, .ok
    inc a
    jr z, .ok
    bit 7, d
    ld de, 256
    jr z, .ok
    ld d, HIGH(-256)
.ok:
    call .times8
    jp ProjectMul
.times8:
    ld b, 3
.sh:
    sla e
    rl d
    dec b
    jr nz, .sh
    ret

; ---- screen clip -------------------------------------------------------------------------------
; HL = x, DE = y -> A = outcode: 1 left, 2 right, 4 top, 8 bottom. Clobbers B.
Outcode:
    ld b, 0
    bit 7, h
    jr z, .xnn
    ld b, 1
    jr .y
.xnn:
    ld a, h
    and a
    jr nz, .right
    ld a, l
    cp VIEW_W
    jr c, .y
.right:
    ld b, 2
.y:
    bit 7, d
    jr z, .ynn
    ld a, b
    or 4
    ret
.ynn:
    ld a, d
    and a
    jr nz, .bot
    ld a, e
    cp VIEW_H
    jr c, .ok
.bot:
    ld a, b
    or 8
    ret
.ok:
    ld a, b
    ret

SwapPts:
    LD_HL_MEM wPts
    LD_DE_MEM wPts + 4
    LD_MEM_DE wPts
    LD_MEM_HL wPts + 4
    LD_HL_MEM wPts + 2
    LD_DE_MEM wPts + 6
    LD_MEM_DE wPts + 2
    LD_MEM_HL wPts + 6
    ret

; wPts = x0 y0 x1 y1: 16-bit Cohen-Sutherland, then DrawLine.
ClipDraw:
    ld a, 8
    ld [zGuard], a
.iter:
    LD_HL_MEM wPts
    LD_DE_MEM wPts + 2
    call Outcode
    ld [zOc], a
    LD_HL_MEM wPts + 4
    LD_DE_MEM wPts + 6
    call Outcode
    ld c, a                         ; oc1
    ld a, [zOc]
    or c
    jr z, .draw
    ld a, [zOc]
    and c
    ret nz
    ld a, [zOc]
    and a
    jr nz, .pout
    ld a, c
    ld [zOc], a
    call SwapPts
    ld a, [zOc]
.pout:
    ld c, a
    bit 0, c
    jr nz, .left
    bit 1, c
    jr nz, .rightc
    bit 2, c
    jr nz, .top
    ld hl, VIEW_H - 1
    call ClipY
    jr .next
.left:
    ld hl, 0
    call ClipX
    jr .next
.rightc:
    ld hl, VIEW_W - 1
    call ClipX
    jr .next
.top:
    ld hl, 0
    call ClipY
.next:
    ld hl, zGuard
    dec [hl]
    jr nz, .iter
    ret
.draw:
    ld a, [wPts]
    ld b, a
    ld a, [wPts + 2]
    ld c, a
    ld a, [wPts + 4]
    ld d, a
    ld a, [wPts + 6]
    ld e, a
    jp DrawLine

; Clip point 0 against x = HL.
ClipX:
    LD_MEM_HL zBnd
    LD_DE_MEM wPts
    and a
    SBC_HL_DE
    ld b, h
    ld c, l                         ; n = bnd - x0
    LD_HL_MEM wPts + 6
    LD_DE_MEM wPts + 2
    and a
    SBC_HL_DE
    push hl                         ; y1 - y0
    LD_HL_MEM wPts + 4
    LD_DE_MEM wPts
    and a
    SBC_HL_DE                       ; d = x1 - x0
    pop de
    call Lerp16
    LD_HL_MEM wPts + 2
    add hl, de
    LD_MEM_HL wPts + 2
    LD_HL_MEM zBnd
    LD_MEM_HL wPts
    ret

; Clip point 0 against y = HL.
ClipY:
    LD_MEM_HL zBnd
    LD_DE_MEM wPts + 2
    and a
    SBC_HL_DE
    ld b, h
    ld c, l                         ; n = bnd - y0
    LD_HL_MEM wPts + 4
    LD_DE_MEM wPts
    and a
    SBC_HL_DE
    push hl                         ; x1 - x0
    LD_HL_MEM wPts + 6
    LD_DE_MEM wPts + 2
    and a
    SBC_HL_DE                       ; d = y1 - y0
    pop de
    call Lerp16
    LD_HL_MEM wPts
    add hl, de
    LD_MEM_HL wPts
    LD_HL_MEM zBnd
    LD_MEM_HL wPts + 2
    ret

SECTION "rzvars", WRAM0
zCam:       ds 2
zTc::       ds 2                    ; zTc, zTs: one 4-byte record
zTs::       ds 2
zX:         ds 2
zRec:       ds 1
zCount::    ds 1
zPtr::      ds 2
zVi::       ds 1                    ; 2 * vertex index
zCol::      ds 1
zVa:        ds 1
zVb:        ds 1
zMe:        ds 1
zOth:       ds 1
zDst:       ds 2
zN:         ds 2
zD:         ds 2
zSx:        ds 2
zMeV:       ds 6                    ; x, y, z
zOtV:       ds 6
zBnd:       ds 2
zOc:        ds 1
zGuard:     ds 1
