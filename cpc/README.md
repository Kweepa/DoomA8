# Amstrad CPC rendering spike

E1M1 spawn room, camera spinning on the spot: the room (24 edges), two crates, three doors and one
barrel (no enemies in that room). Render only. Target machine: 6128 (128K, built-in disk).

```bat
build-cpc.bat                  :: cpc\build\doomcpc.sna
python tools\cpc_check.py      :: pixels vs tools\cpc_spec.py, plus timings
python tools\cpc_unit.py       :: math and line routines vs the same spec
```

Needs RASM (`C:\dev\tools\rasm\rasm_w64.exe`, or env `RASM`). Mode 0, 112x160 fat (2:1) pixels,
CRTC R1 = 32, R6 = 25, buffers `&4000` / `&C000`, no firmware. The renderer works in square 224x160
coordinates with FOCAL 117 (the A8's horizontal field of view) and the line routine halves x, as the
BBC build does. The routines use no IX / IY, and the ISR leaves the alternate registers alone (`A'`
is math scratch). The viewport clear writes through SP with interrupts off, about 1.2 ms at a time.

Under the view, `msNNN` is the last frame's length including the vsync wait, as the other ports show
it, so it moves in 20 ms steps. It counts 300 Hz interrupts; holding them off for more than about
2 ms (32 scanlines) makes the Gate Array stretch a period and the count run slow. That behaviour is
from memory and `tools/cpc_z80.py` does not model it.

## Results (2026-12-03)

The snapshot loads and runs in an emulator (2026-12-03). Timings are from `tools/cpc_z80.py`, our
own model of CPC instruction timing. Steve's emulator agrees with it (below); nothing has run on
hardware.

All 256 yaws at the spawn position: 0 wrong pixels against `tools/cpc_spec.py`, room only and with
objects.

| ms | clear | room | objects | readout | work | fps without vsync wait |
|---|---|---|---|---|---|---|
| Spawn pose | 20.1 | 32.7 | 46.2 | 1.5 | 100.4 | 10.0 |
| Spin average, room + objects | 20.1 | 27.3 | 20.8 | 1.5 | 69.7 | 14.4 |
| Spin average, room only | 20.1 | 27.3 | 0 | 1.5 | 48.9 | 20.5 |

With the vsync wait the spin averages 12.4 fps; the slowest frame is 119.7 ms.

**Emulator check:** the model predicts 69.6 s for 10 full turns (256 frames make 3 turns, 20.89 s),
and readouts of 40 to 120 with a mean of about 82. **Result (2026-12-04): about as predicted.**

### Against the first viewport (128x112, mode 1; before the readout was added)

| | 128x112 | 112x160 fat |
|---|---|---|
| Spawn pose | 85.5 ms | 98.7 ms |
| Spin average | 54.3 ms | 68.0 ms |
| Clear (3584 / 8960 bytes) | 8.0 ms | 19.8 ms |

Most of the extra time is the clear. Not built: clearing only the character rows drawn last time in
that buffer. Lines span 13 of the 20 rows at the spawn pose and 16.4 on average over 256 yaws, so
about 7 ms and 3.5 ms saved (estimates, before the cost of tracking the span).

### Optimisation steps (spawn pose, measured at 128x112)

| Step | work ms | saved |
|---|---|---|
| First spike (straight translation of `gbc/`) | 123.7 | |
| Objects share unique X / Z products and columns, as the room does | 111.3 | 12.4 |
| 8-bit reciprocal (2 multiplies per projection, not 4) | 103.5 | 7.8 |
| Per-vertex outcodes and screen bytes, 8-bit lerp, vertex loop in registers | 97.2 | 6.3 |
| Multiplies inlined on the hot paths | 94.7 | 2.5 |
| Viewport clear by `push` | 91.1 | 3.6 |
| Vertical line routine | 85.5 | 5.6 |

Spin average over the same steps: 73.0 ms to 54.3 ms.

### Lines

24.0 us per fat pixel including setup for general lines, 11.4 us for verticals. Verticals use one
routine for both pixel phases; inside a character row the scanlines are visited in Gray code order,
so each step is one `set` / `res` on H.

### Size

Program 5945 bytes: code and variables 3056, data 2889 (the split includes page alignment).

## Line loops: options not built (figures from the 128x112 view)

Spawn view (1235 line pixels): 19 vertical lines, 438 px; 15 horizontal lines, 597 px; 18 sloped
lines, 200 px. The non-vertical lines make 76 Y steps in total.

- **8 scanline phases x 4 pixel phases (32 bodies per kind).** Turns most Y steps (~11 us) into a
  `set` / `res` on H (~3.5 us average). Bodies go from 488 B to about 4K. **Rejected for size, and
  it would not pay anyway:** 76 Y steps in non-vertical lines is about 0.6 ms at the spawn pose.
  The earlier 4-7 ms figure for line work was mostly the verticals, now done.
- **Horizontal line routine. Not worth it.** Long horizontals only appear when the view is square
  to the map (multiples of 90 degrees), which is uncommon, and the spawn pose (yaw 0) is one of
  them. `dy = 0` lines are 597 px at yaw 0, 212 px at yaw 1, 37 px at yaw 8, and 19 of 463 px per
  frame averaged over all 256 yaws. A whole-byte routine would save about 5 ms at the spawn pose
  and about 0.2 ms on average (estimates). `src/a8line.asm` special-cases only `dx = 0`.

## Not covered

Object list walk and runtime face culling (done in Python at build time for the fixed camera
position), enemies, movement, HUD, sound, disk. The two 16K screen blocks
are also what the 6128 memory map in `PLAN.md` uses.
