#!/usr/bin/env python3
"""Double hi-res art for the Apple IIe menu (src/a2/a2menuhw.asm). Used by build_a2.py.

The screen is 560 dots by 192 lines; a byte holds 7 dots (bit 0 leftmost), auxiliary and main
bytes alternate, auxiliary first. Colour is the pattern of four dots: dot d of a field of
colour c is bit (d + 1) & 3 of c.

Writes into the given directory:
  menupat.bin     16 colours x 4 bytes: aux / main of an even text column, then of an odd one
  menufont.bin    ASCII 32..127, 8 lines x (aux, main) masks: the UI font without its leftmost
                  column, each pixel two dots (a 40-column cell is one aux and one main byte)
  menulogo.bin    LOGO_H lines x LOGO_CELLS cells x (aux, main): ui/hiresdoomlogo.png
  menuhint.bin    the bottom line: 8 lines x 40 cells x (aux, main), Doom font, white on black
  menucursor.bin  skull: [odd column][frame][3 x 3 cells][8 lines] x (aux, aux mask, main, mask)
"""
from __future__ import annotations

from pathlib import Path

from PIL import Image

import bbc_logo
import genuifont

ROOT = Path(__file__).resolve().parents[1]

# the sixteen colours as AppleWin roughly shows them
RGB = [(0, 0, 0), (221, 0, 51), (0, 0, 153), (221, 34, 221), (0, 119, 34), (85, 85, 85), (34, 34, 255),
       (102, 170, 255), (136, 85, 0), (255, 102, 0), (170, 170, 170), (255, 153, 136), (17, 221, 0),
       (255, 255, 0), (68, 255, 153), (255, 255, 255)]

LOGO_H = 56  # 7 text rows (menu.asm BAR_ROWS)
LOGO_W = 50  # colour pixels: the art's proportions, a colour pixel being 1.83 lines wide
LOGO_X = (140 - LOGO_W) // 2
LOGO_CELL = LOGO_X * 4 // 14
LOGO_CELLS = ((LOGO_X + LOGO_W) * 4 + 13) // 14 - LOGO_CELL

# m_skull_c64.png colours (C64 Pepto) -> double hi-res
SKULL = {(255, 255, 255): 15, (183, 198, 110): 13, (153, 102, 89): 9, (111, 78, 37): 1,
         (66, 56, 0): 0, (103, 55, 43): 1}
SKULL_W, SKULL_TOP = 10, 2  # colour pixels wide, lines down in its 3 x 3 cells


def pack(first_dot: int, colour_of) -> int:
    """One byte: 7 dots from first_dot, colour_of(dot) -> colour or None (dot off)."""
    out = 0
    for i in range(7):
        c = colour_of(first_dot + i)
        if c is not None:
            out |= ((c >> ((first_dot + i + 1) & 3)) & 1) << i
    return out


def patterns() -> bytes:
    return bytes(pack(cell * 14 + half * 7, lambda d, c=c: c)
                 for c in range(16) for cell in (0, 1) for half in (0, 1))


def ui_font() -> bytes:
    """ASCII 32..127, 8 rows each, from editor/font.json (the source of truth; fnt.prg can lag it)."""
    g = genuifont.load_glyphs()
    return bytes(r for code in range(32, 128) for r in g.get(code, [0] * 8))


def font() -> bytes:
    out = bytearray()
    for row in ui_font():
        mask = 0
        for p in range(7):
            if row >> (6 - p) & 1:
                mask |= 3 << (2 * p)
        out += bytes((mask & 0x7F, mask >> 7))
    return bytes(out)


BLUE_GAMMA = 0.55
BLUE_RAMP = ((0.0, (0, 0, 0)), (0.2, (0, 0, 153)), (0.45, (34, 34, 255)), (0.7, (102, 170, 255)),
             (1.0, (255, 255, 255)))


WARM_GAMMA = 1.05
WARM_RAMP = ((0.0, (0, 0, 0)), (0.22, (221, 0, 51)), (0.45, (255, 102, 0)), (0.7, (255, 255, 0)),
             (0.9, (255, 255, 170)), (1.0, (255, 255, 255)))


