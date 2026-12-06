#!/usr/bin/env python3
"""Apple IIe build, work in progress: assembles the menu, and the game into its three segments,
routes every call between main and auxiliary memory through a thunk, and reports the
fit and writes build/a2/doomapple.dsk (src/a2/README.md).

    python tools/build_a2.py        (after build-bbc.bat: borrows its generated includes)

ACME runs in build/a2/game with -DPLATFORM=3 -I src. Outputs there: low.bin ($1540),
main.bin ($6000), aux.bin ($2000, auxiliary memory), thunks.bin ($DF00), menu.bin ($6000).

A thunk is in the language card, so the bank switch does not move the code under it.
It keeps A, X, Y and the flags both ways (soft switch stores change none of them).
Only absolute jsr / jmp in the assembled listing are patched: calls made through
pointers, self-modified operands, and data reached across the banks are not.
"""
from __future__ import annotations

import os
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import a2_genmap  # noqa: E402
import a2_menu  # noqa: E402
from gen_bbc_face import LOOKS, load as load_face  # noqa: E402
from genaisymbols import REQUIRED as AI_SYMS  # noqa: E402
from mkdsk import write_boot_disk  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
OUT = ROOT / "build" / "a2" / "game"
BBC = ROOT / "build" / "bbc"
MENU_BASE = 0x6000  # menu.asm
AI_OUT = OUT / "enemies"
DOS = ["poss", "baron", "pinky", "imp"]  # genaibanks.py order
AUX_CARD = 0xD000  # auxiliary language card, bank 1 (a2auxstubs.asm LoadPrg)

# RAMRD off/on = $C002/$C003, RAMWRT off/on = $C004/$C005
SWITCH = {"aux": (0xC003, 0xC005), "main": (0xC002, 0xC004)}


def acme() -> str:
    exe = os.environ.get("ACME") or shutil.which("acme") or r"C:\app\acme\acme.exe"
    if not Path(exe).is_file():
        sys.exit("ACME not found: set ACME (setup-env.bat)")
    return exe


def run_acme(src: str, *args: str) -> None:
    r = subprocess.run([acme(), "-DPLATFORM=3", "-I", str(SRC), "-v0", *args, str(SRC / src)],
                       cwd=OUT, capture_output=True, text=True)
    msg = "\n".join(ln for ln in (r.stdout + r.stderr).splitlines() if "Output file already chosen" not in ln)
    if msg.strip():
        print(msg)
    if r.returncode:
        sys.exit(f"acme {src} failed")


def strip_a8_maps() -> None:
    """Keep each A8 map's packed map: the Apple prefix is shared (as build_bbc.py)."""
    (OUT / "maps_raw").mkdir(parents=True, exist_ok=True)
    for i in range(1, 9):
        body = (ROOT / "maps" / f"e1m{i}.prg").read_bytes()[2:]
        ov, rel = struct.unpack_from("<HH", body, 0)
        if ov and rel and 4 + ov + rel <= len(body):
            body = body[4 + ov + rel:]
        (OUT / "maps_raw" / f"e1m{i}.prg").write_bytes(b"\0\0" + body)


def assemble_game() -> None:
    """Assemble, build the map prefix from the smc_N sites, repeat until its size settles."""
    prefix_asm = OUT / "bbc" / "level_prefix.asm"
    for _ in range(3):
        before = prefix_asm.read_text()
        run_acme("dooma2.asm", "--vicelabels", "game.lbl", "-r", "game.rpt", "-o", "game.bin", "-f", "plain")
        lab = labels()
        image = (OUT / "game.bin").read_bytes()
        flat = bytearray(0x10000)
        for seg, phys in (("seg_lo", "seg_lo"), ("seg_main", "seg_main"), ("seg_aux", "phys_aux")):
            n, off = lab[seg + "_end"] - lab[seg], lab[phys] - lab["seg_lo"]
            flat[lab[seg]:lab[seg] + n] = image[off:off + n]
        (OUT / "game_flat.prg").write_bytes(b"\0\0" + bytes(flat))
        subprocess.run([sys.executable, str(ROOT / "tools" / "mkreloc.py"), str(OUT / "game_flat.prg"),
                        "--labels", str(OUT / "game.lbl"), "--overlay", str(OUT / "overlay.bin"),
                        "--overlay-lbl", str(OUT / "overlay.lbl"), "--prefix-asm", str(prefix_asm),
                        "--map-in", str(OUT / "maps_raw"), "--map-out", str(OUT / "maps"),
                        "--single-prefix", str(OUT / "prefix.bin")], cwd=ROOT, check=True)
        if prefix_asm.read_text() == before:
            return
    sys.exit("level_prefix.asm did not settle")


