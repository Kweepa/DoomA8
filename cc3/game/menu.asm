; Main menu (cpc/game/menu.asm, itself gbc/menu.asm): the same tree, input rules and text pages.
;   main: New game, Options, Controls, Read this!, Credits, Quit (back to BASIC); each submenu ends in Back
;   New game -> episode (E1 -> skill, E2 / E3 -> the order pages) -> skill (starts on Hurt me plenty)
;   Options: volume (left / right, or fire for one louder; wraps), monitor RGB / composite, joystick off / on
; Up / down move (wrap), fire selects, Break goes back. After E1M8 (wGameDone) the ending pages come first.
;
; An overlay in the level's blocks, run at W1; the screen being shown (A) is mapped at W2 all the while, so it
; is drawn directly. 160 x 16 logo above line MENU_SPLIT, 320 x 4 text below (music.asm FirqMus).
 SECTION "ovgfx", res
OV_MENU equ 8                       ; LevelLoad numbers of the overlays
OV_INTER equ 9
OV_MAP  equ 10                      ; (MapLoad)
OV_SCR  equ W2

; Every colour and the border black, from the next border on.
AllBlack
 clr wPalGo
 ldx #wPal
 ldb #16
 jsr Zero
 clr wPalBord
 inc wPalGo
 jmp WaitVSync

; A = OV_*: black, the overlay loaded, screen A blank, shown and at W2; the game draws into B next.
OvStart
 pshs a
 bsr AllBlack
 lda ,s+
 jsr LevelLoad
 ldb #SCR_A
 stb wDrawBlk
 jsr SetBankB
 jsr Flip
 jsr FlipWait
 ldx #OV_SCR
; X = first address: the screen to pen 0 from there to its end (a multiple of 8 bytes).
OvClear
 stx wOvCol
 ldu #OV_SCR+192*ROWB
 ldd #0
 ldx #0
 leay ,x
.c
 pshu d,x,y
 pshu d
 cmpu wOvCol
 bhi .c
 rts

; U = 16 colours for RGB, 16 for composite.
OvPal
 clr wPalGo
 lda wMonitor
 beq .rgb
 leau 16,u
.rgb
 ldx #wPal
 ldb #16
.c
 lda ,u+
 sta ,x+
 decb
 bne .c
 clr wPalBord
 inc wPalGo
 rts

; A = text row, B = byte column -> X = screen address. Keeps U, Y.
OvAt
 pshs b
 ldb #160
 mul
 lslb
 rola
 lslb
 rola
 addd #OV_SCR
 tfr d,x
 puls b
 abx
 rts

; U = pixels, X = screen, A = bytes a line, B = lines. Advances U and X (a line down each).
OvBlit
 pshs d
.row
 pshs x
 lda 2,s
.x
 ldb ,u+
 stb ,x+
 deca
 bne .x
 puls x
 leax ROWB,x
 dec 1,s
 bne .row
 puls d,pc
; The same area to 0.
OvErase
 pshs d
.row
 pshs x
 lda 2,s
.x
 clr ,x+
 deca
 bne .x
 puls x
 leax ROWB,x
 dec 1,s
 bne .row
 puls d,pc

MenuRun
 lda #OV_MENU
 bsr OvStart
 jsr MenuRunB
 jsr MusStop
 jsr AllBlack
 lda #VRES_16
 sta VRES
 clr wPadLatch
 rts
OvFont
 INCLUDE "cc3font.inc"

 SECTION "ovvars", ram
wOvCol  rmb 2                       ; text colour, in every pixel of a byte

 SECTION "menu", menu
 INCLUDE "cc3menu.inc"
SKULL_BLINK equ 24                  ; 60 Hz ticks per skull frame
PAD_SELECT equ JOY_A
PAD_BACK equ JOY_B+JOY_START
PAD_PAGE equ JOY_A+JOY_B+JOY_SELECT+JOY_START
INK_WHITE equ $55                   ; pens 1 and 2 of 320 x 4
INK_YELLOW equ $AA
NM_BACK equ $F0
NM_START equ $F1
NM_QUIT equ $F2
NM_MON  equ $F3
NM_JOY  equ $F4
NM_VOL  equ $F5
NM_PAGES equ $80                    ; $80 + 2 * n: pages MenuPageTab[n]

