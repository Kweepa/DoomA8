#!/usr/bin/env python3
"""Build the ZX Spectrum +3 game from the CPC build's sources (zx/README.md).

The game logic is the GBC sources translated to Z80 exactly as tools/cpc_game.py does it (same pinned
commit, same patches); the renderer and math are cpc/game/r*.asm; the platform layer is zx/game/.

RGBDS links to Game Boy addresses. Three regions land where the Spectrum wants them unchanged, two do not:

  GB ROM0           $0000-$3FFF  -> ZX $8000-$BFFF (bank 2, resident, uncontended)     relocated
  GB ROMX 1..16     $4000-$7FFF  -> ZX $C000-$FFFF (the bank window)                   relocated
  GB ROMX 17        $5B00-$7FFF  =  ZX bank 5 above screen 0 (variables, cold code)     as linked

Relocation is found by linking twice: every relocated section at its first-link address, then again
$100 higher. A byte that differs by exactly 1 is the high byte of an address in a relocated region and
gets $80 added; any other difference stops the build (an address used in some other arithmetic).

Usage: zx_game.py            -> zx/build/game/doomzx.z80 (E1M1, no menu yet)
RGBDS: env RGBDS, else C:\\dev\\tools\\rgbds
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
import cpc_game  # noqa: E402
import cpc_gamedata  # noqa: E402
import cpc_patches  # noqa: E402
import cpc_translate  # noqa: E402
import zx_gamedata  # noqa: E402

GBC = cpc_ref.GBC
CPCSRC = os.path.join(ROOT, "cpc", "game")
ZXSRC = os.path.join(ROOT, "zx", "game")
OUT = os.path.join(ROOT, "zx", "build", "game")
Z80 = os.path.join(OUT, "doomzx.z80")
GEN = os.path.join(OUT, "gen")
RGBDS = cpc_game.RGBDS
FRAME_MS = 0                        # 1 = last frame time in ms under the armour number; 0 for release

GBC_MODULES = cpc_game.GBC_MODULES
SHARED_MODULES = ["rmath", "rrender", "rentity", "sound", "qsave", "cheats"]    # cpc/game, ZX parts under IF DEF(ZX)
ZX_MODULES = ["platform", "video", "menu", "inter", "disk", "zxstub"]
ALL_MODULES = GBC_MODULES + SHARED_MODULES + ZX_MODULES

VAR_BANK = 17                       # GB ROMX bank linked as ZX bank 5 ($5B00-$7FFF), not relocated
B7_BANK = 16                        # GB ROMX bank for ZX bank 7 above screen 1 (draw-time code and data)
SHIFT = 0x100
# GB bank -> ZX bank in the window. 1 (HUD, level logic, player) and 12 / 15 share ZX bank 3; the levels
# 2..9 take turns in bank 0; 10 meshes bank 1; 11 AI and menu music bank 4; 13 / 14 menu and intermission
# overlays bank 6; 16 bank 7 (screen 1).
ZX_BANK = {0: 3, 1: 3, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0, 8: 0, 9: 0, 10: 1, 11: 4, 12: 3, 13: 6, 14: 6,
           15: 3, 16: 7}
SNA_BANKS = {0: [2], 1: [10], 3: [1, 12, 15], 4: [11], 6: [13]}  # snapshot: E1M1, the menu


def run(cmd, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if r.returncode:
        sys.exit("zx_game: %s failed\n%s%s" % (" ".join(cmd[:3]), r.stdout, r.stderr))
    return r


put, get = cpc_game.put, cpc_game.get


# ---- 1. generated sources ------------------------------------------------------------------------
def generate():
    os.makedirs(GEN, exist_ok=True)
    run([sys.executable, "-c",
         "import sys; sys.path.insert(0, r'%s'); import gbc_room as g; g.FOCAL = 117; "
         "g.RECIP = [int(round(117 * 256.0 / z)) for z in range(128, 256)]; "
         "sys.argv = ['gbc_room', r'%s']; g.main()" % (cpc_ref.TOOLS, GEN)], cwd=cpc_ref.BASE)
    for g in cpc_game.GENERATORS:
        run([sys.executable, os.path.join(cpc_ref.TOOLS, g + ".py"), GEN], cwd=cpc_ref.BASE)
    run([sys.executable, os.path.join(HERE, "cpc_genmusic.py"), GEN, "1773400"], cwd=ROOT)
    run([sys.executable, os.path.join(HERE, "zx_genmenu.py"), GEN], cwd=ROOT)
    wpn_inc = zx_gamedata.weapons(B7_BANK)
    stamp_inc, (wb, h, ox, oy) = cpc_gamedata.stamps()
    # The pointer tables and the enemy muzzle images stay resident (bank 5): objects.asm reads them (and the muzzle
    # headers) from bank 1's code. Only the splat images go to bank 7, read by StampBody inside ScreenIn.
    stamp_inc = stamp_inc.replace('SECTION "stamps", ROM0', 'SECTION "stamps", ROMX, BANK[%d]' % VAR_BANK)
    stamp_inc = stamp_inc.replace("\nSplat0:", '\nSECTION "stamps7", ROMX, BANK[%d]\nSplat0:' % B7_BANK)
    put(os.path.join(GEN, "wpn.inc"), wpn_inc)
    ents = get(os.path.join(GEN, "ents.inc"))
    a, b = ents.index("EmuzPtr::"), ents.index('SECTION "ent_index"')
    put(os.path.join(GEN, "ents.inc"), ents[:a] + ents[b:] + stamp_inc)
    put(os.path.join(GEN, "zxtables.inc"), zx_gamedata.tables())
    put(os.path.join(GEN, "zxrows.inc"), zx_gamedata.rows())
    put(os.path.join(GEN, "zxlines.inc"), zx_gamedata.line_bodies())
    put(os.path.join(GEN, "zxtabres.inc"), zx_gamedata.tables_resident(os.path.join(GEN, "a8const.inc")))
    put(os.path.join(GEN, "zxface.inc"), zx_gamedata.face())
    put(os.path.join(GEN, "cpcconst.inc"),
        "DEF ZX EQU 1\nDEF WPN_BODY_MAX EQU 0\nDEF WPN_FLASH_MAX EQU 0\nDEF SPLAT_WB EQU %d\nDEF SPLAT_H EQU %d\n"
        "DEF SPLAT_OX EQU %d\nDEF SPLAT_OY EQU %d\n" % (wb, h, ox, oy))


# ---- 2. sources ------------------------------------------------------------------------------------
COLD_ROM0 = {"world", "doors"}     # GB ROM0 code run from bank 5 (contended), to leave bank 2 room
BANK1_ROM0 = {"qsave"}             # GB ROM0 code run from GB bank 1 (ZX bank 3): quicksave


def zx_sections(text):
    """RAM sections and COLD_ROM0 -> ROMX bank VAR_BANK (ZX bank 5); BANK1_ROM0 and ROMX without a bank -> bank 1."""
    def ram(m):
        sec, rest = m.group(1), m.group(3)
        align = re.search(r"ALIGN\[[^\]]*\]", rest)
        align = "ALIGN[8]" if "$CE00" in rest else (align.group(0) if align else None)
        return 'SECTION "%s", ROMX, BANK[%d]%s' % (sec, VAR_BANK, ", " + align if align else "")

    text = re.sub(r'(?m)^SECTION\s+"([^"]+)",\s*(HRAM|WRAM0|WRAMX)([^;\n]*)', ram, text)
    text = re.sub(r'(?m)^SECTION\s+"(%s)",\s*ROM0[ \t]*(;.*)?$' % "|".join(COLD_ROM0),
                  r'SECTION "\1", ROMX, BANK[%d]' % VAR_BANK, text)
    text = re.sub(r'(?m)^SECTION\s+"(%s)",\s*ROM0[ \t]*(;.*)?$' % "|".join(BANK1_ROM0), r'SECTION "\1", ROMX', text)
    return re.sub(r'(?m)^SECTION\s+"([^"]+)",\s*ROMX[ \t]*(;.*)?$', r'SECTION "\1", ROMX, BANK[1]', text)


def zx_wpn(t, n):
    """1-5 pick a weapon (platform.asm ZxWpnKey), ahead of the SELECT cycle."""
    return cpc_patches.sub(t, n, "    ldh a, [hJoy]\n    and JOY_SELECT\n",
                           "    call ZxWpnKey\n    ldh a, [hJoy]\n    and JOY_SELECT\n")


def zx_hud(t, n):
    """Stat rows: no health / armour icons, "health" and "armour" above the numbers (video.asm HudDrawRow spreads
    the 20 columns over the screen: ammo 0-3, labels 4-15, keys 16)."""
    sub = cpc_patches.sub
    t = cpc_patches.frame_ms(t, n, "COL_ARMOUR")
    t = sub(t, n, "\nMsgShow:\n", "\nMsgShow::\n")     # cpc/game/qsave.asm
    t = sub(t, n, "DEF COL_AMMO     EQU 2 ", "DEF COL_AMMO     EQU 0 ")
    t = sub(t, n, "DEF COL_HEALTH   EQU 7\n", "DEF COL_HEALTH   EQU 5\n")
    t = sub(t, n, "DEF COL_ARMOUR   EQU 12\n", "DEF COL_ARMOUR   EQU 11\n")
    t = sub(t, n, "DEF COL_KEYS     EQU 17\n", "DEF COL_KEYS     EQU 16\n")
    t = sub(t, n, """    ld hl, wHudRows + HUD_R16 + COL_HEALTH  ; health
    ld a, CH_HEALTH - 32
    ld [hl+], a
    ld a, [wHP]
    call PutNum3
    ld hl, wHudRows + HUD_R16 + COL_ARMOUR  ; armour
    ld a, CH_ARMOUR - 32
    ld [hl+], a
    ld a, [wArmor]
    call PutNum3
