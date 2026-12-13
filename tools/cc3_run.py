#!/usr/bin/env python3
"""CoCo 3 machine model around tools/cc3_6809.py: 128K GIME MMU, video, 60 Hz border and timer interrupts,
keyboard, right joystick, DAC log, WD1773 disk. Timing is this model's, not a real machine's.

Importable: Machine(segs, sym) maps the built segments straight in; m.call(label), m.frames(n, keys),
m.shot(path), m.peek / poke(symbol).
Usage: cc3_run.py [frames] [-k KEYS:FRAMES ...] [-o out.png]      boots cc3/build/doomcc3.dsk
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cc3_6809  # noqa: E402

# name -> (row: PA bit, column: PB bit)
KEYS = {}
for _r, _names in enumerate(("@ a b c d e f g", "h i j k l m n o", "p q r s t u v w",
                             "x y z up down left right space", "0 1 2 3 4 5 6 7",
                             "8 9 : ; , - . /", "enter clear break alt ctrl f1 f2 shift")):
    for _c, _n in enumerate(_names.split()):
        KEYS[_n] = (_r, _c)

LINE = 114                              # CPU cycles a scan line at 1.79 MHz (113.67)
LINES = 262
DONE = 0xFEFE                           # return address that ends call()


BYTE = 28                               # CPU cycles a disk byte, at 0.89 MHz
class FDC:
    """WD1773 behind the CoCo's drive control latch: restore, seek, read and write sector; one drive. The CPU clock is not
    slowed, so disk times are in half-speed cycles."""

    def __init__(self, image):
        self.img = image
        self.latch = self.status = self.track = self.sector = self.data = self.head = 0
        self.buf, self.at = b"", 0
        self.reads = self.writes = 0
        self.wbuf = None
        self.protect = False
        self.fail = 0                   # this many reads end in a CRC error

    def intrq(self, m):
        self.latch &= 0x7F
        if self.latch & 0x20:
            m.nmi = True

    def read(self, m, r):
        assert m.slow, "FDC at 1.79 MHz, PC=%04X" % m.pc
        if r == 0:
            v = self.status | (2 if (self.buf or self.wbuf is not None) and m.cyc >= self.at else 0)
            return v
        if r == 1:
            return self.track
        if r == 2:
            return self.sector
        if self.buf:
            assert m.cyc <= self.at + BYTE, "disk byte lost at PC=%04X" % m.pc
            self.data = self.buf[0]
            self.buf = self.buf[1:]
            self.at += BYTE
            if not self.buf:
                self.status = 0x08 if self.fail else 0
                self.fail = max(0, self.fail - 1)
        return self.data

    def write(self, m, a, v):
        if a == 0xFF40:
            self.latch = v
            if v & 0x80:
                if self.buf or self.wbuf is not None:
                    m.cyc = max(m.cyc, self.at)
                elif not self.status & 1:
                    self.intrq(m)
            return
        assert m.slow and self.latch & 8, "FDC write, PC=%04X" % m.pc
        if a == 0xFF49:
            self.track = v
        elif a == 0xFF4A:
            self.sector = v
        elif a == 0xFF4B:
            self.data = v
            if self.wbuf is not None:
                assert self.at <= m.cyc <= self.at + BYTE, "disk byte late at PC=%04X" % m.pc
                self.wbuf.append(v)
                self.at += BYTE
                if len(self.wbuf) == 256:
                    o = (self.head * 18 + self.sector - 1) * 256
                    self.img = self.img[:o] + bytes(self.wbuf) + self.img[o + 256:]
                    self.wbuf = None
                    self.writes += 1
                    self.status = 0x08 if self.fail else 0
                    self.fail = max(0, self.fail - 1)
        elif a == 0xFF48:
            c = v >> 4
            self.buf, self.wbuf = b"", None
            self.status = 0
            if c == 0:
                self.track = self.head = 0
                self.intrq(m)
            elif c == 1:
                self.track = self.head = self.data
                self.intrq(m)
            elif c == 8:
                assert self.track == self.head < 35 and 1 <= self.sector <= 18
                o = (self.head * 18 + self.sector - 1) * 256
                self.buf = self.img[o:o + 256]
                self.at = m.cyc + 400
                self.status = 1
                self.reads += 1
            elif c == 10:
                assert self.track == self.head < 35 and 1 <= self.sector <= 18
                if self.protect:
                    self.status = 0x40
                    self.intrq(m)
                else:
                    self.wbuf, self.at, self.status = bytearray(), m.cyc + 400, 1


class Machine(cc3_6809.CPU):
    def __init__(self, blocks=None, sym=None):
        super().__init__()
        self.ram = [bytearray(0x2000) for _ in range(16)]           # physical $30-$3F
        for b, d in (blocks or {}).items():
            self.ram[b & 15][:] = d
        self.sym = sym or {}
        self.mmu = [0x38, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37] * 2
        self.task = 0
        self.gime = bytearray(16)                                   # $FF90-$FF9F as written
        self.pal = bytearray(16)
        self.const_page = False
        self.keys = set()
        self.joy = [32, 32]
        self.buttons = 0
        self.pia = bytearray(0x40)
        self.ddr0 = self.ddr1 = 0
        self.dac = []
        self.clicks = 0
        self.log_dac = False
        self.pend_irq = self.pend_firq = 0
        self.timer = 0
        self.timer_on = False
        self.timer_at = 0
        self.line = 0
        self.next_line = LINE
        self.nframes = 0
        self.slow = False
        self.palog = []
        self.fdc = None
        self.writes = None
        self.modes = bytearray(LINES)                               # VRES of each line this frame
        self.hooks = {}                                             # address -> function(m), called before it runs
        self.remap()

    @classmethod
    def disk(cls, image, sym):
        """As Disk BASIC's DOS command leaves it: the boot track at $2600, PC = $2602."""
        m = cls(sym=sym)
        m.fdc = FDC(image)
        m.fdc.latch = 0x29
        m.fdc.track = m.fdc.head = 34
        m.mmu = list(range(0x38, 0x40)) * 2
        m.remap()
        m.gime[0] = 0xCC
        m.slow = True
        m.s = 0x7F00
        for i, v in enumerate(image[34 * 18 * 256:]):
            m.wr(0x2600 + i, v)
        assert m.rd(0x2600) == 0x4F and m.rd(0x2601) == 0x53
        m.pc = 0x2602
        return m

    # ---- memory ----------------------------------------------------------------------------------
    def remap(self):
        base = 8 * self.task
        self.slots = [self.ram[self.mmu[base + i] & 15] for i in range(8)]

    def hi_read(self, a):
        if a < 0xFF00:
            return self.ram[15][0x1E00 + (a & 255)]
        if a >= 0xFFF0:                         # vectors: the ROM's, pointing into $FEEE..
            return {0xFFF2: 0xFE, 0xFFF3: 0xEE, 0xFFF4: 0xFE, 0xFFF5: 0xF1, 0xFFF6: 0xFE, 0xFFF7: 0xF4,
                    0xFFF8: 0xFE, 0xFFF9: 0xF7, 0xFFFA: 0xFE, 0xFFFB: 0xFA, 0xFFFC: 0xFE, 0xFFFD: 0xFD,
                    0xFFFE: 0x8C, 0xFFFF: 0x1B}.get(a, 0)
        return self.io_read(a)

    def hi_write(self, a, v):
        if a < 0xFF00:
            self.ram[15][0x1E00 + (a & 255)] = v
        else:
            self.io_write(a, v)

    def io_read(self, a):
        if a == 0xFF00:
            if not self.pia[1] & 4:
                return self.ddr0
            col = self.pia[2]
            v = 0x7F
            for r, c in self.keys:
                if not col >> c & 1:
                    v &= ~(1 << r)
            v &= ~(self.buttons & 15)
            sel = (self.pia[1] >> 3 & 1) | (self.pia[3] >> 3 & 1) << 1
            level = self.joy[sel] if sel < 2 else 32
            if level >= self.pia[0x20] >> 2:
                v |= 0x80
            return v
        if a == 0xFF92:
            v, self.pend_irq = self.pend_irq, 0
            self.irqs()
            return v
        if a == 0xFF93:
            v, self.pend_firq = self.pend_firq, 0
            self.irqs()
            return v
        if 0xFF48 <= a <= 0xFF4B and self.fdc:
            return self.fdc.read(self, a & 3)
        if 0xFFA0 <= a < 0xFFB0:
            return self.mmu[a & 15]
        if 0xFFB0 <= a < 0xFFC0:
            return self.pal[a & 15]
        if 0xFF00 <= a < 0xFF40:
            return self.pia[a & 0x23]
        return 0

    def irqs(self):
        g = self.gime
        self.irq = bool(g[0] & 0x20 and self.pend_irq & g[2])
        self.firq = bool(g[0] & 0x10 and self.pend_firq & g[3])

    def io_write(self, a, v):
        if 0xFFB0 <= a < 0xFFC0:
            self.palog.append((self.line, a & 15, v))
            self.pal[a & 15] = v & 63
        elif 0xFFA0 <= a < 0xFFB0:
            assert 0x30 <= v & 0x3F <= 0x3F, "MMU %04X = %02X at %04X" % (a, v, self.pc)
            self.mmu[a & 15] = v & 0x3F
            self.remap()
        elif 0xFF90 <= a < 0xFFA0:
            self.gime[a & 15] = v
            if a == 0xFF91:
                if self.task != v & 1:
                    self.task = v & 1
                    self.remap()
            elif a == 0xFF94:
                self.timer_on = bool((v & 15) << 8 | self.gime[5])
                self.timer_at = self.cyc + self.period()
            elif a in (0xFF90, 0xFF92, 0xFF93):
                self.irqs()
        elif a == 0xFFD8 or a == 0xFFD9:
            self.slow = a == 0xFFD8
        elif a == 0xFF00 and not self.pia[1] & 4:
            self.ddr0 = v
        elif 0xFF00 <= a < 0xFF40:
            sel = (self.pia[1] | self.pia[3]) & 8, self.pia[0x23] & 8
            self.pia[a & 0x23] = v
            now = (self.pia[1] | self.pia[3]) & 8, self.pia[0x23] & 8
            if sel[1] != now[1] and self.pia[0x20] >> 2 or now[1] and sel[0] != now[0]:
                self.clicks += 1                # the speaker cut off or on at a level, or switched while on
            # the speaker hears the DAC only with sound on (PIA1 CB2) and the selector at 0 (PIA0 CA2, CB2)
            heard = self.pia[0x23] & 8 and not (self.pia[1] | self.pia[3]) & 8
            if a == 0xFF20 and self.log_dac and heard:
                self.dac.append((self.cyc, v >> 2))
        elif self.fdc and 0xFF40 <= a < 0xFF60:
            self.fdc.write(self, a, v)

    def period(self):
        n = ((self.gime[4] & 15) << 8 | self.gime[5]) + 2
        return n // 2 if self.gime[1] & 0x20 else n * LINE

    # ---- running ------------------------------------------------------------------------------------
    def tick(self):
        """Events up to self.cyc."""
        while self.cyc >= self.next_line:
            self.next_line += LINE
            self.line += 1
            self.modes[self.line % LINES] = self.gime[9]
            if self.line == 192:
                self.pend_irq |= 8
                self.pend_firq |= 8
                self.irqs()
            elif self.line == LINES:
                self.line = 0
                self.nframes += 1
                self.on_frame()
        if self.timer_on and self.cyc >= self.timer_at:
            self.timer_at += max(self.period(), 1)
            self.pend_irq |= 32
            self.pend_firq |= 32
            self.irqs()

    def on_frame(self):
        pass

    def run_until(self, stop, limit=10 ** 8):
        end = self.cyc + limit
        step, tick, hooks = self.step, self.tick, self.hooks
        while not stop():
            if self.pc in hooks:
                hooks[self.pc](self)
            step()
            if self.cyc >= self.next_line or self.timer_on:
                tick()
            if self.cyc > end:
                raise RuntimeError("cycle limit at PC=%04X" % self.pc)

    def frames(self, n, keys=()):
        self.press(keys)
        t = self.nframes + n
        self.run_until(lambda: self.nframes >= t)

    def press(self, keys):
        if isinstance(keys, str):
            keys = [k for k in keys.split("+") if k and k != "-"]
        self.keys = {KEYS[k] for k in keys}

    def call(self, name, limit=3 * 10 ** 7, **regs):
        """JSR to a label with registers set; interrupts as they are. -> cycles."""
        for r, v in regs.items():
            setattr(self, r, v)
        c = self.cyc
        s = self.s
        self.push16(DONE)
        self.pc = self.sym[name] if isinstance(name, str) else name
        step, tick = self.step, self.tick
        while self.pc != DONE:
            step()
            if self.cyc >= self.next_line or self.timer_on:
                tick()
            if self.cyc - c > limit:
                raise RuntimeError("%s: cycle limit at PC=%04X" % (name, self.pc))
        assert self.s == s, "%s: S %04X -> %04X" % (name, s, self.s)
        return self.cyc - c

    # ---- looking in -----------------------------------------------------------------------------------
    def at(self, name):
        return self.sym[name] if isinstance(name, str) else name

    def peek(self, name, n=None):
        a = self.at(name)
        if n is None:
            return self.rd(a)
        return bytes(self.rd(a + i) for i in range(n))

    def peekw(self, name):
        return self.rd16(self.at(name))

    def poke(self, name, *vals):
        a = self.at(name)
        for i, v in enumerate(vals):
            self.wr(a + i, v & 255)

    def pokew(self, name, v):
        self.wr16(self.at(name), v & 0xFFFF)

    def screen(self, block):
        """192 rows of 160 pens from the buffer at a physical block."""
        mem = self.ram[block & 15] + self.ram[block + 1 & 15]
        return [[v >> 4 if i == 0 else v & 15 for v in mem[y * 80:y * 80 + 80] for i in (0, 1)]
                for y in range(192)]

    def shown(self):
        return (self.gime[13] << 8 | self.gime[14]) >> 10 & 0x3F

    def shot(self, path, block=None):
        from PIL import Image
        import cc3_gamedata as gd
        rgb = gd.cmp_rgb if getattr(self, "composite", False) else gd.gime_rgb
        im = Image.new("RGB", (320, 192))
        px = im.load()
        for y, row in enumerate(self.screen(self.shown() if block is None else block)):
            four = self.modes[y] == 0x15                            # 320 x 4 colours
            for x, p in enumerate(row):
                px[2 * x, y] = rgb(self.pal[p >> 2 if four else p])
                px[2 * x + 1, y] = rgb(self.pal[p & 3 if four else p])
        im.resize((640, 384)).save(path)


