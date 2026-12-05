; Colour test disk (tools/a2_colour.py): real game views drawn with a2line.asm in
; several paper / ink schemes, with the scheme's name in the mixed-mode text lines.
; Keys: 1-5 pick a scheme, V changes the view, space steps to the next scheme.
; Booted by the Disk II ROM: it loads track 0 at $0800 and jumps to $0801.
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
scheme		= $a1
view		= $a2
list		= $a3			; 2 bytes
left		= $a5
line_n		= $a6
dst		= $a7			; 2 bytes
src		= $a9			; 2 bytes

!source "a2/a2layout.asm"

KBD		= $c000
KBDSTRB		= $c010
TEXT_ROW20	= $0650			; the four text lines of mixed mode
TEXT_ROW22	= $0750

*= $0800
	!byte 16			; sectors the ROM loads (mkdsk.py sets the real count)

	lda $c088,x			; X = slot * 16: drive motor off
	sei
	cld
	ldx #$ff
	txs
	sta $c000			; 80STORE off
	sta $c00c			; 40 columns
	sta $c050			; graphics
	sta $c053			; mixed: four text lines at the bottom
	sta $c054			; page 1
	sta $c057			; hi-res
	lda #0
	sta a2_page
	sta scheme
	sta view
	sta KBDSTRB

	ldx #0				; blank text page and hi-res page 1
	lda #$a0
-	sta $0400,x
	sta $0500,x
	sta $0600,x
	sta $0700,x
	inx
	bne -
	lda #>HGR1
	sta dst+1
	lda #0
	sta dst
	tay
-	sta (dst),y
	iny
	bne -
	inc dst+1
	ldx dst+1
	cpx #>HGR2
	bne -

show
	jsr label
	jsr clear_black
	jsr draw_view
	jsr compose
	jsr splat

wait_key
	lda KBD
	bpl wait_key
	sta KBDSTRB
	and #$7f
	cmp #' '
	bne +
	ldx scheme
	inx
	cpx #SCHEMES
	bne .pick
	ldx #0
.pick
	stx scheme
	jmp show
+	cmp #'V'
	beq .view
	cmp #'v'
	bne +
.view
	lda view
	clc
	adc #1
	cmp #VIEWS
	bne ++
	lda #0
++	sta view
	jmp show
+	sec
	sbc #'1'
	cmp #SCHEMES
	bcs wait_key
	tax
	jmp .pick

; Scheme name on text row 20, key help on row 22.
label
	ldx scheme
	lda name_lo,x
	sta src
	lda name_hi,x
	sta src+1
	ldy #0
-	lda (src),y
	ora #$80
	sta TEXT_ROW20,y
	iny
	cpy #40
	bne -
	ldy #39
-	lda help,y
	ora #$80
	sta TEXT_ROW22,y
	dey
	bpl -
	rts

; A = line; dst = its first view byte on page 1.
line_addr
	tax
	lda a2_row_lo,x
	sta dst
	lda a2_row_hi,x
	sta dst+1
	rts

; Black with bit 7 set: the line drawer draws on this, compose colours it.
clear_black
	lda #0
	sta line_n
-	jsr line_addr
	ldy #VP_BYTES-1
	lda #$80
--	sta (dst),y
	dey
	bpl --
	inc line_n
	lda line_n
	cmp #VP_LINES
	bne -
	rts

draw_view
	ldx view
	lda view_lo,x
	sta list
	lda view_hi,x
	sta list+1
	ldy #0
	lda (list),y			; line count
	sta left
.next
	inc list
	bne +
	inc list+1
+	ldx #0
-	ldy #0
	lda (list),y
	sta x0,x			; x0 y0 x1 y1 are consecutive
	inc list
	bne +
	inc list+1
+	inx
	cpx #4
	bne -
	lda list			; undo one: .next steps over it
	bne +
	dec list+1
+	dec list
	jsr draw_line
	dec left
	bne .next
	rts

; Every view byte: keep the scheme's ink dots, add its paper, set bit 7 its way.
compose
	ldx scheme
	lda ink_even,x
	sta .ie+1
	lda ink_odd,x
	sta .io+1
	lda high_bit,x
	sta .he+1
	sta .ho+1
	lda #0
	sta line_n
.line
	lda line_n
	jsr line_addr
	ldx scheme
	lda line_n
	and #1
	bne .oddline
	lda paper_even,x
	sta .pe+1
	lda paper_odd,x
	sta .po+1
	jmp .row
.oddline
	lda paper2_even,x
	sta .pe+1
	lda paper2_odd,x
	sta .po+1
.row
	ldy #0
.pair
	lda (dst),y			; even byte column
.ie	and #0
.pe	ora #0
	and #$7f
.he	ora #0
	sta (dst),y
	iny
	lda (dst),y			; odd byte column
.io	and #0
.po	ora #0
	and #$7f
.ho	ora #0
	sta (dst),y
	iny
	cpy #VP_BYTES
	bne .pair
	inc line_n
	lda line_n
	cmp #VP_LINES
	bne .line
	rts

; A splat of red (orange) fat pixels, as the weapon's hit would draw.
splat
	ldx #SPLAT_N-1
-	stx left
	lda splat_x,x
	sta x0
	lda splat_y,x
	sta y0
	jsr plot_red
	ldx left
	dex
	bpl -
	rts

!source "a2/a2line.asm"

splat_x		!byte 46,47,48,49, 45,46,47,48,49,50, 47,48, 43,52
splat_y		!byte 70,70,70,70, 72,72,72,72,72,72, 74,74, 68,75
SPLAT_N		= * - splat_y

; --- schemes -----------------------------------------------------------------
; ink_*: dots kept from the drawn lines. paper_* / paper2_*: dots added on even /
; odd screen lines. Even / odd = byte column. high_bit picks the colour pair.
SCHEMES		= 6
ink_even	!byte $7f,$7f,$7f,$55,$7f,$7f
ink_odd		!byte $7f,$7f,$7f,$2a,$7f,$7f
paper_even	!byte $55,$55,$00,$00,$55,$00
paper_odd	!byte $2a,$2a,$00,$00,$2a,$00
paper2_even	!byte $55,$00,$00,$00,$55,$00
paper2_odd	!byte $2a,$00,$00,$00,$2a,$00
high_bit	!byte $80,$80,$80,$80,$00,$00

name_lo		!byte <n0,<n1,<n2,<n3,<n4,<n5
name_hi		!byte >n0,>n1,>n2,>n3,>n4,>n5
		;      0123456789012345678901234567890123456789
n0		!text "1  BLUE PAPER, WHITE LINES              "
n1		!text "2  STRIPED BLUE PAPER, WHITE LINES      "
n2		!text "3  BLACK PAPER, WHITE LINES             "
n3		!text "4  BLACK PAPER, BLUE LINES              "
n4		!text "5  VIOLET PAPER, WHITE LINES            "
n5		!text "6  BLACK, WHITE, OTHER COLOUR PAIR      "
help		!text "1-6 OR SPACE: SCHEME     V: NEXT VIEW   "

!source "colour_views.asm"		; generated: VIEWS, view_lo / view_hi, the lists
