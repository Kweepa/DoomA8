#!/usr/bin/env python3
"""6809 interpreter with cycle counts for the CoCo 3 port's checks (tools/cc3_run.py adds the machine).

Every documented instruction; an undocumented opcode raises. Memory is eight 8K slots (self.slots) with
I/O hooks for $FF00-$FFFF (io_read / io_write). self.cyc counts CPU cycles.
Importable: CPU(); cpu.step(); cpu.run(cycles).
"""

# cycles of page-0 opcodes (indexed modes: plus the postbyte's)
CYC0 = [
    6, 0, 0, 6, 6, 0, 6, 6, 6, 6, 6, 0, 6, 6, 3, 6,          # 0x direct RMW
    0, 0, 2, 4, 0, 0, 5, 9, 0, 2, 3, 0, 3, 2, 8, 6,          # 1x
    3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3,          # 2x branches
    4, 4, 4, 4, 5, 5, 5, 5, 0, 5, 3, 6, 20, 11, 0, 19,       # 3x
    2, 0, 0, 2, 2, 0, 2, 2, 2, 2, 2, 0, 2, 2, 0, 2,          # 4x
    2, 0, 0, 2, 2, 0, 2, 2, 2, 2, 2, 0, 2, 2, 0, 2,          # 5x
    6, 0, 0, 6, 6, 0, 6, 6, 6, 6, 6, 0, 6, 6, 3, 6,          # 6x indexed RMW
    7, 0, 0, 7, 7, 0, 7, 7, 7, 7, 7, 0, 7, 7, 4, 7,          # 7x extended RMW
    2, 2, 2, 4, 2, 2, 2, 0, 2, 2, 2, 2, 4, 7, 3, 0,          # 8x imm
    4, 4, 4, 6, 4, 4, 4, 4, 4, 4, 4, 4, 6, 7, 5, 5,          # 9x direct
    4, 4, 4, 6, 4, 4, 4, 4, 4, 4, 4, 4, 6, 7, 5, 5,          # Ax indexed
    5, 5, 5, 7, 5, 5, 5, 5, 5, 5, 5, 5, 7, 8, 6, 6,          # Bx extended
    2, 2, 2, 4, 2, 2, 2, 0, 2, 2, 2, 2, 3, 0, 3, 0,          # Cx imm
    4, 4, 4, 6, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5,          # Dx
    4, 4, 4, 6, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5,          # Ex
    5, 5, 5, 7, 5, 5, 5, 5, 5, 5, 5, 5, 6, 6, 6, 6,          # Fx
]
# CC bits
C, V, Z, N, I, H, F, E = 1, 2, 4, 8, 16, 32, 64, 128


