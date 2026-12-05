# Apple IIe port

Enhanced IIe, 128K. Port of the BBC build (`PLATFORM = 3`). View 96x128 fat pixels in hi-res (not to be
made smaller), menus in double hi-res, one 140K disk, speaker sound, tested in AppleWin.

**State (2026-12-05): Phase 3 started.** `doomapple.dsk` boots into E1M1. Doors, enemies and level
advance checked in AppleWin. Sound effects checked in the model only (not heard). No quicksave or menu.

Controls: a joystick is required. Stick moves and turns, button 0 (Open-Apple) fires, button 1
(Closed-Apple) turns left / right into strafe, keys 1-5 pick weapons. There are no movement keys: the
keyboard reports only the last key pressed, so two held keys stick. The stick needs no setting; it is
used once it has been read centred.

```bat
build-a2.bat            &rem or build-a2.bat --no-bbc to reuse the BBC outputs
python tools\a2_game.py --disk --png build\a2\disk.png
run-a2.bat
```

| segment | where | bytes | free |
|---|---|---|---|
| low (line, clear) | main `$1540-$1FFF` | 2,610 | 142 |
| main | `$6000-$BFFF` | 24,017 | 559 |
| aux (game logic) | auxiliary `$2000-$5FFF` | 14,393 | 1,991 |
| thunks | language card `$DF00-$E3FF` | 1,094 | 186 |
| heap | language card `$E400-$FFEF` | 7,152 | |

90 targets, 43 calls from main and 132 from aux go through thunks, patched in by `build_a2.py`.
The level store holds the shared prefix, the four enemy banks and all 8 levels in two regions: auxiliary
`$6000-$BFFF` (745 bytes free) and the auxiliary language card, `$D000-$FFFF` bank 1 (2,154 free).
`LoadPrg` reads with ALTZP on around each load, which also serves the main-memory addresses; the boot
loader copies the card chunk the same way. All levels and banks load intact in the model.

## Enemies

`build_a2.py` assembles the four banks after the game. Banks load into the heap (language card) and run
with auxiliary memory on: auxiliary game symbols are direct, main ones (`rnd8`, `rkt_alloc`, ...) go
through thunks. With each map and its worst room's banks, every level fits the heap (550 bytes spare on
E1M5, over 1K elsewhere).

## Time base and input (`a2input.asm`)

No interrupts. `tick_poll` watches `$C019` and counts a 17 ms tick per vertical blank seen, sampling the
input. It is called from the clear, line, blit, projection and math routines (`PLATFORM = PLAT_A2` lines in
the shared sources). A blank between two calls is lost: in the model all are seen standing still, about
95% while walking (long lines), so game time runs slightly slow then. NTSC only: on a 50 Hz machine it
would run 15% slow.

The stick is read every 4th tick (about 2 ms, both axes against two thresholds). If it is never centred in
the first 32 reads it is not read again. Unplugging a stick during play reads as down and right.

## Weapon (`a2blit.asm`)

`build_a2.py` converts the A8 sprite rects to one 4-bit ink mask per byte. Gun outlines are white, as on
the BBC.

## HUD (`a2hud.asm`)

The BBC layout below the view: message on text row 17, ammo / health / armour / keys and the face on
rows 19-21, white on black. 40 cells of 7 dots: the A8 UI font without its leftmost column, and the
BBC's face art without 2 blank columns each side. Changed cells are drawn into both pages after the
flip. The keycard glyphs are told apart by position only.

The frame time in ms is at the left of the last stat row (`HUD_FRAME_MS`, on for the Apple only). It
counts 17 ms ticks, so it steps by 17 and reads low when blanks are missed.

## Sound (`a2sound.asm`)

A burst per tick was tried first: everything sounded like the 60 Hz tick. Now `apply_show` plays the
highest-priority effect queued in the frame, whole and in one run, about 5 ms a data byte (pistol
45 ms, shotgun 84 ms, baron sight 212 ms), and the game waits. No ticks are counted meanwhile (at
most one afterwards), so nothing jumps forward. The chainsaw
and a moving elevator give a few random clicks a tick. No volume control.

The explosion, switch, door-open and pickup sounds play each byte `SPK_LONG` (3) times, near the other ports'
17 ms tick: door about 260 ms, explosion 212 ms, item pickup 249 ms, switch 46 ms. The exit switch plays its sound before the
level loads. The intermission screens do not exist yet; their sounds should call `a2_play` from the
card loop, at the long length.

Death goes through `a2_death_wait` (scream, then 1 s): the shared wait needs an IRQ and hung here.

## Damage and radsuit

The hurt flash is orange paper: `clear_draw` swaps its two bytes, at no cost. There is no border colour,
so the radsuit paints the byte columns beside the view green (`a2_strips`), and death paints them
orange. Painting both pages takes 40-50 ms, so nothing in combat does it.

## Disk

`a2boot.asm` is two sectors, running at `$0400`. It loads the memory image from track 1 on with the
boot ROM's sector read, staging each track in hi-res page 2 (`$4000`). Page `$08` is loaded last: the ROM compares its sector count with `$0800` and
returns through `$0801`.

## Not done

- Disk code (quicksave) has to fit in main's 559 bytes. If it does not, the weapon art (about 2K)
  moves to aux.
- No PAL time base.
- Indirect and self-modified calls across the banks are not routed.
- Hooks marked STUB in `a2stubs.asm` / `a2auxstubs.asm`.
- The DHGR half of aux (`$2000-$3FFF`) overlaps the aux code, so the menu and the intermission cards
  will reload the game from disk.

## Tools

`a2_run.py` is a py65 IIe model. `a2_game.py` runs the build in it and stops on any access outside what
is loaded on the side in use. Phase 0:

```bat
python tools\bbc_prof.py --lines build\a2\bbclines.json
python tools\a2_spike.py --bbc build\a2\bbclines.json --png build\a2\spike.png
```

## Timing (models, not emulators)

E1M1 spawn with the weapon and HUD, no sound playing: **about 204 ms per frame (5 fps)**. Without weapon and
polling it was 167.6 ms; the BBC takes 106.5 ms at that view. Rooms with enemies: 115-250 ms mean.

The Phase 0 figures over all eight spawns at four headings:

| per frame | BBC (2 MHz) | Apple (1.02 MHz) |
|---|---|---|
| clear | 32,794 cycles, 16.4 ms | 18,195 cycles, 17.8 ms |
| lines, mean | 27,358 cycles | 22,404 cycles |
| whole frame, mean | 67.2 ms, 14.9 fps | **estimate** 112.5 ms, 8.9 fps (60%) |
| worst sample (E1M2) | 109.4 ms | **estimate** 191.6 ms |

The estimate took all code other than clear and lines as costing the same cycles as on the BBC, with no
thunks, so it is likely optimistic.

## Memory

All shared game state is in the main language card, because RAMRD / RAMWRT leave only zero page, stack
and the card alone (`a2mem.asm`). The read-only tables sit at `$0800-$153F`; aux has its own copy.
ACME lists `!pseudopc` code at its physical address; `build_a2.py` allows for that.

## Screen

Blue paper, white ink, orange red, bit 7 set on every byte (scheme 1, checked in AppleWin with TV
emulation). `a2_run.hgr_png` colours dot pairs only; composite fringing is not modelled.
`a2_colour.py --png` and `run-a2-colour.bat` are the scheme viewer.
