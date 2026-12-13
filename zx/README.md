# ZX Spectrum +3 port

## Game (first pass 2026-12-11; quicksave 2026-12-12, v1.01.0)

```bat
build-zx.bat               :: doomzx.dsk (repo root, also zx\build\disk\) and zx\build\game\doomzx.z80
run-zx.bat                 :: boot the disk in Fuse as a +3 (env FUSE, else C:\app\fuse\fuse.exe)
run-zx.bat snap            :: the snapshot instead
```

`FRAME_MS` in `tools/zx_game.py`: 1 shows the last frame time in ms under the armour number (60 Hz ticks, so steps
of 17). Off (0) by default.

- `doomzx.dsk`: the whole game. +3, **Loader** (Fuse's auto-load picks it). One side, 11 sectors free.
- `doomzx.z80`: menu and E1M1 only (+3 snapshot); finishing the level restarts E1M1.

Built from the CPC 6128 build (`cpc/`, same pinned GBC commit `08f8fec`, same translation and patches,
the same hand-written renderer `cpc/game/r*.asm` and AY code `cpc/game/sound.asm`). Needs what the CPC
build needs: RGBDS, Python with Pillow and numpy, `ref/DOOM.WAD`, the menu tune SID.

**Nothing has run in Fuse or on hardware yet.** Everything below was checked with our own model
(`tools/zx_run.py`: `tools/cpc_z80.py` plus +3 paging, 50 Hz IM 2, keyboard, Kempston, AY register log and
the CPC model's floppy controller, no timing). The model does not model memory contention, the +3 ROM
or its boot path (it puts the boot sector at `&FE00` and starts at `&FE10`).

| Keys | |
|---|---|
| W / S | move |
| A / D | strafe |
| O / P | turn |
| Space (Enter too, for the menus) | fire / menu select |
| 1-5 in a menu | pick and select that numbered item |
| 1 | chainsaw, or the fist when the chainsaw is up (Doom's slot 1) |
| 2, 3, 4, 5 | pistol, shotgun, chaingun, rocket launcher (if held) |
| Symbol Shift | menu back (each submenu also has Back) |
| Caps Shift + S, Caps Shift + L | quicksave, quickload (disk build) |
| joystick, chosen in Options (Kempston by default) | Kempston (port `&1F`) or Sinclair 1 (6 left, 7 right, 8 down, 9 up, 0 fire) |
| Options: 1 / 2 | volume one step up (15 wraps to 0) / switch joystick; fire on a row does the same |

The keyboard has no diodes, so three keys on the corners of a rectangle of the matrix also read as the
fourth. Of the keys above only Symbol Shift can be produced that way (Space with A + S, or with O + P),
so `KeyScan` ignores it while Space is down.

Only the joystick chosen in Options (`wJoyMode`) is read. Sinclair 2 (keys 1-5) and Cursor / Protek /
AGF (5-8, 0) are not offered: they would take the weapon and menu digits. After a joystick change,
nothing more is read until every key is released.

### How it is built

- `tools/zx_game.py` runs the CPC build's steps (`cpc_game`'s generators, translation, assembly) on
  `cpc/game/{rmath,rrender,rentity,sound}.asm` (Spectrum parts under `IF DEF(ZX)`) and `zx/game/`.
  `cpc_game.py` is not changed; CPC output is byte-identical (checked against `zx/build/ref`).
- **Relocation by diffing links.** RGBDS links to Game Boy addresses. The build links twice, the second
  time with every relocated section `$100` higher; a byte that differs by 1 is an address high byte and
  gets `$80` added, any other difference stops the build.
  - GB ROM0 `$0000-$3FFF` -> bank 2 at `&8000` (resident, uncontended)
  - GB ROMX banks 1-16 `$4000-$7FFF` -> the window at `&C000`
  - GB ROMX bank 17 -> bank 5 above screen 0, `&5B00-&7FFF`, linked where it runs (variables, and the
    cold `world` / `doors` code, contended)
- **Screen:** view 224 x 160 hi-res 1bpp, character rows 0-19, bytes 2-29, the CPC's square projection
  coordinates as they are (no x halving). HUD rows 20-23. The two screens are banks 5 and 7; the
  interrupt flips at the frame start (`wFlipReq`). Screen 1 is in the window, so drawing maps bank 7
  around each access (`ScreenIn` / `ScreenOut`), as the CPC maps its screen B; the drawing code and its
  tables live in bank 7 above screen 1 (GB bank 16).
- **Colour:** per cell. The view's paper and ink come from the room's A8 hue (`tools/zx_gamedata.py`),
  everything in the view is ink: white on blue, red and magenta paper, black on green, cyan and yellow.
  Red paper turns magenta while a live enemy is in the room (`video.asm` `RoomTint`, checked every
  frame). Red stamps (blood, enemy muzzle flashes) and fireballs / rockets (the circle's bounding box,
  `CirRed`) turn their cells' ink red; those rows go back to the
  room colour the next time that buffer is drawn. The two byte columns either side of it are border colour on itself:
  `ClearView` clears by `PUSH` with interrupts on, and the interrupt's return address can land there.
- **Lines:** generated x-major loops unrolled over the 8 bit positions; verticals visit the scanlines
  of a cell in Gray code order (H bits 0-2). Line code and row tables are resident, so a frame drawn in
  screen 0 pages nothing.
- **HUD:** the 8 x 8 Doom font, the CPC's colours (yellow ammo and messages, red health, armour green or, for combat
  armour, cyan: `video.asm` `HudColAttr`), only changed cells drawn, across the screen: ammo (columns
  1-4), "health" (7-12) and "armour" (19-24) above their numbers with no icons (`zx_game.py` `zx_hud`
  patches the GBC's HUD rows), keys (27). **The BBC face** (`tools/gen_bbc_face.py`'s art, 4 x 3
  cells, columns 14-17) between health and armour, looking left / centre / right at the BBC's odds and
  cadence; only the eye row is redrawn on a look.
- **Weapons:** the Game Boy build's sprites (the pinned `editor/doom64.json` gbSprites) at their own
  size, ORed in as row runs from bank 7, placed as `gbc/wpn.asm` places them (centred, flash 15 pixels
  above the body).
- **Interrupt:** IM 2 at 50 Hz, on its own stack. It runs one 60 Hz game tick, two on every fifth, so
  `hFrame`, sound and input steps keep the GBC's 60 Hz timing.
- **Sound:** the CPC's AY effects and music, through `&FFFD` / `&BFFD`; periods rescaled for the
  1.7734 MHz clock (`cpc_genmusic.py GEN 1773400`, `sound.asm` `IF DEF(ZX)`).
- **Cheats** (`cpc/game/cheats.asm`, typed during play; disk build only): `iddqd` god mode on / off,
  `idkfa` keys, all weapons, full ammo and armour, `idmap1N` warp to E1MN. The key queue's ring sits with
  its code in bank 2, the rest of its variables in bank 5.
- **Quicksave** (`cpc/game/qsave.asm`, the A8's state list; disk build only). One slot: two sectors
  `tools/zx_dsk.py` reserves (no file), patched into `QsLba`. The code runs from bank 3 with its 1K buffer
  at `&F800`; `ZxQuickHook` (`platform.asm`) maps it once a frame. A load reloads the level and puts the slot
  over it: living enemies wake up idle, shots in flight are gone. It works while dead; saving does not.
  After three failed tries it says "save failed" (write protected). Rebuilding the disk empties the slot.
  In Fuse the writes go to the image in memory: save the disk from Fuse's Media menu to keep them.
- **Menus:** items numbered `1. `, the current one white, no skull. The digit keys go through
  `KeyScan`'s 1-5 latch (`wWpnKey`); 6-0 are the Sinclair 1 joystick, so no menu has more than 5
  items. There is no Quit (switch the machine off or reset it).
- **Menu and intermission:** overlays in bank 6 (GB 13 / 14), drawing in screen 0 (`zx/game/menu.asm`,
  `inter.asm`, `ovgfx.inc`: the CPC's logic, Spectrum drawing). Art from `tools/zx_genmenu.py`:
  - logo: the steel-blue tops remapped onto a blue -> cyan -> white ramp (as `cpc_genmenu`'s COOL
    ramp), then each cell's best ink / paper pair of black, blue, red, cyan, yellow, white, ordered dither; text pages `zx/game/text/` (32 columns);
    credits stamp `DoomZX v1.5 built <date>`
  - intermission map: `ui/intermission/zx_map.png` (256 x 160 at y 32, under the two-line caption to the bottom of the screen; from the editor's ZX preview; another size is scaled to it with a warning), black
    paper, no bright colours (bright and normal side by side look patchy on line art); level nodes are
    the CPC's (`cpc_map_nodes.txt`) x 0.8 until a `zx_map_nodes.txt` exists. Splats are ORed in with red
    ink; "you are here" and the arrow are drawn whole, white, on cell-aligned rows.
- **Disk** (`tools/zx_dsk.py`, `zx/game/disk.asm`): +3 format (40 x 9 x 512, ids 1-9, interleaved 2:1),
  an empty +3DOS directory, no files: the game reads sectors directly. The boot sector holds the disk
  spec, a 31-byte stub run at `&FE10` (normal paging, copy, jump) and the 413-byte loader block, which
  is part of bank 2 (reading bank 2 rewrites it with the same bytes). The loader fills banks 2, 5, 7, 1,
  3 and 4; levels (bank 0) and overlays (bank 6) are read when needed. Read errors retry for ever with a
  red border.

### Memory

| bank | holds | used |
|---|---|---|
| 5 `&4000` | screen 0, variables and cold code from `&5B00` | top `&7DF6` (disk build) |
| 2 `&8000` | GB ROM0: hot code, IM 2 table `&BC00` / jump `&BDBD`, stacks, line code | 15,913 of 16,384 (disk build) |
| 0 | the current level (GB 2-9) | up to 15,536 |
| 1 | entity meshes (GB 10) | 10,280 |
| 3 | HUD, level logic (GB 1) | 3,635 |
| 4 | AI, menu music data (GB 11) | 15,163 |
| 6 | menu overlay + music player (GB 13) or intermission (GB 14) | 9,701 / 6,109 |
| 7 | screen 1, draw-time code and data from `&DB00` (GB 16) | top `&FB5A` |

Bank 2's real limit is `&BF00` (the second link puts it `&100` higher), and it has under 100 bytes left below
that; bank 3 has most of its 16K free.

### Checked in the model

- Room render: E1M1 spawn room, 3 positions x 32 yaws, 0 wrong pixels against `gbc_room` at full x
  (`python tools\zx_check.py`).
- Menu tree, skill choice, text pages, ending pages after E1M8 (`zx_run.py -m`).
- Disk: boots, loads the menu and E1M1; every level change E1M1 -> E1M8 through the three intermission
  cards, each level read from disk and drawn (`python tools\zx_gamecheck.py levels`).
- Doors (`python tools\zx_gamecheck.py doors`): 459 cases (every door of every level, locked doors
  with and without keys, the level reloaded each time, the spec stepped by the game's own frame times):
  450 end in the spec's room. Of the other 9, the CPC model ends in the same room as the ZX in 7: they
  come from the shared logic or the test start (starts beside ledges, one exit door that ends the
  level), as on the CPC. The other two (E1M1 door 16, E1M6 door 29) depend on what earlier cases left
  behind: E1M1 door 16 run on its own matches the spec's position exactly on all 20 frames.
- Quicksave (`python tools\zx_gamecheck.py save`): save and load on E1M1, E1M3 and E1M8, from another level,
  while dead and after a reboot; empty slot; write-protected disk.
- 0 lost interrupts while playing (the loads and the `di` around `SndInit` at a new game lose some).

### Not checked

- Anything in Fuse or on hardware: the +3 boot path (Loader, boot sector checksum, the boot paging),
  real FDC timing, contention, the flip timing, keys, joysticks.
- Anything audible.
- Pickups, switches, triggers, lifts, death restart, combat (the logic is the CPC's, which were checked
  there; the ZX differences are banking and relocation).

### Speed (model, no contention; E1M1 spawn, 16 yaws, ms)

| | project | flip wait | clear | room | objects | weapon | HUD | logic | frame |
|---|---|---|---|---|---|---|---|---|---|
| CPC 6128 (`cpc/`) | 9.5 | 1.2 | 21.1 | 20.9 | 30.3 | 1.9 | - | 6.2 | 91.1 |
| ZX +3 | 9.4 | 1.4 | 11.2 | 24.0 | 31.5 | 1.9 | 0.3 | 6.5 | 86.2 |

The clear is half the CPC's (4,480 bytes). Contention will add to the ZX figures for code and data in
banks 5 and 7 (variables, the cold code, screen 1 drawing); how much is not measured.