""", """    ld hl, wHudRows + HUD_R16 + COL_HEALTH  ; health
    ld a, [wHP]
    call PutNum3
    ld hl, wHudRows + HUD_R16 + COL_ARMOUR  ; armour
    ld a, [wArmor]
    call PutNum3
    ld hl, wHudRows + HUD_R15 + 4           ; labels above them
    ld de, ZxHudLabels
    ld b, 12
.zxlbl:
    ld a, [de]
    inc de
    ld [hl+], a
    dec b
    jr nz, .zxlbl
""")
    return t + ('\nSECTION "zxhudlabels", ROMX, BANK[1]\nZxHudLabels:\n    db %s\n'
                % ", ".join(str(ord(c) - 32) for c in "healtharmour"))   # the font's small capitals


def zx_objects(t, n):
    """Fireballs and rockets: red ink in the circle's cells once it is drawn (video.asm CirRed)."""
    return cpc_patches.sub(t, n, "    jr nc, .loop                     ; while x >= y\n    ret\n",
                           "    jr nc, .loop                     ; while x >= y\n    jp CirRed\n")


ZX_PATCHES = {"wpn.asm": [zx_wpn], "hud.asm": [zx_hud], "objects.asm": [zx_objects]}     # after cpc_patches (the CPC build does not see these)


