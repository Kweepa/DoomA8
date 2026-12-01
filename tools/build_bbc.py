#!/usr/bin/env python3
"""BBC Master 128 build: doombbc.ssd (project root) from the shared A8 sources.

    python tools/build_bbc.py [--no-a8]

Runs the A8 build first (tables, font, maps, poses, sounds are its outputs), then:
  1. src/bbc/_bbcline_bodies.asm (genbbclinebodies.py)
  2. overlay.asm, the GAME label pass, ai_game_syms, the four AI banks linked at
     $E000, genaimeta / genaibanks / checkaibanks, all with -DPLATFORM=2 into build/bbc
  3. src/doombbc.asm, a flat 64K image of its segments, mkreloc (single shared
     prefix), and the reloc reassemble until bbc/level_prefix.asm is stable
  4. the HAZEL image (tables + HAZEL code), SWR data banks 5-7 with a directory
     (maps, shared prefix, enemy banks), the boot loader, and the .ssd
  5. the memory gate (segment ends, heap vs. worst level, ZP $F0-$FF unused)

ACME runs in build/bbc with -I src, so BBC-generated includes there
(ai_game_syms.asm, enemy_sizes.asm, bbc/level_prefix.asm) shadow the A8 ones.
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
TOOLS = ROOT / "tools"
OUT = ROOT / "build" / "bbc"
EN_OUT = OUT / "enemies"
sys.path.insert(0, str(TOOLS))
from mkssd import SsdFile, write_ssd  # noqa: E402

DOS = ["poss", "baron", "pinky", "imp"]
AI_LINK = 0xE000
LOCODE = 0x0E00
SWR_DIR = 0x8000
BANK7_DATA_END = 0x8D00  # bbcmem.asm B7_DATA_END: quicksave / MOS-call areas above
DATA_BANKS = [(5, 0xC000), (6, 0xC000), (7, BANK7_DATA_END)]
HZ_TABLES = {  # mem.asm / bbcmem.asm placements, checked against game.lbl
    "sqlo": 0xC000, "ALOGHI": 0xC800, "LOGTAB": 0xC900, "SINTAB": 0xCA00,
    "invzl": 0xCB40, "invzh": 0xCBC0, "ALOGTAB": 0xCC40,
}


def find_acme() -> str:
    env = os.environ.get("ACME")
    if env and Path(env).is_file():
        return env
    found = shutil.which("acme")
    if found:
        return found
    default = Path(r"C:\app\acme\acme.exe")
    if default.is_file():
        return str(default)
    sys.exit("ACME not found: set ACME (setup-env.bat)")


ACME = find_acme()


def acme(src: str, out: Path | None, labels: Path | None = None, fmt: str = "plain") -> None:
    args = [ACME, "-DPLATFORM=2", "-I", str(SRC), "-v0", *os.environ.get("BBC_DEFS", "").split()]
    if labels:
        args += ["--vicelabels", str(labels)]
    args += ["-o", str(out) if out else os.devnull, "-f", fmt, str(SRC / src)]
    r = subprocess.run(args, cwd=OUT, capture_output=True, text=True)
    msg = "\n".join(ln for ln in (r.stdout + r.stderr).splitlines() if "Output file already chosen" not in ln)
    if r.returncode != 0:
        sys.exit(f"acme {src} failed:\n{msg}")
    if msg.strip():
        print(msg)


def tool(*args: str) -> None:
    subprocess.run([sys.executable, str(TOOLS / args[0]), *args[1:]], cwd=ROOT, check=True)


def labels(path: Path) -> dict[str, int]:
    return {m.group(2): int(m.group(1), 16)
            for m in re.finditer(r"al C:([0-9a-fA-F]+) \.(\S+)", path.read_text())}


def payload(prg: Path) -> bytes:
    return prg.read_bytes()[2:]


SPRITE_FILES = ["weapon_spr.asm", "splat_spr.asm", "enemy_muzzle.asm"]


def a8_to_mode5(b: int) -> int:
    """A8 mode E byte (pixel p = bits 7-2p, 6-2p) -> MODE 5 (pixel p = bits 7-p, 3-p)."""
    out = 0
    for p in range(4):
        hi = (b >> (7 - 2 * p)) & 1
        lo = (b >> (6 - 2 * p)) & 1
        out |= hi << (7 - p) | lo << (3 - p)
    return out


def convert_sprites() -> None:
    """build/bbc copies of the A8 sprite rects with MODE 5 bit order.

    A rect is a run of hex !byte lines after a label: x_byte, y, w, h, then w*h
    bytes. Only runs whose length matches their own header are converted; pointer
    tables and anything else pass through untouched. ACME finds these first (cwd).
    """
    hexline = re.compile(r"^\t!byte\s+(\$[0-9a-fA-F]{2}(?:\s*,\s*\$[0-9a-fA-F]{2})*)\s*$")
    for name in SPRITE_FILES:
        lines = (SRC / name).read_text(encoding="utf-8").splitlines()
        out = list(lines)
        i = 0
        nrect = 0
        while i < len(lines):
            j = i
            data: list[int] = []
            while j < len(lines) and (m := hexline.match(lines[j])):
                data += [int(v.strip()[1:], 16) for v in m.group(1).split(",")]
                j += 1
            if j > i:
                if len(data) >= 4 and len(data) == 4 + data[2] * data[3]:
                    conv = data[:4] + [a8_to_mode5(b) for b in data[4:]]
                    k = 0
                    for ln in range(i, j):
                        n = len(hexline.match(lines[ln]).group(1).split(","))
                        out[ln] = "\t!byte " + ",".join(f"${v:02x}" for v in conv[k:k + n])
                        k += n
                    nrect += 1
                i = j
            else:
                i += 1
        if nrect == 0:
            sys.exit(f"{name}: no sprite rects found")
        text = "; BBC MODE 5 bit order (tools/build_bbc.py convert_sprites)\n" + "\n".join(out) + "\n"
        (OUT / name).write_text(text, encoding="utf-8")


POKEY_CLK = 63921  # gensounds.py: AUDF = round(63921 / (2*hz) - 1)


def sn_table() -> None:
    """sn_tab.asm: SN76489 tone N for each A8 AUDF byte (4 MHz / 32 / f)."""
    lo, hi = [], []
    for audf in range(256):
        hz = POKEY_CLK / (2 * (audf + 1))
        n = max(1, min(1023, round(125000 / hz)))
        lo.append(n & 15)
        hi.append(n >> 4)
    rows = ["; Generated by tools/build_bbc.py - SN76489 N per A8 AUDF (N = 125000 / f)"]
    for name, vals in (("sn_lo", lo), ("sn_hi", hi)):
        rows.append(name)
        rows += ["\t!byte " + ",".join(f"${v:02x}" for v in vals[i:i + 16]) for i in range(0, 256, 16)]
    (OUT / "sn_tab.asm").write_text("\n".join(rows) + "\n", encoding="utf-8")


NL = chr(10)
TAB = chr(9)


# A8 colour byte -> BBC logical colour for the MODE 2 logo (0 black 1 red 3 yellow 4 blue 5 magenta;
# None = red/yellow checkerboard for the orange). Steve, 2026-11-30: pink as magenta.
LOGO_COLOUR = {0x00: 0, 0x06: 0, 0x42: 1, 0x24: 1, 0x26: None, 0x4A: 5, 0x1C: 3, 0x84: 4, 0x64: 4}


def logo_colour(a8: int, x: int, y: int) -> int:
    c = LOGO_COLOUR.get(a8, 0)
    if c is None:
        return 1 if (x + y) & 1 == 0 else 3
    return c


def mode2_byte(l0: int, l1: int) -> int:
    """Two MODE 2 pixels (logical colours < 8): left = bits 5,3,1, right = bits 4,2,0."""
    return ((l0 >> 2 & 1) << 5 | (l0 >> 1 & 1) << 3 | (l0 & 1) << 1
            | (l1 >> 2 & 1) << 4 | (l1 >> 1 & 1) << 2 | (l1 & 1))


def menu_data() -> None:
    """build/bbc/menu_title.asm: the A8 logo as MODE 2 cells. Each scanline's A8 colours
    (title_src_pf0/pf1/pf2) are baked into the pixels. Layout: per char row, 32 chars x 8 bytes."""
    text = (SRC / "menu_title.asm").read_text(encoding="utf-8")
    head, tail = text.split("menu_title_data", 1)

    def arr(name: str) -> list[int]:
        m = re.search(r"title_src_%s\s*\n((?:\s*!byte[^\n]*\n)+)" % name, text)
        return [int(v, 16) for v in re.findall(r"\$([0-9a-fA-F]{2})", m.group(1))]

    pf = [arr("pf0"), arr("pf1"), arr("pf2")]
    data = [int(v, 16) for v in re.findall(r"\$([0-9a-fA-F]{2})", tail)]
    assert len(data) == 896, f"menu_title_data {len(data)} bytes"
    w, h = 64, 56
    pix = [[0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            b = data[((y // 8) * 16 + x // 4) * 8 + y % 8]
            v = (b >> (6 - 2 * (x % 4))) & 3
            pix[y][x] = 0 if v == 0 else logo_colour(pf[v - 1][y], x, y)
    out = []
    for r in range(h // 8):
        for bx in range(w // 2):
            for line in range(8):
                y = r * 8 + line
                out.append(mode2_byte(pix[y][2 * bx], pix[y][2 * bx + 1]))
    rows = [head + "menu_title_data"]
    for i in range(0, len(out), 16):
        rows.append(TAB + "!byte " + ",".join(f"${v:02x}" for v in out[i:i + 16]))
    (OUT / "menu_title.asm").write_text(NL.join(rows) + NL, encoding="utf-8")


def font_bin() -> None:
    """UI font glyphs 32..127 (A8 mode 2 bytes = MODE 4 cells) for bbchud.asm."""
    fnt = payload(ROOT / "fnt.prg")
    (OUT / "bbcfont.bin").write_bytes(fnt[32 * 8:128 * 8])


def seed_includes() -> None:
    """First build: start from the A8 generated includes (rewritten below)."""
    for src, dst in (("ai_game_syms.asm", "ai_game_syms.asm"), ("enemy_sizes.asm", "enemy_sizes.asm"),
                     ("level_prefix.asm", "bbc/level_prefix.asm")):
        d = OUT / dst
        if not d.is_file():
            d.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(SRC / src, d)


def build_ai_banks() -> None:
    acme("doombbc.asm", None, OUT / "game-ai.lbl")
    tool("genaisymbols.py", "--labels", str(OUT / "game-ai.lbl"), "--out", str(OUT / "ai_game_syms.asm"))
    EN_OUT.mkdir(parents=True, exist_ok=True)
    for dos in DOS:
        acme(f"ai_{dos}.asm", EN_OUT / f"ai_{dos}.bin", EN_OUT / f"ai_{dos}.lbl")
    tool("genaimeta.py", "--in", str(EN_OUT), "--link", f"${AI_LINK:04X}")
    tool("genaibanks.py", "--in", str(EN_OUT), "--out", str(EN_OUT), "--sizes", str(OUT / "enemy_sizes.asm"))
    tool("checkaibanks.py", "--in", str(EN_OUT), "--out", str(EN_OUT), "--link", f"${AI_LINK:04X}")


def strip_a8_maps() -> None:
    """A8 maps carry the A8 prefix; keep the packed map (mkreloc adds nothing in single mode)."""
    raw = OUT / "maps_raw"
    raw.mkdir(parents=True, exist_ok=True)
    for i in range(1, 9):
        data = (ROOT / "maps" / f"e1m{i}.prg").read_bytes()
        body = data[2:]
        if len(body) >= 4:
            ov, rel = struct.unpack_from("<HH", body, 0)
            if 4 + ov + rel <= len(body) and ov > 0 and rel > 0:
                body = body[4 + ov + rel:]
        (raw / f"e1m{i}.prg").write_bytes(b"\0\0" + body)


def flat_image(lab: dict[str, int], game: bytes) -> bytes:
    img = bytearray(0x10000)
    for seg, phys in (("seg_lo", "seg_lo"), ("seg_main", "seg_main"), ("seg_swr", "phys_swr"), ("seg_hz", "phys_hz")):
        start, end = lab[seg], lab[seg + "_end"]
        off = lab[phys] - LOCODE
        img[start:end] = game[off: off + end - start]
    return bytes(img)


def build_game() -> dict[str, int]:
    prefix_asm = OUT / "bbc" / "level_prefix.asm"
    for _ in range(3):
        before = prefix_asm.read_text()
        acme("doombbc.asm", OUT / "game.bin", OUT / "game.lbl")
        lab = labels(OUT / "game.lbl")
        game = (OUT / "game.bin").read_bytes()
        (OUT / "game_flat.prg").write_bytes(b"\0\0" + flat_image(lab, game))
        tool("mkreloc.py", str(OUT / "game_flat.prg"), "--labels", str(OUT / "game.lbl"),
             "--overlay", str(OUT / "overlay.bin"), "--overlay-lbl", str(OUT / "overlay.lbl"),
             "--prefix-asm", str(prefix_asm), "--map-in", str(OUT / "maps_raw"),
             "--map-out", str(OUT / "maps"), "--single-prefix", str(OUT / "prefix.bin"))
        if prefix_asm.read_text() == before:
            return lab
    sys.exit("bbc/level_prefix.asm did not settle")


def segment(lab: dict[str, int], game: bytes, seg: str, phys: str) -> bytes:
    n = lab[seg + "_end"] - lab[seg]
    off = lab[phys] - LOCODE
    return game[off: off + n]


def hazel_image(lab: dict[str, int], game: bytes) -> bytes:
    for name, want in HZ_TABLES.items():
        if lab.get(name) != want:
            sys.exit(f"HAZEL table {name} at ${lab.get(name, 0):04X}, expected ${want:04X}")
    img = bytearray(0x2000)
    sqt = payload(ROOT / "sqt.prg")[:0x800]
    tab = payload(ROOT / "tab.prg")
    alog, log, rest = tab[0:512], tab[512:768], tab[768:]  # rest = sin 320, invzl 128, invzh 128
    img[0x0000:0x0800] = sqt
    img[0x0800:0x0900] = alog[256:512]  # ALOGHI
    img[0x0900:0x0A00] = log  # LOGTAB
    img[0x0A00:0x0A00 + len(rest)] = rest  # SINTAB, invzl, invzh
    img[0x0C40:0x0D40] = alog[0:256]  # ALOGTAB
    code = segment(lab, game, "seg_hz", "phys_hz")
    base = lab["seg_hz"] - 0xC000
    if base < 0x0D40:
        sys.exit("HAZEL code overlaps the tables")
    img[base: base + len(code)] = code
    return bytes(img)


def data_banks(lab: dict[str, int]) -> tuple[list[bytes], list[str]]:
    files: list[tuple[str, int, bytes]] = []  # name, flags, payload
    for i in range(1, 9):
        files.append((f"E1M{i}", 1, payload(OUT / "maps" / f"e1m{i}.prg")))
    for dos in DOS:
        files.append((dos.upper(), 0, payload(EN_OUT / f"{dos}.prg")))
    files.append(("QSAVE", 0, (OUT / "qsave.bin").read_bytes()))
    prefix = (OUT / "prefix.bin").read_bytes()
    if len(prefix) != lab["LEVEL_PREFIX"]:
        sys.exit(f"prefix.bin {len(prefix)} B != LEVEL_PREFIX {lab['LEVEL_PREFIX']}")

    banks = {b: bytearray(top - 0x8000) for b, top in DATA_BANKS}
    cursor = {b: 0x8000 for b, _ in DATA_BANKS}
    cursor[5] = SWR_DIR + 16 + 16 * len(files)
    report: list[str] = []

    tops = dict(DATA_BANKS)

    def place(n: int) -> tuple[int, int]:
        """Best fit: the bank with the least room that still takes n bytes."""
        fits = [b for b, top in DATA_BANKS if cursor[b] + n <= top]
        if not fits:
            sys.exit(f"SWR data banks full placing {n} bytes")
        b = min(fits, key=lambda k: tops[k] - cursor[k])
        a = cursor[b]
        cursor[b] += n
        return b, a

    # Largest first, so the small files fill the gaps.
    where: dict[str, tuple[int, int]] = {}
    for name, _, data in sorted([("\0PREFIX", 0, prefix), *files], key=lambda f: -len(f[2])):
        where[name] = place(len(data))
    pb, pa = where["\0PREFIX"]
    banks[pb][pa - 0x8000: pa - 0x8000 + len(prefix)] = prefix
    report.append(f"  PREFIX  bank {pb} ${pa:04X} {len(prefix):5}")
    d = banks[5]
    d[0:4] = b"DA8M"
    d[4] = len(files)
    d[5] = pb
    struct.pack_into("<HH", d, 6, pa, len(prefix))
    for i, (name, flags, data) in enumerate(files):
        b, a = where[name]
        banks[b][a - 0x8000: a - 0x8000 + len(data)] = data
        e = 16 + 16 * i
        d[e:e + 8] = name.encode("ascii").ljust(8, b"\0")
        d[e + 8] = b
        d[e + 9] = flags
        struct.pack_into("<HH", d, e + 10, a, len(data))
        report.append(f"  {name:7} bank {b} ${a:04X} {len(data):5}")
    for b, top in DATA_BANKS:
        report.append(f"  bank {b}: {cursor[b] - 0x8000} / {top - 0x8000} used")
    return [bytes(banks[b]) for b, _ in DATA_BANKS], report


def build_qsave(lab: dict[str, int]) -> None:
    """QSAVE overlay for QS_OVL (a8qsave.asm, BBC qsyms); must fit the LO restore span."""
    if lab.get("B7_DATA_END") != BANK7_DATA_END:
        sys.exit(f"B7_DATA_END ${lab.get('B7_DATA_END', 0):04X} != build_bbc BANK7_DATA_END ${BANK7_DATA_END:04X}")
    tool("genqsyms.py", "--bbc", "--labels", str(OUT / "game.lbl"), "--out", str(OUT / "qsyms.asm"))
    acme("a8qsave.asm", OUT / "qsave.bin", OUT / "qsave.lbl")
    ql = labels(OUT / "qsave.lbl")
    end = ql["qso_buf"] + 640
    if end > lab["BBC_QS_END"]:
        sys.exit(f"QSAVE overlay + slot ends ${end:04X}, past BBC_QS_END ${lab['BBC_QS_END']:04X}")
    print(f"QSAVE ${lab['QS_OVL']:04X}-${end:04X} (span to ${lab['BBC_QS_END']:04X})")


def gate(lab: dict[str, int]) -> list[str]:
    errs = []
    if lab["seg_lo_end"] > 0x3000:
        errs.append("LO past $3000")
    if lab["seg_swr_end"] > 0xC000:
        errs.append("SWR past $C000")
    if lab["seg_hz_end"] > 0xE000:
        errs.append("HAZEL past $E000")
    zp_bad = sorted({n for n, a in lab.items() if 0xF0 <= a <= 0xFF and re.fullmatch(r"[a-z][a-z0-9_]*", n)
                     and n in ZP_NAMES})
    if zp_bad:
        errs.append(f"game ZP in $F0-$FF: {', '.join(zp_bad)}")
    heap = 0x8000 - lab["end_game"]
    text = (SRC / "map_sizes.asm").read_text()
    lo = [int(v) for v in re.search(r"map_size_lo\s+!byte\s+([\d,\s]+)", text).group(1).split(",")]
    hi = [int(v) for v in re.search(r"map_size_hi\s+!byte\s+([\d,\s]+)", text).group(1).split(",")]
    need_load = max(l + 256 * h for l, h in zip(lo, hi)) + lab["LEVEL_PREFIX"]
    if heap < need_load:
        errs.append(f"heap {heap} < worst map load {need_load}")
    return errs


ZP_NAMES: set[str] = set()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--no-a8", action="store_true", help="skip the A8 build (its outputs must exist)")
    a = ap.parse_args()
    if not a.no_a8:
        subprocess.run([sys.executable, str(TOOLS / "build.py")], cwd=ROOT, check=True)
    OUT.mkdir(parents=True, exist_ok=True)
    tool("genbbclinebodies.py")
    convert_sprites()
    menu_data()
    font_bin()
    sn_table()
    seed_includes()
    acme("overlay.asm", OUT / "overlay.bin", OUT / "overlay.lbl")
    build_ai_banks()
    strip_a8_maps()
    lab = build_game()
    game = (OUT / "game.bin").read_bytes()
    ZP_NAMES.update(m.group(1) for m in re.finditer(r"^([a-z_][a-z0-9_]*)\s*=\s*\$([0-9a-fA-F]{2})\b",
                                                     (SRC / "zp.asm").read_text(), re.M))

    glo = segment(lab, game, "seg_lo", "seg_lo")
    gmn = segment(lab, game, "seg_main", "seg_main")
    gsw = segment(lab, game, "seg_swr", "phys_swr")
    hzl = hazel_image(lab, game)
    build_qsave(lab)
    banks, report = data_banks(lab)
    acme("bbc/bbcboot.asm", OUT / "boot.bin", OUT / "boot.lbl")
    acme("menu.asm", OUT / "menu.bin", OUT / "menu.lbl")
    ml = labels(OUT / "menu.lbl")
    if ml["end_menu"] > 0x4800:
        sys.exit(f"menu ends ${ml['end_menu']:04X}, past $4800")
    menu = (OUT / "menu.bin").read_bytes()
    boot = (OUT / "boot.bin").read_bytes()
    edata = payload(ROOT / "enemydata.prg")

    files = [
        SsdFile("!BOOT", boot, 0x7400, 0x7400),
        SsdFile("DAT5", banks[0], 0x3000, 0x3000),
        SsdFile("DAT6", banks[1], 0x3000, 0x3000),
        SsdFile("DAT7", banks[2], 0x3000, 0x3000),
        SsdFile("HZL", hzl, 0x3000, 0x3000),
        SsdFile("GSW", gsw, 0x3000, 0x3000),
        SsdFile("MENU", menu, LOCODE, LOCODE),
        SsdFile("GMN", gmn, lab["seg_main"], lab["seg_main"]),
        SsdFile("GLO", glo, LOCODE, LOCODE),
        SsdFile("EDATA", edata, 0x0701, 0x0701),
    ]
    ssd = ROOT / "doombbc.ssd"
    write_ssd(ssd, files, title="DOOM", boot_opt=2)

    print(f"LO    ${lab['seg_lo']:04X}-${lab['seg_lo_end']:04X} {len(glo):6}  free {0x3000 - lab['seg_lo_end']}")
    print(f"main  ${lab['seg_main']:04X}-${lab['seg_main_end']:04X} {len(gmn):6}  heap {0x8000 - lab['end_game']}")
    print(f"SWR4  ${lab['seg_swr']:04X}-${lab['seg_swr_end']:04X} {len(gsw):6}  free {0xC000 - lab['seg_swr_end']}")
    print(f"HAZEL ${lab['seg_hz']:04X}-${lab['seg_hz_end']:04X} {lab['seg_hz_end'] - lab['seg_hz']:6}  free {0xE000 - lab['seg_hz_end']}")
    print("\n".join(report))
    errs = gate(lab)
    for e in errs:
        print(f"GATE: {e}", file=sys.stderr)
    print(f"Wrote {ssd}")
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
