; Enemy knockback / damage source (enemy.asm, all builds). KB_BSS is set by the includer:
; gameplay_bss.asm (BBC, Apple II), mem.asm (A8).
; kb_dp[ENEMY_MAX = 24]: push direction octant << 5 | pending push 0..31.
kb_dp		= KB_BSS
kb_acc_l	= KB_BSS + 24		; push tick accumulator ms
kb_acc_h	= KB_BSS + 25
kb_any		= KB_BSS + 26		; 1 = some enemy has a pending push
kb_tmp		= KB_BSS + 27
dmg_mode	= KB_BSS + 28		; bit0 push this damage, bit7 source is dmg_sx/dmg_sz (else the player)
dmg_sx		= KB_BSS + 29		; damage source (int world X/Z), set per damage_enemy call
dmg_sz		= KB_BSS + 30
KB_BSS_N	= 31
