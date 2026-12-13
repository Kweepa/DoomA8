#!/usr/bin/env python3
"""Data for the CoCo 3 menu and intermission overlays (cc3/game/menu.asm, inter.asm).

The CPC's (tools/cpc_genmenu.py) for a 192 line screen and the GIME's colours: cc3menu.inc (palettes, logo, skull,
menus, text pages), cc3font.inc (the 8 x 8 Doom font), cc3inter.inc (palettes, sprites, node positions,
level stats and names), and preview PNGs.

The intermission's map is Doom's own (ui/intermission/cc3_map.png, tools/cc3_genwimap.py): cc3map.bin, the whole
screen, packed on the disk by itself.

The menu is split: 160 x 16 colours for the logo, 320 x 4 (pens 0-3) from line MENU_SPLIT down; both are 80 bytes a
row. The logo uses pen 0 and 4-15 only, so no palette change is needed. The intermission is 160 x 16
throughout.

Text pages: cc3/game/text/<name>.txt (as the CPC's: '^' alone ends a page, '^' in a line switches yellow / white).

Usage: cc3_genmenu.py <outdir>
"""
import datetime
import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401  (the pinned GBC tools)
import cpc_genmenu as cm  # noqa: E402
import cc3_gamedata as gd  # noqa: E402
import bbc_logo  # noqa: E402
import gbc_genintermission as gint  # noqa: E402
import gbc_genmenu as gmenu  # noqa: E402
import gbc_hudfont  # noqa: E402

ROOT = os.path.dirname(HERE)
VERSION = "1.5"
LOGO_W, LOGO_H = 76, 84
MENU_SPLIT = 88                         # first 320 x 4 line; the logo is above it, the top skull starts at 91
COLS, ROWS = 40, 24
MENU_ROW0, PAGE_ROW0, PAGE_ROWS = 12, 12, 12
MAP_W, MAP_H = 160, 192
# Doom's lnodes[0] (wi_stuff.c), on the 320 x 200 map
NODES = [(185, 164), (148, 143), (69, 122), (209, 102), (116, 89), (166, 55), (71, 56), (135, 29)]
BLACK, WHITE, YELLOW, RED, GREEN = range(5)
MENUS = cm.MENUS[:3] + [("Options", ["Volume 15", "Monitor Composite", "Joystick Off", "Back"])]
VALUES = ("15", "Composite", "Off")     # on the Options page: room for the widest, menu.asm MenuItem draws them


def gime(r, g, b):
    """Levels 0..3 -> GIME RGB colour."""
    return sum((v >> 1) << (5 - i) | (v & 1) << (2 - i) for i, v in enumerate((r, g, b)))


# as cpc_genmenu COOL / WARM, with the GIME's steps
COOL = ((0.00, gime(0, 0, 0)), (0.12, gime(0, 0, 1)), (0.26, gime(0, 0, 2)), (0.42, gime(0, 1, 3)),
        (0.60, gime(1, 2, 3)), (0.80, gime(2, 3, 3)), (1.00, gime(3, 3, 3)))
WARM = ((0.00, gime(0, 0, 0)), (0.18, gime(1, 0, 0)), (0.36, gime(2, 0, 0)), (0.56, gime(2, 1, 0)),
        (0.76, gime(3, 2, 0)), (0.92, gime(3, 3, 1)), (1.00, gime(3, 3, 3)))
FIXED = {BLACK: gime(0, 0, 0), WHITE: gime(3, 3, 3), YELLOW: gime(3, 3, 0), RED: gime(2, 0, 0)}
IM_FIXED = dict(FIXED)                  # the intermission's red is brighter: it sits on brown
IM_FIXED[RED] = gime(3, 0, 0)


def db(vals):
    return gd.db(list(vals))


def palettes(label, pal):
    """16 GIME values for an RGB monitor, then 16 for composite."""
    vals = [pal.get(p, 0) for p in range(16)]
    return ["%s:" % label, db(vals), db([gd.nearest_cmp(gd.gime_rgb(v)) if v else 0 for v in vals])]


