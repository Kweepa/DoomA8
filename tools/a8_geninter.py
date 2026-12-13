#!/usr/bin/env python3
"""Generate Atari 8-bit intermission map & stats data -> src/a8inter_data.asm.

Inputs:
  ui/intermission/cpc_map.png          (320x168 doubled = 160x168 Mode E pixels)
  ui/intermission/cpc_map_nodes.txt    (8 node coords in 320x168 PNG pixels)
  ui/intermission/WISPLAT_160.png      (16x16 splat -> 8x16 Mode E 1bpp)
  ui/intermission/WIURH0_160.png       (8x8 down-left arrow -> 8x8 1bpp)
  ui/intermission/WIURH1_160.png       (8x8 down-right arrow -> 8x8 1bpp)
  ui/intermission/WIURHT_160.png       (24x16 "YOU ARE HERE" -> 3x 8x16 1bpp)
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
OUT = ROOT / "src" / "a8inter_data.asm"
PREVIEW = ROOT / "build" / "a8" / "inter_preview.png"

TOP_LINES = 96
BOT_LINES = 72
MAP_W = 160
MAP_H = TOP_LINES + BOT_LINES


def fmt_bytes(data: list[int] | bytes | bytearray, width: int = 16) -> str:
    return "\n".join(
        "\t!byte " + ",".join(f"${b:02x}" for b in data[i : i + width])
        for i in range(0, len(data), width)
    )


def rgb_to_mode_e(rgb: tuple[int, int, int]) -> int:
    r, g, _b = rgb
    if r >= 128 and g < 64:
        return 1  # %01 -> COLPF0 (rust craters)
    if g >= 128 and r < 64:
        return 2  # %10 -> COLPF1 (green bases)
    return 0      # %00 -> COLBK (black)


def lz_encode(data: bytes) -> bytes:
    """Byte-oriented LZSS + RLE:
      $00:       EOF
      $01..$7F:  copy c literal bytes
      $80..$BF:  RLE repeat next byte (c & $3F) + 3 times (3..66)
      $C0..$FF:  LZ backref len = (c & $3F) + 3 (3..66), next byte = dist (1..255)
    """
    out = bytearray()
    i = 0
    n = len(data)
    lit = bytearray()

    def flush_lit() -> None:
        nonlocal lit
        while lit:
            chunk = lit[:127]
            out.append(len(chunk))
            out.extend(chunk)
            lit = lit[127:]

    while i < n:
        r = 1
        while i + r < n and r < 66 and data[i + r] == data[i]:
            r += 1
        best_l = 0
        best_d = 0
        for d in range(1, min(255, i) + 1):
            l = 0
            while i + l < n and l < 66 and data[i + l] == data[i - d + l]:
                l += 1
            if l > best_l:
                best_l = l
                best_d = d
        if r >= 3 and r >= best_l:
            flush_lit()
            out.append(0x80 | (r - 3))
            out.append(data[i])
            i += r
        elif best_l >= 3:
            flush_lit()
            out.append(0xC0 | (best_l - 3))
            out.append(best_d)
            i += best_l
        else:
            lit.append(data[i])
            i += 1
    flush_lit()
    out.append(0)
    return bytes(out)


def lz_decode(enc: bytes) -> bytes:
    out = bytearray()
    i = 0
    while i < len(enc):
        c = enc[i]
        i += 1
        if c == 0:
            break
        if c < 0x80:
            out.extend(enc[i : i + c])
            i += c
        elif c < 0xC0:
            cnt = (c & 0x3F) + 3
            out.extend([enc[i]] * cnt)
            i += 1
        else:
            cnt = (c & 0x3F) + 3
            dist = enc[i]
            i += 1
            for _ in range(cnt):
                out.append(out[-dist])
    return bytes(out)


def load_nodes() -> list[tuple[int, int]]:
    nodes: list[tuple[int, int]] = []
    for raw in (UI / "cpc_map_nodes.txt").read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        x_s, y_s = line.split()
        nodes.append((int(x_s), int(y_s)))
    if len(nodes) != 8:
        raise SystemExit(f"Expected 8 nodes in cpc_map_nodes.txt, got {len(nodes)}")
    return nodes


def pack_splat_8x16(path: Path) -> bytes:
    im = Image.open(path).convert("RGBA")
    if im.size != (16, 16):
        raise SystemExit(f"Expected {path.name} 16x16, got {im.size}")
    px = im.load()
    out = bytearray()
    for y in range(16):
        b = 0
        for x in range(8):
            a0 = px[2 * x, y][3]
            a1 = px[2 * x + 1, y][3]
            if a0 >= 128 or a1 >= 128:
                b |= 1 << (7 - x)
        out.append(b)
    return bytes(out)


def pack_1bpp_8px(path: Path, x0: int, h: int) -> bytes:
    im = Image.open(path).convert("RGBA")
    px = im.load()
    out = bytearray()
    for y in range(h):
        b = 0
        for dx in range(8):
            if px[x0 + dx, y][3] >= 128:
                b |= 1 << (7 - dx)
        out.append(b)
    return bytes(out)


def write_preview(
    raw: bytes,
    nodes: list[tuple[int, int, int, int, int, int, int]],
    splat: bytes,
    arrow0: bytes,
    arrow1: bytes,
    here_cols: tuple[bytes, bytes, bytes],
) -> None:
    pal = [
        (0, 0, 0),       # 0: black
        (140, 44, 16),   # 1: COLPF0 rust craters
        (56, 200, 56),   # 2: COLPF1 green bases
        (220, 44, 44),   # 3: COLPF2 red splats
        (255, 255, 255), # 4: P0 white arrow
    ]
    grid = [[0] * MAP_W for _ in range(32 + MAP_H)]
    for y in range(MAP_H):
        for cx in range(40):
            b = raw[y * 40 + cx]
            for dx in range(4):
                grid[32 + y][cx * 4 + dx] = (b >> ((3 - dx) * 2)) & 3

    for k in range(3):
        sx, sy = nodes[k][0], nodes[k][1]
        for r in range(16):
            row_b = splat[r]
            for dx in range(8):
                if (row_b >> (7 - dx)) & 1:
                    if 0 <= sx + dx < MAP_W and 0 <= sy + r < MAP_H:
                        grid[32 + sy + r][sx + dx] = 3

    _, _, side, ax, ay, tx, ty = nodes[3]
    arr = arrow0 if side == 0 else arrow1
    for r in range(8):
        for dx in range(8):
            if (arr[r] >> (7 - dx)) & 1:
                if 0 <= ax + dx < MAP_W and 0 <= ay + r < MAP_H:
                    grid[32 + ay + r][ax + dx] = 4
    for col_i, col_bytes in enumerate(here_cols):
        for r in range(16):
            for dx in range(8):
                if (col_bytes[r] >> (7 - dx)) & 1:
                    px_x = tx + col_i * 8 + dx
                    if 0 <= px_x < MAP_W and 0 <= ty + r < MAP_H:
                        grid[32 + ty + r][px_x] = 3

    pv = Image.new("RGB", (320, 200))
    pv_px = pv.load()
    for y in range(200):
        for x in range(MAP_W):
            c = pal[grid[y][x]]
            pv_px[2 * x, y] = c
            pv_px[2 * x + 1, y] = c
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    pv.save(PREVIEW)


def main() -> None:
    im = Image.open(UI / "cpc_map.png").convert("RGB")
    if im.size != (320, MAP_H):
        raise SystemExit(f"Expected cpc_map.png 320x{MAP_H}, got {im.size}")
    px = im.load()

    raw = bytearray()
    for y in range(MAP_H):
        for cx in range(40):
            b = 0
            for dx in range(4):
                c = rgb_to_mode_e(px[(cx * 4 + dx) * 2, y])
                b |= c << ((3 - dx) * 2)
            raw.append(b)

    top_raw = bytes(raw[: TOP_LINES * 40])
    bot_raw = bytes(raw[TOP_LINES * 40 :])
    top_lz = lz_encode(top_raw)
    bot_lz = lz_encode(bot_raw)

    if lz_decode(top_lz) != top_raw:
        raise SystemExit("LZ self-check failed on top_raw")
    if lz_decode(bot_lz) != bot_raw:
        raise SystemExit("LZ self-check failed on bot_raw")

    splat = pack_splat_8x16(UI / "WISPLAT_160.png")
    arrow0 = pack_1bpp_8px(UI / "WIURH0_160.png", 0, 8)
    arrow1 = pack_1bpp_8px(UI / "WIURH1_160.png", 0, 8)
    here0 = pack_1bpp_8px(UI / "WIURHT_160.png", 0, 16)
    here1 = pack_1bpp_8px(UI / "WIURHT_160.png", 8, 16)
    here2 = pack_1bpp_8px(UI / "WIURHT_160.png", 16, 16)

    nodes_out: list[tuple[int, int, int, int, int, int, int]] = []
    for x_png, y_png in load_nodes():
        nx = x_png // 2
        ny = y_png
        splat_x = max(0, min(152, nx - 4))
        splat_y = max(0, min(152, ny - 8))
        side = 0 if nx + 32 <= 160 else 1
        if side == 0:
            arrow_x = nx
            text_x = nx + 8
        else:
            arrow_x = max(0, nx - 8)
            text_x = max(0, arrow_x - 24)
        arrow_y = max(0, ny - 8)
        text_y = max(0, ny - 10)
        for v in (splat_x, arrow_x, text_x):
            assert 0 <= v < 160, f"X out of range: {v}"
        for v in (splat_y, arrow_y, text_y):
            assert 0 <= v < 168, f"Y out of range: {v}"
        nodes_out.append((splat_x, splat_y, side, arrow_x, arrow_y, text_x, text_y))

    pars: list[int] = []
    names: list[str] = []
    for i in range(1, 9):
        m = json.loads((MAPS / f"e1m{i}.json").read_text(encoding="utf-8"))
        pars.append(int(m.get("parSeconds", 60)))
        names.append(str(m.get("name", f"E1M{i}")))

    write_preview(raw, nodes_out, splat, arrow0, arrow1, (here0, here1, here2))

    lines = [
        "; Auto-generated by tools/a8_geninter.py — do not edit",
        "!macro a8_inter_tables {",
        "inter_splat_x\t!byte " + ",".join(str(n[0]) for n in nodes_out),
        "inter_splat_y\t!byte " + ",".join(str(n[1]) for n in nodes_out),
        "inter_arrow_side\t!byte " + ",".join(str(n[2]) for n in nodes_out),
        "inter_arrow_x\t!byte " + ",".join(str(n[3]) for n in nodes_out),
        "inter_arrow_y\t!byte " + ",".join(str(n[4]) for n in nodes_out),
        "inter_text_x\t!byte " + ",".join(str(n[5]) for n in nodes_out),
        "inter_text_y\t!byte " + ",".join(str(n[6]) for n in nodes_out),
        "",
        "inter_spr_splat",
        fmt_bytes(splat),
        "inter_spr_arrow0",
        fmt_bytes(arrow0),
        "inter_spr_arrow1",
        fmt_bytes(arrow1),
        "inter_spr_here0",
        fmt_bytes(here0),
        "inter_spr_here1",
        fmt_bytes(here1),
        "inter_spr_here2",
        fmt_bytes(here2),
        "",
        "inter_par_lo\t!byte " + ",".join(f"<{p}" for p in pars),
        "inter_par_hi\t!byte " + ",".join(f">{p}" for p in pars),
        "inter_name_lo\t!byte " + ",".join(f"<inter_nm_{i}" for i in range(1, 9)),
        "inter_name_hi\t!byte " + ",".join(f">inter_nm_{i}" for i in range(1, 9)),
    ]
    for i, nm in enumerate(names, 1):
        clean = nm.replace('"', "").lower()
        lines.append(f'inter_nm_{i}\t!text "{clean}",0')
    lines.extend([
        "}",
        "",
        "!macro a8_inter_map_rle {",
        "inter_map_top",
        fmt_bytes(top_lz),
        "inter_map_bot",
        fmt_bytes(bot_lz),
        "}",
    ])

    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(
        f"Wrote {OUT.relative_to(ROOT)} (top_lz={len(top_lz)} B, bot_lz={len(bot_lz)} B, "
        f"preview={PREVIEW.relative_to(ROOT)})"
    )


if __name__ == "__main__":
    main()