class CPU:
    def __init__(self):
        self.a = self.b = self.dp = 0
        self.x = self.y = self.u = self.s = self.pc = 0
        self.cc = I | F
        self.cyc = 0
        self.slots = [bytearray(0x2000) for _ in range(8)]
        self.irq = self.firq = False        # line levels, set by the machine
        self.nmi = False                    # edge, cleared when taken
        self.wait = 0                       # 1 SYNC, 2 CWAI
        self.ninstr = 0

    # ---- memory ----------------------------------------------------------------------------------
    def rd(self, a):
        if a >= 0xFE00:
            return self.hi_read(a)
        return self.slots[a >> 13][a & 0x1FFF]

    def wr(self, a, v):
        if a >= 0xFE00:
            self.hi_write(a, v)
        else:
            self.slots[a >> 13][a & 0x1FFF] = v

    def hi_read(self, a):
        return self.slots[7][a & 0x1FFF]

    def hi_write(self, a, v):
        self.slots[7][a & 0x1FFF] = v

    def rd16(self, a):
        return self.rd(a) << 8 | self.rd(a + 1 & 0xFFFF)

    def wr16(self, a, v):
        self.wr(a, v >> 8)
        self.wr(a + 1 & 0xFFFF, v & 255)

    def f8(self):
        pc = self.pc
        self.pc = pc + 1 & 0xFFFF
        if pc >= 0xFE00:
            return self.hi_read(pc)
        return self.slots[pc >> 13][pc & 0x1FFF]

    def f16(self):
        h = self.f8()
        return h << 8 | self.f8()

    @property
    def d(self):
        return self.a << 8 | self.b

    @d.setter
    def d(self, v):
        self.a, self.b = v >> 8 & 255, v & 255

    # ---- addressing ------------------------------------------------------------------------------
    def ea_dir(self):
        return self.dp << 8 | self.f8()

    def getr(self, n):
        return (self.x, self.y, self.u, self.s)[n]

    def setr(self, n, v):
        v &= 0xFFFF
        if n == 0:
            self.x = v
        elif n == 1:
            self.y = v
        elif n == 2:
            self.u = v
        else:
            self.s = v

    def ea_idx(self):
        p = self.f8()
        n = p >> 5 & 3
        r = self.getr(n)
        if p < 0x80:
            o = p & 31
            self.cyc += 1
            return r + (o - 32 if o & 16 else o) & 0xFFFF
        m = p & 15
        ind = p & 16
        if m == 0:
            assert not ind, "[,r+]"
            self.setr(n, r + 1)
            self.cyc += 2
            ea = r
        elif m == 1:
            self.setr(n, r + 2)
            self.cyc += 3
            ea = r
        elif m == 2:
            assert not ind, "[,-r]"
            ea = r - 1 & 0xFFFF
            self.setr(n, ea)
            self.cyc += 2
        elif m == 3:
            ea = r - 2 & 0xFFFF
            self.setr(n, ea)
            self.cyc += 3
        elif m == 4:
            ea = r
        elif m == 5:
            ea = r + (self.b ^ 128) - 128 & 0xFFFF
            self.cyc += 1
        elif m == 6:
            ea = r + (self.a ^ 128) - 128 & 0xFFFF
            self.cyc += 1
        elif m == 8:
            ea = r + (self.f8() ^ 128) - 128 & 0xFFFF
            self.cyc += 1
        elif m == 9:
            ea = r + self.f16() & 0xFFFF
            self.cyc += 4
        elif m == 11:
            ea = r + self.d & 0xFFFF
            self.cyc += 4
        elif m == 12:
            o = (self.f8() ^ 128) - 128
            ea = self.pc + o & 0xFFFF
            self.cyc += 1
        elif m == 13:
            o = self.f16()
            ea = self.pc + o & 0xFFFF
            self.cyc += 5
        elif m == 15 and ind and n == 0:
            ea = self.f16()
            self.cyc += 2
        else:
            raise RuntimeError("bad index postbyte $%02X at %04X" % (p, self.pc))
        if ind:
            ea = self.rd16(ea)
            self.cyc += 3
        return ea

    # ---- flags / ALU -------------------------------------------------------------------------------
    def nz8(self, v):                           # also clears V
        self.cc = self.cc & 0xF1 | (Z if v == 0 else 0) | (N if v & 128 else 0)

    def nz16(self, v):
        self.cc = self.cc & 0xF1 | (Z if v == 0 else 0) | (N if v & 0x8000 else 0)

    def add8(self, a, m, c=0):
        r = a + m + c
        cc = self.cc & 0xD0
        if (a ^ m ^ r) & 16:
            cc |= H
        if r > 255:
            cc |= C
        if (a ^ r) & (m ^ r) & 128:
            cc |= V
        r &= 255
        self.cc = cc | (Z if r == 0 else 0) | (N if r & 128 else 0)
        return r

    def sub8(self, a, m, c=0):
        r = a - m - c
        cc = self.cc & 0xF0
        if r < 0:
            cc |= C
        if (a ^ m) & (a ^ r) & 128:
            cc |= V
        r &= 255
        self.cc = cc | (Z if r == 0 else 0) | (N if r & 128 else 0)
        return r

    def add16(self, a, m):
        r = a + m
        cc = self.cc & 0xF0 | (r >> 16)
        if (a ^ r) & (m ^ r) & 0x8000:
            cc |= V
        r &= 0xFFFF
        self.cc = cc | (Z if r == 0 else 0) | (N if r & 0x8000 else 0)
        return r

    def sub16(self, a, m):
        r = a - m
        cc = self.cc & 0xF0 | (C if r < 0 else 0)
        if (a ^ m) & (a ^ r) & 0x8000:
            cc |= V
        r &= 0xFFFF
        self.cc = cc | (Z if r == 0 else 0) | (N if r & 0x8000 else 0)
        return r

    def rmw(self, op, v):
        """op = low nibble of the read-modify-write group."""
        cc = self.cc
        if op == 0:                             # NEG
            r = -v & 255
            cc = cc & 0xF0 | (C if v else 0) | (V if v == 128 else 0)
        elif op == 3:                           # COM
            r = v ^ 255
            cc = cc & 0xF0 | C
        elif op == 4:                           # LSR
            r = v >> 1
            cc = cc & 0xF2 | v & 1
        elif op == 6:                           # ROR
            r = v >> 1 | (cc & 1) << 7
            cc = cc & 0xF2 | v & 1
        elif op == 7:                           # ASR
            r = v >> 1 | v & 128
            cc = cc & 0xF2 | v & 1
        elif op == 8:                           # ASL
            r = v << 1 & 255
            cc = cc & 0xF0 | v >> 7 | (V if (v ^ v << 1) & 128 else 0)
        elif op == 9:                           # ROL
            r = v << 1 & 255 | cc & 1
            cc = cc & 0xF0 | v >> 7 | (V if (v ^ v << 1) & 128 else 0)
        elif op == 10:                          # DEC
            r = v - 1 & 255
            cc = cc & 0xF1 | (V if v == 128 else 0)
        elif op == 12:                          # INC
            r = v + 1 & 255
            cc = cc & 0xF1 | (V if v == 127 else 0)
        elif op == 13:                          # TST
            r = v
            cc &= 0xF1
        elif op == 15:                          # CLR
            r = 0
            cc = cc & 0xF0
        else:
            raise RuntimeError("bad RMW op %X at %04X" % (op, self.pc))
        self.cc = cc | (Z if r == 0 else 0) | (N if r & 128 else 0)
        return r

    # ---- stack ---------------------------------------------------------------------------------------
    def push8(self, v):
        self.s = self.s - 1 & 0xFFFF
        self.wr(self.s, v)

    def push16(self, v):
        self.push8(v & 255)
        self.push8(v >> 8)

    def pull8(self):
        v = self.rd(self.s)
        self.s = self.s + 1 & 0xFFFF
        return v

    def pull16(self):
        h = self.pull8()
        return h << 8 | self.pull8()

    def psh(self, m, use_u):
        p = self.u if use_u else self.s
        other = self.s if use_u else self.u
        n = 0
        for bit, v in ((128, self.pc), (64, other), (32, self.y), (16, self.x)):
            if m & bit:
                self.wr(p - 1 & 0xFFFF, v & 255)
                p = p - 2 & 0xFFFF
                self.wr(p, v >> 8)
                n += 2
        for bit, v in ((8, self.dp), (4, self.b), (2, self.a), (1, self.cc)):
            if m & bit:
                p = p - 1 & 0xFFFF
                self.wr(p, v)
                n += 1
        if use_u:
            self.u = p
        else:
            self.s = p
        self.cyc += n

    def pul(self, m, use_u):
        p = self.u if use_u else self.s
        n = 0
        for bit, name in ((1, "cc"), (2, "a"), (4, "b"), (8, "dp")):
            if m & bit:
                setattr(self, name, self.rd(p))
                p = p + 1 & 0xFFFF
                n += 1
        for bit, name in ((16, "x"), (32, "y"), (64, "s" if use_u else "u"), (128, "pc")):
            if m & bit:
                setattr(self, name, self.rd16(p))
                p = p + 2 & 0xFFFF
                n += 2
        if use_u:
            self.u = p
        else:
            self.s = p
        self.cyc += n

    # ---- TFR / EXG -------------------------------------------------------------------------------------
    R = {0: "d", 1: "x", 2: "y", 3: "u", 4: "s", 5: "pc", 8: "a", 9: "b", 10: "cc", 11: "dp"}

    def tfr(self, p, exg):
        s, t = self.R[p >> 4], self.R[p & 15]
        assert (p >> 4 < 8) == (p & 15 < 8), "mixed size TFR at %04X" % self.pc
        v = getattr(self, s)
        if exg:
            setattr(self, s, getattr(self, t))
        setattr(self, t, v)

    # ---- interrupts --------------------------------------------------------------------------------------
    def take(self, vec, full, mask):
        if self.wait != 2:
            if full:
                self.cc |= E
                self.psh(0xFF, False)
                self.cyc += 7
            else:
                self.cc &= ~E & 255
                self.psh(0x81, False)
                self.cyc += 7
        self.wait = 0
        self.cc |= mask
        self.pc = self.rd16(vec)

    def poll(self):
        """Interrupts between instructions; True if one was taken."""
        if self.nmi:
            self.nmi = False
            self.take(0xFFFC, True, I | F)
            return True
        if self.firq and not self.cc & F:
            self.take(0xFFF6, False, I | F)
            return True
        if self.irq and not self.cc & I:
            self.take(0xFFF8, True, I)
            return True
        if self.wait == 1 and (self.firq or self.irq):
            self.wait = 0
        return False

    # ---- one instruction ----------------------------------------------------------------------------------
    def cond(self, n):
        cc = self.cc
        n2 = n >> 1
        if n2 == 0:
            t = True
        elif n2 == 1:
            t = not cc & (C | Z)
        elif n2 == 2:
            t = not cc & C
        elif n2 == 3:
            t = not cc & Z
        elif n2 == 4:
            t = not cc & V
        elif n2 == 5:
            t = not cc & N
        elif n2 == 6:
            t = bool(cc & N) == bool(cc & V)
        else:
            t = not cc & Z and bool(cc & N) == bool(cc & V)
        return t != bool(n & 1)

    def step(self):
        if self.firq or self.irq or self.nmi:
            if self.poll():
                return
        if self.wait:
            self.cyc += 1
            return
        self.ninstr += 1
        op = self.f8()
        if op == 0x10 or op == 0x11:
            return self.paged(op)
        self.cyc += CYC0[op]
        hi = op >> 4
        if hi >= 8:
            self.alu(op, hi)
        elif hi == 2:
            o = self.f8()
            if self.cond(op & 15):
                self.pc = self.pc + (o ^ 128) - 128 & 0xFFFF
        elif hi == 4:
            self.a = self.rmw(op & 15, self.a)
        elif hi == 5:
            self.b = self.rmw(op & 15, self.b)
        elif hi == 0 or hi == 6 or hi == 7:
            ea = self.ea_dir() if hi == 0 else self.ea_idx() if hi == 6 else self.f16()
            lo = op & 15
            if lo == 14:
                self.pc = ea
            elif lo == 15:
                self.rmw(15, 0)
                self.wr(ea, 0)
            else:
                r = self.rmw(lo, self.rd(ea))
                if lo != 13:
                    self.wr(ea, r)
        else:
            self.misc(op)

    def alu(self, op, hi):
        lo = op & 15
        mode = hi & 3
        wide = lo == 3 or lo >= 12
        if lo == 13 and op < 0xC0:                          # BSR / JSR
            if mode == 0:
                o = self.f8()
                self.push16(self.pc)
                self.pc = self.pc + (o ^ 128) - 128 & 0xFFFF
            else:
                ea = self.ea_dir() if mode == 1 else self.ea_idx() if mode == 2 else self.f16()
                self.push16(self.pc)
                self.pc = ea
            return
        if mode == 0:
            ea = None
            if lo in (7, 13, 15):
                raise RuntimeError("bad opcode $%02X at %04X" % (op, self.pc - 1))
            v = self.f16() if wide else self.f8()
        else:
            ea = self.ea_dir() if mode == 1 else self.ea_idx() if mode == 2 else self.f16()
            if lo in (7, 13, 15):
                v = 0
            elif wide:
                v = self.rd16(ea)
            else:
                v = self.rd(ea)
        isb = op >= 0xC0
        if lo == 3:
            self.d = self.add16(self.d, v) if isb else self.sub16(self.d, v)
        elif lo == 12:
            if isb:
                self.d = v
                self.nz16(v)
            else:
                self.sub16(self.x, v)
        elif lo == 13:                                      # STD
            v = self.d
            self.nz16(v)
            self.wr16(ea, v)
        elif lo == 14:
            if isb:
                self.u = v
            else:
                self.x = v
            self.nz16(v)
        elif lo == 15:
            v = self.u if isb else self.x
            self.nz16(v)
            self.wr16(ea, v)
        else:
            r = self.b if isb else self.a
            if lo == 0:
                r = self.sub8(r, v)
            elif lo == 1:
                self.sub8(r, v)
            elif lo == 2:
                r = self.sub8(r, v, self.cc & 1)
            elif lo == 4:
                r &= v
                self.nz8(r)
            elif lo == 5:
                self.nz8(r & v)
            elif lo == 6:
                r = v
                self.nz8(r)
            elif lo == 7:
                self.nz8(r)
                self.wr(ea, r)
            elif lo == 8:
                r ^= v
                self.nz8(r)
            elif lo == 9:
                r = self.add8(r, v, self.cc & 1)
            elif lo == 10:
                r |= v
                self.nz8(r)
            elif lo == 11:
                r = self.add8(r, v)
            if isb:
                self.b = r
            else:
                self.a = r

    def misc(self, op):
        if op == 0x12:
            pass
        elif op == 0x13:
            self.wait = 1
        elif op == 0x16:
            o = self.f16()
            self.pc = self.pc + o & 0xFFFF
        elif op == 0x17:
            o = self.f16()
            self.push16(self.pc)
            self.pc = self.pc + o & 0xFFFF
        elif op == 0x19:                                    # DAA
            a, cc, add = self.a, self.cc, 0
            if cc & H or a & 15 > 9:
                add = 6
            if cc & C or a > 0x99 or (a > 0x8F and a & 15 > 9):
                add |= 0x60
            r = a + add
            self.a = r & 255
            c = cc & C | (C if r > 255 else 0)
            self.nz8(self.a)
            self.cc = self.cc & ~C & 255 | c
        elif op == 0x1A:
            self.cc |= self.f8()
        elif op == 0x1C:
            self.cc &= self.f8()
        elif op == 0x1D:
            self.a = 255 if self.b & 128 else 0
            v = self.cc & V
            self.nz16(self.d)
            self.cc |= v
        elif op == 0x1E or op == 0x1F:
            self.tfr(self.f8(), op == 0x1E)
        elif op == 0x30 or op == 0x31:
            v = self.ea_idx()
            if op == 0x30:
                self.x = v
            else:
                self.y = v
            self.cc = self.cc & ~Z & 255 | (Z if v == 0 else 0)
        elif op == 0x32:
            self.s = self.ea_idx()
        elif op == 0x33:
            self.u = self.ea_idx()
        elif op == 0x34:
            self.psh(self.f8(), False)
        elif op == 0x35:
            self.pul(self.f8(), False)
        elif op == 0x36:
            self.psh(self.f8(), True)
        elif op == 0x37:
            self.pul(self.f8(), True)
        elif op == 0x39:
            self.pc = self.pull16()
        elif op == 0x3A:
            self.x = self.x + self.b & 0xFFFF
        elif op == 0x3B:
            self.cc = self.pull8()
            if self.cc & E:
                self.pul(0xFE, False)
                self.cyc += 2 - 3 + 1 - 0               # 15 in all (6 + 12 pulled - 3)
            else:
                self.pc = self.pull16()
        elif op == 0x3C:
            self.cc &= self.f8()
            self.cc |= E
            self.psh(0xFF, False)
            self.cyc -= 12
            self.wait = 2
        elif op == 0x3D:
            v = self.a * self.b
            self.d = v
            self.cc = self.cc & 0xFA | (Z if v == 0 else 0) | (C if v & 128 else 0)
        elif op == 0x3F:
            self.cc |= E
            self.psh(0xFF, False)
            self.cyc -= 12
            self.cc |= I | F
            self.pc = self.rd16(0xFFFA)
        else:
            raise RuntimeError("bad opcode $%02X at %04X" % (op, self.pc - 1 & 0xFFFF))

    def paged(self, pre):
        op = self.f8()
        if pre == 0x10 and 0x21 <= op <= 0x2F:
            o = self.f16()
            self.cyc += 5
            if self.cond(op & 15):
                self.pc = self.pc + o & 0xFFFF
                self.cyc += 1
            return
        if op == 0x3F:
            self.cc |= E
            self.psh(0xFF, False)
            self.cyc += 8
            self.pc = self.rd16(0xFFF4 if pre == 0x10 else 0xFFF2)
            return
        lo, mode = op & 15, op >> 4 & 3
        isb = op >= 0xC0
        ok = {(0x10, False): (3, 12, 14, 15), (0x10, True): (14, 15), (0x11, False): (3, 12)}.get((pre, isb), ())
        if op < 0x80 or lo not in ok or (mode == 0 and lo == 15):
            raise RuntimeError("bad opcode $%02X%02X at %04X" % (pre, op, self.pc - 2 & 0xFFFF))
        ld = lo >= 14
        self.cyc += ((4, 6, 6, 7) if ld else (5, 7, 7, 8))[mode]
        if mode == 0:
            ea, v = None, self.f16()
        else:
            ea = self.ea_dir() if mode == 1 else self.ea_idx() if mode == 2 else self.f16()
            v = 0 if lo == 15 else self.rd16(ea)
        if pre == 0x10:
            if lo == 3:
                self.sub16(self.d, v)
            elif lo == 12:
                self.sub16(self.y, v)
            elif lo == 14:
                if isb:
                    self.s = v
                else:
                    self.y = v
                self.nz16(v)
            else:
                v = self.s if isb else self.y
                self.nz16(v)
                self.wr16(ea, v)
        else:
            self.sub16(self.u if lo == 3 else self.s, v)
