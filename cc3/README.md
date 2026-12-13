# TRS-80 Color Computer 3 port

```bat
build-cc3.bat              :: doomcc3.dsk (repo root, also cc3\build\)
run-cc3.bat                :: boot it in XRoar, RGB monitor (env XROAR, else C:\app\xroar\xroar.exe)
run-cc3.bat composite      :: the same on a composite TV
```

`FRAME_MS` in `tools/cc3_game.py`: 1 shows the last frame time in ms under the armour number (60 Hz ticks, so steps
of 17). Off (0) by default.

The whole game on one 35-track disk, for a stock 128K CoCo 3 with one drive. `RUN"DOOM"` or `DOS` starts it.

Needs lwtools (env `LWTOOLS`, else `C:\dev\tools\lwtools`) and what the CPC build needs: Python with Pillow and
numpy, `ref/DOOM.WAD`, the menu tune SID, and the CPC build's pinned sources (`tools/cpc_ref.py`).

XRoar needs `coco3.rom` and `disk11.rom` (or `disk.rom`) in its folder. ROM dumps that stop at `$FEFF` lack the
reset vectors; `tools/cc3_xroar.py` adds them to a copy in `cc3/build/`.

| Keys | |
|---|---|
| W / S, up / down | move |
| A / D | strafe |
| left / right, O / P | turn |
| Space (Enter too) | fire, menu select |
| 1-5 | fist or chainsaw, pistol, shotgun, chaingun, rocket launcher (if held) |
| Shift+S, Shift+L | quicksave, quickload |
| Break | menu back |
| right joystick, when on in Options | move and turn; button 1 fires, button 2 makes turns strafe |

Cheats, typed during play, as on the CPC (`cc3/game/cheats.asm`): `iddqd` god mode on / off, `idkfa` keys, all weapons,
full ammo and armour, `idmap11` to `idmap18` warp to a level.

Options: volume (left / right, or fire for one louder; wraps), monitor (RGB or composite palettes), joystick. Quit cold-starts BASIC.

## How it is built

Base: the CPC 6128 build, that is the GBC logic pinned at `08f8fec`. The 6809 code is hand-written with the same
labels and `w*` / `h*` names, so `tools/cc3_diff.py` can run both builds side by side. Tables and art come from
the pinned GBC and CPC generators.

| tool | |
|---|---|
| `cc3_dsk.py` | the build: runs `cc3_game.py`, packs, writes the disk |
| `cc3_game.py` | generators, then one absolute lwasm assembly of `cc3/game/*.asm`, cut into segments |
| `cc3_gamedata.py`, `cc3_genmenu.py`, `cc3_genmusic.py` | tables, palettes, weapons, levels; menu and intermission; the tune |
| `cc3_genwimap.py` | by hand only: Doom's own map (`ref/wi/WIMAP0.png`) in 16 colours -> `ui/intermission/cc3_map.png` |
| `cc3_6809.py`, `cc3_run.py` | 6809 and CoCo 3 model (GIME, PIA, WD1773) |
| `cc3_check.py`, `cc3_diff.py`, `cc3_gamecheck.py` | checks, see below |
| `cc3_xroar.py` | XRoar through its GDB port |

**Screen.** 160 x 192 x 16 colours, 80 bytes a row, two buffers. The view is the top 160 x 160 fat pixels,
the HUD the bottom 32 lines. Same scale as the CPC's 112 x 160 (focal length 117), so a wider field: 108 degrees
for 87. With no surround beside the view, the hurt flash (red) and radsuit (green) show in the hardware border only.
`VIEW_FAT=112` (`cc3_game.build112`, `const.asm`) builds the CPC's width, for `cc3_diff.py`. The menu switches to 320 x 4 colours below the logo (line 88).

**CPU map**

| address | |
|---|---|
| `$0000-$1FFF` | direct page, stack, variables, small tables |
| `$2000-$5FFF` (W1) | MMU task 0: the level, or the menu / intermission overlay. Task 1: the draw buffer |
| `$6000-$9FFF` (W2) | banked code and data |
| `$A000-$FDFF` | resident code |
| `$FE00-$FEFF` | constant page: interrupt vectors |

**Physical blocks:** 30-31 and 32-33 screens, 34-35 W1's level or overlay, 36-37 meshes, 38-39 AI, 3A-3B level
logic, HUD and weapons, 3C low memory, 3D-3F resident.

**Interrupts.** 60 Hz vertical border IRQ: flip, palette, clock, sound tick, keys. Timer FIRQ: DAC only. In the
menu the FIRQ mixes three voices and noise at 7.87 kHz (a sample every two lines) and counts samples to the split.

**Sound effects.** One voice: the highest-priority running channel. The FIRQ toggles the DAC each half period.

