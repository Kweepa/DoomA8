#!/usr/bin/env python3
"""Doom's episode 1 map for the C64 intermission: ref/wi/WIMAP0.png (tools/extract_wi.py) as multicolour
characters, 160 x 168, three colours shared by the whole map and one of colours 0-7 per cell.

Writes to ui/intermission/, all in C64 colours and all editable by hand:
  c64_map.png        160 x 168, one pixel per multicolour pixel
  c64_map_nodes.txt  level nodes
  c64_splat.png      12 x 21 multicolour sprite (transparent = index 16)
tools/c64_geninter.py reads them. Run this by hand when the art or the method changes (a minute); it
overwrites hand edits.

Usage: c64_genwimap.py
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from c64_geninter import H, MAX_TILES, SHARED, SPLIT_ROW, W  # noqa: E402
from c64_gensplash import load_palette  # noqa: E402

UI = ROOT / "ui" / "intermission"
PAL = np.array(load_palette(), float)
ROWS, COLS = H // 8, W // 4

# WIMAP0 pixels
Y0, Y1 = 4, 194                 # lines kept, squashed to H
NODES = [(185, 164), (148, 143), (69, 122), (209, 102), (116, 89), (166, 55), (71, 56), (135, 29)]
# cx, cy, rx, ry, the colour RAM colours its cells may use, brightness
BASES = [
    (73, 25, 18, 20, (0, 2, 7), 1), (74, 55, 13, 11, (0, 5, 7), 1), (135, 28, 9, 12, (2, 7), 1.25),
    (174, 52, 31, 16, (0, 7), 1), (116, 94, 33, 18, (0, 6, 7), 1), (69, 124, 23, 17, (0, 5, 7), .88),
    (229, 101, 32, 23, (0, 2, 7), 1.05), (142, 145, 40, 12, (0, 5, 7), .88), (179, 171, 40, 19, (0, 7), 1)]
GROUND_USE = (0,)
GROUND_LOOK = (.92, 1.3, 1.1)   # brightness, contrast, colour
BASE_LOOK = (1.15, 1.5, 1.7)
BASE_WEIGHT = 5.
PEN = 9000.                     # cost of the cell's own colour on a ground pixel (black is free)

# RGB -> luma and two chromas, chroma counting a little less
YCC = np.array([[.299, .587, .114], [-.169, -.331, .5], [.5, -.419, -.081]]).T * (1, .8, .8)
PY = PAL @ YCC


def fy(y):
    return (y - Y0) * H / (Y1 - Y0)


def cells(a):
    return a.reshape(ROWS, 8, COLS, 4, -1).transpose(0, 2, 1, 3, 4).reshape(ROWS * COLS, 32, -1)


def base_dist(xx, yy):
    """Distance from each base in units of its radii; xx, yy in WIMAP0 x and map lines."""
    return np.array([np.hypot((xx - b[0]) / b[2], (yy - fy(b[1])) / (b[3] * H / (Y1 - Y0))) for b in BASES])


def source():
    """-> the picture to match, and how far each pixel is a base and not ground (0..1)."""
    im = Image.open(ROOT / "ref/wi/WIMAP0.png").convert("RGB").resize((W, H), Image.LANCZOS, box=(0, Y0, 320, Y1))
    yy, xx = np.mgrid[0:H, 0:W]
    dist = base_dist(xx * 2 + 1, yy + .5)
    near = np.clip((1.15 - dist.min(0)) / .15, 0, 1)
    # inside a base's ellipse, what is off the ground's hue is the base
    a = np.asarray(im, float)
    y = a @ (.299, .587, .114) + 8
    u, v = (a[..., 2] - a[..., 0]) / y, (a[..., 1] - (a[..., 0] + a[..., 2]) / 2) / y
    g = near == 0
    off = np.hypot((u - np.median(u[g])) / u[g].std(), (v - np.median(v[g])) / v[g].std())
    key = near * np.clip((off - 1.6) / 1.6, 0, 1)

    im = im.filter(ImageFilter.UnsharpMask(1, 60, 0))
    mean = np.asarray(im, float).mean()

    def look(bright, contrast, colour):
        p = np.asarray(ImageEnhance.Color(im).enhance(colour), float)
        return np.clip((p - mean) * contrast + mean * bright, 0, 255)
    lift = np.array([b[5] for b in BASES])[dist.argmin(0)][..., None]
    k = key[..., None]
    return look(*GROUND_LOOK) * (1 - k) + np.clip(look(*BASE_LOOK) * lift, 0, 255) * k, key


def qform(raw=.22):
    """x'Qx = pixel error + error after a blur, over one cell's 32 pixels."""
    yy, xx = (v.ravel() for v in np.mgrid[0:8, 0:4])
    b = np.exp(-(yy[:, None] - yy) ** 2 / (2 * 1.1 ** 2) - (xx[:, None] - xx) ** 2 / (2 * .75 ** 2))
    b /= b.sum(1, keepdims=True)
    return raw * np.eye(32) + b.T @ b


Q = qform()
ROOT_Q = np.linalg.cholesky(Q).T


def pals(c):
    return PY[list(SHARED) + [c]]


def solve(t, pal, pen, passes=6):
    """t (n, m, 32, 3), pal (n, m, 4, 3), pen (n, m, 32) -> n patterns (n, 32), each the best for its m
    cells together, and their errors. Pixel by pixel descent on x'Qx."""
    n, m = t.shape[:2]
    pen = pen.sum(1)
    d = ((t[:, :, :, None] - pal[:, :, None]) ** 2).sum(-1).sum(1)
    d[..., 3] += pen
    p = d.argmin(-1)

    def colours(ix):                                    # (n, k) -> (n, m, k, 3)
        return np.take_along_axis(pal, np.broadcast_to(ix[:, None, :, None], (n, m, ix.shape[1], 3)), 2)
    x = colours(p)
    r = x - t
    order = np.random.RandomState(1).permutation(32)
    for _ in range(passes):
        changed = 0
        for j in order:
            g = np.einsum("k,nmkc->nmc", Q[j], r)
            dx = pal - x[:, :, j, None]
            e = (2 * (dx * g[:, :, None]).sum(-1) + Q[j, j] * (dx ** 2).sum(-1)).sum(1)
            e[:, 3] += pen[:, j]
            b = e.argmin(-1)
            changed += int((b != p[:, j]).sum())
            p[:, j] = b
            nx = colours(b[:, None])[:, :, 0]
            r[:, :, j] += nx - x[:, :, j]
            x[:, :, j] = nx
        if not changed:
            break
    return p, np.einsum("nmkc,kl,nmlc->n", r, Q, r) + (pen * (p == 3)).sum(1)


