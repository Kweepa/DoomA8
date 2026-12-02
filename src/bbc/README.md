# BBC Master 128 port

Port of the A8 game to the Master 128 (65C02, 128K, no co-pro). Plan of record:
MODE 5 viewport + MODE 4 HUD (raster split), both screen buffers in shadow RAM, SWR 4 as a
permanently paged code bank, HAZEL for tables, SWR 5-7 for maps/enemy banks. The core `src/`
sources are shared with the A8 build, which must stay byte-identical.

## Build and run

```bat
build-bbc.bat          :: A8 build, then tools\build_bbc.py -> doombbc.ssd (root)
build-bbc.bat --no-a8  :: reuse the A8 outputs
run-bbc.bat            :: boot doombbc.ssd in BeebEm (Master 128)
```

`tools/build_bbc.py` assembles with `-DPLATFORM=2` in `build/bbc` with `-I src`, so the
BBC-generated includes there (`ai_game_syms.asm`, `enemy_sizes.asm`, `bbc/level_prefix.asm`)
shadow the A8 ones (ACME searches the cwd before `-I`). Pipeline: line bodies, overlay, GAME
label pass, AI banks linked at `$E000`, `src/doombbc.asm`, flat 64K image -> `mkreloc
--single-prefix`, reloc reassemble, HAZEL image, SWR data banks, boot, `.ssd`, memory gate.

Disc: `!BOOT` (`bbcboot.asm` at `$7400`, `*OPT 4,2`), `DAT5`-`DAT7` (SWR 5-7: directory at
`$8000` in bank 5, shared level prefix, maps, enemy banks), `HZL` (8 KB HAZEL image: tables
`$C000-$CD3F`, code `$CD40`), `GSW` (SWR 4 code), `GMN` (`$3600`), `GLO` (`$0E00`), `EDATA`
(`$0701`). Boot stages the SWR and HAZEL images through `$3000`, parks HAZEL in bank 7 at
`$A000` until after the last disk access, takes the machine, then jumps to `$0E00`.

| File | Segment | Role |
|---|---|---|
| `src/doombbc.asm` | all | top level, segment placement |
| `bbcirq.asm` | LO | IRQ1V handler: vsync (flip, display hold, palette build, VBI work) and the T1 split chain; `init_irq`, `a8_nmi_on`; sources `input_core.asm` |
| `bbcvideo.asm` | LO | layout constants, row tables, `init_vic`, `set_draw_ptrs`, publish, room palette |
| `bbcline.asm` + `_bbcline_bodies.asm` | LO | `draw_line` / `plot_pixel` (`tools/genbbclinebodies.py`) |
| `bbcleaves.asm` | LO | `clear_draw`, `clear_buffers` |
| `bbcload.asm` | LO | `LoadPrg` from the SWR directory |
| `bbcstubs.asm` | LO | not ported yet: `stamp_view`, SN76489 output |
| `bbcboot.asm` | `$7400` | boot loader (MOS live) |

## Play screen

