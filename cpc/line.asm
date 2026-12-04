; Line setup for the generated mode 0 bodies (tools/cpc_genlines.py).

; B = x0, C = y0, D = x1, E = y1: hires, inside VIEW_W x VIEW_H; x is halved here. Clobbers all.
drawline
        srl b
        srl d
        ld a,d
        sub b
        jr nc,.ordered
        neg
        ld h,b
        ld b,d
        ld d,h
        ld h,c
        ld c,e
        ld e,h
.ordered
        or a
        jp z,vline
        ld l,a                  ; dx
        ld h,0                  ; kind: down
        ld a,e
        sub c
        jr nc,.down
        neg
        ld h,2                  ; kind: up (kind * 2)
.down   ld e,a                  ; dy
        ld a,l
        cp e
        jr nc,.xmajor
        ld d,e                  ; D = M = dy
        ld e,l                  ; E = m = dx
        ld a,h
        add a,4                 ; Y-major
        ld h,a
        jr .kind
.xmajor ld d,l                  ; D = M = dx, E = m = dy
.kind   ld a,b
        and 1
        add a,h                 ; kind * 2 + phase
        add a,a
        ld l,a
        ld h,0
        push de                 ; M, m
        ld de,LineTable
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)               ; DE = body
        ld h,hi(RowLo)
        ld l,c
        ld a,(hl)
        inc h
        ld h,(hl)
        ld l,a                  ; HL = row offset
        ld a,b
        rrca
        and 127
        add a,l
        ld l,a
        ld a,h
draw_hi add a,#40               ; patched: high byte of the draw buffer
        ld h,a
        pop bc                  ; B = M, C = m
        push de                 ; entry: `ret` jumps to it
        ld d,b
        inc d                   ; pixel count
        ld a,b
        srl a                   ; err = M / 2
        ret

; Vertical: B = fat x, C / E = the two ys (either order). One byte column, so inside a character
; row the 8 scanlines differ only in H bits 3-5 and can be visited in Gray code order
; (0 1 3 2 6 7 5 4): one set / res per step instead of an add.
vline
        ld a,e
        sub c
        jr nc,.down
        neg
        ld c,e                  ; start at the upper end
.down   inc a
        ld d,a                  ; D = pixels left
        ld h,hi(RowLo)
        ld l,c
        ld a,(hl)
        inc h
        ld h,(hl)
        ld l,a                  ; HL = row offset
        ld a,b
        rrca
        and 127
        add a,l
        ld l,a
        ld a,(draw_hi+1)
        add a,h
        ld h,a
        ld e,#80                ; E = pixel mask: pen 1, left pixel
        bit 0,b
        jr z,.masked
        ld e,#40
.masked
        ld a,c
        and 7
        jr z,.rows
.head   ld a,(hl)               ; down to the next character row (or the end)
        or e
        ld (hl),a
        dec d
        ret z
        ld a,h
        add a,8
        ld h,a
        and #38
        jr nz,.head
        ld a,l                  ; scanline 7 -> scanline 0 of the next row
        add a,#40
        ld l,a
        ld a,h
        adc a,#c0
        ld h,a
.rows   ld a,d
        sub 8
        jr c,.tail
        ld d,a
        ld a,(hl) : or e : ld (hl),a : set 3,h          ; scanline 0 -> 1
        ld a,(hl) : or e : ld (hl),a : set 4,h          ; 1 -> 3
        ld a,(hl) : or e : ld (hl),a : res 3,h          ; 3 -> 2
        ld a,(hl) : or e : ld (hl),a : set 5,h          ; 2 -> 6
        ld a,(hl) : or e : ld (hl),a : set 3,h          ; 6 -> 7
        ld a,(hl) : or e : ld (hl),a : res 4,h          ; 7 -> 5
        ld a,(hl) : or e : ld (hl),a : res 3,h          ; 5 -> 4
        ld a,(hl) : or e : ld (hl),a : res 5,h          ; 4 -> 0
        ld a,d
        or a
        ret z
        ld bc,64
        add hl,bc
        jp .rows
.tail   ld a,d                  ; 0..7 left
        or a
        ret z
.t      ld a,(hl)
        or e
        ld (hl),a
        dec d
        ret z
        ld a,h
        add a,8
        ld h,a
        jr .t
