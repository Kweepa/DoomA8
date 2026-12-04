; Room renderer: rotate, project, near clip, screen clip, draw.
; From gbc/render.asm (spec: tools/cpc_spec.py).
;
; Mesh record (tools/cpc_build.py, indices pre-scaled to offsets):
;   db nux, nuz, nuy, nc, nv, ne
;   db ux[nux], uz[nuz], uy[nuy]
;   cols  (xid*4, zid*4)[nc]
;   verts (col*16, yid*2)[nv]
;   edges (a*16, b*16)[ne]
;
;
; Rooms and objects differ only in how they fill UNIQ; meshdraw is shared.
; UNIQ page : X entries at +0, Z entries at +64 (4 bytes), view Y at +128 (2 bytes).
;             Column X' = X.0 - Z.2, Z' = X.2 + Z.0
; COLS page : 16-byte records  0 X, 2 Z, 4 SX, 6 M, 7 shift, 9 front
; VERTS page: 16-byte records  0 outcode, 1 x, 2 y (bytes, valid when outcode 0),
;             4 SX, 6 SY (16-bit), 8 X, 10 Y, 12 Z
; Outcode: 1 left, 2 right, 4 top, 8 bottom; #80 alone = behind the near plane.

CX      equ VIEW_W/2            ; VIEW_*, NEAR_MUL: build/gen_const.asm
CY      equ VIEW_H/2

macro neg_de
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
mend

; B = count, HL -> unique values, DE -> UNIQ dest; (rot_cam) = camera coordinate.
rotuniq
.l      push bc
        push de
        ld a,(hl)
        inc hl
        push hl
        ld h,a
        ld l,0
        ld de,(rot_cam)
        or a
        sbc hl,de               ; d = u*256 - cam
        push hl
        ex de,hl
        ld a,(r_cos)
        call smul16
        ld (rot_c),de
        pop de
        ld a,(r_sin)
        call smul16
        ld (rot_s),de
        pop hl                  ; source pointer
        ld (rot_src),hl
        pop de                  ; dest
        ld hl,rot_c
        ldi
        ldi
        ldi
        ldi
        ld hl,(rot_src)
        pop bc
        djnz .l
        ret

; sin / cos of the camera yaw.
camtrig
        ld a,(cam_yaw)
        ld l,a
        ld h,hi(SinTab)
        ld a,(hl)
        ld (r_sin),a
        ld a,l
        add a,64
        ld l,a
        ld a,(hl)
        ld (r_cos),a
        ret

; HL -> mesh record.
renderscene
        push hl
        call camtrig
        pop hl
        ld de,m_nux
        ld bc,6
        ldir                    ; HL -> ux
        ld de,(cam_x)
        ld (rot_cam),de
        ld a,(m_nux)
        ld b,a
        ld de,UNIQ
        call rotuniq
        ld de,(cam_z)
        ld (rot_cam),de
        ld a,(m_nuz)
        ld b,a
        ld de,UNIQ+64
        call rotuniq
        ; view Y per unique height: y*256 - camY
        ld a,(m_nuy)
        ld b,a
        ld de,UNIQ+128
.uy     ld a,(hl)
        inc hl
        push hl
        ld h,a
        ld l,0
        push de
        ld de,(cam_y)
        or a
        sbc hl,de
        pop de
        ex de,hl
        ld (hl),e
        inc l
        ld (hl),d
        inc l
        ex de,hl
        pop hl
        djnz .uy

; HL -> cols; UNIQ filled, m_* set.
meshdraw
        ld (m_ptr),hl

        ; ---- columns -------------------------------------------------
        ld a,(m_nc)
        ld (r_count),a
        ld de,COLS
        ld (r_dst),de
