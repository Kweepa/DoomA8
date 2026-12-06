; Doom - Apple IIe top level (work in progress; src/a2/README.md). Same core sources as
; doom64.asm (A8) and doombbc.asm, in three segments:
;   low   $1540-$1FFF  main memory: line drawer and frame clear
;   main  $6000-$BFFF  main memory: renderer, weapon, HUD, frame loop
;   aux   $2000-$5FFF  auxiliary memory: game logic (RAMRD / RAMWRT on)
; Calls between main and aux go through thunks that tools/build_a2.py patches in.
; Assemble with -DPLATFORM=3 from build/a2 with -I src.

!cpu 6502

!source "build_flags.asm"

!source "mem.asm"
!source "zp.asm"
!source "map_counts.asm"
!source "mapacc.asm"
!source "a2/a2layout.asm"
!if  ENEMY_PTR_N != ENEMY_NTYPES {
	!error "mem.asm ENEMY_PTR_N must equal ENEMY_NTYPES"
}
!if PLATFORM != PLAT_A2 {
	!error "dooma2.asm needs -DPLATFORM=3"
}

PLAY_BLOCK	= $ca00 + A8_OFF
A2_TICK		= 1			; line and clear poll the time base (a2input.asm)

; ============================================================ low
*= LOCODE_BASE
seg_lo
mod_line
!source "a2/a2line.asm"
mod_clear
!source "a2/a2leaves.asm"
seg_lo_end

; ============================================================ main
*= MAIN_BASE
seg_main
mod_doom
!source "doom_main.asm"
mod_profil
!source "profil.asm"
mod_hud
!source "hud.asm"
mod_math
!source "math.asm"
mod_util
!source "util.asm"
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
mod_weapon_spr
!source "weapon_spr.asm"
mod_splat_spr
!source "splat_spr.asm"
mod_enemy_muzzle
!source "enemy_muzzle.asm"
mod_input
!source "input_core.asm"
mod_a2input
!source "a2/a2input.asm"
mod_stamp
!source "a8stamp.asm"
mod_a2sound
!source "a2/a2sound.asm"
mod_a2hud
!source "a2/a2hud.asm"
mod_a2stats
!source "a2/a2stats.asm"
mod_stubs
!source "a2/a2stubs.asm"
mod_cube
!source "cube.asm"
mod_item_mesh
!source "item_mesh.asm"
mod_mesh
!source "mesh.asm"
mod_circle
!source "bbc/bbccircle.asm"
seg_main_end
end_game = THUNK_END

; ============================================================ aux
phys_aux
!pseudopc AUX_BASE {
seg_aux
mod_world
!source "world.asm"
mod_enemy
!source "enemy.asm"
mod_cheats
!source "cheats.asm"
mod_loader
!source "loader.asm"
mod_process
!source "process.asm"
mod_elevator
!source "elevator.asm"
mod_door
!source "door.asm"
mod_auxstats
!source "a2/a2auxstats.asm"
mod_auxmap
!source "a2/a2auxmap.asm"
mod_auxstubs
!source "a2/a2auxstubs.asm"
seg_aux_end
}
phys_end

!source "map_bss.asm"

!if seg_lo_end > $2000 {
	!warn "low segment runs into hi-res page 1: ", seg_lo_end
}
!if seg_main_end > $c000 {
	!warn "main segment past $C000: ", seg_main_end
}
!if seg_aux_end > $6000 {
	!warn "aux segment past $6000: ", seg_aux_end
}
