#!/usr/bin/env python3
"""Pack splash/DOOM_05.png (320x200 Koala/MCM using splash/palette.png) into:
  build/c64/splashc_data.bin  (1000 screen + 1000 color RAM + 1 bg byte = 2001 B)
  build/c64/splash.prg        (PRG header $6000 + 8000 bitmap bytes = 8002 B)
"""
from __future__ import annotations

import struct
from collections import Counter
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
IMG_PATH = ROOT / "splash" / "DOOM_05.png"
PAL_PATH = ROOT / "splash" / "palette.png"
OUT_DIR = ROOT / "build" / "c64"

PEPTO = [
    (0x00, 0x00, 0x00), (0xFF, 0xFF, 0xFF), (0x68, 0x37, 0x2B), (0x70, 0xA4, 0xB2),
    (0x6F, 0x3D, 0x86), (0x58, 0x8D, 0x43), (0x35, 0x28, 0x79), (0xB8, 0xC7, 0x6F),
    (0x6F, 0x4F, 0x25), (0x43, 0x39, 0x00), (0x9A, 0x67, 0x59), (0x44, 0x44, 0x44),
    (0x6C, 0x6C, 0x6C), (0x9A, 0xD2, 0x84), (0x6C, 0x5E, 0xB5), (0x95, 0x95, 0x95),
]


def load_palette() -> list[tuple[int, int, int]]:
    if not PAL_PATH.exists():
        return PEPTO
    im = Image.open(PAL_PATH).convert("RGB")
    w, h = im.size
    px = im.load()
    # palette.png is either 16x1 or a strip of 16 swatches
    step = max(1, w // 16)
    pal = []
    for i in range(16):
        x = min(w - 1, i * step + step // 2)
        pal.append(px[x, h // 2])
    return pal


def nearest_idx(rgb: tuple[int, int, int], pal: list[tuple[int, int, int]]) -> int:
    r, g, b = rgb
    best = 0
    best_d = 10**9
    for i, (pr, pg, pb) in enumerate(pal):
        d = (r - pr) ** 2 + (g - pg) ** 2 + (b - pb) ** 2
        if d < best_d:
            best_d = d
            best = i
    return best


def main() -> None:
    pal = load_palette()
    im = Image.open(IMG_PATH).convert("RGB")
    if im.size != (320, 200):
        im = im.resize((320, 200), Image.Resampling.NEAREST)
    px = im.load()

    # Quantize to 160x200 multicolor pixels (taking even X samples)
    grid = [[nearest_idx(px[x * 2, y], pal) for x in range(160)] for y in range(200)]

    # Global background = most frequent color (tie-break to black 0 if common)
    flat = Counter(c for row in grid for c in row)
    bg = flat.most_common(1)[0][0]

    bmp = bytearray(8000)
    scr = bytearray(1000)
    col = bytearray(1000)

    for cy in range(25):
        for cx in range(40):
            cell_idx = cy * 40 + cx
            counts = Counter()
            for dy in range(8):
                for dx in range(4):
                    c = grid[cy * 8 + dy][cx * 4 + dx]
                    if c != bg:
                        counts[c] += 1
            top3 = [c for c, _ in counts.most_common(3)]
            while len(top3) < 3:
                top3.append(0)
            c01, c10, c11 = top3[0], top3[1], top3[2]
            scr[cell_idx] = (c01 << 4) | c10
            col[cell_idx] = c11
            choices = [(bg, 0), (c01, 1), (c10, 2), (c11, 3)]

            for dy in range(8):
                b = 0
                for dx in range(4):
                    target = grid[cy * 8 + dy][cx * 4 + dx]
                    if target == bg:
                        code = 0
                    elif target == c01:
                        code = 1
                    elif target == c10:
                        code = 2
                    elif target == c11:
                        code = 3
                    else:
                        tr, tg, tb = pal[target]
                        code = min(
                            choices,
                            key=lambda kv: (tr - pal[kv[0]][0]) ** 2
                            + (tg - pal[kv[0]][1]) ** 2
                            + (tb - pal[kv[0]][2]) ** 2,
                        )[1]
                    b |= code << ((3 - dx) * 2)
                bmp[cell_idx * 8 + dy] = b

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    splashc_data = bytes(scr) + bytes(col) + bytes([bg])
    (OUT_DIR / "splashc_data.bin").write_bytes(splashc_data)
    (OUT_DIR / "splash.prg").write_bytes(struct.pack("<H", 0x6000) + bytes(bmp))
    print(f"Wrote build/c64/splashc_data.bin ({len(splashc_data)} B, bg={bg}) and splash.prg ({len(bmp)+2} B)")


if __name__ == "__main__":
    main()
