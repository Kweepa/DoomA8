#!/usr/bin/env python3
"""BBC level-end map card data: ui/intermission/bbc_map.png (320x224, traced from the PC intermission map).

Writes into build/bbc (default):
  MAPD.bin           the map as MODE 5 screen bytes, 28 character rows (8960 B), loaded by OSFILE straight into shadow
                     RAM (OSBYTE &6C) at the second card buffer + 4 rows: green pixels = logical colour 1, red = 3.
  bbcmap_data.asm    overlay data (assembled into MAPC, src/bbc/bbcmapov.asm): the eight node records, the one-colour
                     sprites (splat, the two arrows, "you are here" text) and the level names.
  bbcmap_flag.asm    MAP_PRESENT = 0 / 1 for the game.
Without the PNG nothing is written to the disc and next_level goes straight on.

Node positions come from ui/intermission/bbc_map_nodes.txt (PNG pixel coordinates; prepopulated from Doom's lnodes[0]);
x is halved to the 160-pixel screen, y is 1:1 (+32 for the caption rows). Sprite placement follows the GBC
(tools/gbc_genintermission.py). The ui/intermission/WI*_160.png sprites are 1 pixel = 1 GBC
pixel at 0.64 vertical scale, so they are stretched vertically by 1 / 0.64 here (nearest neighbour).
    python tools/bbc_genmap.py [outdir]
"""
import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "ui" / "intermission"
PNG = UI / "bbc_map.png"
MAPS = ROOT / "editor" / "maps"

NODES_TXT = UI / "bbc_map_nodes.txt"
URH_OFF = [(-2, 15), (62, 15)]           # WIURH0 / WIURH1 lump offsets (text right of / left of the node)
MAP_ROWS = 28
MAP_H = MAP_ROWS * 8                    # 224 lines, as drawn (320x224 PNG)
MAP_Y0 = 32                             # first map line on the screen: under the 4 caption rows
YSCALE = 1 / 0.64                       # GBC sprites were prepared for a 0.64 vertical scale
W, H = 160, 256
ARROW_W, TEXT_W = 8, 24


