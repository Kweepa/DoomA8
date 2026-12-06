#!/usr/bin/env python3
"""Data for the CPC menu and intermission overlays (cpc/game/menu.asm, inter.asm).

Writes <outdir>/menuov.inc (palettes, logo, skull,
menus, text pages), menufont.inc (the 8 x 8 Doom font, menu and intermission), interov.inc (palette, map, splat / arrows / "you are here", node positions, level stats) and
preview PNGs. The menu tree is the GBC's (tools/gbc_genmenu.py) plus Back and Quit items; the map is
the CPC's own, ui/intermission/cpc_map.png (320 x 168, pixels in pairs, CPC colours) with the level
positions in cpc_map_nodes.txt; splat and arrows are the GBC's.

Screens: 80 bytes a row (CRTC R1 = 40), as the game's. The menu is split as the BBC's is: mode 0 (160 x 200,
16 inks) for the logo, mode 1 (320 pixels, black / white / yellow / red) from the split down, so its
text is 40 columns of the font's own 8 x 8 glyphs. The intermission is mode 0 throughout: 20 columns
of 8 fat pixels; the map is the full width, under the 32 caption lines.

Text pages: cpc/game/text/<name>.txt, copies of the BBC build's repaginated for this screen. A line
that is only '^' ends a page; '^' inside a line switches between yellow and white. Each page is drawn
as a block, centred.

Usage: cpc_genmenu.py <outdir>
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
import gen_bbc_cursor  # noqa: E402
import gbc_genintermission as gint  # noqa: E402
import gbc_genmenu as gmenu  # noqa: E402
import gbc_hudfont  # noqa: E402

ROOT = os.path.dirname(HERE)
CPCTEXT = os.path.join(ROOT, "cpc", "game", "text")
VERSION = "1.00.0"
LOGO_W, LOGO_H = 80, 90                 # ends a few lines above the mode split (platform.asm MenuSplit)
SKULL_W, SKULL_H = 20, 19               # mode 1: the art at its own size
SKULL_COLS = 3                          # text columns the skull and its gap take
COLS = 40                               # mode 1 text columns
MENU_ROW0, ROWS = 13, 25
PAGE_ROW0, PAGE_ROWS = 13, 12           # text pages' area (row 12 is where the mode changes)
MAP_W, MAP_H, MAP_Y = 160, 168, 32
MAPUI = os.path.join(os.path.dirname(HERE), "ui", "intermission")   # the working tree's, not the pinned one
BLACK, WHITE, YELLOW, RED, GREEN = 0, 1, 2, 3, 4          # pens
FIXED = {BLACK: 0, WHITE: 26, YELLOW: 24, RED: 6}         # firmware colour numbers
# Logo: (luminance, firmware colour) ramps for its blue and its tan / gold parts, as tools/bbc_logo.py,
# neighbouring steps mixed by ordered dither. No olive or grey steps: they are what looks muddy.
COOL = ((0.00, 0), (0.14, 1), (0.36, 2), (0.56, 11), (0.78, 14), (1.00, 26))
WARM = ((0.00, 0), (0.22, 3), (0.40, 6), (0.60, 15), (0.84, 24), (0.95, 25), (1.00, 26))
COOL_GAMMA, WARM_GAMMA, DITHER, SHADOW = 0.7, 1.05, 0.6, 14 / 255
MONTHS = gmenu.MONTHS
# gbc_genmenu.MENUS with a way back in each submenu and Quit; at 40 columns no label needs wrapping.
# menu.asm MenuNext says what each item does.
MENUS = [
    ("", ["New game", "Options", "Controls", "Read this!", "Credits", "Quit"]),
    ("Which episode?", ["Knee-deep in the dead", "The shores of hell", "Inferno", "Back"]),
    ("Choose skill level", ["I'm too young to die", "Hurt me plenty", "Ultra-violence", "Back"]),
    ("Options", ["Volume 15", "Back"]),
]


def fw_rgb(n):
    """Firmware colour number -> (r, g, b); n = 9 G + 3 R + B in half steps."""
    g, r, b = n // 9, n // 3 % 3, n % 3
    return (r * 127.5, g * 127.5, b * 127.5)


def dist(a, b):
    rm = (a[0] + b[0]) / 2.0
    return (2 + rm / 256) * (a[0] - b[0]) ** 2 + 4 * (a[1] - b[1]) ** 2 + (3 - rm / 256) * (a[2] - b[2]) ** 2


def palette_for(pixels, fixed, first_free):
    """Greedy choice of the CPC colours that lower the error most: pen -> firmware number."""
    pal = dict(fixed)
    weight = {}
    for p in pixels:
        weight[p] = weight.get(p, 0) + 1
    pen = first_free
    while pen < 16:
        def err(extra):
            cols = [fw_rgb(c) for c in list(pal.values()) + [extra]]
            return sum(w * min(dist(p, c) for c in cols) for p, w in weight.items())
        best = min((c for c in range(27) if c not in pal.values()), key=err)
        pal[pen] = best
        pen += 1
    return pal


def nearest_pen(rgb, pal, skip=()):
    return min((p for p in pal if p not in skip), key=lambda p: dist(rgb, fw_rgb(pal[p])))


def pack(rows):
    """Rows of pens (even width) -> mode 0 bytes."""
    return [cpc_gamedata.mode0(r[x], r[x + 1]) for r in rows for x in range(0, len(r), 2)]


def pal_db(pal):
    """17 Gate Array values: pens 0..15, border."""
    return [cpc_gamedata.GA[pal.get(p, 0)] for p in range(16)] + [cpc_gamedata.GA[0]]


def db(vals):
    return cpc_gamedata.lines(list(vals))


def zrle(data):
    """0, n = n zero bytes (n 1..255); anything else is itself. 0, 0 ends."""
    out, i = [], 0
    while i < len(data):
        if data[i]:
            out.append(data[i])
            i += 1
            continue
        n = 1
        while i + n < len(data) and not data[i + n] and n < 255:
            n += 1
        out += [0, n]
        i += n
    return out + [0, 0]


def string(s):
    return '    db "%s", 0' % s.replace("\\", "\\\\").replace('"', '\\"').replace("{", "\\{")


def preview(rows, pal, path):
    im = Image.new("RGB", (len(rows[0]), len(rows)))
    im.putdata([tuple(int(c) for c in fw_rgb(pal[v])) for r in rows for v in r])
    im.resize((len(rows[0]) * 4, len(rows) * 2), Image.NEAREST).save(path)


def menu_font():
    glyphs = gbc_hudfont.load_glyphs()
    rows = sum((glyphs.get(c, [0] * 8) for c in range(32, 128)), [])
    return "; Generated by tools/cpc_genmenu.py - do not edit. ASCII 32..127, 8 x 8, 1bpp.\n" + db(rows) + "\n"


def logo_art():
    """-> rows of firmware colour numbers."""
    im = bbc_logo.load(LOGO_W, LOGO_H)
    out = []
    for y in range(LOGO_H):
        row = []
        for x in range(LOGO_W):
            r, g, b = im.getpixel((x, y))
            lum = (0.3 * r + 0.59 * g + 0.11 * b) / 255
            if lum < SHADOW:
                row.append(0)
                continue
            cool = b > r * 0.95 and b >= g * 0.9
            stops = COOL if cool else WARM
            t = min(1.0, lum ** (COOL_GAMMA if cool else WARM_GAMMA))
            thr = 0.5 + ((bbc_logo.BAYER4[y % 4][x % 4] + 0.5) / 16 - 0.5) * DITHER
            colour = stops[-1][1]
            for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
                if t <= p1:
                    colour = c1 if (t - p0) / (p1 - p0) > thr else c0
                    break
            row.append(colour)
        out.append(row)
    return out


def pack1(rows):
    """Rows of pens 0..3 (width a multiple of 4) -> mode 1 bytes."""
    return [sum((r[x + i] & 1) << (7 - i) | (r[x + i] >> 1) << (3 - i) for i in range(4))
            for r in rows for x in range(0, len(r), 4)]


def skull_rows(path):
    """One frame in mode 1 pens, with the BBC menu's colour choice (tools/gen_bbc_cursor.py)."""
    im = Image.open(path).convert("RGBA")
    assert im.size == (SKULL_W, SKULL_H)
    pen = {0: BLACK, 1: YELLOW, 2: WHITE, 3: RED}       # BBC logical colour -> our pen
    return [[pen[gen_bbc_cursor.MAP[im.getpixel((x, y))[:3]]] if im.getpixel((x, y))[3] >= 16 else BLACK
             for x in range(SKULL_W)] for y in range(SKULL_H)]