def composite(rows, pal, fixed=4):
    """Composite values for a dithered picture: the neighbourhoods should look like the RGB ones, so the pens
    are fitted together (each pen's nearest colour alone drifts to pink)."""
    import numpy as np

    def lab(lin):
        xyz = lin @ np.array([[.4124, .2126, .0193], [.3576, .7152, .1192], [.1805, .0722, .9505]]) / (.9505, 1, 1.089)
        f = np.where(xyz > .008856, np.cbrt(np.maximum(xyz, 0)), 7.787 * xyz + 16 / 116)
        return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)

    def linear(colours):
        return (np.array(colours, float) / 255) ** 2.2
    a = np.array(rows)
    h, w = a.shape[0] // 4, a.shape[1] // 4
    part = np.stack([(a == p).reshape(h, 4, w, 4).mean((1, 3)).ravel() for p in range(16)], -1)
    rgb = linear([gd.gime_rgb(pal.get(p, 0)) for p in range(16)])
    cmp_ = linear([gd.cmp_rgb(c) for c in range(64)])
    want, alone = lab(part @ rgb), ((lab(rgb)[:, None] - lab(cmp_)[None]) ** 2).sum(-1)
    share = part.mean(0)
    vals = [gd.nearest_cmp(gd.gime_rgb(pal[p])) if pal.get(p) else 0 for p in range(16)]

    def err(v):
        return ((lab(part @ cmp_[v]) - want) ** 2).sum(-1).mean() + 3 * sum(share[p] * alone[p][v[p]] for p in range(16))
    best, was = err(vals), None
    while best != was:
        was = best
        for p in range(fixed, 16):
            for c in range(64):
                e = err(vals[:p] + [c] + vals[p + 1:])
                if e < best:
                    best, vals = e, vals[:p] + [c] + vals[p + 1:]
    return vals


def pack4(rows):
    """Rows of pens 0..15 -> two pixels a byte."""
    return [r[x] << 4 | r[x + 1] for r in rows for x in range(0, len(r), 2)]


def pack2(rows):
    """Rows of pens 0..3 -> four pixels a byte."""
    return [r[x] << 6 | r[x + 1] << 4 | r[x + 2] << 2 | r[x + 3] for r in rows for x in range(0, len(r), 4)]


def preview(rows, pal, path, scale=4):
    im = Image.new("RGB", (len(rows[0]), len(rows)))
    im.putdata([gd.gime_rgb(pal[v]) for r in rows for v in r])
    im.resize((len(rows[0]) * scale, len(rows) * 2), Image.NEAREST).save(path)


def menu_font():
    glyphs = gbc_hudfont.load_glyphs()
    return db(sum((glyphs.get(c, [0] * 8) for c in range(32, 128)), [])) + "\n"