def write_data(lab: dict[str, int]) -> None:
    """tables.bin ($0800, both banks), edata.bin, store.bin (auxiliary $6000, a2auxstubs.asm)."""
    sqt = (ROOT / "sqt.prg").read_bytes()[2:][:0x800]
    tab = (ROOT / "tab.prg").read_bytes()[2:]
    alog, log, rest = tab[0:512], tab[512:768], tab[768:]  # rest = sin 320, invzl, invzh (FOCAL 100)
    tables = sqt + alog[256:512] + log + rest + alog[0:256]
    if len(tables) != lab["A2_TABLES_END"] - lab["sqlo"]:
        sys.exit(f"tables are {len(tables)} bytes")
    (OUT / "tables.bin").write_bytes(tables)
    (OUT / "edata.bin").write_bytes((ROOT / "enemydata.prg").read_bytes()[2:])

    # Two regions of auxiliary memory: $6000 (directory first) and the language card.
    base = lab["STORE_BASE"]
    regions = [[base, 0xC000, bytearray()], [AUX_CARD, 0x10000, bytearray()]]
    prefix = (OUT / "prefix.bin").read_bytes()
    files = [(dos.upper(), 0, (AI_OUT / f"{dos}.prg").read_bytes()[2:]) for dos in DOS]
    files += [(f"E1M{i}", 1, (OUT / "maps" / f"e1m{i}.prg").read_bytes()[2:]) for i in range(1, 9)]
    head_len = 5 + 14 * len(files)
    where = {}
    # Largest first, each whole in the first region with room.
    for name, data in sorted([("", prefix), *((f[0], f[2]) for f in files)], key=lambda f: -len(f[1])):
        for i, (start, top, body) in enumerate(regions):
            at = start + (head_len if i == 0 else 0) + len(body)
            if at + len(data) <= top:
                where[name] = at
                body += data
                break
        else:
            sys.exit(f"level store full at {name or 'the prefix'} ({len(data)} bytes)")
    head = struct.pack("<HHB", where[""], len(prefix), len(files))
    for name, flags, data in files:
        head += name.encode("ascii").ljust(8, b"\0") + struct.pack("<BBHH", flags, 0, where[name], len(data))
    (OUT / "store.bin").write_bytes(head + regions[0][2])
    (OUT / "store2.bin").write_bytes(regions[1][2])
    free = [top - start - len(body) - (head_len if i == 0 else 0)
            for i, (start, top, body) in enumerate(regions)]
    print(f"store: {len(files)} files, free {free[0]} at ${base:04X}, {free[1]} in the aux language card")


def assemble_menu() -> None:
    """menu.bin: the menu alone (menu.asm + a2/a2menuhw.asm), loaded before any game code."""
    a2_menu.write(OUT)
    tool("gen_menu_text.py", "--a2")
    run_acme("menu.asm", "--vicelabels", "menu.lbl", "-r", "menu.rpt", "-o", "menu.bin", "-f", "plain")


def chunk_rows(chunks) -> tuple[list[str], bytes]:
    """a2boot.asm chunk list rows and the disk bytes, for (bank, address, bytes)."""
    data = bytearray()
    rows = []
    for bank, at, body in chunks:
        if at & 0xFF:
            sys.exit(f"chunk at ${at:04X} is not page aligned")
        pages = (len(body) + 255) // 256
        if bank == 0 and at < 0x5000 and at + pages * 256 > 0x4000:
            sys.exit(f"chunk ${at:04X} overlaps the boot loader's track buffer $4000-$4FFF")
        rows.append(f"\t!byte {bank}, ${at >> 8:02x}, {pages}")
        data += body.ljust(pages * 256, b"\0")
    return rows, bytes(data)


