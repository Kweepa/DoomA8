#!/usr/bin/env python3
"""Build the CPC 6128 game from the GBC sources.

1. the GBC data generators, with the CPC's projection (FOCAL 117), into cpc/build/game/gen
2. copies of gbc/*.asm patched (tools/cpc_patches.py) and translated to Z80 (tools/cpc_translate.py),
   plus the CPC platform layer in cpc/game/, into cpc/build/game/src
3. rgbasm / rglink (the GB bank numbers are kept as the CPC's RAM pages)
4. cpc/build/game/doomcpc.sna: 128K snapshot with E1M1

Usage: cpc_game.py            RGBDS: env RGBDS, else C:\\dev\\tools\\rgbds
"""
import glob
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402  (first: the pinned GBC tools)
import cpc_gamedata  # noqa: E402
import cpc_patches  # noqa: E402
import cpc_translate  # noqa: E402

GBC = cpc_ref.GBC
CPCSRC = os.path.join(ROOT, "cpc", "game")
OUT = os.path.join(ROOT, "cpc", "build", "game")
SNA = os.path.join(OUT, "doomcpc.sna")
GEN = os.path.join(OUT, "gen")
SRC, OBJ = (os.path.join(OUT, d) for d in ("src", "obj"))
RGBDS = os.environ.get("RGBDS", r"C:\dev\tools\rgbds")
FRAME_MS = 0                        # 1 = last frame time in ms under the armour number; 0 for release

GBC_MODULES = ["vars", "data", "world", "collide", "doors", "objects", "wpn",
               "combat", "ai", "hud", "player", "level", "input", "music"]
CPC_MODULES = ["platform", "rmath", "rrender", "rentity", "video", "sound", "menu", "inter", "disk", "qsave", "cheats", "boot"]
GENERATORS = ["gbc_a8const", "gbc_genmap", "gbc_genworld", "gbc_genent", "gbc_genobj", "gbc_genwpn",
              "gbc_genwpntab", "gbc_gensound", "gbc_game"]
VRAM_SECTIONS = {"mapram", "wpnbufs"}       # &8000-&9FFF; every other variable goes to &A000-&BFFF
# ROM0 sections that run from RAM instead (ROM0 overflows): -> "VRAM" / "SRAM"
RAM_CODE = {"tables_video": "SRAM", "sounddata": "SRAM", "stamps": "VRAM", "qsave": "SRAM", "hudram": "SRAM"}
SNA_PAGES = {1: [13], 4: [2], 5: [10], 6: [1], 7: [11]}     # page -> GB banks (snapshot: menu, level 1)


