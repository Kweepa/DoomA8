# Doom on the Atari 8-bit, C64, BBC Master, Apple IIe, Game Boy Color, CPC, ZX Spectrum and CoCo 3

A line-drawn *Doom* demake for various 8-bit machines: portal rooms, stick-figure enemies, sprite weapons.

## Display

The 3D view is a bitmap window alongside a text HUD. On the Atari XE, the world is still projected at 192×128 and rendered at 96x128; it's double buffered by updating display lists. On the Game Boy Color, the screen is 128x112, double buffered. On the BBC Master 128, the view is a 128x192 MODE 5 window above a four-row MODE 4 HUD (raster split), double buffered in shadow RAM. Lines are unrolled Bresenham bodies. The other ports' screens are described in their READMEs.

## World

The map is **rooms as axis-aligned hulls**, not a global mesh. Floor plans can be a box or a tetromino (**T / L / S**, including a proper S dogleg) a squared-off **C**, a three-row **Stair**, or a **Pit** (sunken area inside the floor plan). Collision is 8-bit tests against the room’s collider boxes. Closed doors are blocking planes; open doors are walk-throughs that switch the active room. Red, yellow, and blue keycards unlock matching doors. Only the current room is drawn — doorways do not punch a view into the next one.

Ramps use the AABB for **rise/run** (`height = slope_y + (local * sy) / run` in 8.8) so the eye rides the slope. Elevators, switches, and crates share the same box tests. Step off a ledge and you fall; a hard landing costs health.

Walk-over **things** grant ammo, weapons, health, armour, keys, a soulsphere, and the radsuit. Message, hurt, and elevator **triggers** are undrawn AABBs; a switch can arm a trigger that would otherwise stay inert. End-of-level advances `e1mN` or returns to the menu endings.

Off-screen **items** (AABB meshes) and **enemies** skip rotate/project/draw. Horizontal and vertical tests use a fat 45° cone (`|axis| ≤ z` plus a size pad) so the miss is drawing something a bit off-screen, not dropping something that is still in view. The active room’s bounding lines are not frustum-culled.

There’s an editor for maps (Unity-style orbit in the viewport), item meshes, fonts, sprites, and enemy animations.

## Entities

Enemies are **Possessed, Imp, Pinky, and Baron**. Poses live in local space as signed offsets from the creature base. Animations are rotoscoped from Doom sprites onto custom skeletons. A few KB of poses and a skeleton line layout per type.

They run a room-scoped state machine (idle / patrol / alert / approach / attack / pain / death). Imp and Baron throw fireballs. Pinky closes to melee. A room holds at most two types.

Yaw is rolled(!) into the world rotation to avoid a double rotate. Perspective and rotation use 8-bit **log / antilog LUTs** (`alog(log|x| + log|cos θ|)`).

**Fist** is two sprites (left fist, right hand). **Chainsaw** is one vibrating sprite. **Shotgun** is a hitscan with range falloff, blood on a hit and a wall splat on a miss. **Chaingun** is a faster centered hitscan that uses the pistol muzzle and swaps two body frames. **Rocket launcher** throws a straight rocket that explodes on impact. Rocket and barrel blasts hurt enemies and you, and set off other barrels nearby a moment later. The blast is a half-dome of charset pixels: six unique directions, the other three quadrants filled with 90° Y rotates.

The player weapon is stamped into the bitmap (body, muzzle, enemy muzzle, impact splat). Bob and recoil move that stamp.

SFX are PC-speaker envelopes on separate sound channels (player / enemy / world).

## Build (Atari XE)

6502 (ACME) plus Python table generators. Copy `setup-env.example.bat` to `setup-env.bat` and point `ACME` at your install. Python 3 needs Pillow (`python -m pip install pillow`). The generators pack the UI font, muzzle, splat, and weapon PNGs. The editor does not use Pillow.

```bat
build-a8.bat       :: generate listings, assemble PRGs, write dooma8.atr
make.bat           :: build-a8.bat, then boot dooma8.atr in Altirra
run-game.bat       :: boot dooma8.atr in Altirra
run-editor.bat     :: local map / skeleton / item editor
```

Controls: joystick to move and fire. Button 2 strafes. Enable an ST mouse in Options to turn and shoot.

## Build (Game Boy Color)

Z80-family assembly (RGBDS) plus Python table generators, CGB-only, MBC5 with battery RAM for saves. Set `RGBDS` (folder with `rgbasm`, `rgblink`, `rgbfix`) and `GBEMU` (BGB) in `setup-env.bat`; both default to `C:\dev\tools\...`. Python 3 needs Pillow, as above. The generators pack the A8 constants, HUD and menu fonts, line bodies, rooms, map, enemies, items, weapons, sound, music, and the menu and intermission screens into `gbc\build`.

```bat
build-gbc.bat      :: generate tables, assemble, link, write doomgbc.gbc
run-gbc.bat        :: boot doomgbc.gbc in BGB
run-editor.bat     :: same local editor (maps, skeletons, items, par times)
```

