; Doom64 — portal-room maps + enemy poses loaded from disk


!cpu 6502

!to "game.prg", cbm

!source "build_flags.asm"

!source "mem.asm"
!source "zp.asm"
!source "map_counts.asm"
!source "mapacc.asm"
!if  ENEMY_PTR_N != ENEMY_NTYPES {
	!error "mem.asm ENEMY_PTR_N must equal ENEMY_NTYPES"
}

*= LOCODE_BASE
mod_doom
!source "doom_main.asm"

mod_vic

!source "a8vic.asm"

mod_irq

!source "a8irq.asm"

mod_profil
!source "profil.asm"
mod_hud
!source "hud.asm"
mod_math
!source "math.asm"
mod_util
!source "util.asm"
mod_line

!source "a8line.asm"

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

!source "a8stamp.asm"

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
!if VIDEO {
mod_video
!source "video.asm"
}

!source "a8sio.asm"
!source "a8tabs.asm"
!source "a8reboot.asm"


!source "map_bss.asm"

!if  PROFILE = 1 {
casc_snap
	!fill 4, 0
prof_dt
	!fill 4, 0
prof_cy
	!fill PROF_NBUCKET * 4, 0
; Per-frame vertex totals (R/P/K stages)
nv_cnt
nv_rot
	!fill 2, 0
nv_proj
	!fill 2, 0
nv_clip
	!fill 2, 0
}

end_game = *
!if  end_game > HEAP_LIM {
	!error "game overlaps screen A at $C000; end=$", end_game
}

	!if  end_game > TAB_STAGE {
		!error "game overlaps tab staging; end=$", end_game
	}
	; heap_alloc fails when end_game >= HEAP_LIM-(map+prefix). E1M1 map is 2373.
	!if  end_game + LEVEL_PREFIX + 2373 >= HEAP_LIM {
		!error "game overlaps e1m1 heap; end=$", end_game
	}

