#!/usr/bin/env python3
"""BBC level-end map card data: ui/intermission/bbc_map.png (320x200, traced from the PC intermission map).

Writes into build/bbc (default):
  MAPD.bin           the map as 1 bit per pixel, 160x200 (each pair of source columns ORed), in the order the
                     overlay expands it: for each character row (25), each scanline (8), each character column
                     (20): one byte, bit 7 = leftmost pixel. 4000 bytes, loaded to the free heap. The map sits on character rows 4..28 (the cards run the CRTC at 29 rows), under the double-height captions.
  bbcmap_data.asm    overlay data (assembled into MAPC, src/bbc/bbcmapov.asm): the eight node records, the one-colour
                     sprites (splat, the two arrows, "you are here" text) and the level names.
  bbcmap_flag.asm    MAP_PRESENT = 0 / 1 for the game.
Without the PNG nothing is written to the disc and next_level goes straight on.

Placement follows the GBC (tools/gbc_genintermission.py): Doom's lnodes[0] are the PC node positions in 320x200;
x is halved to the 160-pixel screen, y is 1:1. The ui/intermission/WI*_160.png sprites are 1 pixel = 1 GBC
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

NODES = [(185, 164), (148, 143), (69, 122), (209, 102), (116, 89), (166, 55), (71, 56), (135, 29)]
URH_OFF = [(-2, 15), (62, 15)]           # WIURH0 / WIURH1 lump offsets (text right of / left of the node)
MAP_ROWS = 25
MAP_H = MAP_ROWS * 8                    # 200 lines, as drawn
MAP_Y0 = 32                             # first map line on the screen: under the 4 caption rows
VSCALE = 1.0
YSCALE = 1 / 0.64                       # GBC sprites were prepared for a 0.64 vertical scale
W, H = 160, 200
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


def level_names():
    names = []
    for i in range(1, 9):
        names.append(json.loads((ROOT / "editor" / "maps" / f"e1m{i}.json").read_text(encoding="utf-8"))["name"])
    return names


def map_bits():
    im = Image.open(PNG).convert("L")
    if im.size != (320, 200):
        sys.exit(f"bbc_genmap: {PNG.name} is {im.size[0]}x{im.size[1]}; need 320x200")
    px = im.load()

    def lit(x, y):
        return px[2 * x, y] > 127 or px[2 * x + 1, y] > 127

    def row_lit(y, col, p):
        s0 = int(y * 200 / MAP_H)
        s1 = max(s0, int((y + 1) * 200 / MAP_H - 1e-9))
        return any(lit(col * 8 + p, sy) for sy in range(s0, s1 + 1))

    out = bytearray()
    for cr in range(MAP_ROWS):
        for line in range(8):
            y = cr * 8 + line
            for col in range(20):
                b = 0
                for p in range(8):
                    b = (b << 1) | (1 if row_lit(y, col, p) else 0)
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
    for nx, ny in NODES:
        cx, cy = nx * 0.5, ny * VSCALE + MAP_Y0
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
            assert 0 <= v < H + MAP_Y0, v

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