Two 30-row buffers in shadow RAM (`BUF_A` `$3000`, `BUF_B` `$5580`, end `$7B00`, below the MOS mode 7 screen
at `$7C00`); CRTC R6 = 30, R7 = 34 (`GAME_R7`, the cards' top). Layout constants are in `bbclayout.asm`.

| Rows | Content |
|---|---|
| 0-23 | MODE 5 viewport, 128 x 192 (32 byte-columns, 4 black columns each side) |
| 24 | blank seam: vsync starts the frame in MODE 5; T1 hop 0 here switches to MODE 4 + message palette |
| 25 | HUD message (A8 matrix row 5), white |
| 26 | blank: hop 1 sets the stat ink (yellow) |
| 27-29 | HUD stats (A8 matrix rows 2-4); frame ms (row 0, cols 0-3) on row 29 |

GBC-style: no title or map name. The shared core's window is `SCREEN_XMAX` x `SCREEN_YMAX` = 256 x 192
hires (`draw_line` halves x), set in `bbcmem.asm` with the A8 values in `mem.asm`; the A8 build stays
byte-identical. FOCAL 127 keeps the A8's horizontal FOV (atan(128/127) vs atan(96/100)) and is the largest
FOCAL whose `invzh` mantissa fits 8 bits; `build_bbc.py` rebuilds `invzl` / `invzh` in the HAZEL image for
it. Screen-space hit bands (`PISTOL_HIT_X`, `CHAIN_HIT_X`, `SHOT_FAN_X`, `shot_hw_tab`) are scaled by
127/100; the shotgun spread (`SHOT_SPREAD_MASK`, a mask) is not, so the fan is ~21% tighter in angle.
`VIEW_SPR_X0` / `VIEW_SPR_Y0` (56 / 58) keep the weapon bottom-centre and projected sprites in a byte.

## Joystick and AMX mouse (`bbcjoy.asm`, main)

- Analogue stick (menu Options "Joystick" = `joy_en`, off by default): the vsync IRQ reads one 8-bit
  ADC conversion and starts the other channel (ch 0 X, ch 1 Y, 25 Hz each); high byte >= `JOY_HI` is left/up,
  < `JOY_LO` right/down. Fire is System VIA PB4; the second fire (PB5) held makes left/right strafe, as the A8
  Pro-Line button 2. Off by default because an empty port's ADC inputs float.
- `mouse_en` / `joy_en` are at `$0140` / `$0141` on the BBC (the A8's `mouse_en` is ZP `$cd`): page 1 is clear of
  the boot's DFS loads and the episode-end `*RUN !BOOT`, above the error blocks paged ROMs build at `$0100`.
  Boot zeroes them only on a cold start (no `B7_PERSIST` magic).
- AMX mouse (menu "AMX mouse" = `mouse_en`): User VIA CB1 / CB2 interrupts (PCR CB bits 0, falling edge),
  dispatched from `bbc_irq` when T1 is not the source. Each CB1 edge is one `mouse_turn` step, PB0 = 1
  counted as right; Y is acknowledged only. Left button (PB5 low) fires; stick and cursor left/right strafe, as the A8 stick.
  `read_input` applies `mouse_turn` exactly as for the ST mouse. Direction sense (PB0) and step scale
  (one step per edge) are untested: flip the `bcc .al` in `bbc_amx` if turning is reversed.

## Quicksave and MOS calls (Phase 5)

- Shift-S / Shift-L run the shared QSAVE overlay (`a8qsave.asm`, BBC `qsyms.asm` from
  `genqsyms.py --bbc`). `bbc_qs_call` loads it from SWR to `QS_OVL` = `$0E00` over the first
  `QS_RESTORE_LEN` (`$700`) bytes of LO, runs it, then copies that span back from the pristine
  copy boot left at `B7_PRISTINE`. The span holds only pure code and read-only data: line
  drawer, frame clear, sprite rects (`doombbc.asm` asserts its size).
- The slot (640 B) goes to the DFS file `QSLOT` through OSFILE (`bbc_qso_io`). `mos_enter`
  exchanges the game's ZP `$00-$EF`, `$0400-$0CFF` and all of HAZEL with the MOS copies in SWR 7
  (`B7_SWAP_*`, captured by boot just before the takeover). It also restores IRQ1V, the VIA IER/ACR/DDRA,
  ROMSEL and ACCCON from `B7_MOS_HW`, and turns keyboard auto-scan back on. `mos_leave` exchanges again,
  so the MOS state carries over to the next call. A private BRKV turns any MOS/DFS error
  into C=1 ("not found", "Disc read only").
- BeebEm write-protects discs given on the command line. `run-bbc.bat` (`bbc_run.py --play`) clears
  "Write Protect 0" through the menu command once the disc is mounted.
- SWR 7 after boot: data `$8000-$8CFF`, pristine LO `$8D00`, ZP swap `$9400`, low-page swap
  `$9500-$9DFF`, MOS hardware state `$9F00`, HAZEL swap `$A000-$BFFF`. Data is packed into
  banks 5-7 by best fit.

## Level flow (Phase 6)

- Death and next level go through the shared `restart_level` / `LoadLevel` (maps and enemy
  banks from SWR). The `idmapNN` cheat warps through all eight maps in BeebEm.
- Episode end (`episode_done` -> `REBOOT_STUB` -> `a8_reboot_menu`): the A8 reloads MENU then
  GAME from disk. The BBC writes `game_complete` / `difficulty` / `effects_vol` to
  `B7_PERSIST` in SWR 7, gives the machine back to the MOS (`mos_enter`) and runs `*RUN !BOOT`.
  Boot picks the settings up again when the magic is present. It reloads the game at E1M1 until
  the menu is ported.
- Test hook: `set BBC_DEFS=-DBBC_TEST_EPISODE=1` before `build-bbc.bat` makes E call
  `episode_done`.

## Menu (Phase 7)

`menu.asm` is shared; `src/bbc/bbcmenuhw.asm` supplies the hardware hooks. Boot loads `MENU` at `$0E00`
and runs it (a job-table entry with name hi `$FF`) before loading the game, which overwrites it, as on the A8.
The MOS keeps running around it: the menu saves `$F0-$FF` (ROMSEL copy at `$F4`) and the VIA / IRQ1V state
at start and restores them in `a8_menu_exit` (interrupts back on before the `VDU 22,7`, or the MOS mode
change waits forever for a vsync).

- Screen: 25 rows x 640 bytes in shadow RAM at `$3000` (ACCCON D shows it), CRTC at 2 MHz. Rows 0-9 are MODE 2
  (the logo), rows 10-27 MODE 1 (text); both are 2 MHz CRTC modes, so the split is one ULA mode + palette write in the
  blank row 10 (`bm_irq`, a single T1 shot per frame). The shadow screen is only reachable with ACCCON X set, which
  hides main `$3000-$7FFF` (menu code and data), so all screen writes go through two tiny routines copied to
  low RAM at `$0B20` (`bm_leaf_copy16`, `bm_leaf_fill`; 16-byte cells staged at `$0B00`; interrupts off while X is set).
- Logo: converted from `ui/hiresdoomlogo.png` (`tools/bbc_logo.py`): cropped to the logo, resampled to 64 x 80 MODE 2
  pixels (10 char rows; pixels are 2:1 so that keeps the proportions), sharpened, then mapped by hue along a warm ramp
  (black, red, yellow, white) or a cool ramp (black, blue, cyan, white) with 4x4 ordered dithering. Tune the ramps and
  `LOGO_ROWS` / `LOGO_W` there. `MENU_TITLE_ROWS` follows `LOGO_ROWS`, and `menu.asm` (BBC branch) uses 28 screen rows.
- Text: the A8 40x19 matrix (`BM_SCR` `$4800`) is flushed to 16-byte cells (two 4-pixel MODE 1 bytes per glyph line) from
  a 16-entry nibble table made from the row's ink / paper. Row colour is just the pixel values: logical 0 black,
  1 yellow, 2 white (the selected row), 3 red; a coloured paper (the story panel) is drawn as inverse pixels. There is no
  per-row palette work. `a8_note_col` redraws a row whose colours change.
- Cursor: the A8 skull (`ui/m_skull_c64.png` / `m_skull2_c64.png`, 20x19) as 3x3 MODE 1 cells (`tools/gen_bbc_cursor.py`,
  yellow bone, white highlights, red shading, eyes open every 20 frames). The cells are text-matrix codes 96-104;
  `bm_glyph` draws them from `bm_cursp` instead of the font. Placement as the A8: rows `cursor_row-1..+1`,
  columns `cursor_col..+2`, cells holding text are left alone.
- Keys: cursors, Return/Space, Escape. Quit does `*BASIC`. The hint bar is text only (no key sprites).
- Joystick (with `joy_en`): up/down/left/right/fire as the cursor keys and Return (`bm_joy`). Options has
  Audio volume, AMX mouse, Joystick, Back (the A8 keeps its three items).
- Debugging recipe that found most of the bugs: run the assembled menu in py65 from a RAM image captured at
  the `$0E00` breakpoint (`file w 0 32768 f` through BeebEm's debugger, driven by script), and compare.

## Menu music

`tools/bbc_genmusic.py` re-targets the A8 tune (the same SID emulation and LZ stream as `genpokey.py`) to the SN76489:
three tone channels (10-bit period, N = 125000 / f, notes below 122 Hz folded up octaves) plus the noise channel for noise
voices. `src/bbc/bbcmusic.asm` is `a8music.asm` with an SN write stage; `bm_irq` calls `a8_music_tick` every vsync
(about 600 cycles). The tune data (5.2 KB) is part of the menu image, so the state page is at `$6C00` and the 2 KB
LZ ring at `$6D00-$74FF` (the generator packs with a 2 KB window); the boot stub moved to `$7500`. The text matrices live in low RAM (`BM_SCR` `$0400`,
`BM_LAST` `$0900`, clear of `$08FC-$08FF` where the menu keeps `level_num` / `effects_vol` / `game_complete` /
`difficulty`). Checked by running the 6502 player in py65 against the generator's own decode (0 mismatching ticks) and by
tracing System VIA accesses in BeebEm; not yet by ear.

## Harness

- `tools/mkssd.py`: DFS `.ssd` writer/reader (`--list`, `--extract`).
- `tools/bbc_run.py --boot prog.bin@1100 --result NAME [--kbd keys] [--keep]`: boots `prog`
  as `!BOOT` (`*OPT 4,2`) in BeebEm 4.23 as a Master 128 and waits for the program to print
  `NAME:` + hex bytes + `END` to the printer (VDU 2). Spikes use `spike/report.inc` for this.
  - Results go through the printer, not the disc: BeebEm write-protects command-line discs
    regardless of `WriteProtectOnLoad`.
  - Private data dir `%TEMP%\da8m_beebem_data` (copy of `BeebEm\UserData` minus `DiscIms`), so
    Steve's own BeebEm prefs and default data folder are untouched.
  - BeebEm quirks: `-CustomData <dir>` skips the next token (the dir is passed twice);
    `-Model` after it is read as a disc image, so the model comes from the prefs.

Build a spike: `acme -o spike/X.bin -f plain spike/X.asm` (run from `src/bbc/spike`).

## Phase 0 spike results (BeebEm 4.23, MOS 3.20, 2026-11-29)

| Spike | Result |
|---|---|
| `spike_mem` | IRQ vector `$FFFE` = `$E59E`; 50 vsync IRQs through IRQ1V with HAZEL paged (ACCCON Y) — HAZEL can stay paged in play. ACCCON X: `$3000` reads shadow/main correctly. SWR 4-7 all writable at `$8000`/`$BFFF`. ACCCON E: code running in HAZEL stores to shadow (main untouched). ACCCON is `$08` (Y set) when `!BOOT` runs. |
| `spike_fs` | Snapshot ZP `$00-$EF`, `$0400-$0CFF`, HAZEL into SWR 7; trash all three with the game IRQ installed; restore; OSFILE load of a 2 KB file verifies. The load touched 18 ZP bytes, 8 bytes in `$0400-$0CFF`, 13 bytes in HAZEL `$C000-$C3FF`, nothing in HAZEL `$C400-$DFFF`. OSFILE **save** is untested (write-protected disc in the harness). |
| `spike_split` | MODE 4 HUD (3 ink bands) / MODE 5 viewport split and R12/R13 flip between two shadow buffers, clean in captures. Changes land at lines 18, 50, 67 for blank rows 2, 6, 8 (16-23, 48-55, 64-71). |
| `spike_keys` | Direct matrix scan with auto-scan off: F `$43`, A `$41`, 1 `$30`, Space `$62`, Return `$49` (standard internal key numbers). ADC ch0/1 idle `$80`, both conversions complete; PB = `$F3` (fire bits 4/5 high = released). |

Phase 2 (2026-11-29): E1M1 boots from `doombbc.ssd` and renders the start room (blue paper,
cyan ink) through the MODE 5 viewport. Segments: LO 4.7 KB (4.0 KB free), main 11.7 KB with a
7,212 B heap (A8 6,761), SWR 4 15.7 KB (664 B free), HAZEL code 4.5 KB (303 B free). SWR data:
bank 5 16,375 / 16,384, bank 6 15,492, bank 7 2,081 / 8,192.

Rules the platform code must follow, from the spikes:

- **IRQ handler**: the MOS entry saves only A (in `$FC`); IRQ1V code saves X/Y itself and exits
  with `lda $fc : rti`.
- **Split timing**: User VIA T1 in free-run (`ACR` = `$40`). Vsync starts T1 with the first delay
  and writes the latch for the next interval; each hop writes the latch for the interval after
  that. Hardware reload means IRQ latency and palette-write time never accumulate. Hop period is
  latch + 2 µs. Every mode/palette change sits in an all-zero row (HUD rows 2, 6, seam row 8),
  so up to ~4 lines of IRQ latency (e.g. a `sei` section) is invisible.
- **Vsync offset**: in BeebEm the first displayed line is ~3.5 lines later than the R4/R7 count
  (`(39-31)*8`) predicts; `spike_split.asm` uses `VS_LAT` = 3 lines. Check on real hardware.
- **MODE 5 palette**: logical colour (hi, lo) = (pixel bit 7-p, bit 3-p) maps to indices
  hi*8 + lo*2 + {0,1,4,5}; MODE 4 logical 0/1 = indices 0-7 / 8-15. `$FE21` byte =
  index<<4 | (colour EOR 7). Paper (%01) fill is `$0F`, blood (%10) `$F0`, ink (%11) `$FF`.
- **MOS-call stash**: stashing ZP `$00-$EF` + `$0400-$0CFF` + HAZEL `$C000-$C3FF` (~3.3 KB) is
  enough for a DFS load; the full-HAZEL stash also works (more copying, same result).

Not covered yet: OSFILE save (needs a writable disc path in the harness), SWR contents across
BREAK, SN76489 output (no automated audio check), AMX mouse (needs BeebEm's AMX emulation driven
by hand). ACCCON E from HAZEL is BeebEm-confirmed only; the plan keeps ACCCON X toggling.
