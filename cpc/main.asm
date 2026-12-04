; CPC rendering spike: E1M1 spawn room, camera spinning on the spot, room + its objects.
; Mode 0, 64 bytes per row, 112 x 160 fat-pixel viewport, buffers at &4000 and &C000.
; Loaded as a snapshot (tools/cpc_build.py); no firmware.

UNIQ    equ #8000
COLS    equ #8100
VERTS   equ #8200
STACK   equ #bf00

        include "build/gen_const.asm"         ; SPAWN_*, SPIN_STEP, DRAW_ENTS

        org #0038
        jp isr

        org #0100
start
        di
        ld sp,STACK
        im 1
        ld bc,#7f8c             ; mode 0, both ROMs off
        out (c),c
        ld bc,#7fc0             ; RAM configuration 0
        out (c),c
        ld hl,inks              ; pens 0..3 and the border
        ld b,#7f
        ld d,6
.ink    ld a,(hl)
        inc hl
        out (c),a               ; select pen
        ld a,(hl)
        inc hl
        out (c),a               ; colour
        dec d
        jr nz,.ink
        ld hl,crtc
        ld d,0
.crtc   ld b,#bc
        out (c),d
        ld b,#bd
        ld a,(hl)
        inc hl
        out (c),a
        inc d
        ld a,d
        cp 14
        jr nz,.crtc

        ; clear both buffers (black border bytes around the viewport are never redrawn)
        ld hl,#4000
        ld de,#4001
        ld bc,#3fff
        ld (hl),#ff             ; pen 15 = black
        ldir
        ld hl,#c000
        ld de,#c001
        ld bc,#3fff
        ld (hl),#ff
        ldir
        ei

        ld a,SPAWN_YAW
        ld (cam_yaw),a
        ld hl,SPAWN_X
        ld (cam_x),hl
        ld hl,SPAWN_Y
        ld (cam_y),hl
        ld hl,SPAWN_Z
        ld (cam_z),hl

mainloop
        call frametime
        ld a,(draw_buf)
        ld (draw_hi+1),a
mark_clear
        call clearview
mark_room
        ld hl,RoomMesh
        call renderscene
mark_ents
        call drawents
mark_hud
        call showms
mark_flip
        call flip
mark_end
        ld hl,cam_yaw
        ld a,(yaw_step)
        add a,(hl)
        ld (hl),a
        jr mainloop

drawents
        ld a,(ent_count)
        or a
        ret z
        ld hl,Instances
.l      push af
        push hl
        call drawentity
        pop hl
        ld de,9
        add hl,de
        pop af
        dec a
        jr nz,.l
        ret

; Show the buffer just drawn (CRTC latches R12 at the next frame), wait for vsync.
flip
        ld a,(draw_buf)
        ld c,a
        rrca
        rrca
        and #30                 ; &40 -> &10, &C0 -> &30
        ld bc,#bc0c
        out (c),c
        ld b,#bd
        out (c),a
        ld b,#f5
.v1     in a,(c)
        rra
        jr c,.v1                ; leave a vsync already under way
.v2     in a,(c)
        rra
        jr nc,.v2
        ld a,(draw_buf)
        xor #80
        ld (draw_buf),a
        ret

; Fill the draw buffer's viewport with paper (pen 0). One pass per scanline-in-row (8), pushing
; the char rows bottom up in two halves; SP points into the screen, so interrupts are off for each
; half (~1.2 ms; see hud.asm for why it must stay under about 2 ms).
; Row ends are 64 bytes apart; the viewport is VIEW_BYTES from byte VIEW_X of each row.
VIEW_ROWS equ VIEW_H/8
clearview
        ld a,(draw_buf)
        ld h,a
        ld l,0
        ld de,(VIEW_ROWS-1)*64+VIEW_X+VIEW_BYTES
        add hl,de               ; end of the last row, scanline 0
        ld de,0                 ; paper
        ld a,8
.pass   ex af,af'               ; A' = passes left
        ld bc,-64
        call clearrows
        call clearrows
        ld bc,VIEW_ROWS*64+#800
        add hl,bc               ; end of the last row, next scanline
        ex af,af'
        dec a
        jp nz,.pass
        ret

; Half the rows of one pass: HL = end of the lowest row, BC = -64, DE = 0. Moves HL up.
clearrows
        ld a,VIEW_ROWS/2
        di
        ld (.sp+1),sp           ; (with the return address on it)
.row    ld sp,hl
        repeat VIEW_BYTES/2
        push de
        rend
        add hl,bc
        dec a
        jp nz,.row
.sp     ld sp,0
        ei
        ret

isr
        push af
        push hl
        ld hl,(ticks)
        inc hl
        ld (ticks),hl
        pop hl
        pop af
        ei
        ret

ticks    dw 0                   ; 300 Hz Gate Array interrupts
draw_buf db #c0                 ; high byte of the buffer being drawn
yaw_step db SPIN_STEP
ent_count db DRAW_ENTS

inks    db 0,#44, 1,#53, 2,#4c, 3,#54, 15,#54, #10,#54   ; blue, bright cyan, bright red, black; border
crtc    db 63,32,42,#8e,38,0,25,30,0,7,0,0,#10,0

        include "math.asm"
        include "build/gen_lines.asm"
        include "line.asm"
        include "render.asm"
        include "entity.asm"
        include "hud.asm"

mod_data
        include "build/gen_data.asm"
mod_end
