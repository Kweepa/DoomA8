#!/usr/bin/env python3
"""Run the ZX game (snapshot, or the +3 disk with -d) headless: tools/cpc_z80.py's Z80 with Spectrum +3
paging, a 50 Hz IM2 interrupt, keyboard, AY register log and the floppy controller, with screenshots of
the shown screen. Time is cpc_z80's microsecond model (CPC instruction timing, which is close to
Spectrum T-states / 3.5469 on average); memory contention is not modelled.

Usage: zx_run.py [-d] [frames] [-k KEYS:FRAMES ...] [-o out.png]
       zx_run.py [-o out.png] -m KEY,KEY,...      (menu: those presses from the start, then a shot)
  keys: up down left right fire sleft sright esc 1-5 (or w a s d o p) (joined with +; "-" for none)
Importable: Machine(), m.frames(n, keys), m.shot(path), m.peek(symbol).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401
import cpc_game  # noqa: E402
import cpc_run  # noqa: E402
import cpc_z80  # noqa: E402
import zx_game  # noqa: E402
import zx_gamedata  # noqa: E402

FRAME_US = 19968                    # 69888 T at 3.5 MHz
INT_LEN_US = 9                      # /INT is held about 32 T
ROWS = {0xFE: 0, 0xFD: 1, 0xFB: 2, 0xF7: 3, 0xEF: 4, 0xDF: 5, 0xBF: 6, 0x7F: 7}
# name -> (row index as ROWS, bit)
KEYS = {"up": (2, 1), "down": (1, 1), "left": (5, 1), "right": (5, 0), "fire": (7, 0), "space": (7, 0),
        "enter": (6, 0), "return": (6, 0), "sleft": (1, 0), "sright": (1, 2), "esc": (7, 1), "y": (5, 4),
        "n": (7, 3), "w": (2, 1), "s": (1, 1), "a": (1, 0), "d": (1, 2), "o": (5, 1), "p": (5, 0),
        "1": (3, 0), "2": (3, 1), "3": (3, 2), "4": (3, 3), "5": (3, 4),
        "shift": (0, 0), "l": (6, 1), "0": (4, 0), "9": (4, 1), "8": (4, 2), "7": (4, 3), "6": (4, 4), "e": (2, 2),
        "i": (5, 2), "q": (2, 0), "k": (6, 2), "f": (1, 3), "m": (7, 2)}


class FDC(cpc_run.FDC):
    """The CPC model's uPD765 on +3 sector ids (1-9)."""


