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

; Past end_game: loaded with GAME, run once by start, then the heap takes it back.
; Every entry to start follows a fresh GAME load. Start-only code belongs here, not
; below end_game: E1M5 room 7 (poss + imp) has the least heap (tools/a8_roomcheck.py).
; All of it runs before the first LoadLevel.
!if PLATFORM = PLAT_A8 {
!source "a8tabs.asm"
a8_os_capture
	+a8_os_capture_body
install_reboot_stub
	+install_reboot_stub_body
!if VIDEO = 0 {
cheat_init
	+cheat_init_body
}
a8_low_init
	ldx #0
-	lda low1_src,x
	sta LOW1_BASE,x
	inx
	cpx #low1_end - LOW1_BASE
	bne -
	ldx #0
-	lda low2_src,x
	sta LOW2_BASE,x
	inx
	cpx #low2_end - LOW2_BASE
	bne -
	rts
low1_src
!pseudopc LOW1_BASE {
	+pc_low1
low1_end
}
low2_src
!pseudopc LOW2_BASE {
	+pc_low2
low2_end
}
low_carrier_end
!if low1_end > LOW1_END {
	!error "low RAM window 1 overflows (tools/gensounds.py A8_LOW_HOLES), end=", low1_end
}
!if low2_end > LOW2_END {
	!error "low RAM window 2 overflows (tools/gensounds.py A8_LOW_HOLES), end=", low2_end
}
!if ENEMY_DATA_END > KB_BSS {
	!error "enemy_data reaches the knockback BSS, end=", ENEMY_DATA_END
}
!if low_carrier_end > TAB_STAGE {
	!error "low RAM carrier overlaps tab staging, end=", low_carrier_end
}
}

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

