# CPC 6128 port: memory map and plan (draft)

**2026-12-04:** a first pass of the whole game exists and differs from this draft in places. See
`README.md` for what was built.

Based on the GBC build (`gbc/`, translated from the A8). Target: Amstrad CPC 6128, 128K, built-in
disk, no firmware. Sizes marked "GBC" are from `gbc/build/doomgbc.map` (release, 2026-12-02);
everything marked "est." is a guess until the code exists.

## Memory

Four 16K slots; the extra 64K appears one page at a time. Configurations used (value written to port
`&7Fxx`; table as given by [CPCtelera](https://lronaldo.github.io/cpctelera/files/memutils/banks-h.html)):

| config | `&0000` | `&4000` | `&8000` | `&C000` | used for |
|---|---|---|---|---|---|
| `&C0` | 0 | 1 | 2 | 3 | drawing: both screen buffers visible |
| `&C4`..`&C7` | 0 | 4..7 | 2 | 3 | level, meshes, weapon art, AI |

Video is fetched from the base 64K whatever the CPU has mapped. That is from memory, not from a
source I could check; phase 0 proves it.

The two screen buffers no longer fit in one page (8,960 bytes of view each, plus HUD), so they take
pages 1 and 3, as in the spike.

| page | contents | size | spare in 16K |
|---|---|---|---|
| 0, 2 (resident) | engine, tables, variables, stack | about 26.6K of 32K (est., below) | about 5.9K |
| 1 (screen B) | view + HUD | 11,200 | gaps, visible only in `&C0` |
| 3 (screen A) | view + HUD | 11,200 | gaps |
| 4 | current level: map, collision, objects | worst 15,320 (E1M6, GBC) | 1,064 |
| 5 | enemy and object meshes | 10,421 (GBC) | about 6K |
| 6 | weapon art with masks | about 7K (est.: GBC 3.4K, no masks) | about 9K |
| 7 | enemy AI | 9,135 (GBC) | about 7K |

Menu, intermission and menu music load from disk over the level and mesh pages, since no level is
being played then.

**The levels fit unpacked**, so the A8's packed map format is not needed. The map is writable in
place; the GBC's 4K RAM copy goes away, but a death restart has to reload the level from disk or keep
the changed bytes restorable. There is no free extended page: growth has to go into the spare
space above.

### Resident budget

| | bytes (est.: GBC sizes unless noted) |
|---|---|
| Renderer, lines, math, clear (measured on the spike) | 3,300 |
| Objects, collision, combat, weapons, world, doors, input, misc | 9,600 |
| HUD, level mechanics, player | 5,600 |
| Tables and sound data | 2,800 |
| Variables | 3,800 |
| Stack | 500 |
| Disk loader (est.) | 1,000 |
| **Total of 32,512 usable** | **26,600** |

This assumes Z80 code is no bigger than SM83 code. The render code came out 11% smaller, but a quick
translation of game logic could come out bigger. If resident overflows, level mechanics move to
page 7 beside the AI.

### Banking rules

- ISR, stack and every bank-switch stub live in pages 0 and 2.
- Nothing holds interrupts off for more than about 2 ms, or the frame timer runs slow. The disk
  loader is the case to watch.
- **Screen B is hidden while a bank is mapped.** The renderer copies the room and object mesh records
  to resident memory, switches to `&C0`, then draws (est. 2-3 ms a frame).
- The level, meshes and AI are in different pages and only one can be mapped. AI reaches level and
  mesh data (fireball spawn reads the wrist joint) through resident stubs. The GBC has the same
  one-window rule for its ROM banks; auditing `gbc/ai.asm` for exceptions is part of phase 5.

## Screen

Mode 0, 112x160 fat (2:1) pixels, 16 colours. CRTC R1 = 40 (80-byte rows, the middle 56 used by the view;
was R1 = 32 until the HUD took the font unmodified), R6 = 25: view in character rows 0-19, HUD in rows
20-23. Buffers at `&4000` and `&C000`,
flip by writing R12.

- Projection works in square 224x160 coordinates, FOCAL 117 (A8 horizontal field of view); the line
  routine halves x. This is built and checked in the spike.
- The GBC's 20-column HUD layout does not carry over to 112 fat pixels; the BBC's fat-pixel HUD is
  the closer model.
- 16 colours cover the HUD text and key colours without a mid-screen palette change.

## Code translation

I earlier said the game logic would be a hand translation. A **mechanical source translator** is worth
trying first: most SM83 instructions are valid Z80, and the exceptions (`ldh`, `[hl+]` / `[hl-]`,
`swap`, `reti`, `ld hl,sp+n`) are few and local. Hazards: flags differ after some rotates and
adds, RGBDS macros need converting, and hardware access (banks, interrupts, video) stays manual.
Not tried yet. `ai.asm` is the test case: it is the largest block of pure logic, and its output size
checks the resident and page 7 budgets.

The renderer is already translated by hand and stays that way.

## Disk

Own loader for the floppy controller (no firmware), and a Python tool that writes the `.dsk`.

**One side may not be enough.** The GBC build holds about 160K in total (92K of it levels), and a
data-format side is 178K. CPC weapon and full-screen art will differ in size. Options, in order:
compress levels, then use both sides.

## Testing

- The Python specs in `tools/gbc_*.py` stay the reference for game logic; `tools/cpc_spec.py` for
  pixels.
- `tools/cpc_z80.py` needs bank switching added. It has no floppy controller and its timing is our
  own model, so the loader and anything timing-sensitive need a real emulator or hardware.

## Phases

| | work | done when |
|---|---|---|
| 0 | Bank switching in the spike (112x160 screen done) | pixel checks pass; runs on your emulator; frame time re-measured |
| 1 | Translator trial on `ai.asm` | size ratio known; budgets above updated |
| 2 | `.dsk` builder and loader | boots and loads a level on your emulator |
| 3 | Full scene: object walk, culling, all 8 levels | pose checks pass on every level |
| 4 | Player, collision, doors, level mechanics | ports of the GBC move / world tests pass |
| 5 | Enemies and AI | entity and line-of-sight tests pass |
| 6 | Combat, weapons, HUD | combat and pickup tests pass; E1M1 playable |
| 7 | Sound, music, menus, intermission | complete episode |

Phases 0 and 1 come first because either can change this map.

## Risks

- **Frame rate.** Only rendering is measured (69.7 ms spin average, 100.4 ms spawn view, no enemies);
  the viewport clear is 19.8 ms of that.
  Game logic, enemies, HUD and weapon drawing are all on top.
- **Weapon drawing** is done by sprite hardware on the GBC. Here it is a masked software blit every
  frame, and it has not been measured.
- **Resident space**, if translated code grows.
- **Only the rendering spike has run on an emulator**, at about the speed our model predicts.
  Nothing has run on hardware.
