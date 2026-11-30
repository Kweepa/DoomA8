; Platform entries not ported yet. Each names the phase that replaces it.
!zone bbcstubs

; Phase 4: SN76489 output (playsound.asm keeps queue / priority / step).
a8_pokey_play
bbc_sfx_write_tone
bbc_sfx_gate_off
bbc_sfx_silence
	rts
