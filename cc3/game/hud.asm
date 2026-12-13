; HUD rows, message line, palettes (gbc/hud.asm). Logic bank; video.asm draws the rows.
HUD_W   equ 20
HUD_MSG equ 0
HUD_R15 equ HUD_W
HUD_R16 equ 2*HUD_W
HUD_R17 equ 3*HUD_W
COL_AMMO equ 0
COL_HEALTH equ 4
COL_ARMOUR equ 12
COL_KEYS equ 17
CH_HEALTH equ $5E
CH_ARMOUR equ $7E
A8_RED  equ $46
A8_BLACK equ $00
ROOM_BG_DEFAULT equ $24             ; rooms with no a8Bg
HUD_STAT_INK equ (HUD_PF2_STAT&$F0)|HUD_PF1_STAT
HUD_MSG_INK equ (HUD_PF2_STAT&$F0)|HUD_PF1_MSG

 SECTION "hud", logic
 INCLUDE "cc3glyphs.inc", logic
 SECTION "hudcode", logic
 INCLUDE "cc3colour.inc", logic
; Screen address of each cell: the message row 20 cells side by side; on the stat rows ammo at byte 0, health
; 18, the face at 36, armour 46, keys 68 (the CPC's layout; cells 8-11, 16 and 19 are never drawn).
HudPos
HUDP set HUD_ROW
 fdb HUDP,HUDP+4,HUDP+8,HUDP+12,HUDP+16,HUDP+20,HUDP+24,HUDP+28,HUDP+32,HUDP+36
 fdb HUDP+40,HUDP+44,HUDP+48,HUDP+52,HUDP+56,HUDP+60,HUDP+64,HUDP+68,HUDP+72,HUDP+76
STATP macro
 fdb \1,\1+4,\1+8,\1+12,\1+18,\1+22,\1+26,\1+30,\1+34,\1+36
 fdb \1+40,\1+44,\1+46,\1+50,\1+54,\1+58,\1+62,\1+68,\1+72,\1+76
 endm
 STATP HUD_ROW+8*ROWB
 STATP HUD_ROW+16*ROWB
 STATP HUD_ROW+24*ROWB
; Two font bits a byte pair: 4 bits -> 4 fat pixels.
NIBS macro
 fdb \1*$1111
 fdb \1*$1110+\2
 fdb \1*$1101+\2*$10
 fdb \1*$1100+\2*$11
 fdb \1*$1011+\2*$100
 fdb \1*$1010+\2*$101
 fdb \1*$1001+\2*$110
 fdb \1*$1000+\2*$111
 fdb \1*$0111+\2*$1000
 fdb \1*$0110+\2*$1001
 fdb \1*$0101+\2*$1010
 fdb \1*$0100+\2*$1011
 fdb \1*$0011+\2*$1100
 fdb \1*$0010+\2*$1101
 fdb \1*$0001+\2*$1110
 fdb \2*$1111
 endm

HudInitB
 ldx #wHudRows
 ldb #80
 jsr Zero
 ldd #0
 std wStatusMs
 std wHurtMs
 lda #$FF                           ; force the first palette build
 sta wPalBorder
 sta wPalRoom
 bra PaletteUpdate

; Stats and keys into the rows, message timer, palettes.
HudUpdateB
 ldx #wStatusMs
 jsr TickDown
 bcc .rows
 jsr MsgBlank
.rows
 ldx #wHudRows+HUD_R15
 ldb #3*HUD_W
 jsr Zero
 lda wAmmoBul
 ldb #HUD_CH_BULLET-32
 ldx #wHudRows+HUD_R15+COL_AMMO
 jsr PutNum3
 lda wAmmoShl
 ldb #HUD_CH_SHELL-32
 ldx #wHudRows+HUD_R16+COL_AMMO
 jsr PutNum3
 lda wAmmoRkt
 ldb #HUD_CH_ROCKET-32
 ldx #wHudRows+HUD_R17+COL_AMMO
 jsr PutNum3
 lda wHP
 ldb #CH_HEALTH-32
 ldx #wHudRows+HUD_R16+COL_HEALTH
 jsr PutNum3
 lda wArmor
 ldb #CH_ARMOUR-32
 ldx #wHudRows+HUD_R16+COL_ARMOUR
 jsr PutNum3
 ifdef FRAME_MS
 ldx #wHudRows+HUD_R17+COL_ARMOUR+1 ; frame time in ms under the armour
 jsr FrameMs
 endc
 ldb wHaveKeys                      ; keys: blue and red to the right, yellow to the left
 bitb #HAVE_BLUE
 beq .nb
 lda #HUD_CH_KEY_BLU-32
 sta wHudRows+HUD_R15+COL_KEYS+1
.nb
 bitb #HAVE_YELLOW
 beq .ny
 lda #HUD_CH_KEY_YEL-32
 sta wHudRows+HUD_R16+COL_KEYS
.ny
 bitb #HAVE_RED
 beq PaletteUpdate
 lda #HUD_CH_KEY_RED-32
 sta wHudRows+HUD_R17+COL_KEYS+1

; Hurt flash and radsuit timers; the palette again when the room or the surround changed.
PaletteUpdate
 ldx #wHurtMs
 jsr TickDown
 ldx #wPuMs
 jsr TickDown
 ldd ,x
 bne .on
 clr wPuKind
.on
 lda #COL_HURT_A8                   ; bright red while hurt, else dark green under the radsuit
 ldx wHurtMs
 bne .b
 lda #A8_BLACK
 ldb wPuKind
 beq .b
 lda #COL_SUIT_A8
.b
 ldb wArmorKind
 cmpb wPalArm
 bne .arm
 ldb <wRoom
 cmpa wPalBorder
 bne .rebuild
 cmpb wPalRoom
 beq MsgShow.ret
.arm
 stb wPalArm
 ldb <wRoom
.rebuild
 sta wPalBorder
 stb wPalRoom
 MAPF F_ROOM_BG
; A = the room's A8 paper byte, wPalBorder = A8 surround: build wPal; the next border takes it.
SetPalette
 clr wPalGo
 ldy #InkTabR
 ldb wMonitor
 beq .rgb
 ldy #InkTabC
.rgb
 tfr a,b
 pshs a
 lsrb
 lsrb
 lsrb
 lsrb
 leax PaperHueR-InkTabR,y
 abx
 lda ,x
 puls b
 andb #$FE                          ; the A8 ignores bit 0
 bne .nb
 clra                               ; pure black paper stays black
.nb
 sta wPal
 lda InkHueR-PaperHueR,x
 sta wPal+1
 lda #A8_RED
 bsr .ink
 sta wPal+2
 sta wPal+3
 lda wPalBorder
 bsr .ink
 sta wPal+9
 sta wPalBord
 lda #HUD_PF2_STAT
 bsr .ink
 sta wPal+4
 lda #HUD_STAT_INK
 bsr .ink
 sta wPal+5
 lda #HUD_MSG_INK
 bsr .ink
 sta wPal+6
 lda #63                            ; weapon: white
 sta wPal+15
 leax FlashInkR-InkTabR,y           ; muzzle flash: bright yellow
 lda ,x+
 sta wPal+PEN_YEL
 lda ,x+
 sta wPal+PEN_FACE
 lda 2,x
 sta wPal+PEN_BLUE
 lda 3,x
 sta wPal+PEN_HAIR
 ldb wArmorKind                     ; 1 = combat armour: blue
 lda b,x
 sta wPal+PEN_ARM
 inc wPalGo
 rts
.ink                                ; A8 colour byte -> GIME
 lsra
 lda a,y
 rts

; B = icon, A = 0..255, X = dest: icon and three digits, leading zeros kept.
PutNum3
 stb ,x+
 ldb #'0-32-1
.h
 incb
 suba #100
 bcc .h
 adda #100
 stb ,x+
 ldb #'0-32-1
.t
 incb
 suba #10
 bcc .t
 adda #10+'0-32
 std <zMv
 stb ,x+
 sta ,x+
 rts

 ifdef FRAME_MS
; The last game frame in ms -> three digits at X (wRawDt 60 Hz ticks, 17 n - n / 4; 989 max).
FrameMs
 ldb #'0-32
 stb ,x
 lda wRawDt
 cmpa #59
 bls .ok
 lda #59
.ok
 pshs a
 ldb #17
 mul
 lsr ,s
 lsr ,s
 subb ,s+
 sbca #0
.h
 subd #100
 bcs .t
 inc ,x
 bra .h
.t
 addd #100
 leax 1,x
 tfr b,a
 ldb #'0-32-1
 jmp PutNum3.t
 endc

MsgBlank
 ldx #wHudRows+HUD_MSG
 ldb #HUD_W
 jmp Zero

; A = TH_* type -> "+<name>".
HudGotB
 cmpa #TH_BARREL+1
 bhs MsgShow.ret
 lsla
 ldu #ThNames
 ldu a,u
 ldx #wMsgTmp
 lda #'+
 sta ,x+
.c
 lda ,u+
 sta ,x+
 bne .c
 ldu #wMsgTmp
; U = NUL-terminated text: centred on the message row for STATUS_MS.
MsgShow
 bsr MsgBlank
 pshs u
 clrb
.len
 tst ,u+
 beq .got
 incb
 cmpb #HUD_W
 blo .len
.got
 puls u
 ldx #wHudRows+HUD_MSG
 pshs b
 negb
 addb #HUD_W
 lsrb
 abx                                ; first column = (W - len) / 2
 puls b
 tstb
 beq .timer
.cp
 lda ,u+
 suba #32
 sta ,x+
 decb
 bne .cp
.timer
 ldd #STATUS_MS
 std wStatusMs
.ret
 rts

; A = door key (1 yellow, 2 blue, 4 red, 3 remote).
HudKeyReqB
 ldu #StrNeedRemote
 cmpa #3
 beq MsgShow
 ldu #StrNeedBlue
 cmpa #2
 beq MsgShow
 ldu #StrNeedRed
 cmpa #4
 beq MsgShow
 ldu #StrNeedYellow
 bra MsgShow
StrNeedYellow fcn "Need a \ keycard"
StrNeedBlue fcn "Need a ] keycard"
StrNeedRed fcn "Need a [ keycard"
StrNeedRemote fcn "Opened elsewhere"
ThNames
 fdb .hsm,.hlg,.ag,.ab,.bul,.shl,.rkt,.shot,.chain,.saw,.rl,.pack
 fdb .red,.yel,.blu,.soul,.suit,.lamp,.barrel
.hsm fcn "stimpack"
.hlg fcn "medikit"
.ag fcn "security armor"
.ab fcn "combat armor"
.bul fcn "ammo box"
.shl fcn "shells"
.rkt fcn "box of rockets"
.shot fcn "shotgun"
.chain fcn "chaingun"
.saw fcn "chainsaw"
.rl fcn "rocket launcher"
.pack fcn "backpack"
.red fcn "[ keycard"
.yel fcn "\ keycard"
.blu fcn "] keycard"
.soul fcn "soulsphere"
.suit fcn "radsuit"
.lamp fcn "lightpost"
.barrel fcn "barrel"

 SECTION "hudstub", res
NibMsg
 NIBS 4,6
NibRed
 NIBS 4,PEN_RED
NibYel
 NIBS 4,PEN_YEL
NibBlue
 NIBS 4,PEN_BLUE
NibFace
 NIBS 4,PEN_FACE
NibArm
 NIBS 4,PEN_ARM
; By column of the stat rows: ammo, health, (face), armour, keys (by character instead).
HudInks
 fdb NibYel,NibYel,NibYel,NibYel,NibRed,NibRed,NibRed,NibRed,NibMsg,NibMsg
 fdb NibMsg,NibMsg,NibArm,NibArm,NibArm,NibArm,NibMsg,NibMsg,NibMsg,NibMsg
KeyInks                             ; HUD_CH_KEY_RED, _YEL, _BLU
 fdb NibRed,NibYel,NibBlue
HudInit
 ldb #BANK_LOGIC
 jsr SetBankB
 jmp HudInitB
HudUpdate
 ldb #BANK_LOGIC
 jsr SetBankB
 jmp HudUpdateB