def prepare(src):
    shutil.rmtree(src, ignore_errors=True)
    os.makedirs(src)
    sources = {}
    for pat in (os.path.join(GBC, "*.inc"), os.path.join(GEN, "*.inc"), os.path.join(GEN, "*.asm"),
                os.path.join(CPCSRC, "*.inc"), os.path.join(ZXSRC, "*.inc")):
        for p in glob.glob(pat):
            sources[os.path.basename(p)] = p
    for m in GBC_MODULES:
        sources[m + ".asm"] = os.path.join(GBC, m + ".asm")
    for m in SHARED_MODULES:
        sources[m + ".asm"] = os.path.join(CPCSRC, m + ".asm")
    for m in ZX_MODULES:
        sources[m + ".asm"] = os.path.join(ZXSRC, m + ".asm")
    for name, path in sources.items():
        text = get(path)
        if os.path.dirname(path) == GBC and name in cpc_patches.PATCHES:
            text = cpc_patches.PATCHES[name](text, name)
        if os.path.dirname(path) == GBC:
            for patch in ZX_PATCHES.get(name, []):
                text = patch(text, name)
        put(os.path.join(src, name), zx_sections(cpc_translate.translate(text, name)))


def assemble(src, obj, defines):
    cpc_game.SRC, cpc_game.OBJ = src, obj
    saved = cpc_game.GBC_MODULES, cpc_game.CPC_MODULES
    cpc_game.GBC_MODULES, cpc_game.CPC_MODULES = ALL_MODULES, []
    try:
        return cpc_game.assemble(defines)
    finally:
        cpc_game.GBC_MODULES, cpc_game.CPC_MODULES = saved


