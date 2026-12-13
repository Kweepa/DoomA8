# Doom GBC (port of the A8 build)

Build: `build-gbc.bat` -> `doomgbc.gbc` (project root, committed). Run: `run-gbc.bat` (BGB). A8 build untouched.
CGB-only MBC5+RAM+battery, RGBDS 1.0.4.

## Controls
- Menu: up/down move the skull, A / Start select, B back, left/right change the volume; any button turns a text page.
- D-pad: up/down move, left/right turn. B + left/right: strafe.
- A: fire. Select: cycle weapon.
- Start + A: quicksave. Start + B: quickload (also while dead). Start is the A8's Shift; A does not fire while it is down.
- Start + Select: debug cheat (all keys, weapons, ammo, full HP), only in builds with `GBC_DEFS=-D DEBUG=1` (A8 has none in play).

## What's in
- Menu (`menu.asm`, ROMX; port of A8 src/menu.asm): the A8 tree without Quit and Mouse. Main: New game, Options,
  Controls, Read this!, Credits. New game -> episode (Knee-Deep in the Dead -> skill; The Shores of Hell / Inferno -> the
  order pages) -> skill (cursor on Hurt me plenty) -> E1M1. Options: Volume 0..15 (A8 effects_vol: the effects and
  the menu music). Long labels wrap onto two lines (second line indented one character, items 3 rows apart) so the skull and the text fit 20 columns.
  - Screen: 128x64 logo on tile rows 0-7 (`ui/hiresdoomlogo.png` point-sampled, 8x8 tiles of 4 colours,
    `tools/gbc_genmenu.py` clusters the tiles onto the 8 BG palettes, colour 0 black in all; palette 7 also holds
    the text yellow / white; preview in `gbc/build/menu_logo_preview.png`), black below, items every other row from
    row 8 (title on row 8 in the submenus), HUD font in yellow, the selected row white (a bank 1 copy of the font).
  - Skull cursor: `ui/m_skull_c64.png` / `m_skull2_c64.png` as 8x16 OBJ, two layers of 3x2 sprites (3 colours each),
    eyes blink every 24 VBlanks (A8 20 VBIs).
  - Text pages: `gbc/text/{controls,order,readthis,credits,ending}.txt`, pages split on `^` lines, at most 20 x 9
    (the generator stops on a longer line / page or a character the font lacks); logo on top, row 8 blank, text on
    rows 9-17 centred (a 9-line page starts on row 8). Any button turns the page.
  - Music (`music.asm`, ROMX; port of src/a8music.asm): `tools/gbc_genmusic.py` runs the A8 converter
    (`tools/genpokey.py`: SID emulation, pitch grid, envelopes, LZ) and maps SID voice 1 -> CH3 (square wave),
    2 -> CH1, 3 -> CH2, any noise voice -> CH4; the A8 per-frame envelope from (AD, SR), ring in WRAM bank 3, a
    phase accumulator for the 50.12 Hz tune on 59.73 Hz frames. GB volume needs a retrigger, so a pulse / noise
    channel retriggers when its volume changes. Plays only in the menu (as on the A8).
  - Skill: `wDifficulty` scales `PlayerDamage` (A8 take_damage: / 2 at least 1, x 3/2 at most 255) and
    `AiDamageEnemy` (A8 damage_enemy: x 3/2 on I'm too young to die).
  - After E1M8 the game goes back to the menu, which shows the ending pages first (A8 episode_done /
    game_complete). Test builds (`TEST_EXIT`, `LIVETEST`) skip the menu and keep wrapping to E1M1.
- Wireframe room renderer (128x112 viewport, WRAM framebuffer, double-buffered VRAM, HDMA).
- All 8 levels cooked from the editor data; room-hull collision, floor/slope/fall, doors (passage only, no animation), key bits.
- Static objects, pickups/props and the four enemy types drawn as wireframe meshes (poses by AI state). Pickups sit at
  cell + 1 and spin on the A8 `item_spin` (dt_ms << 4, ~1 rev / 4.1 s); the lightpost and barrel never spin (A8 `fill_item_verts`).
- Player weapons as OAM sprites (fist, shotgun, chaingun, rocket launcher, pistol, chainsaw) with flash tiles.
- Level mechanics (`level.asm`, ROMX; A8 world.asm / door.asm / elevator.asm):
  - Switches: a blocked move into the pad from its air side (`SW_USE_RANGE`, facing, one fire per press) fires it:
    unlock the doors of its tag, arm the triggers waiting on its tag, start the elevator whose index is its tag, or
    end the level. Shootable switches (`SW_SHOOT`) are not ported.
  - Triggers: per-room volumes, enter fires once per visit: unlock / unhide (`DOOR_UNHIDE_MS`, then hidden again) the
    remote doors of a tag, spawn the `EN_GONE` enemies of a tag, hurt (`HURT_LG_HP` / `HURT_SM_HP` per `HURT_MS`
    while inside, none under the radsuit), end of level, elevator (every car of the group; two or more latch the
    gate) and summon. Message triggers are not ported (the map text is not in the GBC payload and every shipped
    message trigger is empty). The map payload is written in place (WRAM bank 2) and reloads with the level.
    SVBK is 2 only inside `MapGet` / `MapPut` / the `LoadLevel` copy; the VBlank and STAT interrupts switch to bank 1 around
    `WpnTick` / `SndTick` and restore the interrupted bank (a frame is 5-7 VBlanks, so they land in those windows all the time;
    unprotected, `WpnTick` read map bytes as OAM loop bounds and ran into the IO registers: LCD off, HDMA wait forever).
  - Level change: the keys are cleared and the loadout kept; after E1M8 the menu (ending pages first). Banked code only sets `wNextLevelReq`; the ROM0 stub `LevelUpdate` calls `LoadLevel` and the intermission.
  - Elevators: per car current height, target and step timer; one unit per `ELEV_STEP_MS` (x4 for slow cars);
    the player boards the car top (`elev_update_floor`, always snaps while riding), enemies on the top ride, the
    top plate is drawn at the current height, and enemy floor probes / line of sight see the car. Things on a car are
    not carried (the object lists are ROM). The A8 process-slot limit is not modelled.
  - Drawing: crates draw only the edges of faces the eye can see (all 12 with `crate_flags`), doors only from their
    air side, switches only from the other side, small non-solid platforms not from below.
  - Bump crack (A8 `note_bump` / `draw_crack`, `collide.asm` + `objects.asm`): a rejected move into a wall (outside
    every room collider) or a crate arms one `Crack` mesh (x1) on the face for `CRACK_MS`, at the legal pose
    +- `PLAYER_R` (a crate: its face, raised to the crate bottom), drawn from the outward side in that room only. An
    enemy, platform, door or step-up arms none; a live mark or `CRACK_HOLD` skips the probe; a switch fire or door
    transit on the same frame drops it.
  - Intermission (Doom `wi_stuff.c` single-player screens; the A8 has none, so this is a Doom-parity addition;
    `gbc/intermission.asm`, ROMX bank 13, hooked in `LevelUpdate`; data from `tools/gbc_genintermission.py`). After
    E1M1..E1M7 (E1M8 goes straight to the ending pages as in Doom; test builds skip it) the screen is taken over (LCD off,
    STAT interrupt off, own VRAM) for three screens, A advancing each:
    1. stats: level name (white) / "Finished" (red), then Kills, Items, Secret count up one after the other in red
       (+2 % per tick, `SND_PISTOL` every 4th tick, `SND_RXPLOD` at the end of each, 1 s between), then Time and Par
       (+3 s per tick). A before the end jumps to the final numbers.
    2. map: `ui/intermission/WIMAP0_160.png` (quantised to BG palettes 0-5, palettes 6 / 7 are the white / A8 red text)
       with a splat OBJ on every finished level, name / "Finished" above. Up to 20 building overlay sprites (`InterBld`, OBJ palettes 3-7, bank 1 tiles after the map's overflow) are cut from the original image where the 4-colour tiles lost detail (windows around the nodes; `NBLD_MAX = 0` in the generator turns them off).
    3. entering: the same map, "Entering" (red) / next name (white); the arrow + "you are here" sprites blink on the
       next level (Doom: on while tick & 31 < 20). A starts the level (`SND_SGCOCK` on each accept).
    A tick is 2 VBlanks (~30 Hz, Doom 35 Hz). Node positions are Doom's `lnodes[0]` scaled 0.5 x 0.64 with the lump
    offsets, the arrow side follows Doom's fit rule (WIURH0 text right, WIURH1 left). Counters: `wKills`, `wStItems`
    (pickups taken), `wStSec` / `wStMs` (time, accumulated in `LevelTimeTick` while the player lives); `LoadLevel` clears
    them (a death reload starts over). Totals and par come from `InterStats` (generator: enemies, pickups with
    `type < TH_LIGHTPOST`, Doom E1 pars); percentage = found * 100 / total (100 when the total is 0). Secrets: `wStSecrets` (entered
    "Secret area" triggers, one-shot via gate 15) / the map's secret triggers (counted at snapshot, 100% when none); par is the map JSON `parSeconds` (editor inspector "Par (s)", 0-255). On return `LevelUpdate` rebuilds the
    game video (`ImExit` wipes VRAM and rebuilds the view map, then `HudInit`, `WpnVideoInit`, interrupts, LCDC).
    The old "entering" card is gone (also at game start). `build-gbc.bat inter` + `tools/gbc_intercheck.py` take
    headless screenshots of every screen (and the game after it) from a fake exit with 7 kills, 12 items, 95 s.
- Player rules are the A8's (`player.asm`, gbc/ai.asm shots; constants and the `gb_*` pickup tables generated from
  src/ by `tools/gbc_a8const.py`):
  - Pickups: a thing at the cap, an owned key / chainsaw, a second backpack, armour that is not better stays on the
    floor; ammo amounts and caps are the A8's (backpack doubles the caps); armour sets the value and class (green
    saves 5/16, blue 1/2); a new gun is selected; one grab per `PICKUP_HOLD_MS`; reach is `near_box_xz` (Chebyshev
    `TH_GRAB_R` from the `TH_FOOT_SX` square) plus the Y overlap; the radsuit starts `POWERUP_MS` (green border).
  - Start loadout 50 bullets / 25 shells, pistol. Falling more than `FALL_SAFE` cells costs `FALL_DAMAGE`. Dead = the
    weapon is hidden, the eye drops to the floor and bounces (`DeathCamB`, NebulaSkip `death_cam`), the game holds
    `DEATH_HOLD_MS` (2 s, GBC-only; A8 uses `PL_DEATH_WAIT_MS`) once it settles, then the starting loadout and a level reload. `take_damage` scaled by the menu skill.
  - Guns: pistol / chaingun one bullet, 1..16, nearest body in a +-12 / +-6 px cone; shotgun `SHOT_PELLETS` pellets,
    each a random column +-32 px and the body half-width `block_r`, 2..6 each; range `SHOT_Z_MAX` cells, clear line
    from the eye. Fist / chainsaw: first live enemy within `PUNCH_HIT_R` cells in any direction, 1..16. The A8 tests in
    screen pixels at FOCAL 100; here the same tests are made on the view-space tangent, so the cones are the same
    angle on the GBC viewport.
  - Rockets: player projectile at `RKT_SPEED_PL`, explodes on a wall / solid / enemy / barrel, splash `RKT_RAD` cells
    for 16..47 to enemies and 6 a cell inside `RKT_RAD` to the player. A shot barrel is taken at once. Rocket and
    barrel blasts are the same (`Blast`): splash, then barrels within `RKT_RAD` go off after `BARREL_CHAIN_MS`.
    Explosion graphic (A8 fx.asm): `FX_N` red pixels (A8 plots ink; red by request) thrown from the blast origin, velocities picked at the first draw
    (random direction on a quarter sphere, flattened by how near and how far above the eye the blast is), each at
    projected origin + projected (velocity * elapsed / 16) for `EXPLODE_MS`; the one-at-a-time gate lasts
    `EXPLODE_MS - FX_START_MS`, as on the A8.
