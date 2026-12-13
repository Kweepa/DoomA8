#!/usr/bin/env python3
"""Build the CoCo 3 game (cc3/README.md): the pinned GBC data generators with the CPC's projection, the
hand-written 6809 sources in cc3/game/, one absolute lwasm assembly, then an image per memory segment.

The sources are lwasm 6809 plus a little preprocessing (Source.add):
  SECTION "name", seg       code / data of one segment (SEGS); segments collect from all files in order
  .label                    local to the last plain label
  RGBDS data files          db / dw / ds / DEF x EQU y / label:: (dw is big-endian here)
Each segment starts with a marker block (two bytes at $FFF0) in lwasm's DECB output, so banks that share
addresses come apart again.

Usage: cc3_game.py            LWTOOLS: folder of lwasm.exe, else C:\\dev\\tools\\lwtools
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402  (first: the pinned GBC tools)
import cpc_game  # noqa: E402

SRCDIR = os.path.join(ROOT, "cc3", "game")
OUT = os.path.join(ROOT, "cc3", "build", "game")
GEN = os.path.join(OUT, "gen")
LWASM = os.path.join(os.environ.get("LWTOOLS", r"C:\dev\tools\lwtools"), "lwasm.exe")
FRAME_MS = 0                        # 1 = last frame time in ms under the armour number; 0 for release

# segment -> (origin, limit, physical blocks); None: follows the segment before it
W1, W2 = 0x2000, 0x6000
SEGS = {"dp": (0x0000, 0x0100, None), "ram": (0x0100, None, None), "low": (None, 0x2000, (0x3C,)),
        "res": (0xA000, 0xFE00, (0x3D, 0x3E, 0x3F)),
        "mesh": (W2, 0xA000, (0x36, 0x37)), "ai": (W2, 0xA000, (0x38, 0x39)),
        "logic": (W2, 0xA000, (0x3A, 0x3B)),
        "menu": (W1, 0x6000, (0x34, 0x35)), "inter": (W1, 0x6000, (0x34, 0x35))}
SEGS["boot"] = (0x2600, 0x3800, None)
SEGS.update(("level%d" % n, (W1, 0x6000, (0x34, 0x35))) for n in range(1, 9))
ORDER = list(SEGS)
MODULES = ["const", "vars", "boot", "platform", "rmath", "rrender", "rentity", "video", "world", "collide",
           "doors", "objects", "level", "player", "combat", "wpn", "ai", "aiact", "shots", "hud", "sound", "music", "menu",
           "inter", "qsave", "cheats", "disk", "data"]
GENERATORS = cpc_game.GENERATORS


def run(cmd, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if r.returncode:
        sys.exit("cc3_game: %s failed\n%s%s" % (" ".join(cmd[:3]), r.stdout[-3000:], r.stderr[-6000:]))
    return r


put, get = cpc_game.put, cpc_game.get


def generate():
    """The pinned GBC generators at the CPC's FOCAL, into GEN; then this port's own data."""
    os.makedirs(GEN, exist_ok=True)
    run([sys.executable, "-c",
         "import sys; sys.path.insert(0, r'%s'); import gbc_room as g; g.FOCAL = 117; "
         "g.RECIP = [int(round(117 * 256.0 / z)) for z in range(128, 256)]; "
         "sys.argv = ['gbc_room', r'%s']; g.main()" % (cpc_ref.TOOLS, GEN)], cwd=cpc_ref.BASE)
    for g in GENERATORS:
        run([sys.executable, os.path.join(cpc_ref.TOOLS, g + ".py"), GEN], cwd=cpc_ref.BASE)
    import cc3_gamedata
    cc3_gamedata.generate(GEN)
    for g in ("cc3_genmusic", "cc3_genmenu"):
        run([sys.executable, os.path.join(HERE, g + ".py"), GEN])


# ---- sources ---------------------------------------------------------------------------------------
LABEL = re.compile(r"^([A-Za-z_]\w*)(::?)?(?=\s|$)")
LOCAL = re.compile(r"(?<![\w.$\"'])\.([A-Za-z_]\w*)")


class Source:
    def __init__(self, defines=()):
        self.seg = {s: [] for s in ORDER}
        self.cur = None
        self.parent = ""
        self.where = {}                 # label -> segment
        self.defines = defines
        self.from_ = {}                 # (index, segment) -> source line
        self.macros = []                # definitions go first, whatever their segment
        self.inmac = False
        self.lines = {}                 # line of game.asm -> source line

    def emit(self, line):
        self.seg[self.cur].append(line)

    @staticmethod
    def strip(line):
        q = None
        for i, ch in enumerate(line):
            if q:
                if ch == q:
                    q = None
            elif ch == '"':
                q = ch
            elif ch == ";":
                return line[:i].rstrip()
        return line.rstrip()

    def section(self, line):
        m = re.match(r'\s*SECTION\s+"([^"]+)",\s*(\w+)(.*)$', line)
        if not m:
            return False
        seg = m.group(2)
        if seg not in self.seg:
            sys.exit("cc3_game: unknown segment in %r" % line)
        self.cur = seg
        return True

    def add(self, text, name):
        """One of cc3/game/*.asm."""
        self.cur = None
        for n, raw in enumerate(text.split("\n"), 1):
            line = self.strip(raw)
            if not line or self.section(line):
                continue
            if self.inmac or re.match(r"\w+\s+macro\b", line, re.I):
                self.macros.append(line)
                self.inmac = line.strip().lower() != "endm"
                continue
            m = re.match(r"INCLUDE\s+\"([^\"]+)\"(?:,\s*(\w+))?", line.strip())
            if m:
                if m.group(2):
                    self.cur = m.group(2)
                keep = self.cur
                if m.group(1).endswith(".asm"):     # 6809 already
                    for s in get(os.path.join(GEN, m.group(1))).split("\n"):
                        if s:
                            self.emit(s)
                    self.cur = keep
                    continue
                self.data(get(os.path.join(GEN, m.group(1))), m.group(1))
                self.cur = keep
                continue
            if self.cur is None:
                self.cur = "dp"
            m = LABEL.match(line)
            if m and not re.match(r"\w+\s+(macro)\b", line, re.I):
                if not re.match(r"\S+\s+(equ|set)\b", line, re.I):
                    self.parent = m.group(1)
                    self.where[m.group(1)] = self.cur
                line = m.group(1) + line[m.end():]
            if line[0] == ".":
                line = re.sub(r"^(\.\w+):", r"\1", line)
            line = LOCAL.sub(lambda k: "%s.%s" % (self.parent, k.group(1)), line)
            self.from_[len(self.seg[self.cur]), self.cur] = "%s.asm:%d" % (name, n)
            self.emit(line)

    def data(self, text, name, seg=None):
        """An RGBDS data file. Its SECTION lines are dropped: everything goes to the current segment."""
        if seg:
            self.cur = seg
        for raw in text.split("\n"):
            line = self.strip(raw).rstrip()
            s = line.strip()
            if not s or s.startswith(("SECTION", "IF ", "ENDC", "INCLUDE", "ENDL")):
                continue
            m = re.match(r"DEF\s+(\w+)\s+EQU\s+(.+)$", s)
            if m:
                self.emit("%s equ %s" % (m.group(1), m.group(2).replace(" ", "")))
                continue
            m = re.match(r"(\w+)(::?)\s*(.*)$", s)
            if m and m.group(2):
                self.where[m.group(1)] = self.cur
                self.emit(m.group(1))
                s = m.group(3)
                if not s:
                    continue
            m = re.match(r"(db|dw|ds)\s+(.*)$", s)
            if not m:
                sys.exit("cc3_game: %s: cannot convert %r" % (name, raw))
            op = {"db": "fcb", "dw": "fdb", "ds": "rmb"}[m.group(1)]
            self.emit(" %s %s" % (op, m.group(2).replace(" ", "")))

    def master(self):
        out = [" pragma autobranchlength,noforwardrefmax,nodollarlocal", " setdp 0"]
        out += ["%s equ %s" % tuple((d + "=1").split("=")[:2]) for d in self.defines]
        out += ["W1 equ $%04X" % W1, "W2 equ $%04X" % W2] + self.macros
        for i, s in enumerate(ORDER):
            org = SEGS[s][0]
            if org is not None and s != "ram":
                out += ["__resume set *", " org $FFF0", " fdb $%04X" % i, " org $%04X" % org]
            elif s == "low":
                out += ["__ramend equ *", " org (*+255)&$FF00", "__lowstart set *", " org $FFF0", " fdb $%04X" % i,
                        " org __lowstart"]
            elif s == "ram":
                out += [" org $0100"]
            self.lines.update((len(out) + 1 + i, self.from_.get((i, s), "")) for i in range(len(self.seg[s])))
            out += self.seg[s]
            out += ["__end_%s equ *" % s]
        return "\n".join(out) + "\n"


def sources(defines=()):
    src = Source(defines)
    for m in MODULES:
        p = os.path.join(SRCDIR, m + ".asm")
        if os.path.exists(p):
            src.add(get(p), m)
    return src


def assemble(src, odir):
    """-> (segment name -> (start, bytes), symbols)."""
    os.makedirs(odir, exist_ok=True)
    asm, binf, lst, sym = (os.path.join(odir, "game." + e) for e in ("asm", "bin", "lst", "sym"))
    put(asm, src.master())
    r = subprocess.run([LWASM, "-9", "--format=decb", "-o", binf, "--list=" + lst, "--symbol-dump=" + sym,
                        asm], capture_output=True, text=True)
    if r.returncode:
        rows = get(asm).split("\n")
        msg = r.stderr
        for n in sorted(set(int(v) for v in re.findall(r"game\.asm[:(](\d+)", msg)))[:25]:
            msg += "\n%s: %s" % (src.lines.get(n, n), rows[n - 1])
        sys.exit("cc3_game: lwasm\n" + msg[:7000])
    d = open(binf, "rb").read()
    segs, cur, i = {}, None, 0
    while d[i] == 0:
        n, a = d[i + 1] << 8 | d[i + 2], d[i + 3] << 8 | d[i + 4]
        body = d[i + 5:i + 5 + n]
        i += 5 + n
        while body:
            if a == 0xFFF0:
                cur = ORDER[body[0] << 8 | body[1]]
                segs[cur] = []
                body, a = body[2:], a + 2
                continue
            segs[cur].append((a, body))
            break
    out = {}
    for s, parts in segs.items():
        if not parts:
            continue
        lo = min(a for a, _ in parts)
        hi = max(a + len(b) for a, b in parts)
        buf = bytearray(hi - lo)
        for a, b in parts:
            buf[a - lo:a - lo + len(b)] = b
        lim = SEGS[s][1]
        if lim and hi > lim:
            sys.exit("cc3_game: segment %s ends at $%04X, limit $%04X" % (s, hi, lim))
        out[s] = (lo, bytes(buf))
    return out, symbols(sym)


def symbols(path):
    out = {}
    for line in get(path).split("\n"):
        m = re.match(r"(\S+)\s+EQU\s+\$([0-9A-Fa-f]+)", line, re.I)
        if m:
            out[m.group(1)] = int(m.group(2), 16)
    return out


def blocks(segs, level="level1", overlay=None):
    """The physical 8K blocks as the loader leaves them: block number -> bytearray."""
    mem = {b: bytearray(0x2000) for b in range(0x30, 0x40)}
    for s, (lo, data) in segs.items():
        phys = SEGS[s][2]
        if not phys or (phys[0] == 0x34 and s != (overlay or level)):
            continue
        base = {"low": 0}.get(s, SEGS[s][0])
        for i, v in enumerate(data):
            o = lo - base + i
            mem[phys[o >> 13]][o & 0x1FFF] = v
    return mem


def build(defines=(), odir=None, gen=True, quiet=False, frame_ms=FRAME_MS):
    if gen:
        generate()
    src = sources(list(defines) + ["FRAME_MS"] * frame_ms)
    segs, sym = assemble(src, odir or OUT)
    size = sym["wMapEnd"] - sym["wMap"]
    for s, (lo, data) in segs.items():
        n = data[2] << 8 | data[3]                      # L_LEN
        if s.startswith("level") and n > size:
            sys.exit("cc3_game: %s: map payload %d bytes, wMap (vars.asm) %d" % (s, n, size))
    if not quiet:
        for s, (lo, data) in segs.items():
            lim = SEGS[s][1]
            print("  %-7s $%04X-$%04X  %5d bytes%s" % (s, lo, lo + len(data) - 1, len(data),
                                                      ", %d free" % (lim - lo - len(data)) if lim else ""))
        print("  ram ends at $%04X" % sym["__ramend"])
    return segs, sym, src


def build112():
    """The same sources with the CPC's 112-pixel view, to compare with it. Needs the generated data."""
    return build(["VIEW_FAT=112"], OUT + "112", gen=False, quiet=True, frame_ms=0)


if __name__ == "__main__":
    build(gen="--nogen" not in sys.argv)
