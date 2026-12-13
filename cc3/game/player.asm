; Pickups and weapon choice (gbc/player.asm). Logic bank.
 SECTION "player", logic
 INCLUDE "a8pick.inc"
GbPtr
 fdb wHP,wHP,0,0,wAmmoBul,wAmmoShl,wAmmoRkt,wAmmoShl,wAmmoBul,0,wAmmoRkt,0,0,0,0,wHP,0,0,0

; A = TH_* type -> carry = used up (taken); clear = refused (stays on the floor).
ApplyPickupB
 cmpa #TH_LIGHTPOST
 bhs .no
 sta wApTy
 tfr a,b
 clra
 tfr d,u                            ; U = type
 lda GbMode,u
 cmpa #GB_ADD
 beq .add
 cmpa #GB_GUN
 beq .gun
 cmpa #GB_ARM
 beq .arm
 cmpa #GB_PU
 beq .pu
 cmpa #GB_KEY
 beq .key
 lda wHavePack                      ; GB_PACK
 bne .no
 inc wHavePack
.yes
 SEC
 rts
.no
 CLC
 rts
.add
 clra
 bra GbAddAmt
.gun
 lda wHaveWpn
 bita GbBits,u
 beq .new
 lda GbAdd,u
 beq .no                            ; owned, no ammo with it (chainsaw)
 clra
 bra GbAddAmt
.new
 ora GbBits,u
 sta wHaveWpn
 lda GbAdd,u
 beq .sw
 lda #1
 bsr GbAddAmt
.sw
 lda GbWpn,u
 jsr SwitchWeaponB
 bra .yes
.arm
 lda wArmor
 cmpa GbMax,u
 bhs .no                            ; armour already at least this good
 lda GbMax,u
 sta wArmor
 clr wArmorKind
 lda wApTy
 cmpa #TH_ARMOR_B
 bne .yes
 inc wArmorKind
 bra .yes
.pu
 lda wApTy
 sta wPuKind
 ldd #POWERUP_MS
 std wPuMs
 bra .yes
.key
 lda wHaveKeys
 bita GbBits,u
 bne .no
 ora GbBits,u
 sta wHaveKeys
 bra .yes

; U = type, A = force (1: always add, then clamp). Carry = stored. The cap is GbMax, doubled (saturating)
; with the backpack for the ammo types. Keeps U.
GbAddAmt
 sta wApForce
 lda GbMax,u
 ldb GbDbl,u
 beq .cap
 ldb wHavePack
 beq .cap
 asla
 bcc .cap
 lda #255
.cap
 sta wApCap
 pshs u
 tfr u,d
 lslb
 ldx #GbPtr
 abx
 ldx ,x
 puls u
 lda wApForce
 bne .go
 lda ,x
 cmpa wApCap
 bhs .refuse                        ; at the cap
.go
 lda ,x
 adda GbAdd,u
 bcs .clamp
 cmpa wApCap
 bls .store
.clamp
 lda wApCap
.store
 sta ,x
 SEC
 rts
.refuse
 CLC
 rts

; A = weapon id (the fist is always owned). Clears the weapon timers on a change.
SwitchWeaponB
 tsta
 beq .own
 tfr a,b
 ldx #.bit
 abx
 ldb ,x
 bitb wHaveWpn
 beq .ret
.own
 cmpa wWpnCur
 beq .ret
 sta wWpnCur
 clr wWpnTimer
 clr wWpnAnim
 clr wFlashTimer
.ret
 rts
.bit fcb 1,2,4,8,16,32