def direct(level=1, build=None):
    """The game's segments mapped as after loading `level`, stack ready, interrupts off. build:
    (segs, sym) of cc3_game.build()."""
    import cc3_game
    segs, sym = (build or cc3_game.build(gen=False, quiet=True))[:2]
    m = Machine(cc3_game.blocks(segs, "level%d" % level), sym)
    m.mmu = [0x3C, 0x34, 0x35, 0x36, 0x37, 0x3D, 0x3E, 0x3F, 0x3C, 0x30, 0x31, 0x36, 0x37, 0x3D, 0x3E, 0x3F]
    m.remap()
    m.s = sym["wStackTop"]
    m.gime[0] = 0x4C | 0x20 | 0x10
    m.poke("wHeld", level - 1)
    return m


def main():
    import cc3_dsk
    args = sys.argv[1:]
    n = int(args.pop(0)) if args and args[0].isdigit() else 600
    out, keys = os.path.join(os.path.dirname(HERE), "cc3", "build", "run.png"), []
    while args:
        a = args.pop(0)
        if a == "-k":
            k, f = args.pop(0).rsplit(":", 1)
            keys.append((k, int(f)))
        elif a == "-o":
            out = args.pop(0)
    m = Machine.disk(*cc3_dsk.make(gen=False, quiet=True))
    for k, f in keys:
        m.frames(f, k)
    m.frames(n)
    m.shot(out)
    print("PC=%04X after %d frames, %d sectors read; %s" % (m.pc, m.nframes, m.fdc.reads, out))


if __name__ == "__main__":
    main()