**Disk.** Track 34 is the boot track, track 17 the directory; `DOOM.BAS` is `10 DOS` and `DOOM.DAT` covers the
game's sectors. Everything is LZ-packed. A level is read into screen B with the palette black, then unpacked to
W1. Read errors are retried for ever. 171 of 594 sectors are free.

**Intermission map.** The picture is a screen of its own on the disk. It goes to screen B when the intermission
starts; each card (stats too) copies it to screen A and draws its text, splats and arrow over it.

**Quicksave** (`cc3/game/qsave.asm`, the A8's and CPC's state list). One slot: `QSAVE.DAT`, 1K on the game disk. A
load reloads the level and puts the slot over it; living enemies wake up idle, shots in flight are gone. It works
while dead; saving does not. After three failed tries it says "save failed" (write protected, no disk). A slot from
a level whose door, trigger, thing or enemy counts have changed restores the inventory only. **A rebuild makes a new
disk with an empty slot.** XRoar writes saves back to `doomcc3.dsk`.

**Free space:** resident 5.8K, logic 4.5K, AI 9.9K, meshes 4.4K; the fullest level (E1M6) leaves 836 bytes.

## Where it differs from the CPC build

- The view is 160 pixels wide, not 112; objects are culled against that wider edge.
- Enemy muzzle flashes are yellow; the CPC's are red.

This port was written against CPC v1.01.0, and fixed these on the way. All are now fixed in the CPC build and the
other versions too (12 December 2026):

- Fist and chainsaw roll 1-16 damage, as on the A8 (`MeleeShot` overwrote the roll with 1).
- Doors shown by a trigger hide again after 10 s, as on the A8 (`DoorUnhideTick` lost a borrow).
- Enemy muzzle flashes are drawn (`DrawMuzzle` had lost its `StampImage` call).
- Objects are culled with a margin of 1.5 x radius: against a 45 degree view edge it takes radius x sqrt 2. With
  the bare radius, large crates, lifts and platforms vanished near their corners.
- A vertical edge 1/8 to 1 unit ahead is drawn (`DrawEdges.both`). Dropped at the near plane, a crate's corner
  edge went missing with the eye right beside it.

## Checked

In the model:

- `cc3_diff.py 1-8 400 7`: game state, sounds, HUD and every fifth view at 112 pixels wide, frame by frame against CPC v1.01.0
  (commit `41c8fcb`, built into `cc3/build/`)
  (with the first three fixes above patched into it, and the last two switched off here): 3,200 frames, 0 differences. Frames with a muzzle flash are left
  out of the view comparison; the flash was checked by eye at its three sizes.
- `cc3_check.py` (at 160 wide; `cc3_check.py 112` for the other): math, lines, 342 room views and 103 entity meshes against the Python specs; 3,660 views from beside the
  corners of every crate, each on-screen corner edge against an exact projection.
- `cc3_gamecheck.py`: menu tree and text pages, hurt and radsuit border, every level change and the ending, death restart, keys and
  joystick, quicksave and quickload on every level (whole state compared, also after a reboot and while dead; write
  errors, write protection, damaged slot), all 28 effects' tones, the tune's 11,491 ticks, disk errors.
- `cc3_gamecheck.py cheats`: each cheat typed on the keyboard matrix, god mode against damage, all eight warps, one
  with the joystick on; what must not set one off (a short code, map 10, 19 or 21, typing while dead).
- `cc3_gamecheck.py doors` (`tools/door_check.py`, shared with the ZX port): every door of every level, locked ones
  with and without keys, 20 frames of walking at each: 459 cases, 0 differences from the Python spec in room,
  position, eye height, floor, falling, or any door's lock and type. The spec runs the unlock and show triggers
  itself; the heights of the lifts and the enemies' places are the game's.

The stick is compared with the sound DAC and its axis lines switch the speaker, so it is read only while the DAC is at
0 (`JoyCmp`): at any other level it ticks. XRoar's audio written to a file (`SDL_AUDIO_DRIVER=disk`), menu music, 25 s: no
spikes with the joystick on; about 33 a second when it was read at any level.

In XRoar 1.13.1 (128K CoCo 3, Disk BASIC 2.1): boots from `RUN"DOOM"`, menu, options, RGB and composite palettes,
E1M1 walking, turning and firing, level changes as far as E1M6 (level data compared byte for byte), Quit to BASIC. At 112 wide, 60 frames at the E1M1 start take 245 ticks there and 250 in the model.

| | ms a frame at the start of E1M1 ... E1M8 |
|---|---|
| CoCo 3 (model) | 76, 99, 51, 44, 69, 40, 52, 50; mean 60 |
| CoCo 3, 112 wide | 71, 86, 50, 37, 65, 35, 51, 37; mean 54 |
| CPC 6128 | mean 87 |

**Not checked:** real hardware; the sound by ear; the keyboard and joystick in XRoar (the model's only); E1M7
and E1M8 in XRoar.
