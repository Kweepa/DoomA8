#!/usr/bin/env python3
"""Convert ui/hiresdoomlogo.png to BBC MODE 2 pixels (8 colours, error-diffusion dither).

    bbc_logo.py [out_preview.png]      write an enlarged preview of the result

Used by build_bbc.py (logo_pixels). The logo is cropped to its non-background bounding box and
resampled to W x H MODE 2 pixels (H = 8 * rows scanlines); MODE 2 pixels are twice as wide as
tall, so W / H = (image width / image height) / 2 keeps the proportions.
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "ui" / "hiresdoomlogo.png"

# Physical BBC colours by logical number (0 black .. 7 white).
BBC_RGB = [(0, 0, 0), (255, 0, 0), (0, 255, 0), (255, 255, 0), (0, 0, 255), (255, 0, 255), (0, 255, 255), (255, 255, 255)]


def is_background(p: tuple[int, int, int]) -> bool:
    return min(p) >= 235


def load(width: int, height: int, gain: float = 1.0) -> Image.Image:
    im = Image.open(SRC).convert("RGB")
    px = im.load()
    w, h = im.size
    # background (white) -> black, and find the bounding box of the logo
    x0, y0, x1, y1 = w, h, 0, 0
    for y in range(h):
        for x in range(w):
            if is_background(px[x, y]):
                px[x, y] = (0, 0, 0)
            else:
                x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
    im = im.crop((x0, y0, x1 + 1, y1 + 1))
    im = im.resize((width, height), Image.LANCZOS)
    from PIL import ImageFilter, ImageEnhance
    im = im.filter(ImageFilter.UnsharpMask(radius=1, percent=120, threshold=2))
    im = ImageEnhance.Contrast(im).enhance(1.25)
    if gain != 1.0:
        im = im.point(lambda v: min(255, int(v * gain)))
    return im


BAYER4 = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
# (position, BBC colour) stops along the luminance ramp; adjacent stops are mixed with ordered dither.
WARM = [(0.00, 0), (0.30, 1), (0.62, 3), (1.00, 7)]  # black, red, yellow, white
COOL = [(0.00, 0), (0.20, 4), (0.60, 6), (1.00, 7)]  # black, blue, cyan, white (blue early: little black)
COOL_GAMMA = 0.75  # lifts the dark blue-greys of the circuit texture towards blue / cyan


def ramp(stops: list[tuple[float, int]], t: float, thr: float) -> int:
    t = max(0.0, min(1.0, t))
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        if t <= p1:
            f = (t - p0) / (p1 - p0)
            return c1 if f > thr else c0
    return stops[-1][1]


def dither(im: Image.Image) -> list[list[int]]:
    """Ordered dither along a warm or cool colour ramp chosen per pixel; deep shadow stays black."""
    w, h = im.size
    out = [[0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            r, g, b = im.getpixel((x, y))
            lum = 0.3 * r + 0.59 * g + 0.11 * b
            if lum < 14:
                continue
            thr = (BAYER4[y % 4][x % 4] + 0.5) / 16
            stops = COOL if b > r * 0.95 and b >= g * 0.9 else WARM
            t = lum / 255
            if stops is COOL:
                t = t ** COOL_GAMMA
            out[y][x] = ramp(stops, t, thr)
    return out


def logo_pixels(width: int = 64, height: int = 80, gain: float = 1.0) -> list[list[int]]:
    return dither(load(width, height, gain))


def preview(pix: list[list[int]], path: str, scale: int = 8) -> None:
    h, w = len(pix), len(pix[0])
    im = Image.new("RGB", (w, h))
    for y in range(h):
        for x in range(w):
            im.putpixel((x, y), BBC_RGB[pix[y][x]])
    # MODE 2 pixels are twice as wide as tall
    im.resize((w * scale * 2, h * scale), Image.NEAREST).save(path)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "logo_preview.png"
    preview(logo_pixels(), out)
    print("wrote", out)