def ramped() -> Image.Image:
    """The art with its blue and warm parts lifted onto bright saturated ramps first, as
    tools/cpc_genmenu.py does for the Amstrad logo."""
    def along(stops, t):
        for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
            if t <= p1:
                f = (t - p0) / (p1 - p0)
                return tuple(int(u + (v - u) * f) for u, v in zip(c0, c1))
        return stops[-1][1]

    im = bbc_logo.load(LOGO_W, LOGO_H)
    for y in range(LOGO_H):
        for x in range(LOGO_W):
            r, g, b = im.getpixel((x, y))
            if r + g + b < 42:
                continue
            lum = (0.3 * r + 0.59 * g + 0.11 * b) / 255
            if b > r * 0.95 and b >= g * 0.9:
                im.putpixel((x, y), along(BLUE_RAMP, min(1.0, lum ** BLUE_GAMMA)))
            else:
                im.putpixel((x, y), along(WARM_RAMP, min(1.0, lum ** WARM_GAMMA)))
    return im


def logo_pixels() -> list[list[int]]:
    """All sixteen colours, Floyd-Steinberg, after the ramps."""
    im = ramped()
    pal = Image.new("P", (1, 1))
    pal.putpalette([v for c in RGB for v in c] + [0, 0, 0] * 240)
    q = im.quantize(palette=pal, dither=Image.FLOYDSTEINBERG)
    return [[0 if sum(im.getpixel((x, y))) < 42 else q.getpixel((x, y)) & 15 for x in range(LOGO_W)]
            for y in range(LOGO_H)]


def logo() -> bytes:
    pix = logo_pixels()
    out = bytearray()
    for y in range(LOGO_H):
        def colour(d, y=y):
            x = d // 4 - LOGO_X
            return pix[y][x] if 0 <= x < LOGO_W else 0

        for cell in range(LOGO_CELL, LOGO_CELL + LOGO_CELLS):
            out += bytes((pack(cell * 14, colour), pack(cell * 14 + 7, colour)))
    return bytes(out)


HINT = "dooma2e by steve mccrea 2026"


def hint() -> bytes:
    """The strapline in the Doom font (editor/font.json, lower case), proportional, a pixel two dots wide, centred."""
    glyphs = ui_font()
    cols: list[list[int]] = []  # per pixel column: 8 line bits
    for ch in HINT:
        if ch == " ":
            cols += [[0] * 8] * 4
            continue
        g = glyphs[(ord(ch) - 32) * 8:(ord(ch) - 31) * 8]
        c = [[g[y] >> (7 - x) & 1 for y in range(8)] for x in range(8)]
        while c and not any(c[0]):
            c.pop(0)
        while c and not any(c[-1]):
            c.pop()
        cols += c + [[0] * 8]
    cols = cols[:-1]
    left = (280 - len(cols)) // 2
    out = bytearray()
    for y in range(8):
        def colour(d, y=y):
            x = d // 2 - left
            return 15 if 0 <= x < len(cols) and cols[x][y] else 0

        for cell in range(40):
            out += bytes((pack(cell * 14, colour), pack(cell * 14 + 7, colour)))
    return bytes(out)


def cursor() -> bytes:
    frames = []
    for name in ("m_skull_c64.png", "m_skull2_c64.png"):
        im = Image.open(ROOT / "ui" / name).convert("RGBA")
        w, h = im.size
        grid = [[None] * SKULL_W for _ in range(24)]
        for y in range(h):
            for x in range(SKULL_W):
                # of the two source pixels, the brighter opaque one
                pair = [im.getpixel((x * w // SKULL_W + i, y)) for i in range(2)]
                pair = [p for p in pair if p[3] >= 16]
                if pair:
                    grid[y + SKULL_TOP][x] = SKULL[max(pair, key=lambda p: sum(p[:3]))[:3]]
        frames.append(grid)
    out = bytearray()
    for odd in (0, 1):
        left = odd * 14
        for grid in frames:
            for cr in range(3):
                for cc in range(3):
                    for line in range(8):
                        row = grid[cr * 8 + line]

                        def colour(d, row=row):
                            x = (d - left) // 4
                            return row[x] if 0 <= x < SKULL_W else None

                        for half in (0, 1):
                            first = left + cc * 14 + half * 7
                            mask = sum(1 << i for i in range(7) if colour(first + i) is not None)
                            out += bytes((pack(first, colour), mask))
    return bytes(out)


def write(out: Path) -> None:
    for name, data in (("menupat.bin", patterns()), ("menufont.bin", font()), ("menulogo.bin", logo()), ("menuhint.bin", hint()),
                       ("menucursor.bin", cursor())):
        (out / name).write_bytes(data)
    (out / "menuart.asm").write_text(
        f"; Generated by tools/a2_menu.py\nLOGO_H = {LOGO_H}\nLOGO_CELL = {LOGO_CELL}\n"
        f"LOGO_CELLS = {LOGO_CELLS}\nLOGO_SIZE = {LOGO_H * LOGO_CELLS * 2}\n", encoding="ascii")