- HUD (`hud.asm`, ROMX; port of A8 hud.asm contents, Doom-style GBC layout): row 14 the message line ("+<item>",
  "Need a <key> keycard", "Opened elsewhere": the A8 texts shortened to 20 columns) for STATUS_MS; rows 15-17 an ammo
  column on the left (bullets, shells, rockets), health and armour on row 16, the frame time ("ms" + ms per game
  frame, only in `-D FRAME_MS=1` builds) under the armour, and a key card column on the right (blue, yellow, red). Three digits with leading zeros,
  no labels, no title / map name.
  Glyphs are the A8 UI charset (editor/font.json (Font tab) via `tools/gbc_hudfont.py`) at $9000, tile id = ASCII - 32; the A8
  icons are `{ | }` (ammo) and `[ \ ]` (red / yellow / blue key); `^` health and `~` armour are GBC glyphs, drawn as
  placeholders (cross, shield) while their cells in the sheet are empty. The LY 111 STAT interrupt switches the HUD
  rows to $8800 tile addressing (and sprites off); VBlank switches back.
- Colour follows the A8 (src/a8irq.asm): BG palette 0 = room paper (`room_bg`), ink (same hue, lum $C), red $46,
  black, rebuilt when the room changes; palette 1 = border, black or COL_HURT_A8 for HURT_FLASH_MS after damage;
  palettes 2 / 3 = HUD stats / message (A8 text mode: hue of HUD_PF2_STAT, lum HUD_PF1_STAT / HUD_PF1_MSG).
  A8 bytes map to BGR555 through the editor's A8_HEX table. Walls, enemies and pickups are all ink, as on the A8;
  red is reserved for blood splats, explosion pixels and the projectile circles.
