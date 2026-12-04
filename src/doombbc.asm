; Doom — BBC Master 128 top level. Same core sources as doom64.asm (A8), placed in
; four segments (src/bbc/README.md, plan "Play-time memory"):
;   LO    $0E00-$2FFF  leaves (all shadow writes), IRQ, loader glue, sprite data
;   main  $3600-       core; heap from end_game up to HEAP_LIM ($8000)
;   SWR   $8000-$BFFF  bank 4, paged for the whole of play
;   HAZEL $CD40-$DFFF  after the tables at $C000-$CD3F
; One ACME output: LO and main at their run addresses, then the SWR and HAZEL
; code under !pseudopc. tools/build_bbc.py cuts it with the phys_* / seg_* labels.
; Assemble with -DPLATFORM=2 from build/bbc with -I src (BBC-generated includes
; there shadow the A8 ones).

!cpu 6502

!source "build_flags.asm"

!source "mem.asm"
!source "zp.asm"
!source "map_counts.asm"
!source "mapacc.asm"
!source "bbc/bbchw.asm"
!source "bbc/bbclayout.asm"
!if  ENEMY_PTR_N != ENEMY_NTYPES {
	!error "mem.asm ENEMY_PTR_N must equal ENEMY_NTYPES"
}
!if PLATFORM != PLAT_BBC {
	!error "doombbc.asm needs -DPLATFORM=2"
}
!if PROFILE = 1 {
	!error "PROFILE=1 is A8-only for now (profil.asm VCOUNT clock)"
}

PLAY_BLOCK	= $CA00 + A8_OFF	; $3000-$35FF
MAIN_BASE	= PLAY_BLOCK + $600
SWR_BASE	= $8000
HZ_TABLES_END	= ALOGTAB + 256
HZ_BASE		= HZ_TABLES_END

; ============================================================ LO
*= LOCODE_BASE
seg_lo
; [$0E00, BBC_QS_END): pure code and read-only data only. The QSAVE overlay
; loads over it and bbc_qs_restore_leaves copies it back from SWR 7, so nothing
; here may hold state that must survive a quicksave (SMC is rewritten per call
; or restored to its assembled default, e.g. rocket.asm rkt_red_off).
boot_entry
	jmp start
mod_line
!source "bbc/bbcline.asm"
!source "bbc/bbcleaves.asm"
mod_weapon_spr
!source "weapon_spr.asm"
mod_splat_spr
!source "splat_spr.asm"
mod_enemy_muzzle
!source "enemy_muzzle.asm"
qs_span_end
!if qs_span_end < BBC_QS_END {
	!error "LO pure span shorter than the QSAVE overlay area; end=$", qs_span_end
}
; Everything below keeps state (IRQ, loader glue, HUD cache, stamp vars).
mod_irq
!source "bbc/bbcirq.asm"
mod_vic
!source "bbc/bbcvideo.asm"
mod_hud_flush
!source "bbc/bbchud.asm"
mod_stamp
!source "a8stamp.asm"
mod_loader_glue
!source "bbc/bbcload.asm"
!source "bbc/bbcstubs.asm"
mod_sound
!source "bbc/bbcsound.asm"
seg_lo_end
!if seg_lo_end > PLAY_BLOCK {
	!error "LO segment runs into the play block; end=$", seg_lo_end
}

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
mod_process
!source "process.asm"
mod_elevator
!source "elevator.asm"
mod_door
!source "door.asm"
mod_bbcstats
!source "bbc/bbcstats.asm"
mod_bbcjoy
!source "bbc/bbcjoy.asm"
!if VIDEO {
mod_video
!source "video.asm"
}
seg_main_end
end_game = seg_main_end

; ============================================================ SWR bank 4
phys_swr
!pseudopc SWR_BASE {
seg_swr
mod_world
!source "world.asm"
mod_enemy
!source "enemy.asm"
mod_cube
!source "cube.asm"
mod_cheats
!source "cheats.asm"
mod_loader
!source "loader.asm"
mod_face
!source "bbc/bbcface.asm"
seg_swr_end
}
!if seg_swr_end > $C000 {
	!error "SWR code bank overflow; end=$", seg_swr_end
}

; ============================================================ HAZEL
phys_hz
!pseudopc HZ_BASE {
seg_hz
mod_item_mesh
!source "item_mesh.asm"
mod_mesh
!source "mesh.asm"
mod_circle
!source "bbc/bbccircle.asm"
seg_hz_end
}
!if seg_hz_end > $E000 {
	!error "HAZEL code overflow; end=$", seg_hz_end
}
phys_end

!source "map_bss.asm"

!if  end_game > HEAP_LIM {
	!error "main segment past HEAP_LIM; end=$", end_game
}
; heap_alloc fails when end_game >= HEAP_LIM-(map+prefix). E1M1 map is 2373.
!if  end_game + LEVEL_PREFIX + 2373 >= HEAP_LIM {
	!error "game overlaps e1m1 heap; end=$", end_game
}
