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