class Machine(cpc_z80.CPC):
    def __init__(self, banks=None, pc=None, symfile=None, z80=None):
        if banks is None:
            banks, pc = load_z80(z80 or zx_game.Z80)
        self.banks = [bytearray(b) for b in banks]
        mem = bytearray(0x10000)
        mem[0:0x4000] = b"\xFF" * 0x4000
        mem[0x4000:0x8000] = self.banks[5]
        mem[0x8000:0xC000] = self.banks[2]
        mem[0xC000:] = self.banks[0]
        super().__init__(mem, pc, 0x5B00)
        self.cur = 0
        self.scr = 0
        self.i = 0x3F
        self.next_int = FRAME_US
        self.int_end = 0
        self.lines = [0] * 8
        self.joy = 0
        self.border = 0
        self.ay_sel = 0
        self.ay = [0] * 16
        self.ay_log = []
        self.port1ffd = 0
        self.sym = cpc_game.symbols(symfile or os.path.join(zx_game.OUT, "a", "game.sym"))
        self.nframes = 0
        self.fdc = None
        self.lost = 0

    @classmethod
    def disk(cls, dsk=None):
        """Boot a +3 disk as the Loader option would: its first sector at &FE00 in bank 3, entered at
        &FE10 (the boot configuration's banks 4, 7, 6 below are not modelled: the stub pages normally
        before it touches them)."""
        dsk = dsk or os.path.join(zx_game.ROOT, "zx", "build", "disk", "doomzx.dsk")
        fdc = FDC(open(dsk, "rb").read())
        banks = [bytearray(0x4000) for _ in range(8)]
        banks[3][0x3E00:] = fdc.sectors[0, 0, 1]
        m = cls(banks, 0xFE10, os.path.join(os.path.dirname(dsk), "a", "game.sym"))
        m.map(3)
        m.fdc = fdc
        m.fdc.motor = True
        return m

    # ---- paging and ports ----------------------------------------------------------------------------
    def map(self, bank):
        if bank == self.cur:
            return
        self.banks[self.cur][:] = self.m[0xC000:]
        self.m[0xC000:] = self.banks[bank]
        self.cur = bank

    def bank(self, n):
        """Current contents of ZX bank n."""
        if n == 5:
            return self.m[0x4000:0x8000]
        if n == 2:
            return self.m[0x8000:0xC000]
        return self.m[0xC000:] if n == self.cur else self.banks[n]

    def out(self, port, v):
        if port & 1 == 0:
            self.border = v & 7
        elif port & 0xC002 == 0x4000:
            if v & 0x20:
                raise RuntimeError("&7FFD lock bit at %04X" % self.pc)
            self.map(v & 7)
            self.scr = v >> 3 & 1
        elif port & 0xF002 == 0x1000:
            self.port1ffd = v
            if self.fdc:
                self.fdc.motor = bool(v & 8)
        elif port & 0xF002 == 0x3000:
            self.fdc.write(v)
        elif port & 0xC002 == 0xC000:
            self.ay_sel = v & 15
        elif port & 0xC002 == 0x8000:
            self.ay[self.ay_sel] = v
            self.ay_log.append((self.us, self.ay_sel, v))

    def inp(self, port):
        if port & 1 == 0:
            v = 0
            hi = port >> 8
            for row, idx in ROWS.items():
                if ~hi & ~row & 0xFF:
                    v |= self.lines[idx]
            return (~v & 0x1F) | 0xE0
        if port & 0xFF == 0x1F:
            return self.joy
        if port & 0xF002 == 0x2000:
            return self.fdc.status() if self.fdc else 0x80
        if port & 0xF002 == 0x3000:
            return self.fdc.read()
        return 0xFF

    # ---- interrupt (IM 2) and the instructions cpc_z80 leaves out -------------------------------------------
    def step(self):
        if self.us >= self.next_int:
            self.int_end = self.next_int + INT_LEN_US
            self.next_int += FRAME_US
            self.pending = True
        if self.pending:
            if self.iff and not self.ei_delay:
                self.pending = False
                self.iff = False
                self.push(self.pc)
                self.pc = self.rd16(self.i << 8 | 0xFF)
                self.us += 5
                return
            if self.us > self.int_end:
                self.pending = False
                self.lost += 1
        super().step()

    def step_ed(self):
        op = self.m[self.pc]
        if op == 0x47:                  # ld i, a
            self.pc = (self.pc + 1) & 0xFFFF
            self.i = self.r[7]
            return 2
        return super().step_ed()

    # ---- running -----------------------------------------------------------------------------------
    def addr(self, name):
        bank, a = self.sym[name]
        return zx_game.zx_addr(bank, a)

    def keys(self, spec):
        self.lines = [0] * 8
        for name in spec.split("+"):
            if name and name != "-":
                row, bit = KEYS[name]
                self.lines[row] |= 1 << bit

    def run_to(self, name, limit=30_000_000):
        addr = self.addr(name)
        step = self.step
        for _ in range(limit):
            step()
            if self.pc == addr:
                return
        raise RuntimeError("%s not reached; PC=%04X SP=%04X bank %d" % (name, self.pc, self.sp, self.cur))

    def frames(self, n, keys=None, mark="Flip"):
        if keys is not None:
            self.keys(keys)
        for _ in range(n):
            self.run_to(mark)
            self.nframes += 1

    def ticks(self, n, keys=None):
        """Run n 60 Hz ticks of machine time, keys held (menus, intermission)."""
        if keys is not None:
            self.keys(keys)
        end = self.us + n * 1e6 / 60
        step = self.step
        while self.us < end:
            step()

    def press(self, keys, n=1):
        """Press and release keys n times (6 ticks each way)."""
        for _ in range(n):
            self.ticks(6, keys)
            self.ticks(6, "-")

    def start_game(self):
        """Through the menu (New game, Knee-deep in the dead, Hurt me plenty) to the first game frames."""
        if self.fdc:
            self.run_to("MenuRunB", 200_000_000)        # (loading)
        self.ticks(30)
        self.press("fire", 2)
        self.keys("fire")
        self.run_to("InputReset")
        self.keys("-")
        self.frames(2)
        self.nframes = 0

    def peek(self, name, n=1, off=0):
        a = self.addr(name) + off
        v = self.m[a:a + n]
        return v[0] if n == 1 else bytes(v)

    def poke(self, name, value, off=0):
        self.m[self.addr(name) + off] = value & 255

    # ---- screen ------------------------------------------------------------------------------------
    def screen_bytes(self, which=None):
        b = self.bank(7 if (self.scr if which is None else which) else 5)
        return bytes(b[:0x1B00])

    def image(self, which=None):
        from PIL import Image
        scr = self.screen_bytes(which)
        im = Image.new("RGB", (256 + 32, 192 + 32), zx_gamedata.ZX_RGB[self.border])
        px = im.load()
        for y in range(192):
            off = zx_gamedata.row_offset(y)
            for bx in range(32):
                b = scr[off + bx]
                a = scr[0x1800 + (y >> 3) * 32 + bx]
                br = 8 if a & 0x40 else 0
                ink, paper = zx_gamedata.ZX_RGB[(a & 7) | br], zx_gamedata.ZX_RGB[(a >> 3 & 7) | br]
                for i in range(8):
                    px[16 + bx * 8 + i, 16 + y] = ink if b >> (7 - i) & 1 else paper
        return im.resize((2 * im.width, 2 * im.height), Image.NEAREST)

    def shot(self, path, which=None):
        self.image(which).save(path)