def write_disk(lab: dict[str, int]) -> None:
    """build/a2/doomapple.dsk: the loader (a2boot.asm), the menu from track 1, then the game's
    memory image from the next free track, both in chunks."""
    def read(name):
        return (OUT / name).read_bytes()

    tables, low = read("tables.bin"), read("low.bin")
    resident = tables + b"\0" * (lab["seg_lo"] - lab["sqlo"] - len(tables)) + low
    edata_at = lab["ENEMY_DATA_BASE"]
    # (bank, address, bytes). Page $08 goes last of all: the ROM compares its sector count
    # with $0800 and returns through $0801, so no read may follow it.
    chunks = [(2, lab["THUNK_BASE"], read("thunks.bin")),
              (2, edata_at & 0xFF00, bytes(edata_at & 0xFF) + read("edata.bin")),
              (0, lab["seg_main"], read("main.bin")),
              (1, lab["sqlo"], tables),
              (1, lab["seg_aux"], read("aux.bin")),
              (1, lab["STORE_BASE"], read("store.bin")),
              (1, a2_genmap.A_BASE, read("a2map_a.bin")),
              (1, a2_genmap.B_BASE & 0xFF00, tables[a2_genmap.B_BASE - 0x40 - lab["sqlo"]:a2_genmap.B_BASE - lab["sqlo"]]
               + read("a2map_b.bin")),  # the page's first 64 bytes are the last of the tables
              (3, AUX_CARD, read("store2.bin")),
              (0, lab["sqlo"] + 256, resident[256:]),
              (0, lab["sqlo"], resident[:256])]
    menu = read("menu.bin")
    menu_rows, menu_data = chunk_rows([(0, MENU_BASE, menu)])
    # the loader goes on from the next track, so the game's data starts on a fresh one
    menu_data = menu_data.ljust((len(menu_data) + 4095) // 4096 * 4096, b"\0")
    rows, data = chunk_rows(chunks)
    (OUT / "boot_cfg.asm").write_text(
        f"; Generated by tools/build_a2.py\nSTART = ${lab['start']:04x}\nMENU_START = ${MENU_BASE:04x}\n"
        + "".join(f"!macro {name} {{\n" + "\n".join(r) + "\n}\n"
                  for name, r in (("menu_chunk_list", menu_rows), ("chunk_list", rows))), encoding="utf-8")
    run_acme("a2/a2boot.asm", "-o", "boot.bin", "-f", "plain")
    disk = OUT.parent / "doomapple.dsk"
    write_boot_disk(disk, read("boot.bin"), menu_data + data)
    menu_tracks, game_tracks = len(menu_data) // 4096, (len(data) + 4095) // 4096
    print(f"Wrote {disk}: menu {len(menu)} bytes ({menu_tracks} tracks), game {len(data)} bytes "
          f"({game_tracks} tracks), {34 - menu_tracks - game_tracks} tracks free")


def convert_sprites() -> None:
    """build/a2/game copies of the A8 sprite rects as ink masks (a2/a2blit.asm).

    A rect is a run of hex !byte lines after a label: x_byte, y, w, h, then w*h bytes
    of four 2-bit pixels. Each becomes a nibble, bit p = pixel p (0 leftmost) is ink.
    Gun bodies are inverted (ink %00); flashes and splats are ink where non-zero.
    ACME finds these copies first.
    """
    hexline = re.compile(r"^\t!byte\s+(\$[0-9a-fA-F]{2}(?:\s*,\s*\$[0-9a-fA-F]{2})*)\s*$")
    for name in ("weapon_spr.asm", "splat_spr.asm", "enemy_muzzle.asm"):
        lines = (SRC / name).read_text(encoding="utf-8").splitlines()
        out, i, label, nrect = list(lines), 0, "", 0
        while i < len(lines):
            j, data = i, []
            while j < len(lines) and (m := hexline.match(lines[j])):
                data += [int(v.strip()[1:], 16) for v in m.group(1).split(",")]
                j += 1
            if j == i:
                if m := re.match(r"(spr_\w+)", lines[i]):
                    label = m.group(1)
                i += 1
                continue
            if len(data) >= 4 and len(data) == 4 + data[2] * data[3]:
                body = name == "weapon_spr.asm" and "muzzle" not in label
                conv = data[:4] + [sum(1 << p for p in range(4)
                                       if ((b >> (6 - 2 * p) & 3) == 0) == body) for b in data[4:]]
                k = 0
                for ln in range(i, j):
                    n = len(hexline.match(lines[ln]).group(1).split(","))
                    out[ln] = "\t!byte " +",".join(f"${v:02x}" for v in conv[k:k + n])
                    k += n
                nrect += 1
            i = j
        if not nrect:
            sys.exit(f"{name}: no sprite rects found")
        text = "\n".join(["; Ink masks (tools/build_a2.py convert_sprites)", *out, ""])
        (OUT / name).write_text(text, encoding="utf-8")


def hud_assets() -> None:
    """a2font.bin and a2face.asm for a2/a2hud.asm: hi-res bytes, bit 0 = left dot.

    Font: the UI font's glyphs 32..127 without their leftmost column (7 dots a cell).
    Face: the BBC's 32x24 art without 2 blank columns each side (4 cells of 7), as rows
    head, eyes left / centre / right, mouth; each row is 4 cells of 8 bytes.
    """
    def dots(bits):
        return sum(1 << i for i, v in enumerate(bits) if v)

    fnt = a2_menu.ui_font()
    (OUT / "a2font.bin").write_bytes(bytes(dots((b >> (6 - i)) & 1 for i in range(7)) for b in fnt))
    frames = {n: load_face(n) for n in LOOKS}
    centre = frames["centre"]
    if any(r[x] for f in frames.values() for r in f for x in (0, 1, 30, 31)):
        sys.exit("face art uses its outer 2 columns, which a2hud drops")
    rows = [centre[0:8]] + [frames[n][8:16] for n in LOOKS] + [centre[16:24]]
    lines = ["; Generated by tools/build_a2.py hud_assets", "face_gfx"]
    for row in rows:
        data = [dots(line[2 + c * 7:9 + c * 7]) for c in range(4) for line in row]
        lines.append("\t!byte " + ",".join(f"${v:02x}" for v in data))
    (OUT / "a2face.asm").write_text("\n".join(lines) + "\n", encoding="ascii")


def assemble() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, str(ROOT / "tools" / "gena2linebodies.py")], check=True)
    # Starting values from the BBC build: the map prefix and the bank sizes are both
    # included by the game and rewritten below.
    for rel in ("bbc/level_prefix.asm", "enemy_sizes.asm"):
        if (OUT / rel).is_file():
            continue
        if not (BBC / rel).is_file():
            sys.exit(f"{BBC / rel} missing: run build-bbc.bat first")
        (OUT / rel).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(BBC / rel, OUT / rel)
    # genenemies.py writes the metadata labels as numbers in the low BSS; move them with it.
    # (ACME searches the build directory before -I src.)
    text = (SRC / "enemy_data.asm").read_text(encoding="utf-8")
    moved = re.sub(r"^(\w+\s*=\s*\$0[78][0-9a-fA-F]{2})", r"\1 + LOW_OFF", text, flags=re.M)
    (OUT / "enemy_data.asm").write_text(moved, encoding="utf-8")
    run_acme("overlay.asm", "--vicelabels", "overlay.lbl", "-o", "overlay.bin", "-f", "plain")
    strip_a8_maps()
    convert_sprites()
    hud_assets()
    a2_genmap.write(OUT)
    assemble_menu()
    assemble_game()