def sprite(name, to_h=None):
    """Opaque pixels of ui/intermission/<name>.png, stretched vertically; rows of ceil(w/8) bytes."""
    im = Image.open(UI / f"{name}.png").convert("RGBA")
    w, h = im.size
    dh = to_h or max(1, round(h * YSCALE))
    rows = []
    for y in range(dh):
        sy = min(h - 1, int(y * h / dh))
        bits = 0
        for x in range(w):
            bits = (bits << 1) | (1 if im.getpixel((x, sy))[3] > 0 else 0)
        rows.append(bits.to_bytes((w + 7) // 8, "big"))
    return w, dh, b"".join(rows)


def read_nodes():
    """ui/intermission/bbc_map_nodes.txt: eight "x y" lines in the PNG's pixel coordinates (320x224)."""
    nodes = []
    for line in NODES_TXT.read_text().splitlines():
        f = line.split("#")[0].split()
        if f:
            nodes.append((int(f[0]), int(f[1])))
    if len(nodes) != 8 or any(not (0 <= x < 320 and 0 <= y < MAP_H) for x, y in nodes):
        sys.exit(f"bbc_genmap: {NODES_TXT.name} needs 8 nodes inside 320x{MAP_H}")
    return nodes


def level_names():
    names = []
    for i in range(1, 9):
        names.append(json.loads((ROOT / "editor" / "maps" / f"e1m{i}.json").read_text(encoding="utf-8"))["name"])
    return names


def map_bits():
    """The map as MODE 5 screen bytes: 28 character rows x (40 byte columns x 8 lines). Logical colours:
    1 = green (low plane), 3 = red (both planes); black stays 0. Each pair of source columns becomes one pixel
    (the left one, unless it is black)."""
    im = Image.open(PNG).convert("RGB")
    if im.size != (320, MAP_H):
        sys.exit(f"bbc_genmap: {PNG.name} is {im.size[0]}x{im.size[1]}; need 320x{MAP_H}")
    px = im.load()

    def colour(x, y):
        r, g, b = px[x, y]
        if r > 127:
            return 3                      # red (yellow too)
        if g > 127:
            return 1                      # green
        return 0

    def pm(v, p):
        return ((v >> 1) << (7 - p)) | ((v & 1) << (3 - p))

    out = bytearray()
    for cr in range(MAP_ROWS):
        for bc in range(40):
            for line in range(8):
                y = cr * 8 + line
                b = 0
                for p in range(4):
                    x = bc * 4 + p
                    v = colour(2 * x, y) or colour(2 * x + 1, y)
                    b |= pm(v, p)
                out.append(b)
    return bytes(out)


def hexrows(data):
    return "\n".join("\t!byte " + ",".join("$%02x" % v for v in data[i:i + 16]) for i in range(0, len(data), 16))


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "bbc"
    out.mkdir(parents=True, exist_ok=True)
    (out / "MAPD.bin").unlink(missing_ok=True)
    flag = out / "bbcmap_flag.asm"
    data = out / "bbcmap_data.asm"
    if not PNG.exists():
        flag.write_text("MAP_PRESENT = 0\n")
        data.write_text("; no ui/intermission/bbc_map.png\n")
        print("bbc_genmap: no map PNG")
        return
    (out / "MAPD.bin").write_bytes(map_bits())
    flag.write_text("MAP_PRESENT = 1\n")

    sw, sh, splat = sprite("WISPLAT_160")
    aw, ah, arrow0 = sprite("WIURH0_160")
    _, _, arrow1 = sprite("WIURH1_160", ah)
    tw, th, text = sprite("WIURHT_160")
    assert (sw, aw, tw) == (16, ARROW_W, TEXT_W)

    nodes = []
    for nx, ny in read_nodes():
        cx, cy = nx * 0.5, ny + MAP_Y0
        splat_xy = (round(cx - sw / 2), round(cy - sh / 2))
        left0 = round((nx - URH_OFF[0][0]) * 0.5)
        ay = round(cy) - ah                  # the arrow's bottom edge on the node
        if left0 + ARROW_W + TEXT_W < W:
            side, ax = 0, left0
            tx = ax + ARROW_W
        else:
            side = 1
            ax = round((nx - URH_OFF[1][0]) * 0.5) + TEXT_W
            tx = ax - TEXT_W
        ty = ay + (ah - th) // 2             # text centred on the arrow
        nodes.append((splat_xy, (ax, ay), (tx, ty), side))
    for (sx, sy), (ax, ay), (tx, ty), _ in nodes:
        for v in (sx, ax, tx):
            assert 0 <= v + 0 < W, v
        for v in (sy, ay, ty):
            assert 0 <= v < H, v

    names = level_names()
    o = ["; generated by tools/bbc_genmap.py", f"SPLAT_H = {sh}", f"ARROW_H = {ah}", f"TEXT_H = {th}", ""]
    for label, idx in (("nsx", lambda n: n[0][0]), ("nsy", lambda n: n[0][1]), ("nax", lambda n: n[1][0]),
                       ("nay", lambda n: n[1][1]), ("ntx", lambda n: n[2][0]), ("nty", lambda n: n[2][1]),
                       ("nside", lambda n: n[3])):
        o.append(f"{label}\t!byte " + ",".join(str(idx(n)) for n in nodes))
    for label, d in (("spr_splat", splat), ("spr_arrow0", arrow0), ("spr_arrow1", arrow1), ("spr_text", text)):
        o.append(label)
        o.append(hexrows(d))
    o.append("name_lo\t!byte " + ",".join(f"<name{i}" for i in range(8)))
    o.append("name_hi\t!byte " + ",".join(f">name{i}" for i in range(8)))
    for i, n in enumerate(names):
        o.append(f'name{i}\t!text "{n}",0')
    data.write_text("\n".join(o) + "\n")
    print(f"bbc_genmap: MAPD {len(map_bits())} B, splat {sw}x{sh}, arrow {aw}x{ah}, text {tw}x{th}")


if __name__ == "__main__":
    main()
