# Amstrad CPC 6128 port

## Game (first pass, 2026-12-04)

```bat
build-cpcgame.bat          :: cpc\build\game\doomcpc.dsk and doomcpc.sna
run-cpc.bat                :: boot the disk in WinAPE (env WINAPE)
```

- `doomcpc.dsk` (also copied to the repo root by the build, v1.01.0): the whole game. 6128, then `RUN"DOOM`. Single side, 4K free.
- `doomcpc.sna`: menu and E1M1 only (128K snapshot); finishing the level restarts it.

Needs RGBDS (env `RGBDS`, else `C:\dev\tools\rgbds`), Python with Pillow and numpy,
`ref/DOOM.WAD` and the menu tune SID.

**On a real emulator it has only been seen to reach the game with the HUD up** (before the renderer
patch). Everything listed below was checked with our own model
(`tools/cpc_run.py`: `tools/cpc_z80.py` plus banking, keyboard, AY register log and a floppy
controller with no timing).

| Keys | |
|---|---|
| Cursor up / down, W / S | move |
| Cursor left / right | turn |
| A / D, or Shift + turn | strafe |
| Space, Control, Return | fire / menu select |
| Tab, Q, E | next weapon |
| Esc, Shift | menu back (each submenu also has Back; the main menu's Quit resets to BASIC) |
| Joystick | move, turn, fire 1; fire 2 = strafe. Menus: fire 1 select, fire 2 back |

### How it is built

- The game logic is the GBC sources, translated from SM83 to Z80 by `tools/cpc_translate.py` after
  the edits in `tools/cpc_patches.py`. `gbc/` is not modified.
- The renderer is hand-written Z80 from the spike below, on the GBC's data layouts:
  `cpc/game/rmath.asm` (also the game logic's multiplies and divide), `rrender.asm` (room) and
  `rentity.asm` (entity meshes). They replace `gbc/math.asm`, `render.asm` and `entity.asm`, so a
  change to those three has to be made here by hand. Output is bit-exact with the GBC specs.
- **Pinned to commit `08f8fec`** (`tools/cpc_ref.py` extracts it to `cpc/build/ref`), so work on
  `gbc/` does not reach this build. `CPC_GBC_REF=<commit>` or `worktree` changes that;
  `cpc_patches.py` stops the build if a patched line no longer matches.
- Two things in the translated logic are rewritten in Z80: the per-frame enemy loops find the
  next enemy of the player's room with `CPIR` (the `ai.asm` patch), and `Div24x8` is unrolled, with
  eight steps instead of sixteen for the small quotients the sight tests ask for.
- Enemy meshes have their own vertex loop in `rentity.asm`: cos, sin, the reciprocals and the shift
  counts are patched into the code. Pixels are unchanged.
- The menu screen is split as the BBC's is: mode 0 for the logo, mode 1 below it for the 8 x 8
  Doom font (`editor/font.json`) and the skull, 40 columns wide. The 300 Hz interrupt switches mode and
  pens 1..3 (`platform.asm` `MenuSplit`).
- HUD stat rows: ammo, health, the face, armour, key cards (two columns, as on the A8). The face is VicDoom's
  (`ui/cpc_face_*.png`, only the eye row differs), looking left / centre / right.
- The screen is 80 bytes a row (CRTC R1 = 40) everywhere. The HUD and intermission are mode 0 with
  the font's own 8 x 8 glyphs, a fat pixel per font pixel: 20 columns fill the width. The game view
  is the middle 56 bytes. The stats and map cards draw their text at double height, as the BBC's do;
  the map is the CPC's own `ui/intermission/cpc_map.png` (320 x 168, drawn in pixel pairs), full
  width under the two caption lines, with the level positions in `cpc_map_nodes.txt`.
- **Weapons are the BBC build's** (the A8 rects in `src/weapon_spr.asm`, placed as the BBC places
  them), not the GBC's art. `tools/cpc_gamedata.py` compiles each frame to Z80 code; it is copied to
  one of two resident buffers when the frame changes. Pen 15 is the weapon (every bit set, so a pixel
  is a plain `OR`); pen 9 is the surround.
- CPC code is in `cpc/game/`: platform (interrupt, keys, banking), video, AY sound, menu,
  intermission, floppy loader and boot.
- GB bank numbers are kept: levels share page 4 (loaded from disk), meshes page 5, HUD / level
  logic / weapon art page 6, AI and menu music page 7. The menu and intermission are overlays in
  screen B's page, drawing in screen A.

### Checked in the model

- Room render matches the spec (E1M1 spawn, 96 poses; 534 poses over every room of every level
  match the previous build or, in the two that differed, the spec). Entity meshes match it (1003
  cases, 392 with pixels). The math routines match Python.
- Menu tree, options, text pages, skill choice, ending pages, music register writes.
- All eight levels load from disk and render.
- Doors: 366 of 370 walked through. The other four are ledge doors where the test start falls
  below the door, and the Python spec stops at the same place. (E1M5 door 25 failed in the batch run
  but passes run on its own.)
- Pickups: all taken on every level, except three on E1M8 (type 11) that were not, cause unknown.
- Triggers on E1M1 / E1M2, switches on all levels (including exit switches), lifts carrying the
  player, level exit, intermission, death restart, enemy attacks, pistol, rockets, barrels.

### Not checked

- Anything audible: no one has heard the effects or the music.
- Real disk timing, real CRTC / Gate Array behaviour, real keyboard.
- The menu's mode split on hardware. It, the 40-column menus and Quit worked in Steve's emulator
  (2026-12-04); the model switches at line 95 and `cpc_run.py` draws the split itself.
- Triggers on E1M3-E1M8, E1M8's boss ending played through (the ending was entered by forcing the
  exit), shotgun / chaingun damage figures, a human playthrough.