def tool(*args: str) -> None:
    subprocess.run([sys.executable, str(ROOT / "tools" / args[0]), *args[1:]], cwd=ROOT, check=True)


def build_ai_banks(lab: dict[str, int], in_main, thunk_from_aux) -> bool:
    """The four enemy banks (heap, language card), called with auxiliary memory on.

    Game symbols they use: auxiliary ones direct, main ones through a thunk.
    Returns True if the bank sizes changed, so the game must be assembled again.
    """
    used = set()
    for dos in DOS:
        used |= set(re.findall(r"\w+", re.sub(r";.*", "", (SRC / f"ai_{dos}.asm").read_text())))
    lines = ["; Generated by tools/build_a2.py: game entries for the AI banks"]
    for name in AI_SYMS:
        value = lab.get(name, 0)
        if name in used:
            if name not in lab:
                sys.exit(f"AI banks use {name}, which the game does not define")
            if in_main(value):
                value = thunk_from_aux(value)
        lines.append(f"{name}	= ${value:04x}")
    (OUT / "ai_game_syms.asm").write_text("\n".join(lines) + "\n", encoding="utf-8")
    AI_OUT.mkdir(parents=True, exist_ok=True)
    for dos in DOS:
        run_acme(f"ai_{dos}.asm", "--vicelabels", f"enemies/ai_{dos}.lbl", "-o", f"enemies/ai_{dos}.bin",
                 "-f", "plain")
    link = f"${lab['AI_LINK_BASE']:04X}"
    sizes = OUT / "enemy_sizes.asm"
    before = sizes.read_text()
    tool("genaimeta.py", "--in", str(AI_OUT), "--link", link)
    tool("genaibanks.py", "--in", str(AI_OUT), "--out", str(AI_OUT), "--sizes", str(sizes))
    tool("checkaibanks.py", "--in", str(AI_OUT), "--out", str(AI_OUT), "--link", link)
    return sizes.read_text().split("\n", 1)[1] != before.split("\n", 1)[1]