def load_z80(path):
    data = open(path, "rb").read()
    n = data[30] | data[31] << 8
    pc = data[32] | data[33] << 8
    i = 32 + n
    banks = [bytearray(0x4000) for _ in range(8)]
    while i < len(data):
        ln = data[i] | data[i + 1] << 8
        page = data[i + 2]
        assert ln == 0xFFFF, "compressed pages not supported"
        banks[page - 3][:] = data[i + 3:i + 3 + 0x4000]
        i += 3 + 0x4000
    return banks, pc


def main(argv):
    out = os.path.join(zx_game.OUT, "shot.png")
    script, n, i, disk = [], 3, 0, False
    while i < len(argv):
        if argv[i] == "-d":
            disk = True
            i += 1
            continue
        if argv[i] == "-o":
            out = argv[i + 1]
            i += 2
        elif argv[i] == "-m":                  # menu: shot after these presses, e.g. -m down,fire,-
            m = Machine.disk() if disk else Machine()
            if disk:
                m.run_to("MenuRunB", 200_000_000)
            m.ticks(30)
            for k in argv[i + 1].split(","):
                m.press(k) if k != "-" else m.ticks(12)
            m.shot(out)
            print(out, "lost interrupts:", m.lost)
            return
        elif argv[i] == "-k":
            k, f = argv[i + 1].split(":")
            script.append((k, int(f)))
            i += 2
        else:
            n = int(argv[i])
            i += 1
    m = Machine.disk() if disk else Machine()
    m.start_game()
    m.frames(n)
    t0, f0 = m.us, m.nframes
    for k, f in script:
        m.frames(f, k)
    if m.nframes > f0:
        print("%.1f ms per frame (model)" % ((m.us - t0) / 1000 / (m.nframes - f0)))
    m.shot(out)
    print(out, "lost interrupts:", m.lost)


if __name__ == "__main__":
    main(sys.argv[1:])
