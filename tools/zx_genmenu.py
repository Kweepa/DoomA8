#!/usr/bin/env python3
"""Data for the ZX menu and intermission overlays (zx/game/menu.asm, inter.asm).

Writes <outdir>/menufont.inc (the CPC's: the 8 x 8 Doom font), menuov.inc (logo, menus, text
pages) and interov.inc (map, splat / arrows / "you are here", node positions, level stats), plus preview
PNGs. Menu tree, text and level data as tools/cpc_genmenu.py; this file only changes the pixel format.

Spectrum art is 1bpp with an ink / paper pair per 8 x 8 cell:
  logo: tools/bbc_logo.py's resample of ui/hiresdoomlogo.png, each cell's best pair of the 15 colours
        mixed by ordered dither (MENU_LOGO_* rows 0-9, centred)
  menus: items numbered "1. " (Spectrum style: the digit keys pick them), no skull
  map:  256 x 160 at y 32, under the two-line caption (rows 0-3) to the bottom of the screen:
        ui/intermission/zx_map.png (256 x 160; another size is scaled to it, with a warning) if there,
        else cpc_map.png (320 x 168, three colours) scaled to 256 x 160. Nodes: zx_map_nodes.txt
        (256 x 160 coordinates) if there, else cpc_map_nodes.txt scaled the same way;
        black paper, ink the commonest line colour of the cell (nearest of the 7, none bright: bright
        and normal side by side look patchy on line art). The splat is ORed in, red; arrow and text
        are drawn whole, white.
Text pages: zx/game/text/<name>.txt, 32 columns (cpc_genmenu.py's rules).

Usage: zx_genmenu.py <outdir>
"""
import datetime
import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401  (the pinned GBC tools)
import bbc_logo  # noqa: E402
import cpc_gamedata  # noqa: E402
import cpc_genmenu  # noqa: E402
import gbc_genintermission as gint  # noqa: E402
import gbc_genmenu as gmenu  # noqa: E402
import gbc_hudfont  # noqa: E402
from zx_gamedata import ZX_RGB  # noqa: E402

ROOT = os.path.dirname(HERE)
ZXTEXT = os.path.join(ROOT, "zx", "game", "text")
VERSION = "1.61"
LOGO_W, LOGO_H = 144, 80                # 18 columns x rows 0-9
NUM_FMT = "%d. "                         # menu item prefix
# The CPC's menu tree without Quit (Steve): the main menu is 1-5, all on digit keys.
# Options also chooses the joystick (menu.asm MenuJoyName writes its name over "Sinclair 1", which is the
# longest, so the menu is centred for it).
MENUS = [(t, [i for i in items if i != "Quit"]) for t, items in cpc_genmenu.MENUS]
assert len(MENUS[0][1]) == 5
JOY_ITEM_TEXT = "Joystick "
assert MENUS[gmenu.VOL_MENU] == ("Options", ["Volume 15", "Back"])
MENUS[gmenu.VOL_MENU] = ("Options", ["Volume 15", JOY_ITEM_TEXT + "Sinclair 1", "Back"])
COLS, ROWS = 32, 24
MENU_ROW0 = 11
PAGE_ROW0, PAGE_ROWS = 11, 12
MAP_W, MAP_H, MAP_Y = 256, 160, 32      # the map: 192 - 32 lines under the caption (editor ZX preview)
CPC_MAP_W, CPC_MAP_H = 320, 168         # cpc_map.png, cpc_map_nodes.txt: scaled to MAP_W x MAP_H
MAPUI = cpc_genmenu.MAPUI
ATTR_MENU = 0x46                        # cells below the logo: bright yellow on black
INK_RED, INK_WHITE = 0x02, 0x07       # splat: red ink; arrow, text: white (none bright, black paper)


def db(vals):
    return cpc_gamedata.lines(list(vals))


def dist(a, b):
    return 3 * (a[0] - b[0]) ** 2 + 4 * (a[1] - b[1]) ** 2 + 2 * (a[2] - b[2]) ** 2