- Sound (`sound.asm`, ROM0; port of A8 playsound.asm): the A8's 28 PC-speaker effects (`tools/gbc_gensound.py` -> `sound.inc`,
  same ids, voices, priorities and DP* lumps as `tools/gensounds.py`). Three channels as on the A8: player = CH1 pulse,
  enemy = CH2 pulse, world = CH3 (32-sample square wave); a higher or equal priority preempts on a channel, one envelope
  byte per tick, a tick per frame (`SndTick` from the LY 111 `StatISR`, not `VBlankISR`: its budget is the flip, weapon OAM and the HudBlit palette upload), every tone at the Options volume (A8 effects_vol, 12 / 15 scaled; the chainsaw idle / fire rattles at >> 3 / >> 2 of it). The PC byte is the timer divisor,
  so pitch = 1193181 / (byte * 60) Hz, period = byte * 105 / 16 pulse clocks. State is in HRAM; `PlaySound` only stages a
  request (callable anywhere), `LoadLevel` stops only the enemy channel (A8 `stop_streamed_sfx`). Cues follow the A8 sites: weapon fire (`SndWpn`, A8
  `wpn_sound`; fist / saw play PUNCH on a hit), shotgun pump (`SGCOCK` when the pose table reaches its first alt frame,
  `WPN_COCK_SHOT`), enemy sight / wince / death (`SndSight` / `SndWince` / `SndDeath`), the attack clip's sound frame
  (`SndAtkFrame` / `SndAtkId`, from the editor clips), `RLAUNC_E` as the enemy muzzle starts, player pain / death,
  pickups (`SndPick`: ammo WPNUP, the rest ITEMUP), switches (DOROPN if a door unlocked, else SWTCHN), door unhide /
  re-hide (DOROPN / DORCLS), walking through a door (DOROPN; the A8 is silent there), rocket and barrel blasts (RXPLOD), step-up of exactly `STEP_UP` (OOF). Test builds
  (`TEST_EXIT`) stub the driver and carry no sound data to keep ROM0 free. Not ported: cheat sounds (the menu music is
  `music.asm`, see Menu). CH4 (noise) carries the A8 chainsaw motor (`a8_saw`: idle rattle,
  fire rattle, bite re-pitched every tick from the A8 LFSR; `hSawBite` is set by `MeleeShot`) and the elevator rumble
  (`a8_noise`, while `ElevTick` has a car moving and no world effect plays; the saw wins while it is out). POKEY AUDF
  becomes NR43 by nearest LFSR clock; volumes are the A8's scaled 12/15 like the pulses.