.col    ld hl,(m_ptr)
        ld e,(hl)               ; xid*4
        inc hl
        ld a,(hl)               ; zid*4
        inc hl
        ld (m_ptr),hl
        add a,64
        ld c,a                  ; C = Z entry
        ld d,hi(UNIQ)           ; DE -> X entry
        ld b,d                  ; BC -> Z entry
        ; X' = XC - ZS
        ld a,(de)
        ld l,a
        inc e
        ld a,(de)
        ld h,a                  ; HL = XC
        inc e
        push de
        inc c
        inc c                   ; BC -> ZS
        ld a,(bc)
        ld e,a
        inc c
        ld a,(bc)
        ld d,a
        or a
        sbc hl,de
        ld (r_x),hl
        ; Z' = XS + ZC
        pop de                  ; DE -> XS
        ld a,(de)
        ld l,a
        inc e
        ld a,(de)
        ld h,a
        dec c
        dec c
        dec c                   ; BC -> ZC
        ld a,(bc)
        ld e,a
        inc c
        ld a,(bc)
        ld d,a
        add hl,de               ; Z'
        ld de,(r_dst)
        ld a,(r_x)
        ld (de),a
        inc e
        ld a,(r_x+1)
        ld (de),a
        inc e
        ld a,l
        ld (de),a
        inc e
        ld a,h
        ld (de),a
        inc e                   ; DE -> SX
        ld a,h
        dec a
        cp 127
        jr nc,.rear             ; front <=> Z' >= 256
        push de
        ex de,hl
        call setrecip
        ld de,(r_x)
        call projmul
        ld hl,CX
        add hl,de
        pop de
        ld a,l
        ld (de),a
        inc e
        ld a,h
        ld (de),a
        inc e
        ld a,(prj_r)
        ld (de),a               ; M
        inc e
        ld a,(prj_sh)
        ld (de),a
        inc e
        inc e
        ld a,1
        ld (de),a
        jr .colnext
.rear   ld a,e
        add a,5                 ; (SX at +4)
        ld e,a                  ; -> front flag
        xor a
        ld (de),a
.colnext
        ld hl,r_dst
        ld a,(hl)
        add a,16
        ld (hl),a
        ld hl,r_count
        dec (hl)
        jp nz,.col

        ; ---- vertices ------------------------------------------------
        ld a,(m_nv)
        ld (r_count),a
        ld de,VERTS
        ld (r_dst),de
.vert   ld hl,(m_ptr)
        ld a,(hl)               ; col*16
        inc hl
        ld (r_col),a
        ld c,a
        ld a,(hl)               ; yid*2
        inc hl
        ld (m_ptr),hl
        add a,128
        ld l,a
        ld h,hi(UNIQ)
        ld e,(hl)
        inc l
        ld d,(hl)               ; DE = Y'
        ld (r_y),de
        ld b,hi(COLS)           ; BC -> column
        ld hl,(r_dst)
        set 3,l                 ; -> X
        ld a,(bc)
        ld (hl),a
        inc c
        inc l
        ld a,(bc)
        ld (hl),a
        inc c
        inc l
        ld (hl),e               ; Y
        inc l
        ld (hl),d
        inc l
        ld a,(bc)               ; Z
        ld (hl),a
        inc c
        inc l
        ld a,(bc)
        ld (hl),a
        ld a,c
        add a,6                 ; column +3 -> +9
        ld c,a
        ld a,(bc)
        or a
        jr z,.vrear
        ld a,c
        sub 3
        ld c,a                  ; -> M
        ld a,(bc)
        ld (prj_r),a
        inc c
        ld a,(bc)
        ld (prj_sh),a
        ld de,(r_y)
        call projmul
        ld hl,CY
        or a
        sbc hl,de
        ex de,hl                ; DE = sy
        ld a,(r_col)
        add a,4
        ld l,a
        ld h,hi(COLS)
        ld c,(hl)
        inc l
        ld b,(hl)               ; BC = sx
        ld hl,(r_dst)
        set 2,l                 ; -> SX
        ld (hl),c
        inc l
        ld (hl),b
        inc l
        ld (hl),e
        inc l
        ld (hl),d
        ld a,l
        and #f0
        ld l,a                  ; -> outcode
        ld a,b
        or d
        jr nz,.vout
        ld a,c
        cp VIEW_W
        jr nc,.vout
        ld a,e
        cp VIEW_H
        jr nc,.vout
        ld (hl),0
        inc l
        ld (hl),c
        inc l
        ld (hl),e
        jr .vnext
.vout   push hl
        ld h,b
        ld l,c
        call outcode
        pop hl
        ld (hl),a
        jr .vnext
.vrear  ld hl,(r_dst)
        ld (hl),#80
