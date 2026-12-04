; Fixed-point math. From gbc/math.asm with an 8-bit reciprocal and lerp (spec: tools/cpc_spec.py).
; No IX / IY anywhere (tools/cpc_z80.py does not implement them).
; The ISR must not touch the alternate registers: A' is scratch here.

; A * E (unsigned) -> HL via sq[a+e] - sq[|a-e|]. Keeps E. Clobbers A, BC, D.
; mul8i is the same inline (saves the call / ret on the hot paths).
macro mul8i
        ld l,a
        sub e
        jr nc,@pos
        neg
@pos    ld d,a                  ; |a-e|
        ld a,l
        add a,e
        ld c,a
        ld a,hi(SqLo)
        adc a,0
        ld b,a                  ; BC -> sq[a+e]
        ld l,d
        ld h,hi(SqLo)           ; HL -> sq[|a-e|]
        ld a,(bc)
        sub (hl)
        ld d,a
        inc b
        inc b                   ; inc keeps the borrow
        inc h
        inc h
        ld a,(bc)
        sbc a,(hl)
        ld h,a
        ld l,d
mend

mul8
        mul8i
        ret

; DE (s16) * A (s8) >> 7, sign-magnitude truncation -> DE. Clobbers A, BC, HL, A'.
smul16
        ld h,a
        xor d
        ld (.sgn+1),a
        ld a,h
        or a
        jp p,.mpos
        neg
.mpos   ld l,a                  ; |m|
        bit 7,d
        jr z,.dpos
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
.dpos   ld a,d
        ex af,af'               ; A' = value high
        ld a,e
        ld e,l                  ; E = |m|
        mul8i               ; lo * |m|
        push hl
        ex af,af'
        mul8i               ; hi * |m|
        pop bc                  ; B = t1, C = t0
        ld a,l
        add a,b
        ld e,a
        ld a,h
        adc a,0
        ld d,a                  ; DE = t2:t1
        rl c                    ; carry = t0 bit 7
        rl e
        rl d                    ; DE = t >> 7
.sgn    ld a,0
        or a
        ret p
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
        ret

; DE = Z (>= 256) -> (prj_r) = round(80*256/zn), (prj_sh) = s, zn = Z >> s in 128..255.
setrecip
        ld b,0
.l      srl d
        rr e
        inc b
        ld a,d
        or a
        jr nz,.l
        ld a,b
        ld (prj_sh),a
        ld l,e
        ld h,hi(RecipTab)       ; entries 128..255
        ld a,(hl)
        ld (prj_r),a
        ret

; DE (s16) -> DE = sign * ((|DE| * M) >> (8 + prj_sh)). Two 8x8 products. Clobbers A, BC, HL, A'.
projmul
        ld a,d
        ld (.sgn+1),a
        or a
        jp p,.pos
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
.pos    ld a,d
        ex af,af'               ; A' = v high
        ld a,(prj_r)
        ld c,a
        ld a,e
        ld e,c                  ; E = M
        mul8i               ; vl * M
        ld a,h
        ex af,af'               ; A' = its high byte, A = v high
        mul8i               ; vh * M
        ex af,af'
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(prj_sh)
        ld b,a
.sh     srl h
        rr l
        djnz .sh
        ex de,hl
.sgn    ld a,0
        or a
        ret p
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
        ret

; DE = Y, BC = n, HL = d (s16), |n| <= |d| -> DE = sign * ((|Y| * t) >> 8),
; t = round(|n| * 256 / |d|) capped at 255, n and d shrunk to d <= 255 first. (A8 lerp16 style.)
lerp16
        ld a,d
        xor b
        xor h
        ld (.sgn+1),a
        bit 7,d
        jr z,.ypos
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
.ypos   bit 7,b
        jr z,.npos
        xor a
        sub c
        ld c,a
        sbc a,a
        sub b
        ld b,a
.npos   bit 7,h
        jr z,.dpos
        xor a
        sub l
        ld l,a
        sbc a,a
        sub h
        ld h,a
.dpos   ld a,h
        or a
        jr z,.shrunk
        srl h
        rr l
        srl b
        rr c
        jr .dpos
.shrunk ld a,l
        or a
        jr z,.zero
        ld a,c
        cp l
        jr nc,.full
        ld bc,#0800             ; B = bits, C = quotient
.dv     sla c
        add a,a
        jr c,.dsub
        cp l
        jr c,.dnext
.dsub   sub l
        inc c
.dnext  djnz .dv
        add a,a                 ; round up when the remainder is >= d/2
        jr c,.up
        cp l
        jr c,.mul
.up     inc c
        jr nz,.mul
.full   ld c,255
.mul    ld a,d
        ex af,af'               ; A' = Y high
        ld a,e
        ld e,c                  ; E = t
        mul8i
        ld a,h
        ex af,af'
        mul8i
        ex af,af'
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ex de,hl
.sgn    ld a,0
        or a
        ret p
        xor a
        sub e
        ld e,a
        sbc a,a
        sub d
        ld d,a
        ret
.zero   ld de,0
        ret

prj_r   dw 0
prj_sh  db 0
