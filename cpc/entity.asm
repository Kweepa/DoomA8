; Entity meshes. From gbc/entity.asm (spec: tools/cpc_spec.py).
;
; Instance: dw mesh, ox, oy, oz (8.8); db yaw
; Mesh    : db shift, radius ; then the render.asm mesh record (signed local ux / uz / uy)

; A = signed local coordinate, E = signed trig -> DE = sign * ((|a| * |e|) >> (shift - 1)).
mulsh
        ld b,a
        xor e
        ld (ms_sgn+1),a
        ld a,e
        or a
        jp p,.tpos
        neg
        ld e,a
.tpos   ld a,b
        or a
        jp p,.lpos
        neg
.lpos   mul8i
ent_sh  ld b,1                  ; patched: shift - 1 (>= 1)
.sh     srl h
        rr l
        djnz .sh
        ex de,hl
ms_sgn  ld a,0
        or a
        ret p
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
        ret

; HL -> instance. Culls, transforms into VERTS and draws.
drawentity
        ld e,(hl)
        inc hl
        ld d,(hl)               ; mesh
        inc hl
        push de
        ld de,en_ox
        ld bc,7
        ldir                    ; ox, oy, oz, yaw
        pop hl                  ; HL -> mesh
        ld a,(hl)
        inc hl
        ld c,a                  ; shift
        dec a
        ld (ent_sh+1),a
        ld a,8
        sub c
        ld (ent_ysh+1),a        ; Y shift = 8 - S
        ld a,(hl)
        inc hl
        ld (en_rad),a
        ld de,m_nux
        ld bc,6
        ldir
        ld (en_vp),hl           ; -> ux
        call camtrig
        ld hl,(en_ox)
        ld de,(cam_x)
        or a
        sbc hl,de
        ld (en_ax),hl
        ld hl,(en_oz)
        ld de,(cam_z)
        or a
        sbc hl,de
        ld (en_az),hl
        ; X0 = dx*cs - dz*sn
        ld de,(en_ax)
        ld a,(r_cos)
        call smul16
        ld (en_x0),de
        ld de,(en_az)
        ld a,(r_sin)
        call smul16
        ld hl,(en_x0)
        or a
        sbc hl,de
        ld (en_x0),hl
        ; Z0 = dx*sn + dz*cs
        ld de,(en_ax)
        ld a,(r_sin)
        call smul16
        ld (en_z0),de
        ld de,(en_az)
        ld a,(r_cos)
        call smul16
        ld hl,(en_z0)
        add hl,de
        ld (en_z0),hl
        ld hl,(en_oy)
        ld de,(cam_y)
        or a
        sbc hl,de
        ld (en_y0),hl

        ; cull: zt = Z0 + radius*256 < 256, or |X0| > zt
        ld hl,(en_z0)
        ld a,(en_rad)
        add a,h
        ld h,a                  ; HL = zt
        bit 7,h
        ret nz
        or a
        ret z
        ld de,(en_x0)
        bit 7,d
        jr z,.xpos
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
.xpos   or a
        sbc hl,de
        ret c

        ; object rotation: camera yaw + object yaw
        ld a,(cam_yaw)
        ld hl,en_yaw
        add a,(hl)
        ld l,a
        ld h,hi(SinTab)
        ld a,(hl)
        ld (en_sin),a
        ld a,l
        add a,64
        ld l,a
        ld a,(hl)
        ld (en_cos),a

        ; unique X: (X0 + ux*cos, Z0 + ux*sin); unique Z: (uz*cos, uz*sin)
        ld hl,(en_x0)
        ld (en_bx),hl
        ld hl,(en_z0)
        ld (en_bz),hl
        ld a,(m_nux)
        ld b,a
        ld de,UNIQ
        ld hl,(en_vp)
        call entuniq
        push hl
        ld hl,0
        ld (en_bx),hl
        ld (en_bz),hl
        pop hl
        ld a,(m_nuz)
        ld b,a
        ld de,UNIQ+64
        call entuniq
        ; view Y per unique height: Y0 + (uy << (8 - S))
        ld a,(m_nuy)
        ld b,a
        ld de,UNIQ+128
eu_y    ld a,(hl)
        inc hl
        push hl
        ld l,a
        add a,a
        sbc a,a
        ld h,a
ent_ysh ld c,6
.ysh    add hl,hl
        dec c
        jr nz,.ysh
        push de
        ld de,(en_y0)
        add hl,de
        pop de
        ex de,hl
        ld (hl),e
        inc l
        ld (hl),d
        inc l
        ex de,hl
        pop hl
        djnz eu_y
        jp meshdraw

; B = count, HL -> unique local coordinates, DE -> UNIQ dest.
; Writes (en_bx + u*cos, en_bz + u*sin). Returns HL past the list.
entuniq
.l      ld a,(hl)
        inc hl
        push bc
        push hl
        push de
        ld (en_u),a
        ld a,(en_cos)
        ld e,a
        ld a,(en_u)
        call mulsh
        ld hl,(en_bx)
        add hl,de
        ld (en_x),hl
        ld a,(en_sin)
        ld e,a
        ld a,(en_u)
        call mulsh
        ld hl,(en_bz)
        add hl,de
        pop de
        ex de,hl                ; DE = Z part, HL = dest
        ld bc,(en_x)
        ld (hl),c
        inc l
        ld (hl),b
        inc l
        ld (hl),e
        inc l
        ld (hl),d
        inc l
        ex de,hl                ; DE = next dest
        pop hl
        pop bc
        djnz .l
        ret

en_ox   dw 0                    ; ox, oy, oz, yaw: 7 bytes in a row
en_oy   dw 0
en_oz   dw 0
en_yaw  db 0
en_rad  db 0
en_vp   dw 0
en_ax   dw 0
en_az   dw 0
en_x0   dw 0
en_y0   dw 0
en_z0   dw 0
en_sin  db 0
en_cos  db 0
en_u    db 0
en_bx   dw 0
en_bz   dw 0
en_x    dw 0