.vnext  ld hl,r_dst
        ld a,(hl)
        add a,16
        ld (hl),a
        ld hl,r_count
        dec (hl)
        jp nz,.vert

        ld hl,(m_ptr)
        ld a,(m_ne)
        ; fall through

; HL -> edges (vertex offsets), A = count; VERTS filled.
drawedges
        ld (e_count),a
.edge   ld e,(hl)
        inc hl
        ld c,(hl)
        inc hl
        ld (e_ptr),hl
        ld d,hi(VERTS)          ; DE -> vertex a
        ld h,d
        ld l,c                  ; HL -> vertex b
        ld a,(de)
        or (hl)
        jr nz,.slow
        inc e
        inc l
        ld a,(de)
        ld b,a
        inc e
        ld a,(de)
        ld c,a
        ld d,(hl)
        inc l
        ld e,(hl)
        call drawline
.next   ld hl,(e_ptr)
        ld a,(e_count)
        dec a
        ld (e_count),a
        jp nz,.edge
        ret
.slow   ld a,(de)
        and (hl)
        jr nz,.next             ; same side outside, or both behind
        ld a,e
        ld (v_a),a
        ld a,l
        ld (v_b),a
        ld (v_oth),a
        ld a,e
        ld (v_me),a
        ld de,pts
        call pointfor
        ld a,(v_b)
        ld (v_me),a
        ld a,(v_a)
        ld (v_oth),a
        ld de,pts+4
        call pointfor
        call clipdraw
        jr .next

; (v_me) = vertex, (v_oth) = other end, DE = dest (x, y).
pointfor
        ld a,(v_me)
        ld l,a
        ld h,hi(VERTS)
        bit 7,(hl)
        jr nz,nearclip
        set 2,l                 ; -> SX
        ldi
        ldi
        ldi
        ldi
        ret

; (v_me) behind, (v_oth) in front: clip to z = 256. DE = dest.
nearclip
        ld (n_dst),de
        ld h,hi(VERTS)
        ld a,(v_me)
        or 8                    ; -> X, Y, Z
        ld l,a
        ld de,me_x
        ldi
        ldi
        ldi
        ldi
        ldi
        ldi
        ld h,hi(VERTS)
        ld a,(v_oth)
        or 8
        ld l,a
        ld de,ot_x
        ldi
        ldi
        ldi
        ldi
        ldi
        ldi
        ld hl,256
        ld de,(me_z)
        or a
        sbc hl,de
        ld (n_n),hl             ; n = 256 - Z[me]
        ld hl,(ot_z)
        or a
        sbc hl,de
        ld (n_d),hl             ; d = Z[oth] - Z[me]
        ; X
        ld hl,(ot_x)
        ld de,(me_x)
        or a
        sbc hl,de
        ex de,hl
        ld bc,(n_n)
        ld hl,(n_d)
        call lerp16
        ld hl,(me_x)
        add hl,de
        ex de,hl
        ld a,NEAR_MUL
        call smul16
        ld hl,CX
        add hl,de
        ld (n_sx),hl
        ; Y
        ld hl,(ot_y)
        ld de,(me_y)
        or a
        sbc hl,de
        ex de,hl
        ld bc,(n_n)
        ld hl,(n_d)
        call lerp16
        ld hl,(me_y)
        add hl,de
        ex de,hl
        ld a,NEAR_MUL
        call smul16
        ld hl,CY
        or a
        sbc hl,de
        ex de,hl
        ld hl,(n_dst)
        ld bc,(n_sx)
        ld (hl),c
        inc hl
        ld (hl),b
        inc hl
        ld (hl),e
        inc hl
        ld (hl),d
        ret

; ---- screen clip ---------------------------------------------------------

; HL = x, DE = y -> A = outcode: 1 left, 2 right, 4 top, 8 bottom. Clobbers B.
outcode
        ld b,0
        bit 7,h
        jr z,.xnn
        ld b,1
        jr .y
.xnn    ld a,h
        or a
        jr nz,.right
        ld a,l
        cp VIEW_W
        jr c,.y
.right  ld b,2
.y      bit 7,d
        jr z,.ynn
        ld a,b
        or 4
        ret