def menu_data(outdir):
    cm.LOGO_W, cm.LOGO_H, cm.COOL, cm.WARM = LOGO_W, LOGO_H, COOL, WARM
    colours = cm.logo_art()                             # bbc_logo.load fits the art to the size given
    used = sorted({c for r in colours for c in r} - {0})
    assert len(used) <= 12, "%d logo colours" % len(used)
    pal = dict(FIXED)
    pal.update((4 + i, c) for i, c in enumerate(used))
    pen = {c: 4 + i for i, c in enumerate(used)}
    pen[0] = 0
    logo = [[pen[c] for c in r] for r in colours]
    preview(logo, pal, os.path.join(outdir, "cc3_logo.png"))
    o = ["DEF MENU_LOGO_BYTES EQU %d" % (LOGO_W // 2), "DEF MENU_LOGO_H EQU %d" % LOGO_H,
         "DEF MENU_LOGO_X EQU %d" % ((80 - LOGO_W // 2) // 2), "DEF MENU_SPLIT EQU %d" % MENU_SPLIT,
         "DEF MENU_SKULL_BYTES EQU %d" % (cm.SKULL_W // 4), "DEF MENU_SKULL_H EQU %d" % cm.SKULL_H,
         "DEF MENU_OPTIONS EQU 3", "DEF MENU_ROW0 EQU %d" % MENU_ROW0]
    o += palettes("MenuPal", pal) + ["MenuLogo:", db(pack4(logo)), "MenuSkullArt:"]
    o += [db(pack2(cm.skull_rows(p))) for p in gmenu.SKULL]

    # menus: items, text column, skull byte, first item row, title row (0 none) [, col, text]; item strings
    o += ["MenuDefs:"] + ["    dw MenuDef%d" % m for m in range(len(MENUS))]
    for m, (title, items) in enumerate(MENUS):
        width = max(map(len, items))
        left = (COLS - cm.SKULL_COLS - width) // 2
        first = MENU_ROW0 + (2 if title else 0)
        assert first + 2 * (len(items) - 1) < ROWS
        o += ["MenuDef%d:" % m, "    db %d, %d, %d, %d" % (len(items), left + cm.SKULL_COLS, 2 * left, first)]
        o += ["    db %d, %d" % (MENU_ROW0, (COLS - len(title)) // 2), string(title)] if title else ["    db 0"]
        if title == "Options":
            items = [s.removesuffix(v) for s, v in zip(items, VALUES + ("",))]
        o += [string(s) for s in items]

    glyphs = gbc_hudfont.load_glyphs()
    cm.CPCTEXT, cm.PAGE_ROWS, cm.COLS = os.path.join(ROOT, "cc3", "game", "text"), PAGE_ROWS, COLS
    for name in gmenu.PAGES:
        pages = cm.load_pages(name, glyphs)
        if name == "credits":
            d = datetime.date.today()
            stamp = "DoomCC3 v%s, built %d %s %d" % (VERSION, d.day, gmenu.MONTHS[d.month - 1].capitalize(), d.year)
            if len(pages[-1]) + 2 > PAGE_ROWS:
                pages.append([stamp])
            else:
                pages[-1] += ["", stamp]
        label = "Text" + name.capitalize()
        o += ["%s:" % label, "    db %d" % len(pages)] + ["    dw %s%d" % (label, n) for n in range(len(pages))]
        for n, pg in enumerate(pages):
            col = (COLS - max(len(ln.replace("^", "")) for ln in pg)) // 2
            o += ["%s%d:" % (label, n), "    db %d, %d" % (len(pg), PAGE_ROW0 + (PAGE_ROWS - len(pg)) // 2)]
            for ln in pg:
                o += ["    db %d" % col, string(ln)]
    return "\n".join(o) + "\n"


def string(s):
    return "    db " + ",".join(str(ord(c)) for c in s + "\0")


def stamp(parts):
    """[(art file, size, pen, x, y)] -> {(x, y): pen} with a black outline."""
    out = {}
    for name, size, pen, x0, y0 in parts:
        im = gint.load_rgba(name, Image.open(os.path.join(gint.UI, name)).size).resize(size, Image.NEAREST)
        out.update(((x0 + x, y0 + y), pen) for y in range(size[1]) for x in range(size[0])
                   if im.getpixel((x, y))[3] >= 128)
    for x, y in list(out):
        for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            out.setdefault((x + dx, y + dy), BLACK)
    return out


def masked(px, w, h, x0, y0):
    """The stamp in a box of w x h at x0, y0 -> bytes wide, lines, then per byte what to keep, what to add."""
    o = [w // 2, h]
    assert all(x0 <= x < x0 + w and y0 <= y < y0 + h for x, y in px)
    for y in range(h):
        for x in range(0, w, 2):
            a, b = (px.get((x0 + x + i, y0 + y)) for i in (0, 1))
            o += [(0xF0 if a is None else 0) | (0x0F if b is None else 0), (a or 0) << 4 | (b or 0)]
    return o


def names():
    """Level names as the game has them (19 characters at most)."""
    gm = gint.gm
    out = []
    for key in gm.LEVEL_NAMES:
        lv = gm.load_level(key)
        if any(o.get("kind") == "spawn" for o in (lv.get("objects") or [])):
            p = gm.cook_one(lv, key)[23:]
            out.append(bytes(p[:p.index(0)]).decode("ascii")[:19])
    return out


def inter_data(outdir):
    im = Image.open(os.path.join(cm.MAPUI, "cc3_map.png")).convert("RGB")
    assert im.size == (MAP_W, MAP_H)
    gime_of = {gd.gime_rgb(c): c for c in range(64)}
    pal = dict(IM_FIXED)
    rows = [[0] * MAP_W for _ in range(MAP_H)]
    for y in range(MAP_H):
        for x in range(MAP_W):
            c = gime_of[im.getpixel((x, y))]
            if c not in pal.values():
                pal[len(pal)] = c
            rows[y][x] = next(p for p, v in pal.items() if v == c)
    assert len(pal) <= 16, "cc3_map.png: %d colours" % len(pal)
    with open(os.path.join(outdir, "cc3map.bin"), "wb") as f:
        f.write(bytes(pack4(rows)))
    o = palettes("InterPal", pal)
    o[-1] = db(composite(rows, pal))

    # The outline takes a pixel all round, so boxes start a byte to the left and a line up.
    splat = stamp([("WISPLAT_160.png", (8, 16), RED, 0, 0)])
    heres = [stamp([("WIURH0_160.png", (8, 8), WHITE, 0, 4), ("WIURHT_160.png", (24, 16), WHITE, 8, 0)]),
             stamp([("WIURHT_160.png", (24, 16), WHITE, 0, 0), ("WIURH1_160.png", (8, 8), WHITE, 24, 4)])]
    o += ["DEF IM_HERE_B EQU 18", "DEF IM_HERE_H EQU 18", "ImSplat:", db(masked(splat, 12, 18, -2, -1))]
    for n, h in enumerate(heres):
        o += ["ImHere%d:" % n, db(masked(h, 36, 18, -2, -1))]

    # the count-up's characters: outline and shadow as ImOutline's, in a box that starts a byte left, a line up
    o.append("ImDigitArt:")
    glyphs = gbc_hudfont.load_glyphs()
    for c in "0123456789:%":
        ink = {(x, 2 * y + e) for y, b in enumerate(glyphs[ord(c)]) for x in range(8) if b >> (7 - x) & 1 for e in (0, 1)}
        assert all(x for x, _ in ink)                   # so the next one's outline leaves this one alone
        px = {(x + dx, y + dy): BLACK for x, y in ink for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (1, 1), (1, 2))}
        px.update((p, RED) for p in ink)
        o.append(db(masked(px, 12, 19, -2, -1)))

    # per level: splat byte x, line; which arrow, byte x, line of its box
    o.append("InterNodes:")
    places = []
    for x, y in NODES:
        x, y = x // 2, y * MAP_H // 200
        side = 0 if x + 34 <= MAP_W else 1
        places.append(((x - 4) // 2 - 1, y - 9, side, (x if side == 0 else x - 32) // 2 - 1, y - 13))
        assert min(places[-1]) >= 0 and places[-1][3] + 18 <= 80
        o.append("    db %d, %d, %d, %d, %d" % places[-1])
    o.append("InterStats:")
    o += ["    db %d, %d, %d" % s for s in gint.level_stats(outdir)]
    o.append("InterNames:")
    for n in names():
        assert len(n) <= 18                             # room for the outline
        o.append("    db " + ",".join(str(ord(c)) for c in n.ljust(20, "\0")))
    preview(rows, pal, os.path.join(outdir, "cc3_map.png"))
    return "\n".join(o) + "\n"


def main():
    outdir = sys.argv[1]
    for name, text in (("cc3font.inc", menu_font()), ("cc3menu.inc", menu_data(outdir)),
                       ("cc3inter.inc", inter_data(outdir))):
        with open(os.path.join(outdir, name), "w", encoding="ascii", newline="\n") as f:
            f.write("; Generated by tools/cc3_genmenu.py - do not edit.\n" + text)


if __name__ == "__main__":
    main()