def run(cmd, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if r.returncode:
        sys.exit("cpc_game: %s failed\n%s%s" % (" ".join(cmd[:3]), r.stdout, r.stderr))
    return r


def put(path, text):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def get(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def generate():
    os.makedirs(GEN, exist_ok=True)
    run([sys.executable, "-c",
         "import sys; sys.path.insert(0, r'%s'); import gbc_room as g; g.FOCAL = 117; "
         "g.RECIP = [int(round(117 * 256.0 / z)) for z in range(128, 256)]; "
         "sys.argv = ['gbc_room', r'%s']; g.main()" % (cpc_ref.TOOLS, GEN)], cwd=cpc_ref.BASE)
    for g in GENERATORS:
        run([sys.executable, os.path.join(cpc_ref.TOOLS, g + ".py"), GEN], cwd=cpc_ref.BASE)
    for g in ("cpc_genmusic", "cpc_genmenu"):
        run([sys.executable, os.path.join(HERE, g + ".py"), GEN], cwd=ROOT)
    wpn_inc, body_max, flash_max = cpc_gamedata.weapons()
    stamp_inc, (wb, h, ox, oy) = cpc_gamedata.stamps()
    put(os.path.join(GEN, "wpn.inc"), wpn_inc)
    ents = get(os.path.join(GEN, "ents.inc"))
    a, b = ents.index("EmuzPtr::"), ents.index('SECTION "ent_index"')
    put(os.path.join(GEN, "ents.inc"), ents[:a] + ents[b:] + stamp_inc)
    put(os.path.join(GEN, "cpctables.inc"), cpc_gamedata.tables())
    put(os.path.join(GEN, "cpcface.inc"), cpc_gamedata.face())
    put(os.path.join(GEN, "cpchud.inc"), cpc_gamedata.hud())
    put(os.path.join(GEN, "gen_lines.inc"), cpc_gamedata.line_bodies())
    put(os.path.join(GEN, "cpcconst.inc"),
        "DEF WPN_BODY_MAX EQU %d\nDEF WPN_FLASH_MAX EQU %d\nDEF SPLAT_WB EQU %d\nDEF SPLAT_H EQU %d\n"
        "DEF SPLAT_OX EQU %d\nDEF SPLAT_OY EQU %d\n" % (body_max, flash_max, wb, h, ox, oy))


def relocate(text, name):
    """RAM sections into the CPC's &8000-&BFFF; ROMX without a bank is bank 1; RAM_CODE sections get a
    LOAD block (stored in bank 20, run from RAM; the snapshot copies them)."""
    def ram(m):
        sec, rest = m.group(1), m.group(3)
        align = re.search(r"ALIGN\[[^\]]*\]", rest)
        if "$CE00" in rest:
            align = "ALIGN[8]"
        else:
            align = align.group(0) if align else None
        if sec == "stack":
            return 'SECTION "stack", SRAM[$BE80], BANK[0]'
        kind = "VRAM" if sec in VRAM_SECTIONS else "SRAM"
        return 'SECTION "%s", %s, BANK[0]%s' % (sec, kind, ", " + align if align else "")

    text = re.sub(r'(?m)^SECTION\s+"([^"]+)",\s*(HRAM|WRAM0|WRAMX)([^;\n]*)', ram, text)
    text = re.sub(r'(?m)^SECTION\s+"([^"]+)",\s*ROMX[ \t]*(;.*)?$', r'SECTION "\1", ROMX, BANK[1]', text)
    out, open_load = [], None
    for line in text.split("\n"):
        m = re.match(r'SECTION\s+"([^"]+)"', line)
        if m:
            if open_load:
                out += ["__end_%s::" % open_load, "ENDL"]
                open_load = None
            if m.group(1) in RAM_CODE:
                s = m.group(1)
                align = re.search(r"ALIGN\[[^\]]*\]", line)
                out += ['SECTION "%s_rom", ROMX, BANK[20]' % s, "__rom_%s::" % s,
                        'LOAD "%s", %s, BANK[0]%s' % (s, RAM_CODE[s], ", " + align.group(0) if align else ""),
                        "__ram_%s::" % s]
                open_load = s
                continue
        out.append(line)
    if open_load:
        out += ["__end_%s::" % open_load, "ENDL"]
    return "\n".join(out)


def prepare():
    shutil.rmtree(SRC, ignore_errors=True)
    os.makedirs(SRC)
    sources = {}
    for pat in (os.path.join(GBC, "*.inc"), os.path.join(GEN, "*.inc"), os.path.join(GEN, "*.asm"),
                os.path.join(CPCSRC, "*.inc")):
        for p in glob.glob(pat):
            sources[os.path.basename(p)] = p
    for m in GBC_MODULES:
        sources[m + ".asm"] = os.path.join(GBC, m + ".asm")
    for m in CPC_MODULES:
        sources[m + ".asm"] = os.path.join(CPCSRC, m + ".asm")
    for name, path in sources.items():
        text = get(path)
        from_gbc = os.path.dirname(path) == GBC
        if from_gbc and name in cpc_patches.PATCHES:
            text = cpc_patches.PATCHES[name](text, name)
        if from_gbc and name in cpc_patches.CPC_ONLY:
            text = cpc_patches.CPC_ONLY[name](text, name)
        text = relocate(cpc_translate.translate(text, name), name)
        put(os.path.join(SRC, name), text)


def assemble(defines=()):
    """rgbasm every module; a jr pushed out of range by the longer Z80 forms becomes jp."""
    os.makedirs(OBJ, exist_ok=True)
    objs, widened = [], 0
    for m in GBC_MODULES + CPC_MODULES:
        obj = os.path.join(OBJ, m + ".o")
        cmd = [os.path.join(RGBDS, "rgbasm.exe"), "-I", SRC + os.sep, "-o", obj]
        for d in defines:
            cmd += ["-D", d]
        cmd.append(m + ".asm")
        for _ in range(40):
            r = subprocess.run(cmd, cwd=SRC, capture_output=True, text=True)
            if not r.returncode:
                break
            fixed = 0
            for block in re.split(r"(?m)^(?=error:)", r.stderr):
                if not re.search(r"\bJR\b|jr target", block, re.I):
                    continue
                for fname, line in re.findall(r"([\w.]+\.(?:asm|inc))[^\n()]*\((\d+)\)", block):
                    path = os.path.join(SRC, fname)
                    rows = get(path).split("\n")
                    i = int(line) - 1
                    if re.search(r"\bjr\b", rows[i]):
                        rows[i] = re.sub(r"\bjr\b", "jp", rows[i], count=1)
                        put(path, "\n".join(rows))
                        fixed += 1
            if not fixed:
                sys.exit("cpc_game: %s.asm\n%s" % (m, r.stderr[:6000]))
            widened += fixed
        else:
            sys.exit("cpc_game: %s.asm: jr fixing did not converge" % m)
        objs.append(obj)
    return objs, widened


def link(objs, odir=OUT):
    rom, sym, mp = (os.path.join(odir, "game." + e) for e in ("rom", "sym", "map"))
    run([os.path.join(RGBDS, "rgblink.exe"), "-p", "0", "-o", rom, "-n", sym, "-m", mp] + objs)
    return rom, sym, mp


def symbols(path):
    out = {}
    for line in get(path).split("\n"):
        p = line.split(";")[0].split()
        if len(p) == 2 and ":" in p[0]:
            bank, addr = p[0].split(":")
            out[p[1]] = (int(bank, 16), int(addr, 16))
    return out


def image(rom_path, sym):
    """The 128K memory image: pages 0-3 base, 4-7 extended."""
    rom = open(rom_path, "rb").read()

    def bank(n):
        return rom[n * 0x4000:(n + 1) * 0x4000].ljust(0x4000, b"\0")

    mem = bytearray(0x20000)
    mem[0:0x4000] = bank(0)
    for s in RAM_CODE:
        if "__rom_" + s not in sym:               # not every build has every one (tools/zx_game.py)
            continue
        (b, a), (_, ram), (_, end) = sym["__rom_" + s], sym["__ram_" + s], sym["__end_" + s]
        off = b * 0x4000 + a - 0x4000
        mem[ram:end] = rom[off:off + end - ram]
    for page, banks in SNA_PAGES.items():
        data = bytearray(0x4000)
        for n in banks:
            data = bytearray(x | y for x, y in zip(data, bank(n)))
        mem[page * 0x4000:(page + 1) * 0x4000] = data
    return mem


def write_sna(mem, pc, path):
    h = bytearray(256)
    h[:8] = b"MV - SNA"
    h[0x10] = 1
    h[0x21:0x23] = (0xC000).to_bytes(2, "little")
    h[0x23:0x25] = pc.to_bytes(2, "little")
    h[0x25] = 1                                     # IM 1
    h[0x2F:0x40] = bytes([0x14] * 17)
    h[0x40] = 0x8C                                  # mode 0, ROMs off
    h[0x43:0x43 + 14] = bytes([63, 40, 46, 0x8E, 38, 0, 25, 30, 0, 7, 0, 0, 0x30, 0])
    h[0x59] = 0x82                                  # PPI: port B in
    h[0x5B + 7] = 0x3F                              # AY: silent
    h[0x6B] = len(mem) // 1024
    with open(path, "wb") as f:
        f.write(bytes(h) + bytes(mem))


def usage(map_path):
    out = []
    for line in get(map_path).split("\n"):
        m = re.match(r"\s+(ROM0|ROMX|VRAM|SRAM)[^:]*:\s*(\d+) bytes? used / (\d+) free(.*)", line)
        if m:
            out.append("%s %s used, %s free" % (m.group(1), m.group(2), m.group(3)))
    return out


def compile_game(disk=False):
    """Generate, patch, assemble, link. The disk build (cpc_dsk.py) defines DISK and goes to disk/."""
    global SRC, OBJ
    odir = os.path.join(OUT, "disk") if disk else OUT
    SRC, OBJ = os.path.join(odir, "src"), os.path.join(odir, "obj")
    generate()
    prepare()
    objs, widened = assemble(["DISK=1" if disk else "SNAMENU=1"] + ["FRAME_MS=1"] * FRAME_MS)
    rom, sym_path, mp = link(objs, odir)
    return rom, symbols(sym_path), mp, widened


def build():
    rom, sym, mp, widened = compile_game()
    mem = image(rom, sym)
    write_sna(mem, sym["Boot"][1], SNA)
    print("Built %s (%d jr widened)" % (SNA, widened))
    return sym


if __name__ == "__main__":
    build()
