#!/usr/bin/env python3
"""Apple IIe level-end map card data: ui/intermission/a2e_map.png (280x160 dots) as 140 x 160 fat pixels.

A fat pixel is two hi-res dots (white: both, orange: the odd dot, bit 7 set). The BBC's green art is white,
its red is orange; the caption takes the top 32 lines, the map lines 32-191. Writes into the given directory:
  a2map_a.bin  auxiliary $0200: the first rows of the map stream, then $FF
  a2map_b.bin  auxiliary $1540: the rest of the stream, then the tables
  a2map.asm    constants for src/a2/a2auxmap.asm
  a2map.png    preview

Stream: per map row, a segment count, then per segment (skip, count, count screen bytes), a screen byte
being 7 dots with bit 7 set. Sprite records (splat, "you are here" arrow): col, line, rows, bytes a row,
then the bytes (OR-ed into a row). The "you are here" text is one record for every level, on a byte boundary;
each arrow record has the text's column and line in the two bytes before it.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "ui" / "intermission"
W, H, Y0 = 140, 160, 32
SRC_W, SRC_H = 280, 160
SX, SY = W / SRC_W, H / SRC_H                 # the map's scale
SPRITE_SY = SY / 0.64                         # the GBC sprites are drawn for a 0.64 vertical scale
A_BASE, A_MAX = 0x0200, 0x0600                # auxiliary RAM free for the stream's first part
B_BASE, B_END = 0x1540, 0x2000
WHITE, ORANGE = 1, 2
HERE_W, HERE_H = 24, 32                       # "you are here" at twice the PNG's height, so glyph rows stay even


def colour(p):
    r, g, b = p
    return ORANGE if r > 127 else WHITE if g > 127 else 0


def map_pixels():
    im = Image.open(UI / "a2e_map.png").convert("RGB")
    assert im.size == (SRC_W, SRC_H), im.size
    fat = [[0] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            x0, y0 = int(x / SX), int(y / SY)
            x1, y1 = max(x0 + 1, int((x + 1) / SX)), max(y0 + 1, int((y + 1) / SY))
            c = [colour(im.getpixel((sx, sy))) for sx in range(x0, x1) for sy in range(y0, y1)]
            g, r = c.count(WHITE), c.count(ORANGE)
            fat[y][x] = WHITE if g and g >= r else ORANGE if r else 0
    return fat


def dots(fat_row):
    """Fat pixels -> 280 dots (bit 0 of a byte is its leftmost)."""
    d = [0] * 280
    for x, v in enumerate(fat_row):
        if v == WHITE:
            d[2 * x] = d[2 * x + 1] = 1
        elif v == ORANGE:
            d[2 * x + 1] = 1
    return d


def screen_bytes(d, palette=True):
    return [(0x80 if palette else 0) | sum(d[b * 7 + i] << i for i in range(7)) for b in range(40)]


def stream(fat):
    rows = []
    for y in range(H):
        row = screen_bytes(dots(fat[y]))
        segs, i = [], 0
        while i < 40:
            if row[i] == 0x80:
                i += 1
                continue
            j = i
            while j < 40 and row[j] != 0x80:
                j += 1
            if segs and i - segs[-1][1] <= 2:
                segs[-1] = (segs[-1][0], j)
            else:
                segs.append((i, j))
            i = j
        out = [len(segs)]
        pos = 0
        for a, b in segs:
            out += [a - pos, b - a] + row[a:b]
            pos = b
        rows.append(out)
    return rows


def sprite(name, fx, fy, w_to=None, h_to=None, white=False, flip=False):
    """Record bytes for the PNG, its top-left corner at fat pixel (fx, fy)."""
    im = Image.open(UI / f"{name}.png").convert("RGBA")
    sw, sh = im.size
    dw, dh = w_to or round(sw * SX / 0.5), h_to or round(sh * SPRITE_SY)
    grid = {}
    for y in range(dh):
        for x in range(dw):
            sx, sy = min(sw - 1, int(x * sw / dw)), min(sh - 1, int(y * sh / dh))
            if flip:
                sx = sw - 1 - sx
            if im.getpixel((sx, sy))[3] > 0:
                grid[(fx + x, fy + y)] = 1
    ys = [y for _, y in grid]
    y0, rows = min(ys), max(ys) - min(ys) + 1
    xs = [2 * x + (0 if white else 1) for x, _ in grid]
    b0, b1 = min(xs) // 7, (max(xs) + (1 if white else 0)) // 7
    data = bytearray()
    for y in range(y0, y0 + rows):
        d = [0] * (40 * 7)
        for (x, yy) in grid:
            if yy == y:
                d[2 * x + 1] = 1
                if white:
                    d[2 * x] = 1
        data += bytes(((0 if white else 0x80) | sum(d[b * 7 + i] << i for i in range(7))) for b in range(b0, b1 + 1))
    return bytes((b0, y0, rows, b1 - b0 + 1)) + bytes(data)


def place_here(fat, fx, fy):
    """Where "you are here" covers the least map art near the node at (fx, fy): text column, line and whether
    the arrow is on the node's left. Columns are multiples of 7 fat pixels, byte boundaries. Beside the arrow
    is preferred, then above or below it."""
    im = Image.open(UI / "WIURHT_160.png").convert("RGBA")
    ink = [(x, y) for y in range(HERE_H) for x in range(HERE_W)
           if im.getpixel((int(x * im.width / HERE_W), int(y * im.height / HERE_H)))[3] > 0]
    halo = {(x + i, y + j) for x, y in ink for i in (-1, 0, 1) for j in (-2, -1, 0, 1, 2)}
    best = None
    for left in (0, 1):
        x0, x1 = (fx - 7, fx) if left else (fx + 1, fx + 8)    # the arrow's columns
        for tx in range(0, W - HERE_W + 1, 7):
            gap = x0 - (tx + HERE_W) if left else tx - x1
            for ty in range(Y0, 192 - 22 + 1):
                dy = ty - (fy - 16)                            # 0: the ink (22 lines) centred on the arrow
                beside = 0 <= gap <= 7 and abs(dy) <= 8
                stacked = (tx <= x1 and tx + HERE_W >= x0 and (ty + 22 <= fy - 9 and ty >= fy - 36
                                                               or fy <= ty <= fy + 5))
                if not (beside or stacked):
                    continue
                cover = 0
                for x, y in halo:
                    mx, my = tx + x, ty + y - Y0
                    if 0 <= mx < W and 0 <= my < H and fat[my][mx]:
                        cover += 4 if fat[my][mx] == WHITE else 1
                score = cover + (max(gap, 0) + abs(dy) / 2 if beside else 20) + left
                if best is None or score < best[0]:
                    best = score, tx, ty, left
    return best[1:]


def read_nodes():
    nodes = []
    for line in (UI / "a2e_map_nodes.txt").read_text().splitlines():
        f = line.split("#")[0].split()
        if f:
            nodes.append((int(f[0]), int(f[1])))
    assert len(nodes) == 8
    return nodes


def level_names():
    return [json.loads((ROOT / "editor" / "maps" / f"e1m{i}.json").read_text(encoding="utf-8"))["name"]
            for i in range(1, 9)]


def write(out: Path) -> None:
    fat = map_pixels()
    rows = stream(fat)
    a, cut = bytearray(), 0
    while cut < len(rows) and len(a) + len(rows[cut]) + 1 <= A_MAX:
        a += bytes(rows[cut])
        cut += 1
    a += b"\xff"
    b = bytearray(b"".join(bytes(r) for r in rows[cut:]))

    sprites = []
    for nx, ny in read_nodes():
        fx, fy = round(nx * SX), round(ny * SY) + Y0
        splat = sprite("WISPLAT_160", fx - 7, fy - 9, 14, 18)
        tx, ty, left = place_here(fat, fx, fy)
        if left:
            arrow = sprite("WIURH1_160", fx - 7, fy - 9, 7, 9, white=True)
        else:
            arrow = sprite("WIURH0_160", fx + 1, fy - 9, 7, 9, white=True)
        sprites.append((splat, bytes((2 * tx // 7, ty)) + arrow))
    names = [n.encode("ascii") + b"\0" for n in level_names()]

    base = B_BASE + len(b)
    lab = {}
    blobs = bytearray()

    def put(key, data):
        lab[key] = base + len(blobs)
        blobs.extend(data)

    for i, n in enumerate(names):
        put(f"name{i}", n)
    for i, (s, ar) in enumerate(sprites):
        put(f"splat{i}", s)
        put(f"arrow{i}", ar)
    put("MAP_HERE", sprite("WIURHT_160", 0, 0, HERE_W, HERE_H, white=True))  # column, line patched at run time
    if base + len(blobs) < 0x1FC8:  # build_a2 would take an operand inside the main low segment for main data
        put("pad", bytes(0x1FC8 - base - len(blobs)))
    for tab, pre in (("MAP_NAME", "name"), ("MAP_SPLAT", "splat"), ("MAP_ARROW", "arrow")):
        put(tab + "_LO", bytes(lab[f"{pre}{i}"] & 255 for i in range(8)))
        put(tab + "_HI", bytes(lab[f"{pre}{i}"] >> 8 for i in range(8)))
    b += blobs
    if len(a) - 1 + A_BASE > A_BASE + A_MAX or B_BASE + len(b) > B_END:
        sys.exit(f"a2_genmap: map data does not fit: A {len(a)}, B {len(b)} of {B_END - B_BASE}")
    (out / "a2map_a.bin").write_bytes(bytes(a))
    (out / "a2map_b.bin").write_bytes(bytes(b))
    asm = ["; Generated by tools/a2_genmap.py", f"MAP_A = ${A_BASE:04x}", f"MAP_B = ${B_BASE:04x}",
           f"MAP_Y0 = {Y0}", f"MAP_LINES = {H}"]
    asm += [f"{k} = ${v:04x}" for k, v in lab.items() if k.isupper() or k.startswith("MAP")]
    (out / "a2map.asm").write_text("\n".join(asm) + "\n", encoding="ascii")

    pv = Image.new("RGB", (W, 192))
    for y in range(H):
        for x in range(W):
            pv.putpixel((x, Y0 + y), [(0, 0, 0), (255, 255, 255), (255, 102, 0)][fat[y][x]])
    pv.resize((W * 4, 192 * 2), Image.NEAREST).save(out / "a2map.png")
    print(f"a2_genmap: stream {len(a) - 1 + len(b) - len(blobs)} B in {cut} + {len(rows) - cut} rows; "
          f"A {len(a)} of {A_MAX}, B {len(b)} of {B_END - B_BASE}")


if __name__ == "__main__":
    write(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "a2" / "game")