- Quicksave (`qsave.asm`, ROMX; port of A8 a8qsave.asm; ROM0 stub `QuickKeys` between `LevelUpdate` and `WpnUpdate`): one
  slot in cart RAM (1 KB at $A000: magic, version, checksum, level, map sum, then the fields of `QsInv` / `QsWld` and the map
  columns of `QsCols`). A load runs `LoadLevel` and applies the slot over it; living enemies wake up idle with their hp.
  `map_sums.inc` holds a sum of each cooked map: when the level was rebuilt since the save, only the inventory is
  restored (as on the A8). Bump `QS_VER` when a field table changes, the battery RAM outlives the ROM. Like the A8 slot
  it does not hold the skill. Moving elevators carry on from where they were (the A8 parks them at their stop);
  projectiles in flight are not saved.
- Enemy AI (`ai.asm`, ROM bank 11) is a translation of the A8 code, routine by routine: `enemies_update`,
  `enemy_anim_step`, `eu_idle`, `eu_approach`, `enemy_enter_approach`, `select_dodge_dir`, `enemy_try_step`,
  `damage_enemy` (src/enemy.asm) and the per-type entries of src/ai_poss|pinky|imp|baron.asm. Labels in the
  comments name the A8 source. A8 constants (`ANIM_MS`, `DOOM_STEP_MS`, `EN_*`, ...) and the per-type tables
  (clip starts / lengths, range, pain chance, fire frame, block radius, hp) are generated from the A8 sources by
  `tools/gbc_a8const.py` (no hand-copied numbers). Time is `wDtMs` (A8 `dt_ms`, VBlanks * 17).
  - Animation: one clock, frames advance every other `ANIM_MS` step (200 ms) for all four types; idle and
    approach loop, alert / attack / pain end on the clip length, the dying clip plays every frame (bounce
    included) then holds its last frame as `EN_DEAD`.
  - Wake: `gunshot_wake` (guns only, not fist / chainsaw) or Chebyshev <= `ENEMY_DETECT` and `enemy_facing_ok`
    on the `en_dir` octant (half-plane on an axis, quadrant on a diagonal, always within one cell). Waking goes
    straight to approach. Tagged enemies start as `EN_GONE`.
  - Approach: whole-cell hops every `DOOM_STEP_MS`, direction from `select_dodge_dir`, re-picked only on
    approach entry or a blocked step. Enemies and the player block each other (`enemies_block_player`,
    `player_blocks_enemy`, block radius per type).
  - Facing: `en_rot` is the A8 heading (octant * 32 or the analog angle to the player); meshes are drawn
    with yaw -en_rot, as the A8 draws bones with R(yaw - en_rot).
  - Line of sight: the A8 3D segment test from mid-body (feet + SHOT_MID_H) to the eye against the room's
    cutouts, crates, solid platforms, elevators (at their start height until they move), slopes and the room
    shell (`LineSolidsBlocked`; lerpdv exact instead of the A8 log table). Checked by `gbc_losunit.py`.
  - Fireballs: the A8 rocket slots (RKT_MAX). Spawn at the higher wrist joint of the attack pose, aimed in 3D at
    the eye (A8 .z_aim, ~15.6 cells/s), stepped every RKT_TICK_MS (x, z, y) as a point against the player's
    room colliders, solids, ceiling and floor; 10 / 30 + rnd(16) on a hit; RKT_LIFE_MS; drawn as the A8 red
    Bresenham circle (`DrawCircle`, entity bank; A8 `sph_bres`, world radius `RKT_R` = 0.375, min 1 px) in bitplane 1,
    player rockets too (same slots).
  - Muzzle: on the fire frame (possessed, imp / baron throwing) the enemy_muzzle image (3 distance LODs; editor GB Sprites tab,
    `enemy_muzzle_0..2` in doom64.json, seeded from the A8 PNGs) is stamped in red at its own width x height
    (header `db width_bytes, h, ox, oy`, column-major; origin = w/2, h/2) centred on the projected weapon vertex
    for EMUZ_MS, byte-snapped. Not drawn when the enemy was culled or the weapon vertex is outside the viewport.
  - Steps need a floor within STEP_UP of the enemy's feet at the destination (collider floor, crate top, solid
    platform: `FloorBelow` / `EnemyMoveOk`), so enemies stop at ledges as on the A8.
