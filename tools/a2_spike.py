#!/usr/bin/env python3
"""Phase 0 check of the Apple II line drawer and clear, and their cost.

    python tools/a2_spike.py [--bbc bbclines.json] [--png out.png]

Compares draw_line / plot_pixel / plot_red with a Python reference on both pages.
With --bbc (tools/bbc_prof.py --lines), replays the BBC's lines, scaled to the 96x128
view, and estimates the Apple frame time from the BBC samples.
"""
from __future__ import annotations

import argparse
import json
import os
import random
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from a2_run import A2, CPU_HZ, hgr_line_addr, hgr_png  # noqa: E402

OUT = ROOT / "build" / "a2"
ZP = dict(x0=0x12, y0=0x13, x1=0x14, y1=0x15)
A2_PAGE = 0xA0
VP_COL, VP_BYTES, VP_LINES, VP_W = 6, 28, 128, 96
DRAW, CLEAR, PLOT, RED = 0x6000, 0x6003, 0x6006, 0x6009
BLUE_DOT, ORANGE_DOT = 1, 2  # even screen column, odd screen column (bit 7 set)


def build() -> tuple[bytes, dict[str, int]]:
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, str(ROOT / "tools" / "gena2linebodies.py")], check=True)
    acme = os.environ.get("ACME") or shutil.which("acme") or r"C:\app\acme\acme.exe"
    binf, lbl = OUT / "line_spike.bin", OUT / "line_spike.lbl"
    subprocess.run([acme, "-I", str(ROOT / "src"), "-v0", "--vicelabels", str(lbl), "-o", str(binf), "-f", "plain",
                    str(ROOT / "src" / "a2" / "spike" / "line_spike.asm")], check=True)
    labs = {m.group(2): int(m.group(1), 16)
            for m in re.finditer(r"al C:([0-9a-fA-F]+) \.(\S+)", lbl.read_text())}
    return binf.read_bytes(), labs


