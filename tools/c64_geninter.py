#!/usr/bin/env python3
"""Generate C64 intermission map & stats data -> build/c64/inter_data.asm.

Inputs:
  ui/intermission/c64_map.png          (160x168 MCM pixels, C64 colour indices; tools/c64_genwimap.py)
  ui/intermission/c64_map_nodes.txt    (8 node coords in 320x168 hires pixels)
  ui/intermission/c64_splat.png        (12x21 multicolour splat sprite)
  ui/intermission/WIURH0_160.png       (8x8 down-left arrow)
  ui/intermission/WIURH1_160.png       (8x8 down-right arrow)
  ui/intermission/WIURHT_160.png       (24x16 "YOU ARE HERE" label)
  editor/maps/e1m1..8.json             (level names and parSeconds)
"""
from __future__ import annotations

import json
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "ui" / "intermission"
MAPS = ROOT / "editor" / "maps"
OUT = ROOT / "build" / "c64" / "inter_data.asm"

sys.path.insert(0, str(ROOT / "tools"))
from sprmask import SW, SH, pack_24x21  # noqa: E402

W, H = 160, 168
SHARED = (9, 8, 12)        # $d021 ground, $d022 %01, $d023 %10; %11 is colour RAM 0..7
MAX_TILES = 192            # per charset: LUTs and the margin glyph sit above
MAP_TOP_SCAN = 50 + 4 * 8  # row 4 top scanline (82)
# Map rows below this use CH_A_TOP, the rest CH_A_BOT. map_frame polls for the raster line before the
# switch, so sprite DMA must stay off it: main() checks every splat, arrow and label.
SPLIT_ROW = 8
SPLIT_LINE = MAP_TOP_SCAN + SPLIT_ROW * 8
SPLAT_DX, SPLAT_DY = 12, 10
SPLAT_MC = (0, 10)         # $d025, $d026; %10 is the sprite's own red


def fmt_bytes(data: list[int] | bytes | bytearray, width: int = 16) -> str:
    return "\n".join(
        "\t!byte " + ",".join(f"${b:02x}" for b in data[i : i + width])
        for i in range(0, len(data), width)
    )


def load_indexed(path: Path, size: tuple[int, int]) -> list[list[int]]:
    im = Image.open(path)
    if im.mode != "P" or im.size != size:
        raise SystemExit(f"Expected {path.name} {size[0]}x{size[1]} with a palette, got {im.size} {im.mode}")
    raw = im.tobytes()
    return [list(raw[y * size[0] : (y + 1) * size[0]]) for y in range(size[1])]


def pack_splat() -> bytes:
    """12x21 multicolour: 16 clear, $d025 %01, red %10, $d026 %11."""
    code = {16: 0, SPLAT_MC[0]: 1, 2: 2, SPLAT_MC[1]: 3}
    out = bytearray()
    for row in load_indexed(UI / "c64_splat.png", (12, 21)):
        for i in range(0, 12, 4):
            out.append(sum(code[v] << (6 - 2 * k) for k, v in enumerate(row[i : i + 4])))
    return bytes(out) + b"\0"


def check_split(nodes: list[tuple[int, int]]) -> None:
    """Sprite at y: DMA from the end of line y to line y + 21."""
    for i, (_x, y) in enumerate(nodes):
        y += MAP_TOP_SCAN
        for top in (y - SPLAT_DY, y - 7, y - 8):
            if top < SPLIT_LINE + 1 and top + 21 > SPLIT_LINE - 2:
                raise SystemExit(f"E1M{i + 1} node: sprite lines {top}..{top + 21} cross the charset split")


def pack_sprite_24x21(path: Path) -> bytes:
    im = Image.open(path).convert("RGBA")
    w, h = im.size
    px = im.load()
    cell = [[0] * SW for _ in range(SH)]
    for y in range(min(h, SH)):
        for x in range(min(w, SW)):
            r, g, b, a = px[x, y]
            if a >= 128 and (r > 32 or g > 32 or b > 32):
                cell[y][x] = 1
    return pack_24x21(cell)  # 64 bytes (63 data + 1 pad)


def load_nodes() -> list[tuple[int, int]]:
    nodes: list[tuple[int, int]] = []
    for raw in (UI / "c64_map_nodes.txt").read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        x_s, y_s = line.split()
        nodes.append((int(x_s), int(y_s)))
    if len(nodes) != 8:
        raise SystemExit(f"Expected 8 nodes in c64_map_nodes.txt, got {len(nodes)}")
    return nodes