def attr(ink, paper, bright):
    return (bright << 6) | (paper << 3) | ink


def rgb_of(c, bright):
    return ZX_RGB[c | (8 if bright else 0)]


PIXEL_WEIGHT = 0.25     # cell_pair: per-pixel error against the 2 x 2 averages (a dithered orange beats flat
                        # yellow or red)


def cell_pair(px):
    """64 RGB pixels of a cell -> (attribute, 8 bytes) with the least error, ordered dither between the
    two colours (projection of each pixel onto the segment ink - paper). The error is mostly that of 2 x 2
    averages, so a dither that averages to the source wins over a flat colour."""
    best = None
    for bright in (0, 1):
        for paper in LOGO_COLOURS:
            for ink in (i for i in LOGO_COLOURS if i >= paper):
                p, q = rgb_of(paper, bright), rgb_of(ink, bright)
                d = [q[k] - p[k] for k in range(3)]
                dd = sum(v * v for v in d) or 1
                err, bits = 0, []
                for i, c in enumerate(px):
                    t = sum((c[k] - p[k]) * d[k] for k in range(3)) / dd
                    thr = (bbc_logo.BAYER4[(i >> 3) & 3][i & 3] + 0.5) / 16
                    on = t > thr
                    bits.append(on)
                    err += PIXEL_WEIGHT * dist(c, q if on else p)
                for by in range(0, 8, 2):     # what the eye sees: 2 x 2 averages
                    for bx in range(0, 8, 2):
                        idx = [(by + j) * 8 + bx + i for j in (0, 1) for i in (0, 1)]
                        src = [sum(px[n][k] for n in idx) / 4 for k in range(3)]
                        out = [sum((q if bits[n] else p)[k] for n in idx) / 4 for k in range(3)]
                        err += 4 * dist(src, out)
                if best is None or err < best[0]:
                    best = (err, ink, paper, bright, bits)
    _, ink, paper, bright, bits = best
    if ink == paper or not any(bits):
        ink = paper
    return attr(ink, paper, bright), [sum(1 << (7 - x) for x in range(8) if bits[y * 8 + x]) for y in range(8)]


# The logo's steel-blue tops, remapped as tools/cpc_genmenu.py does (its COOL ramp): a blue-leaning pixel
# takes its brightness ** COOL_GAMMA onto a dark blue -> light blue (cyan) -> white ramp of Spectrum
# colours, so the cells pick blue and cyan rather than greys dithered from white and yellow.
COOL_RAMP = ((0.00, ZX_RGB[0]), (0.22, ZX_RGB[1]), (0.54, ZX_RGB[5]), (0.92, ZX_RGB[15]), (1.00, ZX_RGB[15]))
LOGO_COLOURS = (0, 1, 2, 5, 6, 7)       # black, blue, red, cyan, yellow, white: no magenta / green cells


def cool_remap(c):
    r, g, b = c
    if not (b > r * 0.95 and b >= g * 0.9):       # cpc_genmenu's test
        return c
    lum = (0.3 * r + 0.59 * g + 0.11 * b) / 255
    t = min(1.0, lum ** cpc_genmenu.COOL_GAMMA)
    for (p0, c0), (p1, c1) in zip(COOL_RAMP, COOL_RAMP[1:]):
        if t <= p1:
            f = (t - p0) / (p1 - p0)
            return tuple(int(round(c0[k] + (c1[k] - c0[k]) * f)) for k in range(3))
    return COOL_RAMP[-1][1]


