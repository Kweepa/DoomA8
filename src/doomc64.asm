; Doom64 (C64) — 64K portal-room engine with streamed maps & enemy banks.
; Assemble with -DPLATFORM=0 from build/c64 with -I src -I src/c64.
!cpu 6510
!to "game.prg", cbm

!source "build_flags.asm"
!source "mem.asm"
!if PLATFORM != PLAT_C64 {
	!error "doomc64.asm needs -DPLATFORM=0"
}
!source "zp.asm"
!source "map_counts.asm"
!source "mapacc.asm"
!if ENEMY_PTR_N != ENEMY_NTYPES {
	!error "mem.asm ENEMY_PTR_N must equal ENEMY_NTYPES"
}
!if MOUSE_BSS_END > C64_BSS_BASE {
	!error "mouse BSS overlaps C64_BSS_BASE"
}

*= LOCODE_BASE
mod_doom
!source "doom_main.asm"

mod_vic
!source "c64/c64vic.asm"

mod_irq
!source "c64/c64irq.asm"

mod_profil
!source "c64/c64profil.asm"

mod_hud
!source "hud.asm"
mod_math
!source "math.asm"
mod_util
!source "util.asm"

mod_line
!source "c64/c64line.asm"

mod_fx
!source "fx.asm"
mod_rocket
!source "rocket.asm"
mod_playsound
!source "playsound.asm"
mod_pcsounds
!source "pcsounds.asm"
mod_weapon
!source "weapon.asm"

mod_sprites
!source "c64/c64sprites.asm"

mod_weapon_spr
!source "weapon_spr.asm"
mod_splat_spr
!source "splat_spr.asm"
mod_enemy_muzzle
!source "enemy_muzzle.asm"
mod_process
!source "process.asm"
mod_elevator
!source "elevator.asm"
mod_door
!source "door.asm"
mod_world
!source "world.asm"
mod_item_mesh
!source "item_mesh.asm"
mod_mesh
!source "mesh.asm"
mod_cube
!source "cube.asm"
mod_enemy
!source "enemy.asm"
mod_cheats
!source "cheats.asm"
mod_loader
!source "loader.asm"

!source "map_bss.asm"

!if PROFILE = 1 {
casc_snap
	!fill 4, 0
prof_dt
	!fill 4, 0
prof_cy
	!fill PROF_NBUCKET * 4, 0
nv_cnt
nv_rot
	!fill 2, 0
nv_proj
	!fill 2, 0
nv_clip
	!fill 2, 0
}

end_game = *

; KERNAL build: $EE08-$EEF3, the Krill loader's place (charset tail, nothing draws or clears it), holds
; what the heap has no room for. Reached only with RAM banked in ($01 bit 1 clear). The source sits past
; end_game, so it costs the heap nothing: start copies it before the first level load.
!if USE_KRILL = 0 {
HIDE_BASE	= $ee08
HIDE_END	= $eef4
c64_hide
	ldx #c64_hide_len
-	lda c64_hide_src - 1,x
	sta HIDE_BASE - 1,x
	dex
	bne -
	rts
c64_hide_src
!pseudopc HIDE_BASE {
!source "facetick.asm"
!source "c64/c64cheatmsg.asm"
c64_hide_top
}
c64_hide_len	= c64_hide_top - HIDE_BASE
!if c64_hide_top > HIDE_END {
	!error "hidden block too big: ", c64_hide_top
}
}
!if end_game >= SCR_A {
	!error "GAME overlaps SCR_A ($C000); end=$", end_game
}