def paper() -> list[list[int]]:
    return [[BLUE_DOT] * (VP_BYTES * 7 // 2) for _ in range(VP_LINES)]


def ref_line(grid, x0, y0, x1, y1):
    """The bodies' stepping: err = major // 2, minor step on borrow; left to right."""
    x0 >>= 1
    x1 >>= 1
    if x0 > x1:
        x0, x1, y0, y1 = x1, x0, y1, y0
    dx, dy, sy = x1 - x0, abs(y1 - y0), 1 if y1 >= y0 else -1
    major, minor = max(dx, dy), min(dx, dy)
    err = major >> 1
    x, y = x0, y0
    for _ in range(major + 1):
        grid[y][x] = BLUE_DOT | ORANGE_DOT
        err -= minor
        step = err < 0
        if step:
            err += major
        if dx >= dy:
            x += 1
            y += sy if step else 0
        else:
            y += sy
            x += 1 if step else 0


def read_view(a2: A2, page2: bool):
    base = 0x4000 if page2 else 0x2000
    grid = []
    for y in range(VP_LINES):
        row = a2.mem.main[base + hgr_line_addr(y) + VP_COL: base + hgr_line_addr(y) + VP_COL + VP_BYTES]
        if any(not b & 0x80 for b in row):
            raise SystemExit(f"line {y}: bit 7 cleared")
        dots = [b >> i & 1 for b in row for i in range(7)]
        grid.append([dots[x] | dots[x + 1] << 1 for x in range(0, len(dots), 2)])
    return grid


def put(a2: A2, **kw):
    for k, v in kw.items():
        a2.mem.main[ZP[k]] = v


def compare(a2, grid, page2, what):
    got = read_view(a2, page2)
    for y in range(VP_LINES):
        if got[y] != grid[y]:
            x = next(i for i in range(len(grid[y])) if got[y][i] != grid[y][i])
            raise SystemExit(f"{what}: pixel ({x},{y}) is {got[y][x]}, want {grid[y][x]}")


def outside_untouched(a2, page2, what):
    base = 0x4000 if page2 else 0x2000
    for y in range(192):
        a = base + hgr_line_addr(y)
        row = a2.mem.main[a:a + 40]
        if y < VP_LINES:
            row = row[:VP_COL] + row[VP_COL + VP_BYTES:]
        if any(row):
            raise SystemExit(f"{what}: wrote outside the view on line {y}")


def check(a2: A2, png: Path | None) -> int:
    rng = random.Random(1)
    n = 0
    for page2 in (False, True):
        a2.mem.main[A2_PAGE] = 0x60 if page2 else 0
        a2.mem.main[0x2000:0x6000] = bytes(0x4000)
        for batch in range(60):
            a2.call(CLEAR)
            grid = paper()
            compare(a2, grid, page2, "clear")
            for _ in range(12):
                x0, x1 = rng.randrange(192), rng.randrange(192)
                y0, y1 = rng.randrange(128), rng.randrange(128)
                if batch % 6 == 1:
                    x1 = x0  # verticals, all phases
                if batch % 6 == 2:
                    y1 = y0
                if batch % 6 == 3:
                    x1, y1 = x0, y0
                if batch % 6 == 4:  # long lines to the corners: every y-step case
                    x0, y0, x1, y1 = rng.choice([(0, 0, 191, 127), (0, 127, 191, 0), (x0, 0, x1, 127),
                                                 (x0, 127, x1, 0)])
                put(a2, x0=x0, y0=y0, x1=x1, y1=y1)
                a2.call(DRAW)
                ref_line(grid, x0, y0, x1, y1)
                compare(a2, grid, page2, f"line {(x0, y0, x1, y1)} page2={page2}")
                n += 1
            for _ in range(10):
                x, y = rng.randrange(96), rng.randrange(128)
                red = rng.random() < 0.5
                put(a2, x0=x, y0=y)
                a2.call(RED if red else PLOT)
                grid[y][x] = ORANGE_DOT if red else grid[y][x] | BLUE_DOT | ORANGE_DOT
                compare(a2, grid, page2, f"{'red' if red else 'plot'} {(x, y)}")
            if png and batch == 0 and not page2:
                hgr_png(a2.mem, png)
        outside_untouched(a2, page2, f"page2={page2}")
        if any(a2.mem.main[0x4000 if not page2 else 0x2000:0x6000 if not page2 else 0x4000]):
            raise SystemExit("wrote to the other page")
    return n


def replay(a2: A2, path: Path):
    samples = json.loads(path.read_text())
    a2.mem.main[A2_PAGE] = 0
    clear = a2.call(CLEAR)
    rows = []
    for s in samples:
        cyc = 0
        for x0, y0, x1, y1 in s["lines"]:
            # BBC 256x192 -> 192x128; setting x0..y1 costs the same on both machines
            put(a2, x0=x0 * 3 // 4, y0=min(127, y0 * 2 // 3), x1=x1 * 3 // 4, y1=min(127, y1 * 2 // 3))
            cyc += a2.call(DRAW)
        # Everything else is the same code: BBC cycles outside the replaced routines carry
        # over. Weapon blit and HUD flush are taken as equal until they are written.
        rest = s["total"] - s["clear"] - s["line"]
        rows.append((s, cyc, rest + clear + cyc))
    n = len(rows)
    bbc = sum(s["total"] for s, _, _ in rows) / n
    est = sum(t for _, _, t in rows) / n
    bbc_ms, a2_ms = bbc / 2000, est / CPU_HZ * 1000
    print(f"clear: Apple {clear} cycles ({clear / CPU_HZ * 1000:.1f} ms), BBC "
          f"{samples[0]['clear']} ({samples[0]['clear'] / 2000:.1f} ms)")
    print(f"lines: Apple mean {sum(c for _, c, _ in rows) / n:.0f} cycles, BBC mean "
          f"{sum(s['line'] for s, _, _ in rows) / n:.0f}")
    print(f"mean frame: BBC {bbc_ms:.1f} ms ({1000 / bbc_ms:.1f} fps), Apple estimate {a2_ms:.1f} ms "
          f"({1000 / a2_ms:.1f} fps) = {bbc_ms / a2_ms:.0%} of the BBC")
    worst = max(rows, key=lambda r: r[2])
    print(f"worst sample E1M{worst[0]['level']} yaw {worst[0]['yaw']}: BBC {worst[0]['total'] / 2000:.1f} ms, "
          f"Apple {worst[2] / CPU_HZ * 1000:.1f} ms")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bbc", type=Path)
    ap.add_argument("--png", type=Path)
    a = ap.parse_args()
    code, labs = build()
    a2 = A2()
    a2.load(0x6000, code)
    n = check(a2, a.png)
    print(f"{n} lines and the pixel calls match the reference on both pages")
    print(f"code: line {labs['code_clear'] - labs['code_line']} B, clear {labs['code_end'] - labs['code_clear']} B")
    if a.bbc:
        replay(a2, a.bbc)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
