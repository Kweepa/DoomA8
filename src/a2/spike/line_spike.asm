; Phase 0: the Apple II line drawer and frame clear on their own (tools/a2_spike.py).
!cpu 6502
x0		= $12			; as zp.asm
y0		= $13
x1		= $14
y1		= $15
dx		= $16
dy		= $17
sy		= $18
err_l		= $19
colptr		= $4e
a2_page		= $a0

!source "a2/a2layout.asm"

*= $6000
	jmp draw_line
	jmp clear_draw
	jmp plot_pixel
	jmp plot_red

code_line
!source "a2/a2line.asm"
code_clear
!source "a2/a2leaves.asm"
code_end