# ---- 3. link twice, relocate --------------------------------------------------------------------
SEC_RE = re.compile(r'(?m)^(SECTION\s+"([^"]+)",\s*)(ROM0|ROMX)([^;\n]*)')


def sections(map_path):
    """name -> (type, bank, addr, size) from an rgblink map."""
    out, cur = {}, None
    for line in get(map_path).split("\n"):
        m = re.match(r"(ROM0|ROMX|VRAM|SRAM|WRAM0|WRAMX|HRAM) bank #(\d+)", line)
        if m:
            cur = (m.group(1), int(m.group(2)))
            continue
        m = re.match(r'\s+SECTION: \$(\w+)(?:-\$\w+)? \(\$(\w+) bytes?\) \["([^"]+)"\]', line)
        if m and cur:
            out[m.group(3)] = (cur[0], cur[1], int(m.group(1), 16), int(m.group(2), 16))
    return out


def relocated(kind, bank):
    return kind == "ROM0" or (kind == "ROMX" and bank != VAR_BANK)


def pin(src, secs, shift):
    """Rewrite every ROM section declaration to its linked address (+ shift if it is relocated)."""
    for path in glob.glob(os.path.join(src, "*.asm")) + glob.glob(os.path.join(src, "*.inc")):
        text = get(path)

        def fix(m):
            name = m.group(2)
            if name not in secs:
                return m.group(0)
            kind, bank, addr, _ = secs[name]
            if relocated(kind, bank):
                addr += shift
            if kind == "ROM0":
                return '%sROM0[$%04X]' % (m.group(1), addr)
            return '%sROMX[$%04X], BANK[%d]' % (m.group(1), addr, bank)

        new = SEC_RE.sub(fix, text)
        if new != text:
            put(path, new)


def rom_offset(kind, bank, addr):
    return addr if kind == "ROM0" else bank * 0x4000 + addr - 0x4000


def link_dir(odir, defines):
    src, obj = os.path.join(odir, "src"), os.path.join(odir, "obj")
    prepare(src)
    objs, widened = assemble(src, obj, defines)
    return src, obj, objs, widened


def build_relocated(defines):
    """-> (rom bytes with relocations applied, symbols, sections, widened jr count)."""
    a_dir = os.path.join(OUT, "a")
    src, obj, objs, widened = link_dir(a_dir, defines)
    rom_a, sym_a, map_a = cpc_game.link(objs, a_dir)
    secs = sections(map_a)
    # B: the same sources pinned $100 up. A jr widened in A was written into A's sources, so copy them.
    b_dir = os.path.join(OUT, "b")
    shutil.rmtree(b_dir, ignore_errors=True)
    shutil.copytree(src, os.path.join(b_dir, "src"))
    pin(os.path.join(b_dir, "src"), secs, SHIFT)
    objs_b, w2 = assemble(os.path.join(b_dir, "src"), os.path.join(b_dir, "obj"), defines)
    if w2:
        sys.exit("zx_game: link B widened %d jr that link A did not" % w2)
    rom_b, _, map_b = cpc_game.link(objs_b, b_dir)
    secs_b = sections(map_b)
    ra, rb = open(rom_a, "rb").read(), open(rom_b, "rb").read()
    out = bytearray(ra)
    nrel = 0
    for name, (kind, bank, addr, size) in secs.items():
        if kind not in ("ROM0", "ROMX"):
            continue
        k2, b2, addr2, size2 = secs_b[name]
        assert (k2, b2, size2) == (kind, bank, size), name
        assert addr2 == addr + (SHIFT if relocated(kind, bank) else 0), name
        oa, ob = rom_offset(kind, bank, addr), rom_offset(k2, b2, addr2)
        for i in range(size):
            x, y = ra[oa + i], rb[ob + i]
            if x == y:
                continue
            if (y - x) & 255 != 1:
                sys.exit("zx_game: section %s +$%X: $%02X / $%02X, not a relocatable address byte"
                         % (name, i, x, y))
            out[oa + i] = (x + 0x80) & 255
            nrel += 1
    return bytes(out), cpc_game.symbols(sym_a), secs, widened, nrel


