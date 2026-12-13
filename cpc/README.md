# Amstrad CPC 6128 port

## Game (first pass, 2026-12-04)

```bat
build-cpc.bat              :: cpc\build\game\doomcpc.dsk and doomcpc.sna
run-cpc.bat                :: boot the disk in WinAPE (env WINAPE)
```

`FRAME_MS` in `tools/cpc_game.py`: 1 shows the last frame time in ms under the armour number (60 Hz ticks, so steps
of 17). Off (0) by default.

- `doomcpc.dsk` (also copied to the repo root by the build, v1.6): the whole game. 6128, then `RUN"DOOM`. Single side, full.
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
| 1-5 | fist or chainsaw, pistol, shotgun, chaingun, rocket launcher (if held) |
| Esc, Shift | menu back (each submenu also has Back; the main menu's Quit resets to BASIC) |
| Joystick | move, turn, fire 1; fire 2 = strafe. Menus: fire 1 select, fire 2 back |

### How it is built

- The game logic is the GBC sources, translated from SM83 to Z80 by `tools/cpc_translate.py` after
  the edits in `tools/cpc_patches.py`. `gbc/` is not modified.
- The renderer is hand-written Z80 on the GBC's data layouts:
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
- Cheats, typed during play (`cpc/game/cheats.asm`, disk build only): `iddqd` god mode on / off, `idkfa`
  keys, all weapons, full ammo and armour, `idmap1N` warp to E1MN.
- Quicksave (Shift+S) and quickload (Shift+L), disk build only (`cpc/game/qsave.asm`, the A8's state list).
  The slot is `QSAVE.DAT`, 1K on the game disk; a rebuild empties it. In WinAPE the disk image changes, and
  it asks whether to keep it.
- HUD stat rows: ammo, health, the face, armour, key cards (two columns, as on the A8). The face is VicDoom's
  (`ui/cpc_face_*.png`, only the eye row differs), looking left / centre / right.
- HUD colours are the CoCo 3's: ammo yellow, health red, armour green (combat armour blue), key cards
  in their own colours, in messages too; the face is orange with olive hair, a second pass over the head
  (`tools/cpc_gamedata.py` `hud` flood fills it from the face art). Pens 7, 10, 11, 12, set each frame by
  `HudPens`. The HUD's drawing runs from RAM (`hudram`), as ROM0 is full.
- The screen is 80 bytes a row (CRTC R1 = 40) everywhere. The HUD and intermission are mode 0 with
  the font's own 8 x 8 glyphs, a fat pixel per font pixel: 20 columns fill the width. The game view
  is the middle 56 bytes.
- The intermission is Doom's `ref/wi/WIMAP0.png` over all 160 x 200 (`tools/cpc_genmenu.py` `map_rows`,
  a hand-picked brown ramp), a 16K screen image unpacked from disk into screen A.
  The disk is full (under 1K free): that image and the menu overlay's data (logo, text pages, font) are
  packed (`tools/cpc_pack.py`, `cpc/game/unpack.inc`). The menu's file is its code then its packed
  data, which is linked last at `MN_DATA` and unpacked there after loading. Text is double height,
  drawn over it with black copies one pixel left, right, up and down; `inter.asm` keeps the map under
  the text lines and composes against that, so redraws need no erase. Splats, arrow and "you are
  here" are red with the same outline. Black, white and red are pens 0-2.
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