MenuRunB
 clr wMenuId
 clr wMenuItem
 clr wMenuStackD
 clr wMenuFrame
 clr wMenuTick
 clr wMenuSkullOn
 ldu #MenuLogo
 ldx #OV_SCR+MENU_LOGO_X
 lda #MENU_LOGO_BYTES
 ldb #MENU_LOGO_H
 jsr OvBlit
 ldu #MenuPal
 jsr OvPal
 jsr MusStart
 lda wPadLive
 sta wMenuPadPrev
 lda wGameDone
 beq .menu
 clr wGameDone
 ldu #TextEnding
 lbsr MenuPages
.menu
 lbsr MenuDraw
.loop
 lbsr MenuFrame
 lda wMenuPressed
 beq .loop
 bita #JOY_UP
 beq .d
 lbsr MenuUp
.d
 lda wMenuPressed
 bita #JOY_DOWN
 beq .o
 lbsr MenuDown
.o
 lda wMenuId
 cmpa #MENU_OPTIONS
 bne .e
 lbsr MenuOption
.e
 lda wMenuPressed
 bita #PAD_BACK
 beq .s
 lbsr MenuEsc
.s
 lda wMenuPressed
 bita #PAD_SELECT
 beq .loop
 lbsr MenuSelect
 bcc .loop
 rts

; One 60 Hz tick: skull blink, newly pressed keys.
MenuFrame
 jsr WaitVSync
 inc wMenuTick
 lda wMenuTick
 cmpa #SKULL_BLINK
 blo .pad
 clr wMenuTick
 lda wMenuFrame
 eora #1
 sta wMenuFrame
 lda wMenuSkullOn
 beq .pad
 bsr MenuSkull
.pad
 ldb wPadLive
 lda wMenuPadPrev
 stb wMenuPadPrev
 coma
 pshs b
 anda ,s+
 sta wMenuPressed
 rts

; X = the skull's top left: 5 lines above the current item's text.
MenuSkullAt
 lda wMenuItem
 lsla
 adda wMenuRow0
 ldb wMenuSkullX
 jsr OvAt
 leax -5*ROWB,x
 lda #MENU_SKULL_BYTES
 ldb #MENU_SKULL_H
 rts
MenuSkull
 ldu #MenuSkullArt
 tst wMenuFrame
 beq .f
 leau MENU_SKULL_BYTES*MENU_SKULL_H,u
.f
 bsr MenuSkullAt
 jmp OvBlit

MenuClearLower
 ldx #OV_SCR+MENU_SPLIT*ROWB
 jmp OvClear

; U -> the current menu's definition. Keeps A, X.
MenuDef
 pshs x
 ldb wMenuId
 lslb
 ldx #MenuDefs
 ldu b,x
 puls x,pc
MenuDraw
 bsr MenuClearLower
 bsr MenuDef
 ldd ,u++
 sta wMenuSize
 stb wMenuTextCol
 ldd ,u++
 sta wMenuSkullX
 stb wMenuRow0
 lda #1
 sta wMenuSkullOn
 bsr MenuItems
 bsr MenuSkull
 lda wPadLive                       ; no press carried over the redraw
 sta wMenuPadPrev
 rts

; Title and items, the current one in white.
MenuItems
 bsr MenuDef
 leau 4,u
 lda #INK_YELLOW
 sta wOvCol
 lda ,u+                            ; title row (0: none)
 beq .items
 ldb ,u+
 lslb
 jsr OvAt
 lbsr MnText
.items
 clra
.item
 bsr MenuItem
 inca
 cmpa wMenuSize
 bne .item
 rts

; A = item: draw it, and on the Options page its value after it. Keeps A.
MenuItem
 pshs a
 bsr MenuInk
 lsla
 adda wMenuRow0
 ldb wMenuTextCol
 lslb
 jsr OvAt
 lbsr MenuDef
 leau 4,u
 lda ,u+
 beq .find
 leau 1,u
 bsr .skip                          ; the title
.find
 lda ,s
 beq .draw
.n
 bsr .skip
 deca
 bne .n
.draw
 lbsr MnText
 lda wMenuId
 cmpa #MENU_OPTIONS
 bne .out
 lda ,s
 beq .vol
 deca
 beq .mon
 deca
 bne .out
 ldu #.off
 lda wJoyOn
 beq .val
 ldu #.on
 bra .val
