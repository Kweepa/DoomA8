# Apple IIe port

Enhanced IIe, 128K. Port of the BBC build (`PLATFORM = 3`). View 96x128 fat pixels in hi-res (not to be
made smaller), menus in double hi-res, one 140K disk, speaker sound, tested in AppleWin.

**State (2026-12-05):** `doomapple.dsk` boots into the menu; choosing a skill loads the game. Doors,
enemies, level advance and sound checked in AppleWin. The menu is checked in the model only. No menu
music, quicksave. Stats and map cards checked in the model only. The typed cheats (`iddqd`, `idkfa`,
`idmap1N`; `src/cheats.asm`) are checked in the model only: `a2input.asm` queues each new key press (four
deep) in the stack page and `apply_cheats` takes them once a frame.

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
| low (line, clear) | main `$1540-$1FFF` | 2,630 | 122 |
| main | `$6000-$BFFF` | 24,572 | 4 |
| aux (game logic) | auxiliary `$2000-$5FFF` | 16,266 | 118 |
| thunks | language card `$DF00-$E3FF` | 1,166 | 114 |
| heap | language card `$E400-$FFEF` | 7,152 | |

96 targets, 43 calls from main and 145 from aux go through thunks, patched in by `build_a2.py`.
The level store holds the shared prefix, the four enemy banks and all 8 levels in two regions: auxiliary
`$6000-$BFFF` (745 bytes free) and the auxiliary language card, `$D000-$FFFF` bank 1 (2,154 free).
`LoadPrg` reads with ALTZP on around each load, which also serves the main-memory addresses; the boot
loader copies the card chunk the same way. All levels and banks load intact in the model.

## Menu (`menu.asm`, `a2menuhw.asm`)

The shared menu as a program of its own at `$6000` (17.6K), in double hi-res: the A8's 40x24 layout, a
cell being one auxiliary and one main byte. The loader brings in only this; choosing a skill blanks the
screen and loads the whole game over it. `tools/a2_menu.py` makes the logo (50 colour pixels wide),
font, cursor and colour patterns; text is `gen_menu_text.py --a2` (overrides in `a2/text/`).

Arrows or stick move, Return / Space / button 0 select, Esc / button 1 go back. Options is Sound On /
Off only (`effects_vol` 15 / 0). `difficulty` and `effects_vol` pass to the game in the language card.
At the end of the episode the game reboots the disk (slot 6) with a signature, and the menu shows the
ending pages. A long text page takes about a second to draw.

The logo is the art with its blues and fire lifted onto bright ramps (as the Amstrad one), then Floyd-Steinberg to
sixteen colours. The strapline is
drawn ahead of time in the Doom font, white on black (`menuhint.bin`). Text pages keep one blank cell inside
the panel on every side. Text is the UI font with each pixel two dots, so thin strokes show colour fringes.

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

`HUD_FRAME_MS = 1` (off in all builds) shows the frame time in ms at the left of the last stat row. It
counts 17 ms ticks, so it steps by 17 and reads low when blanks are missed.

## Sound (`a2sound.asm`)

A burst per tick was tried first: everything sounded like the 60 Hz tick. Now `apply_show` plays the
highest-priority effect queued in the frame, whole and in one run, about 5 ms a data byte (pistol
45 ms, shotgun 84 ms, baron sight 212 ms), and the game waits. No ticks are counted meanwhile (at
most one afterwards), so nothing jumps forward. The chainsaw
and a moving elevator give a few random clicks a tick. No volume, only the menu's on / off.

The explosion, switch, door-open and pickup sounds play each byte `SPK_LONG` (3) times, near the other ports'
17 ms tick: door about 260 ms, explosion 212 ms, item pickup 249 ms, switch 46 ms. The exit switch plays its sound before the
level loads. The level-end cards play theirs through `st_play` (`a2stats.asm`).

Death goes through `a2_death_wait` (scream, then 1 s): the shared wait needs an IRQ and hung here.

## Damage and radsuit

The hurt flash is orange paper (blue in an orange room), chosen in `clear_draw` at no cost. There is no border
colour, so the radsuit paints the byte columns beside the view green (`a2_strips`). Painting both pages
takes 40-50 ms, so nothing in combat does it.

## Level-end cards (`a2auxstats.asm`, `a2auxmap.asm`, `a2stats.asm`)

`next_level` calls the BBC's two hooks. Both cards are hi-res, white on black, text at double size in the
BBC's 20-column layout (rows in units of 8 lines, a glyph is two rows). The logic is on the aux side (the
BBC's `bbcstats.asm`, mostly as it was); main has the glyph, the waits, `play_sound` + `a2_play` and the
clear (`a2stats.asm`). Sounds play whole: pistol every 4th count tick, explosion at the end of a count,
shotgun cock on leaving a card. Fire skips the roll-in, then leaves. `a2_hud_dirty` (from `init_hud`) makes
the HUD flush redraw every cell afterwards.

Stats: kills / items / secret %, time and par, counted up; E1M8 has none. The map card follows: the BBC's
pictures (finished level + splats, the new splat, "Entering" + the arrow and "you are here" blinking by page flip). The art is
`tools/a2_genmap.py` from `ui/intermission/bbc_map.png`: 140 x 160 fat pixels (green white, red orange) as a
row stream in auxiliary RAM `$0200-$07FF` and `$1540-$1FFF` (two disk chunks), with the node splats, arrows,
the "you are here" text and level names. Aux code builds each picture a row at a time in a buffer (stream, then the sprites that
cover the line) and writes the main screen with RAMWRT off, so almost no main code is spent on it.

## Disk

`a2boot.asm` is three sectors, running at `$0400`, and stays resident. At boot it loads the menu from
track 1 (5 tracks); the menu jumps to `LOAD_GAME` (`$0480`), which loads the game from the next track on
(21 tracks). 8 tracks are free. Sectors are read with the boot ROM's routine, each track staged in
hi-res page 2 (`$4000`). Page `$08` is loaded last: the ROM compares its sector count with `$0800` and
returns through `$0801`.

## Not done

- Disk code (quicksave) has to fit in main's 4 bytes. It will not: the weapon art (about 2K) moves to aux,
  or the code goes into aux (`$0200-$07FF` has 6 bytes spare, `$1540-$1FFF` 64, code 295).
- No PAL time base.
- Indirect and self-modified calls across the banks are not routed.
- Hooks marked STUB in `a2stubs.asm` / `a2auxstubs.asm`.
- Menu music.
- The DHGR half of aux (`$2000-$3FFF`) overlaps the aux code, so the intermission cards cannot be double
  hi-res without reloading it.

## Tools

`a2_run.py` is a py65 IIe model. `a2_game.py` runs the build in it (`--disk` goes through the loader and
menu) and stops on any access outside what is loaded on the side in use. Phase 0:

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

White ink, orange red. The paper follows the hue of the room's editor colour (`apply_room_palette`): grey black,
yellow / orange / red / brown orange, magenta and purple violet, green green, blue and cyan blue. Black, orange
and blue keep bit 7 set (scheme 1, checked in AppleWin with TV emulation); violet and green need it clear,
so `plot_red` and the red blits set it, which turns the paper in those bytes orange / blue. An orange room
draws its red things white. `a2_genmap.py` pads the map tables past the low segment, which now ends at `$1FBD`. `a2_run.hgr_png` colours dot pairs only; composite fringing is not modelled.
`a2_colour.py --png` and `run-a2-colour.bat` are the scheme viewer.