`build-gbc.bat <variant>` (`test`, `bench`, `live`, `map`, `move`, `world`, `ent`, `smoke`, `pick`, `comb`, `los`, `inter`, `pose`) builds a test ROM into `gbc\build` for the checkers in `tools\gbc_*.py`. `GBC_DEFS=-D DEBUG=1` adds the Start+Select cheat. `GBC_DEFS=-D FRAME_MS=1` shows the frame-time readout on the HUD (off by default). From a cmd prompt: `set GBC_DEFS=-D FRAME_MS=1`, `build-gbc.bat`, then `set GBC_DEFS=` so it doesn't stay set for later builds. See `gbc\README.md` for the full notes.

Controls: D-pad to move and turn. B + left/right strafes. A fires, Select cycles weapons. Start + A quicksaves, Start + B quickloads. Menu: A / Start select, B goes back.

## Build (BBC Master 128)

6502 (ACME), built from the same shared sources as the A8 with `-DPLATFORM=2`; the A8 build stays byte-identical. Master 128 only (65C02, shadow RAM, sideways RAM banks 4-7, HAZEL). Uses the same `ACME` setting as the A8 build; set `BEEBEM` in `setup-env.bat` if BeebEm is not at `C:\app\BeebEm\BeebEm.exe`. Intermediates go to `build\bbc`.

```bat
build-bbc.bat          :: A8 build, then tools\build_bbc.py -> doombbc.ssd
build-bbc.bat --no-a8  :: reuse the existing A8 outputs
run-bbc.bat            :: boot doombbc.ssd in BeebEm as a Master 128
```

`BBC_DEFS` passes extra ACME defines, like `GBC_DEFS` (e.g. `set BBC_DEFS=-DBBC_TEST_EPISODE=1` makes E end the episode). Sound and menu music are SN76489. Quicksaves go to the DFS file `QSLOT` on the disc; `run-bbc.bat` clears BeebEm's write protect so they work. See `src\bbc\README.md` for the memory map, disc layout, and port notes.

Controls: Up/Down move, Left/Right turn, Z/X strafe, Space or Return fires, 1-5 change weapon. Shift-S / Shift-L quicksave and quickload. Menu: cursor keys, Return/Space select, Escape goes back.

## Build (Commodore 64)

6502 (ACME), from the shared sources with its own video, IRQ and loader code in `src\c64`. Set `ACME` and `VICE` in `setup-env.bat`.

```bat
build-c64.bat          :: doomc64-krill.d64 (Krill fastloader) and doomc64.d64 (KERNAL loader, quicksave)
run-c64.bat            :: boot doomc64-krill.d64 in VICE
run-c64.bat kernal     :: boot doomc64.d64
make-cart.bat          :: pack doomc64.d64 into an EasyFlash doomc64.crt
```

Controls: W/S move, A/D strafe, J/L turn, Space fires, 1-5 change weapon, F5 / F7 quicksave and quickload (`doomc64.d64` only). Joystick in port 2 (button 2 strafes). A 1351 mouse in port 1 can be enabled in Options.

`make-cart.bat` needs Disk2Easyflash v1.1, which is not in this repository: download `v1.1/disk2easyflash_v1.1.py` from [milasoft64/Disk2Easyflash-v1](https://github.com/milasoft64/Disk2Easyflash-v1) and save it as `3rdparty/disk2easyflash.py` (gitignored). Run `build-c64.bat` first. The cart is built from the KERNAL disk; the Krill loader is 1541-only.

## Other ports

| Port | Build | Run (emulator, `setup-env.bat` variable) | Controls | Notes |
|---|---|---|---|---|
| Apple IIe (128K) | `build-a2.bat` -> `doomapple.dsk` | `run-a2.bat` (AppleWin, `APPLEWIN`) | joystick to move and fire, keys 1-5 | `src\a2\README.md` |
| Amstrad CPC 6128 | `build-cpc.bat` -> `doomcpc.dsk` | `run-cpc.bat` (WinAPE, `WINAPE`) | keys or joystick | `cpc\README.md` |
| ZX Spectrum +3 | `build-zx.bat` -> `doomzx.dsk` | `run-zx.bat` (Fuse, `FUSE`) | keys, Kempston or Sinclair joystick | `zx\README.md` |
| TRS-80 CoCo 3 | `build-cc3.bat` -> `doomcc3.dsk` | `run-cc3.bat` (XRoar, `XROAR`) | keys or joystick | `cc3\README.md` |

## Cheats

Typed during play on the Atari, C64, BBC Master, Apple IIe, CPC, ZX Spectrum and CoCo 3 (disk builds): `iddqd` god mode, `idkfa` keys, all weapons, full ammo and armour, `idmap11` to `idmap18` warp to a level. The Game Boy Color has a Start + Select cheat in `DEBUG` builds.