COLOURS = [c for c in range(8) if c not in SHARED]


def band(t, ground, allow, weight, limit):
    """One charset's cells -> (patterns, pattern of each cell, colour of each cell)."""
    n = len(t)
    tf = (ROOT_Q @ t).reshape(n, -1)
    pen = {c: PEN * ground * (c != 0) for c in COLOURS}
    ban = 1e12 * ~allow[:, COLOURS].T

    # the best pattern for every cell alone
    got = [solve(t[:, None], np.broadcast_to(pals(c), (n, 1, 4, 3)), pen[c][:, None]) for c in COLOURS]
    k = (np.array([e for _, e in got]) + ban).argmin(0)
    p = np.unique(np.array([q for q, _ in got])[k, np.arange(n)], axis=0)

    def cost(p):
        out = []
        for c in COLOURS:
            f = (ROOT_Q @ pals(c)[p]).reshape(len(p), -1)
            out.append((tf ** 2).sum(1)[:, None] - 2 * tf @ f.T + (f ** 2).sum(1) + pen[c] @ (p == 3).T)
        return np.array(out) + ban[:, :, None]

    def assign(p):
        e = cost(p)
        k = e.min(0).argmin(1)
        return k, e.argmin(0)[np.arange(n), k]

    # drop the patterns that others replace most cheaply, then refit the rest to the cells they got
    err = cost(p).min(0) * weight[:, None]
    alive = list(range(len(p)))
    while len(alive) > limit:
        s = err[:, alive]
        two = np.argpartition(s, 1, axis=1)[:, :2]
        v = np.take_along_axis(s, two, 1)
        first = two[np.arange(n), v.argmin(1)]
        loss = np.bincount(first, v.max(1) - v.min(1), len(alive))
        for i in sorted(np.argsort(loss)[:max(1, (len(alive) - limit) // 12)], reverse=True):
            alive.pop(i)
    p = p[alive]
    for _ in range(8):
        k, c = assign(p)
        for j in range(len(p)):
            m = np.where(k == j)[0]
            if len(m):
                s = np.sqrt(weight[m])
                pal = np.array([pals(COLOURS[c[i]]) * q for i, q in zip(m, s)])
                pn = np.array([weight[i] * pen[COLOURS[c[i]]][i] for i in m])
                p[j] = solve((t[m] * s[:, None, None])[None], pal[None], pn[None])[0][0]
    k, c = assign(p)
    return p, k, np.array(COLOURS)[c]


def build():
    img, key = source()
    t = cells(img @ YCC)
    ground = cells(key[..., None])[..., 0] <= .3
    is_base = (~ground).sum(1) >= 2
    yy, xx = np.mgrid[0:ROWS, 0:COLS] * 8 + 4
    owner = base_dist(xx, yy).argmin(0).ravel()
    allow = np.array([[c in (BASES[o][4] if b else GROUND_USE) for c in range(8)] for o, b in zip(owner, is_base)])
    weight = np.where(is_base, BASE_WEIGHT, 1.)
    out = []
    for a, b in ((0, SPLIT_ROW), (SPLIT_ROW, ROWS)):
        s = slice(a * COLS, b * COLS)
        p, k, c = band(t[s], ground[s], allow[s], weight[s], MAX_TILES)
        pen = np.concatenate([np.tile(SHARED, (len(k), 1)), c[:, None]], 1)
        out.append(np.take_along_axis(pen, p[k], 1))
    return np.concatenate(out).reshape(ROWS, COLS, 8, 4).transpose(0, 2, 1, 3).reshape(H, W)


def splat():
    """WISPLAT as a multicolour sprite: black rim, red body, light red core."""
    a = np.asarray(Image.open(UI / "WISPLAT_160.png").convert("RGBA")).astype(int)
    ink = (a[..., 3] >= 128) & (a[..., :3].max(-1) > 32)
    b = np.zeros((21, 12), bool)
    b[2:18, 2:10] = ink[:, ::2] | ink[:, 1::2]

    def grow(m):
        p = np.pad(m, 1)
        return p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
    o = np.full(b.shape, 16)
    o[grow(b)] = 0
    o[b] = 2
    o[b & ~grow(grow(~b))] = 10
    return o


def save(ix, path, clear=False):
    im = Image.frombytes("P", (ix.shape[1], ix.shape[0]), ix.astype(np.uint8).tobytes())
    im.putpalette([int(v) for c in PAL for v in c] + ([255, 0, 255] if clear else []))
    im.save(path, **({"transparency": 16} if clear else {}))
    print("Wrote", path.relative_to(ROOT))


def main():
    save(build(), UI / "c64_map.png")
    save(splat(), UI / "c64_splat.png", clear=True)
    (UI / "c64_map_nodes.txt").write_text(
        "# Level nodes, E1M1..E1M8, one \"x y\" per line: hires pixels on the C64 map (320x168, twice as wide\n"
        "# as c64_map.png). The splat is centred on the node; the \"you are here\" arrow's tip is on it.\n"
        + "".join(f"{x} {round(fy(y))}\n" for x, y in NODES), encoding="utf-8")


if __name__ == "__main__":
    main()
