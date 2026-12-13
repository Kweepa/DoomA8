#!/usr/bin/env python3
"""Run the CPC game (snapshot, or the disk with -d) headless: tools/cpc_z80.py plus 128K banking, keyboard and inks, with
screenshots of the displayed buffer. Timing is that model's, not a real machine's.

Usage: cpc_run.py [-d] [frames] [-k KEYS:FRAMES ...] [-o out.png]
  keys: up down left right fire strafe next esc return (joined with +; "-" for none)
Importable: Machine(), m.frames(n, keys), m.shot(path), m.peek(symbol).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401  (the pinned GBC tools)
import cpc_game  # noqa: E402
import cpc_gamedata  # noqa: E402
import cpc_z80  # noqa: E402

# name -> (keyboard line, bit)
KEYS = {"up": (0, 0), "right": (0, 1), "down": (0, 2), "enter": (0, 6), "left": (1, 0), "return": (2, 2),
        "shift": (2, 5), "ctrl": (2, 7), "fire": (5, 7), "space": (5, 7), "strafe": (2, 5), "next": (8, 4),
        "esc": (8, 2), "w": (7, 3), "s": (7, 4), "l": (4, 4), "a": (8, 5), "d": (7, 5), "y": (5, 3), "n": (5, 6),
        "1": (8, 0), "2": (8, 1), "3": (7, 1), "4": (7, 0), "5": (6, 1), "q": (8, 3), "e": (7, 2),
        "6": (6, 0), "7": (5, 1), "8": (5, 0), "9": (4, 1), "i": (4, 3), "k": (4, 5), "m": (4, 6), "p": (3, 3), "f": (6, 5)}


SPLIT_LINE = 94


class FDC:
    """uPD765A with one 3" drive holding a standard .dsk: the commands the game's loader uses. No
    timing: it is always ready."""

    LEN = {0x03: 3, 0x07: 2, 0x08: 1, 0x0F: 3, 0x45: 9, 0x46: 9}

    def __init__(self, dsk):
        self.sectors = {}
        size = dsk[0x32] | dsk[0x33] << 8
        for t in range(dsk[0x30]):
            base = 256 + t * size
            off = base + 256
            for i in range(dsk[base + 0x15]):
                c, h, r, n = dsk[base + 0x18 + i * 8:base + 0x1C + i * 8]
                self.sectors[c, h, r] = dsk[off:off + (128 << n)]
                off += 128 << n
        self.motor = False
        self.cmd, self.data, self.result = [], [], []
        self.track = 0
        self.irq = None
        self.reads = 0
        self.writing, self.writes, self.protect = None, 0, False

    def status(self):
        if self.writing:
            return 0xB0
        if self.data:
            return 0xF0
        if self.result:
            return 0xD0
        return 0x90 if self.cmd else 0x80

    def read(self):
        if self.data:
            return self.data.pop(0)
        return self.result.pop(0) if self.result else 0xFF

    def write(self, v):
        if self.writing:
            key, got, end = self.writing
            got.append(v)
            if len(got) == 512:
                self.sectors[key] = bytes(got)
                self.writes += 1
                self.writing, self.result = None, end
            return
        assert not self.data and not self.result, "FDC command during a transfer"
        self.cmd.append(v)
        op = self.cmd[0]
        if len(self.cmd) < self.LEN[op]:
            return
        c, self.cmd = self.cmd, []
        if op == 0x07:
            self.track, self.irq = 0, 0x20
        elif op == 0x0F:
            self.track, self.irq = c[2], 0x20
        elif op == 0x08:
            self.result = [0x80] if self.irq is None else [self.irq, self.track]
            self.irq = None
        elif op == 0x45:
            assert self.motor, "write with the motor off"
            assert c[2] == self.track, "write C %d on track %d" % (c[2], self.track)
            end = [0x40, 0x80, 0, c[2], c[3], c[4], c[5]]
            if self.protect:
                self.result = [0x40, 0x02, 0, c[2], c[3], c[4], c[5]]
            else:
                self.writing = (c[2], c[3], c[4]), [], end
        elif op == 0x46:
            assert self.motor, "read with the motor off"
            assert c[2] == self.track, "read C %d on track %d" % (c[2], self.track)
            self.data = list(self.sectors[c[2], c[3], c[4]])
            self.reads += 1
            self.result = [0x40, 0x80, 0, c[2], c[3], c[4], c[5]]


class Machine(cpc_z80.CPC):
    def __init__(self, sna=cpc_game.SNA, symfile=None):
        data = open(sna, "rb").read()
        mem = data[256:]
        super().__init__(mem[:0x10000], data[0x23] | data[0x24] << 8, data[0x21] | data[0x22] << 8)
        self.phys = bytearray(0x20000)
        self.phys[:len(mem)] = mem
        self.page = 1                       # physical page at &4000
        self.pal = [0x54] * 17
        self.pen = 0
        self.lines = [0] * 10
        self.porta = 0
        self.ay_sel = 0
        self.ay = [0] * 16
        self.kline = 0
        self.ay_log = []
        self.sym = cpc_game.symbols(symfile or os.path.join(os.path.dirname(sna), "game.sym"))
        self.nframes = 0
        self.fdc = None

    @classmethod
    def disk(cls, dsk):
        """Boot a .dsk as RUN"DOOM would: DOOM.BIN loaded at its address and entered."""
        image = open(dsk, "rb").read()
        fdc = FDC(image)
        linear = b"".join(fdc.sectors[t, 0, 0xC1 + i] for t in range(40) for i in range(9))
        for n in range(64):
            e = linear[n * 32:n * 32 + 32]
            if e[0] == 0 and e[1:12] == b"DOOM    BIN":
                blocks = [b for b in e[16:32] if b]
                break
        file = b"".join(linear[b * 1024:b * 1024 + 1024] for b in blocks)
        load = file[21] | file[22] << 8
        length = file[24] | file[25] << 8
        mem = bytearray(0x20000)
        mem[load:load + length] = file[128:128 + length]
        path = os.path.join(os.path.dirname(dsk), "disk", "boot.tmp.sna")
        cpc_game.write_sna(mem, file[26] | file[27] << 8, path)
        m = cls(path, os.path.join(os.path.dirname(dsk), "disk", "game.sym"))
        m.fdc = fdc
        return m

    # ---- I/O ---------------------------------------------------------------
    def map(self, page):
        if page == self.page:
            return
        a = self.page * 0x4000
        self.phys[a:a + 0x4000] = self.m[0x4000:0x8000]
        b = page * 0x4000
        self.m[0x4000:0x8000] = self.phys[b:b + 0x4000]
        self.page = page

    def out(self, port, v):
        hi = port >> 8
        if port == 0xFA7E:
            self.fdc.motor = bool(v & 1)
        elif port == 0xFB7F:
            self.fdc.write(v)
        elif hi == 0x7F:
            if v & 0xC0 == 0x00:
                self.pen = v & 31
            elif v & 0xC0 == 0x40:
                self.pal[16 if self.pen & 16 else self.pen] = v
            elif v & 0xC0 == 0xC0:
                cfg = v & 7
                if cfg not in (0, 4, 5, 6, 7):
                    raise RuntimeError("RAM configuration %d at %04X" % (cfg, self.pc))
                self.map(cfg if cfg else 1)
        elif hi == 0xF4:
            self.porta = v
        elif hi == 0xF6:
            self.kline = v & 15
            if v & 0xC0 == 0xC0:
                self.ay_sel = self.porta & 15
            elif v & 0xC0 == 0x80:
                self.ay[self.ay_sel] = self.porta
                self.ay_log.append((self.us, self.ay_sel, self.porta))
        else:
            super().out(port, v)

    def inp(self, port):
        if port == 0xFB7E:
            return self.fdc.status()
        if port == 0xFB7F:
            return self.fdc.read()
        if port >> 8 == 0xF4:
            if self.ay_sel == 14 and self.kline < 10:
                return ~self.lines[self.kline] & 255
            return 0xFF
        return super().inp(port)

    # ---- running -----------------------------------------------------------
    def keys(self, spec):
        self.lines = [0] * 10
        for name in spec.split("+"):
            if name and name != "-":
                line, bit = KEYS[name]
                self.lines[line] |= 1 << bit

    def run_to(self, name, limit=30_000_000):
        bank, addr = self.sym[name]
        step = self.step
        for _ in range(limit):
            step()
            if self.pc == addr:
                return
        raise RuntimeError("%s not reached; PC=%04X SP=%04X page %d" % (name, self.pc, self.sp, self.page))

    def frames(self, n, keys=None, mark="Flip"):
        if keys is not None:
            self.keys(keys)
        for _ in range(n):
            self.run_to(mark)
            self.nframes += 1

    def start_game(self):
        """Through the menu (New game, first episode, default skill) to the first game frames."""
        def tap(k):
            self.frames(3, k, mark="MenuFrame")
            self.frames(3, "-", mark="MenuFrame")
        self.frames(3, "-", mark="MenuFrame")
        tap("fire")
        tap("fire")
        self.keys("fire")
        self.run_to("InputReset")
        self.keys("-")
        self.frames(2)
        self.nframes = 0

    # ---- inspection --------------------------------------------------------
    def peek(self, name, n=1, off=0):
        bank, addr = self.sym[name]
        v = self.m[addr + off:addr + off + n]
        return v[0] if n == 1 else bytes(v)

    def poke(self, name, value, off=0):
        self.m[self.sym[name][1] + off] = value & 255

    def screen(self):
        """Pen numbers of the displayed buffer, 200 rows of 4 x R1 (128; the menu 160)."""
        base = (self.crtc[12] & 0x30) << 10
        if base == 0x4000:
            buf = self.m[0x4000:0x8000] if self.page == 1 else self.phys[0x4000:0x8000]
        else:
            buf = self.m[base:base + 0x4000]
        out = []
        stride = 2 * (self.crtc[1] or 40)
        for y in range(200):
            row = []
            off = (y >> 3) * stride + (y & 7) * 0x800
            for b in buf[off:off + stride]:
                for s in (0, 1):
                    row.append(sum((b >> (bit - s) & 1) << i for i, bit in enumerate(cpc_gamedata.PEN_BITS)))
            out.append(row)
        return out

    def image(self):
        from PIL import Image
        rgb = cpc_gamedata.ga_rgb()
        pens = [tuple(int(c) for c in rgb.get(v, (0, 0, 0))) for v in self.pal[:16]]
        rows = self.screen()
        split = "wSplit" in self.sym and self.peek("wSplit")
        if split:                           # menu: platform.asm MenuSplit, which the model does not draw
            inks = [tuple(int(c) for c in rgb[v]) for v in self.peek("wSplitInks", 6)]
            pens[1:4] = inks[:3]
        width = len(rows[0])
        im = Image.new("RGB", (width, 200))
        im.putdata([pens[p] for row in rows for p in row])
        im = im.resize((4 * width, 400), Image.NEAREST)
        if split:
            text = [pens[0]] + inks[3:]
            low = Image.new("RGB", (2 * width, 200 - SPLIT_LINE))
            # mode 0 pen number back to the byte, then the byte's four mode 1 pixels
            data = []
            for row in rows[SPLIT_LINE:]:
                for x in range(0, width, 2):
                    b = cpc_gamedata.mode0(row[x], row[x + 1])
                    data += [text[(b >> (7 - i) & 1) | (b >> (3 - i) & 1) << 1] for i in range(4)]
            low.putdata(data)
            im.paste(low.resize((4 * width, 2 * low.height), Image.NEAREST), (0, 2 * SPLIT_LINE))
        return im

    def shot(self, path):
        self.image().save(path)


def main(argv):
    out = os.path.join(cpc_game.OUT, "shot.png")
    script = []
    n = 3
    dsk = None
    i = 0
    while i < len(argv):
        if argv[i] == "-d":
            dsk = os.path.join(cpc_game.OUT, "doomcpc.dsk")
            i += 1
        elif argv[i] == "-o":
            out = argv[i + 1]
            i += 2
        elif argv[i] == "-k":
            k, f = argv[i + 1].split(":")
            script.append((k, int(f)))
            i += 2
        else:
            n = int(argv[i])
            i += 1
    m = Machine.disk(dsk) if dsk else Machine()
    m.start_game()
    m.frames(n)
    t0, f0 = m.us, m.nframes
    for k, f in script:
        m.frames(f, k)
    if m.nframes > f0:
        print("%.1f ms per frame (model)" % ((m.us - t0) / 1000 / (m.nframes - f0)))
    m.shot(out)
    print(out)


if __name__ == "__main__":
    main(sys.argv[1:])