- Input is hold-time based like the A8's 50 Hz IRQ: a timer interrupt (~241 Hz, 4 per VBlank, `TimerISR` in main.asm)
  reads the pad and counts a tick for every direction held; each game frame snapshots the counters (`ReadJoy`) and
  turns / moves by the time held, so taps shorter than a frame and release mid-frame count exactly. Rates are the A8's:
  turn 1 yaw unit per 16 ms (67/256 unit per tick, 8.8 accumulator `wTurnFrac`), move (sin * ms) >> 6 = ~7.75 units/s
  (8.25 8.8-units per tick). A / Select / Start taps are latched until the frame reads them.
- Weapon animation follows the A8 build: shotgun snaps up / kicks down / settles then cocks, rocket snaps down, pistol rises
  4 then 6 for 300 / 160 ms, fist swaps to the punch frame, chaingun alternates frames per shot, chainsaw shakes;
  walk bob is down-only (0..4 px, 512 ms per dip, no side sway); fire periods match (pistol 600 ms, rocket 1000 ms,
  fist 800 ms). Art and offsets are the A8's native size (1:1). A STAT (LY = 111) interrupt switches sprites off
  below the viewport, so recoil can push art past the bottom edge exactly as the A8 bitmap clip does.
- Switches are drawn as the A8 up-pointing triangle on their face.

