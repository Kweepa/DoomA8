# BBC Master 128 port

Port of the A8 game to the Master 128 (65C02, 128K, no co-pro). Plan of record:
MODE 5 viewport + MODE 4 HUD (raster split), both screen buffers in shadow RAM, SWR 4 as a
permanently paged code bank, HAZEL for tables, SWR 5-7 for maps/enemy banks. The core `src/`
sources are shared with the A8 build, which must stay byte-identical.

## Build and run

```bat
build-bbc.bat          :: A8 build, then toolsuild_bbc.py -> doombbc.ssd (root)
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
  GAME from disk. The BBC writes `game_complete` / `difficulty` / `effects_vol` / `mouse_en` to
  `B7_PERSIST` in SWR 7, gives the machine back to the MOS (`mos_enter`) and runs `*RUN !BOOT`.
  Boot picks the settings up again when the magic is present. It reloads the game at E1M1 until
  the menu is ported.
- Test hook: `set BBC_DEFS=-DBBC_TEST_EPISODE=1` before `build-bbc.bat` makes E call
  `episode_done`.

## Menu port (Phase 7) - design, not built yet

`menu.asm` assembles for the BBC (`-DPLATFORM=2`, 12.3 KB from `$0E00`) once the platform hooks
below exist (`src/bbc/bbcmenuhw.asm`, `bbcmusic.asm`, both already `!source`d). Findings from
reading `a8menuhw.asm`:

- **Text rows 7-23** are a plain 40x19 character matrix (`A8_SCR`) of font indices from the 96-glyph
  UI font. Render like the HUD: changed cells -> 8-byte MODE 4 glyphs (`bbchud.asm` pattern).
- **Logo rows 0-6** are 16 byte-columns x 56 lines of mode-E art (`menu_title_data`, cell-ordered
  8 bytes per cell) - the same shape as MODE 5 byte columns, so copy it with the
  `build_bbc.py a8_to_mode5` bit permutation. The A8 sets 4 colours per scanline (`title_src_*`);
  MODE 5 gets a fixed logo palette (red/yellow/white to start), tunable in `bbcmenuhw.asm`.
- **Colour per row** (`a8_note_col`: brown option box, orange hint bar, yellow story panel): per-row
  palette from the T1 split chain (decided 2026-11-30), one hop per text row, MODE 5 for rows 0-6
  and MODE 4 from row 7. A8 colours map through `a8_c64pal` to the nearest BBC colour.
- **Cursor skull**: A8 uses four layered player sprites (24 px, 2 frames, `menu_cursor_spr`).
  BBC: OR the layers into one 24x24 1-bpp image per frame at build time, write it pixel-exact at
  `cursor_row*8-6`, and erase by re-flushing the 4x3 text cells under it.
- **Input** (`a8_ui_read`, `a8_idle`): keyboard cursors / Return / Escape (+ joystick in Phase 8).
- **Flow**: boot runs the menu first at `$0E00` (the game overwrites it, as on the A8), then loads
  GLO/GMN/EDATA and starts the game; `a8_menu_exit` returns to the boot stub at `$7400`
  (`a8_quit` -> `*BASIC`). `bbcboot.asm` already carries `game_complete` / `difficulty` /
  `effects_vol` / `mouse_en` through `B7_PERSIST`.
- **ZP**: the menu uses `$F5-$FE` (`ptr_h` = `$FC` is the MOS IRQ A-save) - remap on the BBC.
- **Hooks to provide** (from the probe): `a8_init_vic`, `a8_clear_screen`, `a8_clear_all`,
  `a8_note_col`, `a8_bmp_cell_addr`, `a8_blank_cell`, `a8_blit_title`, `a8_blit_z`, `a8_blit_nd`,
  `a8_text_putc`, `a8_pix_len`, `a8_setup_pm`, `a8_stamp_cursor`, `a8_cursor_erase`,
  `a8_draw_hint`, `a8_ui_read`, `a8_wait_any`, `a8_wait_frame`, `a8_menu_blank`,
  `a8_menu_unblank`, `a8_menu_exit`, `a8_quit`, plus `set_video_ms`, `menu_sfx_init/done`,
  `menu_raster_off`, `A8_TEXT0`, `uifont_udgs`, `MUS_BSS`. Menu music (`bbcmusic.asm`) comes last,
  with `tools/bbc_genmusic.py` modelled on `gbc_genmusic.py`.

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