def logo():
    im = bbc_logo.load(LOGO_W, LOGO_H)
    im = im.convert("RGB")
    im.putdata([cool_remap(im.getpixel((x, y))) for y in range(im.height) for x in range(im.width)])
    cw, ch = LOGO_W // 8, LOGO_H // 8
    pix = [bytearray(cw) for _ in range(LOGO_H)]
    attrs = []
    prev = Image.new("RGB", (LOGO_W, LOGO_H))
    for cy in range(ch):
        for cx in range(cw):
            px = [im.getpixel((cx * 8 + x, cy * 8 + y)) for y in range(8) for x in range(8)]
            if max(max(c) for c in px) < 20:
                a, rows = 0, [0] * 8
            else:
                a, rows = cell_pair(px)
            attrs.append(a)
            for y in range(8):
                pix[cy * 8 + y][cx] = rows[y]
                for x in range(8):
                    on = rows[y] >> (7 - x) & 1
                    c = (a & 7) if on else (a >> 3 & 7)
                    prev.putpixel((cx * 8 + x, cy * 8 + y), rgb_of(c, a >> 6 & 1))
    return [b for r in pix for b in r], attrs, prev


def string(s):
    return cpc_genmenu.string(s)


def load_pages(name, glyphs):
    saved = cpc_genmenu.CPCTEXT, cpc_genmenu.COLS
    cpc_genmenu.CPCTEXT, cpc_genmenu.COLS = ZXTEXT, COLS
    try:
        return cpc_genmenu.load_pages(name, glyphs)
    finally:
        cpc_genmenu.CPCTEXT, cpc_genmenu.COLS = saved