### Known gaps and differences

- **Speed** (model; 16 yaws at each level's spawn, mean of the eight levels):

  | ms | room | objects | whole frame |
  |---|---|---|---|
  | f6a049e, translated renderer | 30.5 | 41.1 | 128 |
  | 08f8fec (GBC optimisations), translated | 26.2 | 33.5 | 117 |
  | 08f8fec, hand-written renderer | 22.0 | 29.3 | 105 |
  | + game logic during the flip wait | 22.0 | 29.3 | 101 |
  | + 80-byte rows, full-width font | 22.1 | 29.5 | 106 |
  | + room projection during the flip wait | 22.1 | 29.5 | 104 |
  | + BBC weapons, compiled; HUD blank cells | 22.1 | 29.4 | 94 |
  | + HUD draws only changed cells | 22.1 | 29.5 | 87 |

  **Several enemies** (model; each level's busiest room, 2-3 woken enemies, 40 frames, seven or
  eight enemy meshes a frame counting the other objects): 181.5 ms before the enemy mesh and AI
  work, 172.8 ms after, against 133.7 ms for the same views with no enemies. Most of the difference
  is drawing: an enemy mesh close up is about 29 ms (transform and projection 14, lines 11, edge
  walk and clip 2.5, interrupt 1.5), 18.6 ms averaged over random on-screen poses (22.2 before). The
  AI is about 4 ms of it.

  Some single views are slower than any of those averages. Of the rest of a frame: view clear 21,
  weapon about 2 (4-6 on a frame that has to copy a new sprite), HUD about 1 while walking (20 when both buffers are
  new, as after a level load), game logic about 10, leftover
  flip wait 0.3.
- **View clear:** 8960 bytes by `PUSH`, the fastest write there is: 17.9 ms in the pushes alone, 21
  with row stepping and interrupts. Unrolling the row loop would save about 0.6 ms for about 270
  bytes. Clearing only the rows drawn last time is not worth it: most frames use all of them.
- **Flip:** `Flip` only moves the CRTC start address; the game logic and the room's projection
  (`ProjectScene`) run next, then `FlipWait` waits for vsync before the clear. Nothing between may
  write to the screen (checked over 640 frames; the level change does, behind its own screens). This
  relies on the CRTC taking the new address at the frame start, which the model does not simulate.
- No weapon recoil / bob animation at VBlank rate (`WpnTick` is not ported).
- Each level load and intermission spins the drive up again.
- The intermission map does not use the GBC's building overlays.
- Disk read errors retry for ever with a red border.

---

# Rendering spike

E1M1 spawn room, camera spinning on the spot: the room (24 edges), two crates, three doors and one
barrel (no enemies in that room). Render only. Target machine: 6128 (128K, built-in disk).

```bat
build-cpc.bat                  :: cpc\build\doomcpc.sna
python tools\cpc_check.py      :: pixels vs tools\cpc_spec.py, plus timings
python tools\cpc_unit.py       :: math and line routines vs the same spec
```

Needs RASM (`C:\dev\tools\rasm\rasm_w64.exe`, or env `RASM`). Mode 0, 112x160 fat (2:1) pixels,
CRTC R1 = 32, R6 = 25, buffers `&4000` / `&C000`, no firmware. The renderer works in square 224x160
coordinates with FOCAL 117 (the A8's horizontal field of view) and the line routine halves x, as the
BBC build does. The routines use no IX / IY, and the ISR leaves the alternate registers alone (`A'`
is math scratch). The viewport clear writes through SP with interrupts off, about 1.2 ms at a time.

Under the view, `msNNN` is the last frame's length including the vsync wait, as the other ports show
it, so it moves in 20 ms steps. It counts 300 Hz interrupts; holding them off for more than about
2 ms (32 scanlines) makes the Gate Array stretch a period and the count run slow. That behaviour is
from memory and `tools/cpc_z80.py` does not model it.

## Results (2026-12-03)

The snapshot loads and runs in an emulator (2026-12-03). Timings are from `tools/cpc_z80.py`, our
own model of CPC instruction timing. Steve's emulator agrees with it (below); nothing has run on
hardware.

All 256 yaws at the spawn position: 0 wrong pixels against `tools/cpc_spec.py`, room only and with
objects.

| ms | clear | room | objects | readout | work | fps without vsync wait |
|---|---|---|---|---|---|---|
| Spawn pose | 20.1 | 32.7 | 46.2 | 1.5 | 100.4 | 10.0 |
| Spin average, room + objects | 20.1 | 27.3 | 20.8 | 1.5 | 69.7 | 14.4 |
| Spin average, room only | 20.1 | 27.3 | 0 | 1.5 | 48.9 | 20.5 |

With the vsync wait the spin averages 12.4 fps; the slowest frame is 119.7 ms.

**Emulator check:** the model predicts 69.6 s for 10 full turns (256 frames make 3 turns, 20.89 s),
and readouts of 40 to 120 with a mean of about 82. **Result (2026-12-04): about as predicted.**

### Against the first viewport (128x112, mode 1; before the readout was added)

| | 128x112 | 112x160 fat |
|---|---|---|
| Spawn pose | 85.5 ms | 98.7 ms |
| Spin average | 54.3 ms | 68.0 ms |
| Clear (3584 / 8960 bytes) | 8.0 ms | 19.8 ms |

Most of the extra time is the clear. Not built: clearing only the character rows drawn last time in
that buffer. Lines span 13 of the 20 rows at the spawn pose and 16.4 on average over 256 yaws, so
about 7 ms and 3.5 ms saved (estimates, before the cost of tracking the span).

### Optimisation steps (spawn pose, measured at 128x112)

| Step | work ms | saved |
|---|---|---|
| First spike (straight translation of `gbc/`) | 123.7 | |
| Objects share unique X / Z products and columns, as the room does | 111.3 | 12.4 |
| 8-bit reciprocal (2 multiplies per projection, not 4) | 103.5 | 7.8 |
| Per-vertex outcodes and screen bytes, 8-bit lerp, vertex loop in registers | 97.2 | 6.3 |
| Multiplies inlined on the hot paths | 94.7 | 2.5 |
| Viewport clear by `push` | 91.1 | 3.6 |
| Vertical line routine | 85.5 | 5.6 |

Spin average over the same steps: 73.0 ms to 54.3 ms.

### Lines

24.0 us per fat pixel including setup for general lines, 11.4 us for verticals. Verticals use one
routine for both pixel phases; inside a character row the scanlines are visited in Gray code order,
so each step is one `set` / `res` on H.

### Size

Program 5945 bytes: code and variables 3056, data 2889 (the split includes page alignment).

## Line loops: options not built (figures from the 128x112 view)

Spawn view (1235 line pixels): 19 vertical lines, 438 px; 15 horizontal lines, 597 px; 18 sloped
lines, 200 px. The non-vertical lines make 76 Y steps in total.

- **8 scanline phases x 4 pixel phases (32 bodies per kind).** Turns most Y steps (~11 us) into a
  `set` / `res` on H (~3.5 us average). Bodies go from 488 B to about 4K. **Rejected for size, and
  it would not pay anyway:** 76 Y steps in non-vertical lines is about 0.6 ms at the spawn pose.
  The earlier 4-7 ms figure for line work was mostly the verticals, now done.
- **Horizontal line routine. Not worth it.** Long horizontals only appear when the view is square
  to the map (multiples of 90 degrees), which is uncommon, and the spawn pose (yaw 0) is one of
  them. `dy = 0` lines are 597 px at yaw 0, 212 px at yaw 1, 37 px at yaw 8, and 19 of 463 px per
  frame averaged over all 256 yaws. A whole-byte routine would save about 5 ms at the spawn pose
  and about 0.2 ms on average (estimates). `src/a8line.asm` special-cases only `dx = 0`.

## Not covered by the spike

Object list walk and runtime face culling (done in Python at build time for the fixed camera
position), enemies, movement, HUD, sound, disk. The two 16K screen blocks
are also what the 6128 memory map in `PLAN.md` uses.
