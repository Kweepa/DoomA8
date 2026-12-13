#!/usr/bin/env python3
"""Doom's episode 1 map for the CoCo 3's intermission: ref/wi/WIMAP0.png (tools/extract_wi.py) scaled to the
whole 160 x 192 screen, matched to the best 16 of the GIME's 64 colours and dithered.

Writes ui/intermission/cc3_map.png, which tools/cc3_genmenu.py reads: run this by hand when the art or the
method changes (20 s). Pens 0-3 stay black, white, yellow and red (text, arrow, splats); the other 12 are
picked for the map.

Usage: cc3_genwimap.py
"""
import os
import sys

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401
import cc3_gamedata as gd  # noqa: E402
import cc3_genmenu as mm  # noqa: E402

ROOT = os.path.dirname(HERE)
SRC = os.path.join(ROOT, "ref", "wi", "WIMAP0.png")
OUT = os.path.join(ROOT, "ui", "intermission", "cc3_map.png")
GIME = np.array([gd.gime_rgb(c) for c in range(64)], float)
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0 - 15 / 32.0


def linear(rgb):
    c = np.asarray(rgb, float) / 255
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def lab(lin):
    xyz = lin @ np.array([[.4124, .2126, .0193], [.3576, .7152, .1192], [.1805, .0722, .9505]]) / (.9505, 1, 1.089)
    f = np.where(xyz > .008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


LIN = linear(GIME)
GLAB = lab(LIN)
GRAIN = .05                             # how much a mix of two unlike colours is held against it


def scaled(h, bright, colour):
    """The map at 160 x h, a little sharper, brighter and more colourful."""
    im = Image.open(SRC).convert("RGB").resize((160, h), Image.LANCZOS)
    im = im.filter(ImageFilter.UnsharpMask(1, 70, 0))
    im = ImageEnhance.Color(im).enhance(colour)
    return 255 * np.clip(np.asarray(im, float) / 255, 0, 1) ** (1 / bright)


def weights(h):
    """The buildings are small: they count for more than the ground."""
    w = np.ones((h, 160))
    yy, xx = np.mgrid[0:h, 0:160]
    for x, y in mm.NODES + [(71, 24)]:
        w += 7 * (((xx - x / 2) / 15) ** 2 + ((yy - y * h / 200) / 16) ** 2 < 1)
    return w


def mixes(pens):
    """-> (a, b, quarters of b, cost, Lab of the mix) for every pen alone and every pair."""
    n = len(pens)
    a, b = np.triu_indices(n, 1)
    a, b = np.concatenate([np.arange(n), a, a, a]), np.concatenate([np.arange(n), b, b, b])
    m = len(a) - n
    q = np.concatenate([np.zeros(n, int), np.repeat([1, 2, 3], m // 3)])
    p = np.array(pens)
    f = q[:, None] / 4
    grain = GRAIN * ((GLAB[p[a]] - GLAB[p[b]]) ** 2 * (1, .4, .4)).sum(-1) * (q > 0)
    return a, b, q, grain, lab(LIN[p[a]] * (1 - f) + LIN[p[b]] * f)


def dither(img, pens):
    """Each pixel takes the mix nearest its colour, laid out by a 4 x 4 pattern."""
    h, w = img.shape[:2]
    a, b, q, grain, mix = mixes(pens)
    px = lab(linear(img)).reshape(-1, 3)
    best = np.concatenate([(((r[:, None] - mix) ** 2).sum(-1) + grain).argmin(1) for r in np.array_split(px, 40)])
    t = np.tile(np.argsort(np.argsort(BAYER.ravel())).reshape(4, 4) // 4, (h // 4 + 1, w // 4 + 1))[:h, :w].ravel()
    return np.where(t < q[best], b[best], a[best]).reshape(h, w)


def choose(img, fixed):
    """The free pens: greedy, then swaps, on a histogram of the picture."""
    px, w = img.reshape(-1, 3), weights(len(img)).ravel()
    key = (px // 10).astype(int) @ (676, 26, 1)
    u, inv = np.unique(key, return_inverse=True)
    cnt = np.bincount(inv, w)
    col = np.stack([np.bincount(inv, w * px[:, k]) / cnt for k in range(3)], -1)
    col, cnt = lab(linear(col)), cnt / cnt.sum()

    def err(pens):
        _, _, _, grain, mix = mixes(pens)
        return float((((col[:, None] - mix) ** 2).sum(-1) + grain).min(1) @ cnt)
    pens = list(fixed)
    while len(pens) < 16:
        pens.append(min((c for c in range(64) if c not in pens), key=lambda c: err(pens + [c])))
    best, was = err(pens), None
    while best != was:
        was = best
        for i in range(len(fixed), 16):
            for c in range(64):
                if c not in pens:
                    e = err(pens[:i] + [c] + pens[i + 1:])
                    if e < best:
                        best, pens[i] = e, c
    return pens, best


def main():
    img = scaled(192, 1.2, 1.5)
    pens, e = choose(img, [mm.IM_FIXED[i] for i in range(4)])
    rows = dither(img, pens).astype(np.uint8)
    im = Image.frombytes("P", (160, 192), rows.tobytes())
    im.putpalette([v for c in pens for v in gd.gime_rgb(c)])
    im.save(OUT)
    print("cc3_genwimap: wrote %s, GIME colours %s, error %.1f" % (os.path.relpath(OUT, ROOT), pens, e))


if __name__ == "__main__":
    main()