def menu_data(outdir):
    pix, attrs, prev = logo()
    prev.resize((LOGO_W * 3, LOGO_H * 3), Image.NEAREST).save(os.path.join(outdir, "menu_logo_preview.png"))
    o = ["; Generated by tools/zx_genmenu.py - do not edit.",
         "DEF MENU_LOGO_BYTES EQU %d" % (LOGO_W // 8), "DEF MENU_LOGO_H EQU %d" % LOGO_H,
         "DEF MENU_LOGO_X EQU %d" % ((COLS - LOGO_W // 8) // 2),
         "DEF MENU_VOL_MENU EQU %d" % gmenu.VOL_MENU, "DEF MENU_VOL_ITEM EQU %d" % gmenu.VOL_ITEM,
         "DEF MENU_VOL_DIGITS EQU %d" % (gmenu.VOL_DIGITS + len(NUM_FMT % 1)), "DEF MENU_ROW0 EQU %d" % MENU_ROW0,
         "DEF MENU_ATTR EQU $%02X" % ATTR_MENU,
         "DEF MENU_JOY_ITEM EQU 1", "DEF MENU_JOY_NAME EQU %d" % len(NUM_FMT % 2 + JOY_ITEM_TEXT),
         "MenuLogo:", db(pix), "MenuLogoAttr:", db(attrs)]

    o.append("MenuDefs:")
    o += ["    dw MenuDef%d" % m for m in range(len(MENUS))]
    for m, (title, items) in enumerate(MENUS):
        items = [NUM_FMT % (k + 1) + s for k, s in enumerate(items)]
        width = max(len(s) for s in items)
        left = (COLS - width) // 2
        first = MENU_ROW0 + (2 if title else 0)
        stride = 2
        assert first + stride * (len(items) - 1) + 1 < ROWS
        o += ["MenuDef%d:" % m, "    db %d, %d, %d, %d" % (len(items), left, first, stride)]
        if title:
            o += ["    db %d, %d" % (MENU_ROW0, (COLS - len(title)) // 2), string(title)]
        else:
            o.append("    db 0")
        for s in items:
            o += [string(s), string("")]

    glyphs = gbc_hudfont.load_glyphs()
    for name in gmenu.PAGES:
        pages = load_pages(name, glyphs)
        if name == "credits":
            d = datetime.date.today()
            stamp = "DoomZX v%s built %d %s %d" % (VERSION, d.day, gmenu.MONTHS[d.month - 1].capitalize(), d.year)
            assert len(stamp) <= COLS, stamp
            if len(pages[-1]) + 2 > PAGE_ROWS:
                pages.append([stamp])
            else:
                pages[-1] += ["", stamp]
        label = "Text" + name.capitalize()
        o += ["%s:" % label, "    db %d" % len(pages)]
        o += ["    dw %s%d" % (label, n) for n in range(len(pages))]
        for n, pg in enumerate(pages):
            col = (COLS - max(len(ln.replace("^", "")) for ln in pg)) // 2
            o += ["%s%d:" % (label, n), "    db %d, %d" % (len(pg), PAGE_ROW0 + (PAGE_ROWS - len(pg)) // 2)]
            for ln in pg:
                o += ["    db %d" % col, string(ln)]
    return "\n".join(o) + "\n"


def zrle(data):
    return cpc_genmenu.zrle(data)


def map_art():
    """-> (rows of colour index 0 bg / 1.. lines, height, colours by index, background colour)."""
    own = os.path.join(MAPUI, "zx_map.png")
    im = Image.open(own if os.path.exists(own) else os.path.join(MAPUI, "cpc_map.png")).convert("RGB")
    w, h = im.size
    if os.path.exists(own) and (w, h) != (MAP_W, MAP_H):
        print("warning: %s is %d x %d, scaled to %d x %d" % (own, w, h, MAP_W, MAP_H), file=sys.stderr)
    scx, scy = MAP_W / w, MAP_H / h
    flat = im.get_flattened_data()
    bg = max(set(flat), key=flat.count)
    cols = [bg] + sorted(set(flat) - {bg})
    idx = {c: i for i, c in enumerate(cols)}
    px = im.load()
    mh = MAP_H
    rows = []
    for y in range(mh):
        sy0, sy1 = int(y / scy), max(int(y / scy) + 1, int((y + 1) / scy))
        row = []
        for x in range(MAP_W):
            sx0, sx1 = int(x / scx), max(int(x / scx) + 1, int((x + 1) / scx))
            seen = {}
            for sy in range(sy0, min(h, sy1)):
                for sx in range(sx0, min(w, sx1)):
                    i = idx[px[sx, sy]]
                    if i:
                        seen[i] = seen.get(i, 0) + 1
            row.append(max(seen, key=seen.get) if seen else 0)
        rows.append(row)
    return rows, mh, cols


def sprite(name, size):
    """RGBA art -> (bytes wide, height, bytes); any opaque pixel is ink."""
    im = gint.load_rgba(name, Image.open(os.path.join(gint.UI, name)).size).resize(size, Image.NEAREST)
    wb = (size[0] + 7) // 8
    out = []
    for y in range(size[1]):
        bits = 0
        for x in range(size[0]):
            if im.getpixel((x, y))[3] >= 128:
                bits |= 1 << (wb * 8 - 1 - x)
        out += [(bits >> (8 * (wb - 1 - k))) & 255 for k in range(wb)]
    return wb, size[1], out


def inter_data(outdir):
    rows, mh, cols = map_art()
    paper = 0
    inks = [min(range(1, 8), key=lambda i: dist(c, ZX_RGB[i])) for c in cols]
    crow0, crows = MAP_Y // 8, (mh + 7) // 8
    pix, attrs = [], []
    for y in range(mh):
        for bx in range(MAP_W // 8):
            pix.append(sum(1 << (7 - i) for i in range(8) if rows[y][bx * 8 + i]))
    for cy in range(crows):
        for cx in range(MAP_W // 8):
            seen = {}
            for y in range(cy * 8, min(mh, cy * 8 + 8)):
                for x in range(cx * 8, cx * 8 + 8):
                    if rows[y][x]:
                        seen[rows[y][x]] = seen.get(rows[y][x], 0) + 1
            ink = inks[max(seen, key=seen.get)] if seen else paper
            attrs.append(attr(ink, paper, 0))
    o = ["; Generated by tools/zx_genmenu.py - do not edit.",
         "DEF IM_MAP_Y EQU %d" % MAP_Y, "DEF IM_MAP_H EQU %d" % mh, "DEF IM_MAP_CROWS EQU %d" % crows,
         "InterMap:", db(zrle(pix)), "InterMapAttr:", db(zrle(attrs))]
    sprites = {}
    for label, name, size in (("ImSplat", "WISPLAT_160.png", (16, 16)), ("ImArrow0", "WIURH0_160.png", (16, 8)),
                              ("ImArrow1", "WIURH1_160.png", (16, 8)), ("ImHere", "WIURHT_160.png", (48, 16))):
        wb, h, data = sprite(name, size)
        sprites[label] = (wb, h, data)
        o += [label + ":", "    db %d, %d" % (wb, h), db(data)]

    # per level: splat byte x, line; arrow side, byte x, line; text byte x, line
    nodes = []
    own = os.path.join(MAPUI, "zx_map_nodes.txt")      # else the CPC's, scaled as cpc_map.png would be
    if os.path.exists(own):
        nsx = nsy = 1.0
    else:
        own, nsx, nsy = os.path.join(MAPUI, "cpc_map_nodes.txt"), MAP_W / CPC_MAP_W, MAP_H / CPC_MAP_H
    for line in open(own).read().splitlines():
        f = line.split("#")[0].split()
        if f:
            nodes.append((int(int(f[0]) * nsx), MAP_Y + int(int(f[1]) * nsy)))
    assert len(nodes) == 8
    o.append("InterNodes:")
    places = []
    for x, y in nodes:
        splat = (max(0, min(30, (x - 8 + 4) // 8)), min(176, y - 8))
        side = 0 if x + 64 <= MAP_W else 1
        ax = x if side == 0 else x - 16
        tx = ax + 16 if side == 0 else ax - 48
        ay = (y - 8 + 4) // 8 * 8                   # arrow and text on whole cells: their boxes are attributes
        place = (splat[0], splat[1], side, max(0, ax // 8), ay, max(0, tx // 8), max(MAP_Y, ay - 8))
        places.append(place)
        o.append("    db %d, %d, %d, %d, %d, %d, %d" % place)
    o.append("InterStats:    ; kills total, items total, par seconds")
    o += ["    db %d, %d, %d" % s for s in gint.level_stats(outdir)]

    # preview: the map, three splats, the fourth level's arrow and text
    scr = [[0] * 256 for _ in range(192)]
    at = [[0] * 32 for _ in range(24)]
    for y in range(mh):
        for x in range(256):
            scr[MAP_Y + y][x] = 1 if rows[y][x] else 0
    for cy in range(crows):
        for cx in range(32):
            at[crow0 + cy][cx] = attrs[cy * 32 + cx]

    def blit(spr, bx, y0, a):
        wb, h, data = sprites[spr]
        opaque = a == INK_WHITE
        for j in range(h):
            for i in range(wb * 8):
                on = data[j * wb + i // 8] >> (7 - i % 8) & 1
                if on or opaque:
                    scr[y0 + j][bx * 8 + i] = on
        for cy in range(y0 // 8, (y0 + h - 1) // 8 + 1):
            for cx in range(bx, bx + wb):
                at[cy][cx] = a if opaque else (at[cy][cx] & 0x38) | a
    for p in places[:3]:
        blit("ImSplat", p[0], p[1], INK_RED)
    p = places[3]
    blit("ImArrow%d" % p[2], p[3], p[4], INK_WHITE)
    blit("ImHere", p[5], p[6], INK_WHITE)
    im = Image.new("RGB", (256, 192))
    for y in range(192):
        for x in range(256):
            a = at[y // 8][x // 8]
            c = (a & 7) if scr[y][x] else (a >> 3 & 7)
            im.putpixel((x, y), rgb_of(c, a >> 6 & 1))
    im.resize((512, 384), Image.NEAREST).save(os.path.join(outdir, "inter_preview.png"))
    return "\n".join(o) + "\n"


def main():
    outdir = sys.argv[1]
    os.makedirs(outdir, exist_ok=True)
    for name, text in (("menufont.inc", cpc_genmenu.menu_font()), ("menuov.inc", menu_data(outdir)),
                       ("interov.inc", inter_data(outdir))):
        with open(os.path.join(outdir, name), "w", encoding="ascii", newline="\n") as f:
            f.write(text)


if __name__ == "__main__":
    main()