def main() -> None:
    px = load_indexed(UI / "c64_map.png", (W, H))

    top_tiles: list[tuple[int, ...]] = []
    top_idx: dict[tuple[int, ...], int] = {}
    bot_tiles: list[tuple[int, ...]] = []
    bot_idx: dict[tuple[int, ...], int] = {}
    screen_map: list[int] = []
    colours: list[int] = []

    for cy in range(21):
        tiles, tile_idx = (top_tiles, top_idx) if cy < SPLIT_ROW else (bot_tiles, bot_idx)
        for cx in range(40):
            cell: list[int] = []
            own = {v for y in range(8) for v in px[cy * 8 + y][cx * 4 : cx * 4 + 4]} - set(SHARED)
            if len(own) > 1 or any(v > 7 for v in own):
                raise SystemExit(f"c64_map.png cell {cx},{cy}: colours {sorted(own)} besides {SHARED}")
            own_colour = own.pop() if own else 0
            colours.append(own_colour)
            for dy in range(8):
                b = 0
                for dx in range(4):
                    v = px[cy * 8 + dy][cx * 4 + dx]
                    b |= (SHARED.index(v) if v in SHARED else 3) << ((3 - dx) * 2)
                cell.append(b)
            key = tuple(cell)
            tid = tile_idx.get(key)
            if tid is None:
                tid = len(tiles)
                tile_idx[key] = tid
                tiles.append(key)
            screen_map.append(tid)

    if max(len(top_tiles), len(bot_tiles)) > MAX_TILES:
        raise SystemExit(
            f"c64_map.png exceeds {MAX_TILES} tiles/bank (top={len(top_tiles)}, bot={len(bot_tiles)})"
        )

    top_bytes = bytearray()
    for t in top_tiles:
        top_bytes.extend(t)
    bot_bytes = bytearray()
    for t in bot_tiles:
        bot_bytes.extend(t)

    # colour RAM, two cells a byte, even cell in the low nibble; bit 3 = multicolour
    col_bytes = bytes((a | 8) | (b | 8) << 4 for a, b in zip(colours[::2], colours[1::2]))

    nodes = load_nodes()
    check_split(nodes)
    # Screen X (24 + x), Screen Y (82 + y)
    nx_lo = [(24 + x) & 0xFF for x, _y in nodes]
    nx_hi = [1 if (24 + x) >= 256 else 0 for x, _y in nodes]
    ny = [MAP_TOP_SCAN + y for _x, y in nodes]

    pars: list[int] = []
    names: list[str] = []
    for i in range(1, 9):
        m = json.loads((MAPS / f"e1m{i}.json").read_text(encoding="utf-8"))
        pars.append(int(m.get("parSeconds", 60)))
        names.append(str(m.get("name", f"E1M{i}")))

    spr_bytes = bytearray()
    spr_bytes.extend(pack_splat())
    spr_bytes.extend(pack_sprite_24x21(UI / "WIURH0_160.png"))
    spr_bytes.extend(pack_sprite_24x21(UI / "WIURH1_160.png"))
    spr_bytes.extend(pack_sprite_24x21(UI / "WIURHT_160.png"))

    lines = [
        "; Auto-generated by tools/c64_geninter.py from ui/intermission/c64_map.png",
        f"INTER_BG\t= {SHARED[0]}",
        f"INTER_MC1\t= {SHARED[1]}",
        f"INTER_MC2\t= {SHARED[2]}",
        f"INTER_SPLIT\t= {SPLIT_LINE}",
        f"SPLAT_DX\t= {SPLAT_DX}",
        f"SPLAT_DY\t= {SPLAT_DY}",
        f"SPLAT_MC1\t= {SPLAT_MC[0]}",
        f"SPLAT_MC2\t= {SPLAT_MC[1]}",
        f"INTER_TOP_N\t= {len(top_tiles)}",
        f"INTER_TOP_BYTES\t= {len(top_bytes)}",
        f"INTER_BOT_N\t= {len(bot_tiles)}",
        f"INTER_BOT_BYTES\t= {len(bot_bytes)}",
        "",
        "inter_map",
        fmt_bytes(screen_map),
        "",
        "inter_colours",
        fmt_bytes(col_bytes),
        "",
        "inter_sprites",
        fmt_bytes(spr_bytes),
        "",
        "inter_node_x_lo\t!byte " + ",".join(str(v) for v in nx_lo),
        "inter_node_x_hi\t!byte " + ",".join(str(v) for v in nx_hi),
        "inter_node_y\t!byte " + ",".join(str(v) for v in ny),
        "",
        "inter_par_lo\t!byte " + ",".join(f"<{p}" for p in pars),
        "inter_par_hi\t!byte " + ",".join(f">{p}" for p in pars),
        "inter_name_lo\t!byte " + ",".join(f"<inter_nm_{i}" for i in range(1, 9)),
        "inter_name_hi\t!byte " + ",".join(f">inter_nm_{i}" for i in range(1, 9)),
    ]
    for i, nm in enumerate(names, 1):
        clean = nm.replace('"', "").lower()
        lines.append(f'inter_nm_{i}\t!text "{clean}",0')

    # Last: the overlay runs on into SCR_A here, and inter_entry copies these out before using the screen.
    lines += ["", "inter_tiles_top", fmt_bytes(top_bytes), "", "inter_tiles_bot", fmt_bytes(bot_bytes)]

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(
        f"Wrote {OUT.relative_to(ROOT)} (top {len(top_tiles)} tiles / {len(top_bytes)} B, "
        f"bot {len(bot_tiles)} tiles / {len(bot_bytes)} B + 840 B map + {len(col_bytes)} B colours + {len(spr_bytes)} B spr)"
    )


if __name__ == "__main__":
    main()