def labels() -> dict[str, int]:
    text = (OUT / "game.lbl").read_text()
    return {m.group(2): int(m.group(1), 16) for m in re.finditer(r"al C:([0-9a-fA-F]+) \.(\S+)", text)}


def calls(lab):
    """(address of the jsr/jmp, target) for every absolute call in the listing."""
    line = re.compile(r"\s*\d+\s+([0-9a-f]{4}) ((?:20|4c)[0-9a-fx]{4})\s+(?:[.\w]+\s+)?(jsr|jmp)\s", re.I)
    for ln in (OUT / "game.rpt").read_text(encoding="latin-1").splitlines():
        if m := line.match(ln):
            yield int(m.group(1), 16), m.group(3).lower()


def data_refs():
    """(listing address, operand) of every absolute data instruction."""
    line = re.compile(r"\s*\d+\s+([0-9a-f]{4}) [0-9a-f]{2}([0-9a-f]{2})([0-9a-f]{2})\s+(?:[.\w]+\s+)?"
                      r"(adc|and|asl|bit|cmp|cpx|cpy|dec|eor|inc|lda|ldx|ldy|lsr|ora|rol|ror|sbc|sta|stx|sty)\s", re.I)
    for ln in (OUT / "game.rpt").read_text(encoding="latin-1").splitlines():
        if m := line.match(ln):
            yield int(m.group(1), 16), int(m.group(3) + m.group(2), 16)