.mon
 ldu #.rgb
 lda wMonitor
 beq .val
 ldu #.cmp
 bra .val
.vol
 lda wEffectsVol
 ldb #$20
 cmpa #10
 blo .one
 suba #10
 ldb #'1
.one
 adda #'0
 pshs a
 tfr b,a
 lbsr MnChar
 puls a
 lbsr MnChar
.out
 puls a,pc
.val
 lbsr MnText
 puls a,pc
.skip
 ldb ,u+
 bne .skip
 rts
.rgb fcn "RGB      "
.cmp fcn "Composite"
.off fcn "Off"
.on  fcn "On "
; A = item: white if it is the current one, else yellow. Keeps A.
MenuInk
 ldb #INK_YELLOW
 cmpa wMenuItem
 bne .i
 ldb #INK_WHITE
.i
 stb wOvCol
 rts

; A = item: move the skull there. Only the two items that change colour are drawn.
MenuSetItem
 pshs a
 lbsr MenuSkullAt
 jsr OvErase
 puls a
 ldb wMenuItem
 sta wMenuItem
 pshs b
 bsr MenuItem
 puls a
 bsr MenuItem
 lbra MenuSkull
MenuUp
 lda wMenuItem
 bne .dec
 lda wMenuSize
.dec
 deca
 bra MenuSetItem
MenuDown
 lda wMenuItem
 inca
 cmpa wMenuSize
 blo MenuSetItem
 clra
 bra MenuSetItem

; Left / right on an Options row.
MenuOption
 lda wMenuPressed
 bita #JOY_LEFT+JOY_RIGHT
 beq .r
 ldb wMenuItem
 beq .vol
 decb
 beq MenuMon
 decb
 beq MenuJoy
.r
 rts
.vol                                ; 0..15, wrapping
 ldb wEffectsVol
 bita #JOY_RIGHT
 beq .l
 incb
.l
 bita #JOY_LEFT
 beq .st
 decb
.st
 andb #$0F
 stb wEffectsVol
MenuValue                           ; the current item again, its value changed
 lda wMenuItem
 bra MenuItem
MenuVol                             ; select: one louder, 15 wraps to 0
 ldb wEffectsVol
 incb
 bra MenuOption.st
MenuMon
 lda wMonitor
 eora #1
 sta wMonitor
 ldu #MenuPal
 jsr OvPal
 bra MenuValue
MenuJoy
 lda wJoyOn
 eora #1
 sta wJoyOn
 bra MenuValue

; Pop the menu stack.
MenuEsc
 ldb wMenuStackD
 beq .ret
 decb
 stb wMenuStackD
 ldx #wMenuStk
 abx
 abx
 ldd ,x
 sta wMenuId
 stb wMenuItem
 lbra MenuDraw
.ret
 rts

; Carry = start the game (skill in wDifficulty).
MenuSelect
 ldb wMenuId
 lslb
 lslb
 lslb
 addb wMenuItem
 ldx #MenuNext
 abx
 lda ,x
 bmi .act
 cmpa wMenuId
 beq .none
 pshs a                             ; a menu: push where we are
 ldb wMenuStackD
 inc wMenuStackD
 ldx #wMenuStk
 abx
 abx
 lda wMenuId
 ldb wMenuItem
 std ,x
 puls a
 sta wMenuId
 clrb
 cmpa #2                            ; skill: starts on Hurt me plenty
 bne .it
 incb
.it
 stb wMenuItem
.draw
 lbsr MenuDraw
.none
 CLC
 rts
.act
 cmpa #NM_BACK
 blo .pages
 bne .nb
 bsr MenuEsc
 bra .none
.nb
 cmpa #NM_QUIT
 beq MenuQuit
 cmpa #NM_VOL
 bne .nv
 bsr MenuVol
 bra .none
.nv
 cmpa #NM_MON
 bne .nm
 bsr MenuMon
 bra .none
.nm
 cmpa #NM_JOY
 bne .start
 bsr MenuJoy
 bra .none
.start
 lda wMenuItem
 sta wDifficulty
 SEC
 rts
.pages
 ldx #MenuPageTab-NM_PAGES
 tfr a,b
 abx
 ldu ,x
 bsr MenuPages
 bra .draw
