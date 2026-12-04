; Frame time readout under the view, "ms" + 3 digits, as the other ports show it: the whole game
; frame, vsync wait included, so it moves in 20 ms steps.
; Counted from the 300 Hz Gate Array interrupts: nothing may hold them off for more than about
; 2 ms (32 scanlines), or the Gate Array stretches the next period and the count runs slow.

MS_ADDR equ 22*64+VIEW_X+(VIEW_BYTES-20)/2      ; char row 22, five 4-byte glyphs, centred
G_M     equ 10
G_S     equ 11

; Call once per frame, right after the flip.
frametime
        ld hl,(ticks)
        ld de,(last_ticks)
        ld (last_ticks),hl
        or a
        sbc hl,de               ; interrupts in the last frame
        ld de,3
        add hl,de               ; frames of 6 interrupts, rounded
        ld de,-6
        ld b,0
.n      add hl,de
        jr nc,.done
        inc b
        ld a,b
        cp 49                   ; 980 ms
        jr c,.n
.done   ld a,b                  ; ms = 20 n: hundreds = n / 5, tens = 2 (n % 5), units = 0
        ld c,0
.h      cp 5
        jr c,.t
        sub 5
        inc c
        jr .h
.t      add a,a
        ld (ms_tens),a
        ld a,c
        ld (ms_hund),a
        ret

; Draw "msNNN" into the draw buffer.
showms
        ld a,(draw_buf)
        add a,hi(MS_ADDR)
        ld d,a
        ld e,lo(MS_ADDR)
        ld a,G_M
        call drawglyph
        ld a,G_S
        call drawglyph
        ld a,(ms_hund)
        call drawglyph
        ld a,(ms_tens)
        call drawglyph
        xor a                   ; fall through

; A = glyph, DE = screen address of its top scanline. 4 bytes x 8 lines; DE moves right 4 bytes.
drawglyph
        ld l,a
        ld h,0
        repeat 5
        add hl,hl
        rend
        ld bc,MsFont
        add hl,bc
        repeat 8
        push de
        ldi
        ldi
        ldi
        ldi
        pop de
        ld a,d
        add a,8
        ld d,a
        rend
        ld a,d
        sub 64                  ; back to scanline 0 (8 x &800)
        ld d,a
        ld a,e
        add a,4
        ld e,a
        ret

last_ticks dw 0
ms_hund    db 0
ms_tens    db 0
