# Video scenarios

`video/scenarios.json` is a shot list. Each scenario puts the player in a room with a loadout, places enemies
and barrels, then plays a timed input script. The next scenario follows automatically.

| Command | Output |
| :--- | :--- |
| `video-a8.bat` | `dooma8_video.atr`, then Altirra |
| `video-bbc.bat` | `doombbc_video.ssd`, then BeebEm |
| `video-gbc.bat` | `doomgbc_video.gbc`, then BGB |
| `python tools/video_build.py all` | all three, no emulator |
| `python tools/video_gen.py --summary` | validate the file, one line per scenario |
| `python tools/video_check.py [N ...]` | headless GBC run: setup state, then end-of-script checks |

The normal `dooma8.atr` / `doombbc.ssd` / `doomgbc.gbc` are untouched: the A8 / BBC video build
runs in `build/video/tree` with `VIDEO = 1`, the GBC one is `build-gbc.bat video`.

Boot runs the menu as usual. After New game the first scenario loads frozen (`start: wait_key`). Start
recording, then press fire (A8 / BBC) or A / Start (GBC). After the last scenario the frame holds and
enemies freeze.

## Format

```json
{ "seed": 165, "start": "wait_key", "god": true,
  "scenarios": [ { ... }, ... ] }
```

| Scenario field | Default | Meaning |
| :--- | :--- | :--- |
| `name` | | label in the summary |
| `level` | 1 | 1..8 or `"E1M3"` |
| `room` | required | editor room name (case-insensitive) or index |
| `player` | required | `{x, z}` eye position in map units (fractions allowed); `y` floor (default room floor); `face` degrees (0 = +Z, 90 = +X) or `face_toward` `"enemyN"` / `"barrelN"` / `[x, z]`; default faces enemy 0 |
| `hp`, `armour`, `armour_kind` | 100, 0, green (blue above 100) | |
| `keys` | [] | `yellow`, `blue`, `red` |
| `weapons` | `["pistol"]` | `fist`, `chainsaw`, `pistol`, `shotgun`, `chaingun`, `rocket` (fist always owned) |
| `select` | pistol | weapon in hand at the start |
| `ammo` | 50 / 25 / 0 | `{bullets, shells, rockets}`; above the normal cap gives a backpack |
| `god` | top-level `god` (true) | player takes no damage |
| `enemies` | [] | see below; every other enemy of the level is removed |
| `barrels` | [] | `{x, z}` centres; must fit the room's own thing slots |
| `pickups` | [] | `{type, x, z}`: `green armor`, `blue armor`, `health bonus`, `medikit`, `shotgun`, `chaingun`, `chainsaw`, `rocket launcher`, `red/yellow/blue keycard`, `radsuit`, `soulsphere`, `backpack`, `shells`, `rockets`, `clip`. They share the room's thing slots with `barrels`. Health is refused at full HP, so lower `hp` for a health grab |
| `clear_barrels` | false | hide the level's other barrels |
| `clear_pickups` | false | hide the room's other things |
| `settle_ms` | 0 | still frames before the script |
| `wait_key` | first scenario only | frozen until fire |
| `script` | required | `[{ms, hold: [...], weapon}]` |

Enemy: `{type, x, z, y?, face?, state, attack, hold}`.

- `type`: `possessed`, `imp`, `pinky`, `baron`. Slots are reused from that level, so the level must
  have one of that type spare. At most 2 types per scenario (A8 / BBC pose banks).
- `face`: degrees; the default faces the player.
- `state`: `idle` (wakes as usual on sight or gunfire) or `awake` (alert when the script starts).
- `attack`: `true`, `false` (never), or ms before it may attack.
- `hold`: `true` or ms. The enemy stands still and does not think, but can still be hurt and killed.
  Use it so a target stays where you put it: an idle enemy that sees the player wakes during
  `settle_ms` and starts dodging.

Script `hold` values: `fwd`, `back`, `strafe_l`, `strafe_r`, `turn_l`, `turn_r`, `fire`. `weapon` switches at the
step start. Turning is about 1 yaw unit per 16 ms (90° ≈ 1 s). GBC cannot strafe and turn in the same
step (B + d-pad); the summary warns and it strafes.

The generator rejects:

- a spot outside the room or inside a crate
- an unknown room
- an enemy type the level has no spare slot of
- more barrels than the room has thing slots
- a weapon that isn't owned

After building, every scenario is checked against the A8 and BBC heaps (map + its enemy types' pose banks).

## Notes

- A player rocket flies at feet + 2 and a barrel's hit box is y..y+2, so a rocket cannot hit a barrel
  standing on the player's floor. A blast within 8 cells does set it off, `BARREL_CHAIN_MS` later, whether
  from a rocket or a barrel. Blasts hurt the player too (6 a cell inside 8). Same on every version.
- Exit switches and end triggers do nothing in video builds, so a shot can end on hitting the switch.
- `video/trailer.json` is the 15-shot trailer (tuned headless on GBC; `video-gbc.bat --scenarios video\trailer.json`).
- Takes repeat closely but not frame-exactly: the RNG is reseeded per scenario, but frame time varies.
- A8 / BBC video builds have no typed cheats; the BBC video build also has no level-end stats card
  (both make room for the runner).