## Test ROMs (all spec-based, headless BGB; Python spec in tools/gbc_*.py)
Every BGB run takes 0.3-2 s; the scripts give BGB 10 s, so a hung ROM fails fast. Test ROMs that call ClearFB
must `ei` afterwards (it leaves interrupts off), or the TEST_EXIT VBlank wait never returns.

| mode | runner | last result |
|---|---|---|
| `test` / `live` | `gbc_check.py [--live]` | PASS |
| `pose` | `gbc_posetest.py` | 160/0 |
| `map` | `gbc_maptest.py` (runs 2 slices, `GBC_MSLICE`) | 342 scene + 342 FindRoom / 0 |
| `move` | `gbc_movetest.py` (also the 7 hold-sampling cases) | 182/0, 7/0 |
| `world` | `gbc_worldtest.py` (`GBC_WSLICE=a:b`, <=120 per ROM; 922 total; elevator floors modelled) | 922/0 |
| `ent` | `gbc_enttest.py` | 103/0 |
| `comb` / `pick` | `gbc_combunit.py` / `gbc_pickunit.py` | 0 mismatches (A8 `take_damage` incl. armour class; 68 pickup steps incl. caps, backpack, refusals) |
| `los` | `gbc_losunit.py` (builds and runs itself) | 600 segments (276 blocked) / 0 |
| `smoke` | `gbc_smoke.py [name]` | 52 scenarios pass (end / hurt / spawn / unlock triggers, elevator trigger and boarding, quicksave / quickload) |

ROM0 (16 KB) is nearly full in the test builds, which is why the map/world tests are sliced.

## Known gaps
- Performance: ~8.5 fps in the E1M1 spawn room. DrawEntity ~29k M-cycles/entity and the serialized HBlank DMA dominate.
  Ideas: axis-aligned statics through the room column path, far-LOD weak perspective for items/enemies,
  overlap game update with DMA, back-face edge culling.
- Not ported: shootable switches, message triggers, the A8's typed cheats (only the `DEBUG` build's
  Start + Select). Doors have no open / close animation, as on the A8.
- Enemy scale: pose data is in stick units (editor `LAYOUT_ENEMY_SCALE` = 1/4), so enemies use shift 4 / radius 3.