; menu id * 8 + item
MenuNext
 fcb 1,3,NM_PAGES,NM_PAGES+2,NM_PAGES+4,NM_QUIT,0,0
 fcb 2,NM_PAGES+6,NM_PAGES+6,NM_BACK,0,0,0,0
 fcb NM_START,NM_START,NM_START,NM_BACK,0,0,0,0
 fcb NM_VOL,NM_MON,NM_JOY,NM_BACK,0,0,0,0
MenuPageTab
 fdb TextControls,TextReadthis,TextCredits,TextOrder

; Cold start: MMU off from the constant page, then, below the ROMs, all-RAM mode off and the reset vector.
MenuQuit
 jsr MusStop
 jsr AllBlack
 orcc #$50
 ldx #.page
 ldu #$FE00
.c
 lda ,x+
 sta ,u+
 cmpx #.end
 bne .c
 jmp $FE00
.page
 sta $FFD8                          ; 0.89 MHz
 lda #$08                           ; MMU off: blocks $38-$3F; the constant page stays
 sta INIT0
 ldx #$FE00+.tail-.page
 ldu #$0200
.t
 lda ,x+
 sta ,u+
 cmpx #$FE00+.end-.page
 bne .t
 jmp $0200
.tail
 clr $FF90
 clr $FF91
 sta $FFDE                          ; ROMs in
 clr >$0071                         ; no warm start
 jmp [$FFFE]
.end

; U = text (fcb pages; fdb page...). Page: fcb lines, first row; per line fcb column, string.
MenuPages
 lda ,u+
 sta wMenuPages
 stu wMenuText
 clr wMenuPage
 clr wMenuSkullOn
.page
 lbsr MenuClearLower
 ldb wMenuPage
 lslb
 ldx wMenuText
 ldu b,x
 ldd ,u++
 sta wMenuLines
 stb wMenuLine
.line
 lda #INK_YELLOW
 sta wOvCol
 lda wMenuLine
 inc wMenuLine
 ldb ,u+
 lslb
 jsr OvAt
 bsr MnText
 dec wMenuLines
 bne .line
 lda wPadLive
 sta wMenuPadPrev
.w
 lbsr MenuFrame
 lda wMenuPressed
 anda #PAD_PAGE
 beq .w
 anda #PAD_BACK
 bne .ret
 inc wMenuPage
 lda wMenuPage
 cmpa wMenuPages
 bne .page
.ret
 rts

; U = string, X = screen address; '^' switches between yellow and white. Returns U past the 0.
MnText
 lda ,u+
 beq MenuPages.ret
 cmpa #'^
 beq .mark
 bsr MnChar
 bra MnText
.mark
 lda wOvCol
 eora #INK_WHITE^INK_YELLOW
 sta wOvCol
 bra MnText
; A = character, X = screen address -> X a column on. Keeps U.
MnChar
 pshs u
 suba #32
 ldb #8
 mul
 addd #OvFont
 tfr d,u
 ldy #.exp
 lda #8
 sta wMenuTmp
.row
 ldb ,u
 lsrb
 lsrb
 lsrb
 lsrb
 lda b,y
 anda wOvCol
 sta ,x
 ldb ,u+
 andb #15
 lda b,y
 anda wOvCol
 sta 1,x
 leax ROWB,x
 dec wMenuTmp
 bne .row
 leax 2-8*ROWB,x
 puls u,pc
.exp fcb $00,$03,$0C,$0F,$30,$33,$3C,$3F,$C0,$C3,$CC,$CF,$F0,$F3,$FC,$FF

wMenuId rmb 1
wMenuItem rmb 1
wMenuSize rmb 1
wMenuTextCol rmb 1
wMenuSkullX rmb 1                   ; byte column of the skull
wMenuRow0 rmb 1
wMenuStackD rmb 1
wMenuStk rmb 8                      ; menu, item
wMenuPadPrev rmb 1
wMenuPressed rmb 1
wMenuFrame rmb 1                    ; skull frame
wMenuTick rmb 1
wMenuSkullOn rmb 1
wMenuPages rmb 1
wMenuPage rmb 1
wMenuText rmb 2                     ; page table of the text being shown
wMenuLine rmb 1
wMenuLines rmb 1
wMenuTmp rmb 1
