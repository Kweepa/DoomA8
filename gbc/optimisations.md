# Render optimisations for the GBC port

Found while building the CPC renderer spike (`cpc/`, a translation of this renderer to Z80).
**Nothing here is built or measured on the GBC.** The millisecond figures are the CPC spike's, at
the E1M1 spawn view (4 MHz Z80, rendering only); they show relative size, not GBC cost.

## Constraints

- ROM0 has 39 bytes free (release link map). `math`, `line` and most of the hot code live there,
  so anything that grows code needs space made first or a move to ROMX.
- All the math changes move pixels. `tools/gbc_room.py` / `gbc_entity.py` are the bit-exact specs;
  they and the test ROM expectations have to change with the code. `tools/cpc_spec.py` already has
  the 8-bit projection and lerp as a patch over those specs.
- WRAM0 has 254 bytes free.

## Candidates

### 1. Objects: shared coordinates and columns (CPC: 12.4 ms)

`DrawEntity` (`entity.asm`) does 4 `SMulSh8` per vertex, then `SetRecip` and 2 `ProjectMul` per
vertex. The room renderer already multiplies each unique X / Z once and projects each column once.
Doing the same for objects:

- rotate: 2 multiplies per unique local x and per unique local z;
- per column (unique x, z pair): X', Z', one `SetRecip`, one `ProjectMul` for screen x;
- per vertex: one `ProjectMul` for screen y.

Rotation multiplies and columns, averaged over the meshes in `gbc_entity`:

| set | vertices | rotation multiplies now | shared | columns | mesh bytes per frame, now / shared |
|---|---|---|---|---|---|
| items and doors | 7.4 | 29.7 | 11.4 | 4.9 | 22 / 36 |
| zombieman | 13.0 | 52.0 | 37.3 | 11.2 | 39 / 80 |
| imp | 16.0 | 64.0 | 46.7 | 14.3 | 48 / 99 |
| baron | 15.0 | 60.0 | 51.5 | 14.6 | 45 / 100 |
| pinky | 16.0 | 64.0 | 56.1 | 15.9 | 48 / 109 |

(Mesh bytes assume the CPC record layout, without edges.)

In the spawn room (two crates, three doors, one barrel) it is 152 rotation multiplies down to 50.
**Worth it for items and doors. Poor for enemies:** their columns are nearly one per vertex and
the mesh data doubles. Needs a second mesh format in `tools/gbc_genent.py` / `gbc_genobj.py`, or a
second path in `DrawEntity`.

### 2. 8-bit reciprocal (CPC: 7.8 ms)

`RecipTab` is 16-bit, so `ProjectMul` is four `Mul8u` calls plus carry handling through HRAM.
With `M = round(FOCAL * 256 / zn)` (FOCAL 80, so M fits a byte) it is
`sign * ((|v| * M) >> (8 + s))`: two multiplies, no `hT3` carry chain, and the table halves to
128 bytes. The A8 does the same (`invzh`). `ProjectMul` also serves `objects.asm` (splats,
explosion, circles), so those move too. This one shrinks the code, so it is the easiest to fit.

### 3. Per-vertex outcodes and screen bytes (part of CPC: 6.3 ms)

`ClipDraw` calls `Outcode` for both ends of every edge, and `PointFor` copies 16-bit points per
edge. Compute the outcode once per vertex, and store screen x / y as bytes when it is 0. Then in
`DrawEdges`:

- `oc_a | oc_b == 0`: load four bytes, call `DrawLine`;
- `oc_a & oc_b != 0`: reject;
- otherwise: the current clip path.

No pixel change.

### 4. 8-bit lerp (part of CPC: 6.3 ms)

`Lerp16` multiplies then runs a 16-iteration divide. Computing an 8-bit fraction first
(`t = min(255, round(n * 256 / d))`, 8 iterations) and then `(|Y| * t) >> 8` is the A8's `lerp16`
approach. Only clipped edges pay for it. Pixels change.

### 5. Vertical lines (CPC: 5.6 ms)

`DrawLine` has no `dx = 0` case; verticals run the Y-major body. The spawn view has 19 vertical
lines, 438 of about 1235 line pixels (counted from the CPC projection). The framebuffer is
column-major with rows 2 bytes apart, so a vertical is one mask and a constant stride, e.g.
`ld a,[hl] / or c / ld [hl+],a / inc l` unrolled, against `set` + count + 16-bit step + Bresenham
per pixel now. `src/a8line.asm` has this case. No pixel change. Needs ROM0 space (the CPC routine
is 136 bytes; a GBC one should be smaller).

### 6. Horizontal lines: not worth it

Long horizontals only appear when the view is square to the map (multiples of 90 degrees), which
is uncommon. The spawn view is one: 597 px at yaw 0, but 37 px at yaw 8, and 19 of 463 line pixels
per frame averaged over all 256 yaws (CPC projection). Do not tune from the spawn view alone.

### 7. Inline multiplies (CPC: 2.5 ms)

`Mul8u` is reached by `call` from `SMul16`, `ProjectMul` and `Lerp16`, and `SMulSh8` calls it and
then shifts in a loop. Inlining it on the hot paths saves the `call` / `ret`. It costs ROM, so it
comes last given the ROM0 budget.

## Not worth porting

- **Clear.** `ClearFBLive` is already unrolled `ld [hl+],a` with interrupts on, which the HUD and
  weapon timing depend on. The CPC's `push` clear does not carry over.

## Suggested order

2 (smaller code, frees ROM), 3, 5, 1 for items and doors only, then 4 and 7 if space allows.
Compare against the ideas already in `README.md` under "Known gaps" (far-LOD, DMA overlap,
back-face edge culling): these are independent of them.