# ---- 4. memory image and snapshot ----------------------------------------------------------------
def zx_addr(bank, addr):
    """GB (bank, address) of a symbol -> ZX address."""
    if addr < 0x4000:
        return addr + 0x8000
    if addr < 0x8000:
        return addr if bank == VAR_BANK else addr + 0x8000
    return addr


def image(rom, banks=SNA_BANKS):
    """ZX banks 0..7 (16K each)."""
    def gb(n):
        return rom[n * 0x4000:(n + 1) * 0x4000].ljust(0x4000, b"\0")

    mem = [bytearray(0x4000) for _ in range(8)]
    mem[2][:] = gb(0)
    for zb, gbs in banks.items():
        for n in gbs:
            mem[zb][:] = bytes(x | y for x, y in zip(mem[zb], gb(n)))
    mem[5][0x1B00:] = gb(VAR_BANK)[0x1B00:]
    mem[7][0x1B00:] = gb(B7_BANK)[0x1B00:]
    return mem


def write_z80(mem, pc, path, port7ffd=0x10, port1ffd=0x04, border=0):
    """Version 3 .z80 snapshot, +3, interrupts off, pages uncompressed."""
    h = bytearray(30)
    h[6:8] = b"\0\0"                                # PC 0: version 2/3 header follows
    h[8:10] = (0x5B00).to_bytes(2, "little")        # SP (the boot code sets its own)
    h[10] = 0x3F                                    # I
    h[12] = 0x01 | (border & 7) << 1                # R bit 7, border
    h[27] = h[28] = 0                               # IFF1, IFF2
    h[29] = 1                                       # IM 1
    ext = bytearray(55)                             # offsets: file offset - 32
    ext[0:2] = pc.to_bytes(2, "little")
    ext[2] = 7                                      # hardware: +3
    ext[3] = port7ffd
    ext[54] = port1ffd                              # last OUT to &1FFD (header length 55)
    out = bytearray(h) + len(ext).to_bytes(2, "little") + ext
    for bank in range(8):
        out += (0xFFFF).to_bytes(2, "little") + bytes([bank + 3]) + bytes(mem[bank])
    with open(path, "wb") as f:
        f.write(out)


def usage(secs):
    tot = {}
    for kind, bank, addr, size in secs.values():
        tot[kind, bank] = tot.get((kind, bank), 0) + size
    return tot


def compile_game(defines=("SNAMENU=1",)):
    generate()
    rom, sym, secs, widened, nrel = build_relocated(list(defines) + ["FRAME_MS=1"] * FRAME_MS)
    open(os.path.join(OUT, "game.rom"), "wb").write(rom)
    return rom, sym, secs, widened, nrel


def build():
    rom, sym, secs, widened, nrel = compile_game()
    mem = image(rom)
    bank, addr = sym["Boot"]
    write_z80(mem, zx_addr(bank, addr), Z80)
    u = usage(secs)
    top = max(a + s for k, b, a, s in secs.values() if (k, b) == ("ROMX", VAR_BANK))
    b7 = max(a + s for k, b, a, s in secs.values() if (k, b) == ("ROMX", B7_BANK))
    print("Built %s (%d jr widened, %d address bytes relocated)" % (Z80, widened, nrel))
    print("  bank 2 (GB ROM0): %d of 16384;  bank 5 top $%04X;  bank 7 top $%04X" %
          (u.get(("ROM0", 0), 0), top, b7 + 0x8000))
    for b in sorted(set(b for k, b in u if k == "ROMX")):
        if b not in (VAR_BANK, B7_BANK):
            print("  GB bank %d -> ZX bank %s: %d bytes" % (b, ZX_BANK.get(b, "-"), u["ROMX", b]))
    return sym


if __name__ == "__main__":
    build()