def main() -> int:
    assemble()
    lab = labels()
    image = bytearray((OUT / "game.bin").read_bytes())
    base = lab["seg_lo"]
    segs = {s: (lab[f"seg_{s}"], lab[f"seg_{s}_end"]) for s in ("lo", "main", "aux")}
    phys = {"lo": lab["seg_lo"] - base, "main": lab["seg_main"] - base, "aux": lab["phys_aux"] - base}

    def segment_of(a):
        return next((s for s, (lo, hi) in segs.items() if lo <= a < hi), None)

    def side(s):
        return "aux" if s == "aux" else "main"

    names: dict[int, str] = {}
    for n, a in lab.items():
        if not n.startswith(("mod_", "seg_", "smc_", ".")):
            names.setdefault(a, n)

    thunks: dict[int, int] = {}
    code = bytearray()
    patched = {"main": 0, "aux": 0}
    back_to: dict[str, int] = {}
    for caller, (_, switches) in (("main", (0, SWITCH["main"])), ("aux", (0, SWITCH["aux"]))):
        back_to[caller] = lab["THUNK_BASE"] + len(code)
        for sw in switches:
            code += bytes((0x8D, sw & 255, sw >> 8))
        code.append(0x60)
    def thunk(target, here, there):
        if target not in thunks:
            thunks[target] = lab["THUNK_BASE"] + len(code)
            for sw in SWITCH[there]:
                code.extend((0x8D, sw & 255, sw >> 8))
            back = back_to[here]
            code.extend((0x20, target & 255, target >> 8, 0x4C, back & 255, back >> 8))
        return thunks[target]

    # The listing gives physical addresses: for the !pseudopc aux segment they run on
    # from phys_aux, not from AUX_BASE.
    aux_len = segs["aux"][1] - segs["aux"][0]
    for at, op in calls(lab):
        if lab["phys_aux"] <= at < lab["phys_aux"] + aux_len:
            here, at = "aux", at - lab["phys_aux"] + lab["seg_aux"]
        elif (here := segment_of(at)) not in ("lo", "main"):
            continue
        off = phys[here] + at - segs[here][0]
        if image[off] != (0x20 if op == "jsr" else 0x4C):
            sys.exit(f"listing and image disagree at ${at:04X}")
        target = image[off + 1] | image[off + 2] << 8
        there = segment_of(target)
        if there is None or side(there) == side(here):
            continue
        t = thunk(target, side(here), side(there))
        image[off + 1], image[off + 2] = t & 255, t >> 8
        patched[side(here)] += 1

    if build_ai_banks(lab, lambda a: segment_of(a) in ("lo", "main"),
                      lambda a: thunk(a, "aux", "main")):
        print("enemy bank sizes changed: assembling again")
        return main()

    mods = sorted((a, n[4:]) for n, a in lab.items() if n.startswith("mod_"))

    def module(a):
        return next((n for at, n in reversed(mods) if at <= a), "?")

    crossing: dict[str, set[str]] = {}
    for at, target in data_refs():
        if lab["STORE_BASE"] <= target < lab["STORE_ENT"]:
            continue  # LoadPrg reading its own directory, in aux
        if lab["phys_aux"] <= at < lab["phys_aux"] + aux_len:
            at = at - lab["phys_aux"] + lab["seg_aux"]
            # aux sees its own $0200-$BFFF: main code and variables are out of reach
            bad = segment_of(target) in ("lo", "main")
        elif segment_of(at) in ("lo", "main"):
            bad = segment_of(target) == "aux" and module(at) != "clear"  # clear writes the screen
        else:
            continue
        if bad:
            crossing.setdefault(f"{module(at)} -> {module(target)}", set()).add(names.get(target, f"${target:04X}"))
    print(f"direct data references across the banks (to fix): {sum(map(len, crossing.values()))}")
    for k, v in sorted(crossing.items()):
        print(f"  {k}: {' '.join(sorted(v))}")

    room = lab["THUNK_END"] - lab["THUNK_BASE"]
    for s, (lo, hi) in segs.items():
        (OUT / ("low.bin" if s == "lo" else f"{s}.bin")).write_bytes(image[phys[s]:phys[s] + hi - lo])
    (OUT / "thunks.bin").write_bytes(code)
    write_data(lab)
    write_disk(lab)

    limits = {"lo": 0x2000, "main": 0xC000, "aux": 0x6000}
    over = False
    for s, (lo, hi) in segs.items():
        free = limits[s] - hi
        over |= free < 0
        print(f"{s:5} ${lo:04X}-${hi:04X} {hi - lo:6}  free {free}")
    print(f"thunks ${lab['THUNK_BASE']:04X} {len(code):5}  free {room - len(code)}: {len(thunks)} targets, "
          f"{patched['main']} calls from main, {patched['aux']} from aux")
    print(f"heap ${lab['THUNK_END']:04X}-${lab['HEAP_LIM']:04X} {lab['HEAP_LIM'] - lab['THUNK_END']}")
    over |= len(code) > room
    if over:
        print("GATE: a segment does not fit", file=sys.stderr)
    return 1 if over else 0


if __name__ == "__main__":
    raise SystemExit(main())