.ynn    ld a,d
        or a
        jr nz,.bot
        ld a,e
        cp VIEW_H
        jr c,.ok
.bot    ld a,b
        or 8
        ret
.ok     ld a,b
        ret

swappts
        ld hl,(pts)
        ld de,(pts+4)
        ld (pts),de
        ld (pts+4),hl
        ld hl,(pts+2)
        ld de,(pts+6)
        ld (pts+2),de
        ld (pts+6),hl
        ret

; pts = x0 y0 x1 y1: 16-bit Cohen-Sutherland, then drawline.
clipdraw
        ld a,8
        ld (c_guard),a
.iter   ld hl,(pts)
        ld de,(pts+2)
        call outcode
        ld (oc0),a
        ld hl,(pts+4)
        ld de,(pts+6)
        call outcode
        ld c,a                  ; oc1
        ld a,(oc0)
        or c
        jr z,.draw
        ld a,(oc0)
        and c
        ret nz
        ld a,(oc0)
        or a
        jr nz,.pout
        ld a,c
        ld (oc0),a
        call swappts
        ld a,(oc0)
.pout   ld c,a
        bit 0,c
        jr nz,.left
        bit 1,c
        jr nz,.rightc
        bit 2,c
        jr nz,.top
        ld hl,VIEW_H-1
        call clipy
        jr .next
.left   ld hl,0
        call clipx
        jr .next
.rightc ld hl,VIEW_W-1
        call clipx
        jr .next
.top    ld hl,0
        call clipy
.next   ld a,(c_guard)
        dec a
        ld (c_guard),a
        jr nz,.iter
        ret
.draw   ld a,(pts)
        ld b,a
        ld a,(pts+2)
        ld c,a
        ld a,(pts+4)
        ld d,a
        ld a,(pts+6)
        ld e,a
        jp drawline

; Clip point 0 against x = HL.
clipx
        ld (c_bnd),hl
        ld de,(pts)
        or a
        sbc hl,de
        ld b,h
        ld c,l                  ; n = bnd - x0
        ld hl,(pts+6)
        ld de,(pts+2)
        or a
        sbc hl,de
        push hl                 ; y1 - y0
        ld hl,(pts+4)
        ld de,(pts)
        or a
        sbc hl,de               ; d = x1 - x0
        pop de
        call lerp16
        ld hl,(pts+2)
        add hl,de
        ld (pts+2),hl
        ld hl,(c_bnd)
        ld (pts),hl
        ret

; Clip point 0 against y = HL.
clipy
        ld (c_bnd),hl
        ld de,(pts+2)
        or a
        sbc hl,de
        ld b,h
        ld c,l                  ; n = bnd - y0
        ld hl,(pts+4)
        ld de,(pts)
        or a
        sbc hl,de
        push hl                 ; x1 - x0
        ld hl,(pts+6)
        ld de,(pts+2)
        or a
        sbc hl,de               ; d = y1 - y0
        pop de
        call lerp16
        ld hl,(pts)
        add hl,de
        ld (pts),hl
        ld hl,(c_bnd)
        ld (pts+2),hl
        ret

cam_x   dw 0
cam_y   dw 0
cam_z   dw 0
cam_yaw db 0
r_sin   db 0
r_cos   db 0
rot_cam dw 0
rot_src dw 0
rot_c   dw 0
rot_s   dw 0                    ; must follow rot_c
m_nux   db 0                    ; header copy, 6 bytes in this order
m_nuz   db 0
m_nuy   db 0
m_nc    db 0
m_nv    db 0
m_ne    db 0
m_ptr   dw 0
r_count db 0
r_dst   dw 0
r_x     dw 0
r_y     dw 0
r_col   db 0
e_count db 0
e_ptr   dw 0
v_a     db 0
v_b     db 0
v_me    db 0
v_oth   db 0
n_dst   dw 0
n_n     dw 0
n_d     dw 0
n_sx    dw 0
me_x    dw 0                    ; x, y, z: 6 bytes in a row
me_y    dw 0
me_z    dw 0
ot_x    dw 0
ot_y    dw 0
ot_z    dw 0
pts     ds 8
oc0     db 0
c_guard db 0
c_bnd   dw 0