def menu_data(outdir):
    colours = logo_art()
    used = [0] + sorted({c for r in colours for c in r} - {0})
    assert len(used) <= 16
    pal = dict(enumerate(used))
    logo_rows = [[used.index(c) for c in r] for r in colours]
    preview(logo_rows, pal, os.path.join(outdir, "menu_logo_preview.png"))
    skulls = [skull_rows(p) for p in gmenu.SKULL]
    o = ["; Generated by tools/cpc_genmenu.py - do not edit.",
         "DEF MENU_LOGO_BYTES EQU %d" % (LOGO_W // 2), "DEF MENU_LOGO_H EQU %d" % LOGO_H,
         "DEF MENU_LOGO_X EQU %d" % ((2 * COLS - LOGO_W // 2) // 2),
         "DEF MENU_SKULL_BYTES EQU %d" % (SKULL_W // 4), "DEF MENU_SKULL_H EQU %d" % SKULL_H,
         "DEF MENU_VOL_MENU EQU %d" % gmenu.VOL_MENU, "DEF MENU_VOL_ITEM EQU %d" % gmenu.VOL_ITEM,
         "DEF MENU_VOL_DIGITS EQU %d" % gmenu.VOL_DIGITS, "DEF MENU_ROW0 EQU %d" % MENU_ROW0,
         "MenuPal:", db(pal_db(pal)),
         "; pens 1..3 above the split, then below it", "MenuSplitInks:",
         db([cpc_gamedata.GA[pal.get(p, 0)] for p in (1, 2, 3)] +
            [cpc_gamedata.GA[FIXED[p]] for p in (1, 2, 3)]),
         "MenuLogo:", db(pack(logo_rows)), "MenuSkullArt:"]
    for s in skulls:
        o.append(db(pack1(s)))

    # menus: nitems, text column, skull byte, first item row, row stride, title row (0 none) [, col, text];
    # items: two strings (the second empty unless the label wraps)
    o.append("MenuDefs:")
    o += ["    dw MenuDef%d" % m for m in range(len(MENUS))]
    for m, (title, items) in enumerate(MENUS):
        lines = [s.split("\n") for s in items]
        lines = [[ln[0], (" " + ln[1]) if len(ln) > 1 else ""] for ln in lines]
        width = max(len(s) for ln in lines for s in ln)
        left = (COLS - SKULL_COLS - width) // 2
        first = MENU_ROW0 + (2 if title else 0)
        stride = 3 if any(ln[1] for ln in lines) else 2
        assert first + stride * (len(items) - 1) + 1 < ROWS
        o += ["MenuDef%d:" % m,
              "    db %d, %d, %d, %d, %d" % (len(items), left + SKULL_COLS, 2 * left, first, stride)]
        if title:
            o += ["    db %d, %d" % (MENU_ROW0, (COLS - len(title)) // 2), string(title)]
        else:
            o.append("    db 0")
        for ln in lines:
            o += [string(ln[0]), string(ln[1])]

    glyphs = gbc_hudfont.load_glyphs()
    for name in gmenu.PAGES:
        pages = load_pages(name, glyphs)
        if name == "credits":
            d = datetime.date.today()
            stamp = "DoomCPC v%s, built %d %s %d" % (VERSION, d.day, gmenu.MONTHS[d.month - 1].capitalize(), d.year)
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


def load_pages(name, glyphs):
    path = os.path.join(CPCTEXT, name + ".txt")
    pages = [[]]
    for line in open(path, encoding="utf-8").read().splitlines():
        if line.strip() == "^":
            pages.append([])
        else:
            pages[-1].append(line.rstrip())
    out = []
    for n, pg in enumerate(pages):
        while pg and not pg[-1]:
            pg.pop()
        while pg and not pg[0]:
            pg.pop(0)
        if not pg:
            continue
        where = "%s.txt page %d" % (name, n + 1)
        if len(pg) > PAGE_ROWS:
            gmenu.die("%s has %d lines (max %d)" % (where, len(pg), PAGE_ROWS))
        for ln in pg:
            if len(ln.replace("^", "")) > COLS:
                gmenu.die("%s: %r is over %d columns" % (where, ln, COLS))
            gmenu.check_chars(ln.replace("^", ""), glyphs, where)
        out.append(pg)
    return out


def map_rows(pal):
    """cpc_map.png as rows of pens, one per mode 0 pixel. Adds its colours to pal; also returns the
    PNG's size and the commonest pen."""
    im = Image.open(os.path.join(MAPUI, "cpc_map.png")).convert("RGB")
    w, h = im.size
    assert (w, h) == (MAP_W * 2, MAP_H), "cpc_map.png must be %d x %d" % (MAP_W * 2, MAP_H)
    px = im.load()
    pens = {}
    rows = []
    for y in range(h):
        row = []
        for x in range(0, w, 2):
            c = px[x, y]
            assert px[x + 1, y] == c, "cpc_map.png: pixels %d,%d and %d,%d differ" % (x, y, x + 1, y)
            if c not in pens:
                n = min(range(27), key=lambda k: dist(c, fw_rgb(k)))
                pens[c] = next((p for p, v in pal.items() if v == n), len(pal))
                pal[pens[c]] = n
            row.append(pens[c])
        rows.append(row)
    flat = [v for r in rows for v in r]
    return rows, (w, h), max(set(flat), key=flat.count)


def sprite(name, size, pal):
    """RGBA art -> (bytes wide, height, mode 0 bytes); pen 0 transparent."""
    im = gint.load_rgba(name, Image.open(os.path.join(gint.UI, name)).size).resize(size, Image.NEAREST)
    rows = [[nearest_pen(im.getpixel((x, y))[:3], pal, skip=(BLACK,)) if im.getpixel((x, y))[3] >= 128 else BLACK
             for x in range(size[0])] for y in range(size[1])]
    return rows, ["    db %d, %d" % (size[0] // 2, size[1]), db(pack(rows))]


def inter_data(outdir):
    fixed = {BLACK: 0, WHITE: 26, YELLOW: 24, RED: 6, GREEN: 18}
    rows, (sw, sh), bg = map_rows(fixed)
    art = []
    for name in ("WISPLAT_160.png", "WIURHT_160.png"):
        art += [p[:3] for p in Image.open(os.path.join(gint.UI, name)).convert("RGBA").get_flattened_data() if p[3] >= 128]
    pal = palette_for(art, fixed, len(fixed))
    o = ["; Generated by tools/cpc_genmenu.py - do not edit.",
         "DEF IM_MAP_X EQU %d" % ((80 - MAP_W // 2) // 2), "DEF IM_MAP_BYTES EQU %d" % (MAP_W // 2),
         "DEF IM_MAP_Y EQU %d" % MAP_Y, "DEF IM_MAP_H EQU %d" % MAP_H,
         "DEF IM_MAP_BG EQU %d" % cpc_gamedata.mode0(bg, bg),
         "InterPal:", db(pal_db(pal)), "InterMap:", db(zrle([v ^ cpc_gamedata.mode0(bg, bg) for v in pack(rows)]))]
    sprites = {}
    for label, name, size in (("ImSplat", "WISPLAT_160.png", (8, 16)), ("ImArrow0", "WIURH0_160.png", (8, 8)),
                              ("ImArrow1", "WIURH1_160.png", (8, 8)), ("ImHere", "WIURHT_160.png", (24, 16))):
        sprites[label], body = sprite(name, size, pal)
        if label != "ImSplat":                  # dark red disappears on black: arrows and text in white
            sprites[label] = [[WHITE if v else BLACK for v in r] for r in sprites[label]]
            body = [body[0], db(pack(sprites[label]))]
        o += [label + ":"] + body

    # per level: splat byte x, line; arrow 0/1, byte x, line; text byte x, line
    nodes = []
    for line in open(os.path.join(MAPUI, "cpc_map_nodes.txt")).read().splitlines():
        f = line.split("#")[0].split()
        if f:
            nodes.append((int(f[0]) * MAP_W // sw, MAP_Y + int(f[1]) * MAP_H // sh))
    assert len(nodes) == 8
    o.append("InterNodes:")
    places = []
    for x, y in nodes:
        splat = (max(0, min(MAP_W // 2 - 4, (x - 4) // 2)), min(184, y - 8))
        side = 0 if x + 32 <= MAP_W else 1
        ax = x if side == 0 else x - 8
        tx = ax + 8 if side == 0 else ax - 24
        place = (splat[0], splat[1], side, ax // 2, y - 8, max(0, tx // 2), max(MAP_Y, y - 12))
        places.append(place)
        o.append("    db %d, %d, %d, %d, %d, %d, %d" % place)
    o.append("InterStats:    ; kills total, items total, par seconds")
    o += ["    db %d, %d, %d" % s for s in gint.level_stats(outdir)]

    full = [[BLACK] * 160 for _ in range(200)]
    left = (160 - MAP_W) // 2
    for y in range(MAP_H):
        full[MAP_Y + y][left:left + MAP_W] = rows[y]

    def blit(spr, bx, y0):
        for j, r in enumerate(spr):
            for i, v in enumerate(r):
                if v and 0 <= y0 + j < 200 and 0 <= bx * 2 + i < MAP_W:
                    full[y0 + j][left + bx * 2 + i] = v
    for p in places[:3]:
        blit(sprites["ImSplat"], p[0], p[1])
    p = places[3]
    blit(sprites["ImArrow%d" % p[2]], p[3], p[4])
    blit(sprites["ImHere"], p[5], p[6])
    preview(full, pal, os.path.join(outdir, "inter_preview.png"))
    return "\n".join(o) + "\n"


def main():
    outdir = sys.argv[1]
    os.makedirs(outdir, exist_ok=True)
    for name, text in (("menufont.inc", menu_font()), ("menuov.inc", menu_data(outdir)), ("interov.inc", inter_data(outdir))):
        with open(os.path.join(outdir, name), "w", encoding="ascii", newline="\n") as f:
            f.write(text)


if __name__ == "__main__":
    main()
