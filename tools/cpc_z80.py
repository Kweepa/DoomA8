#!/usr/bin/env python3
"""Small headless Z80 + CPC timing model for tools/cpc_check.py.

Time is in microseconds: the CPC Gate Array stretches every instruction to whole microseconds.
Models: Gate Array interrupt every 52 scanlines, VSYNC on PPI port B bit 0, CRTC R12/R13 writes.
Covers unprefixed, CB and the ED instructions the spike uses. IX / IY raise an error.
H, N and P/V are not computed (nothing tests them here).
"""

SF, ZF, CF = 0x80, 0x40, 0x01
LINE_US = 64
INT_US = 52 * LINE_US
FRAME_US = 312 * LINE_US
VSYNC_US = 8 * LINE_US


class CPC:
    def __init__(self, mem, pc, sp):
        self.m = bytearray(mem)
        self.pc, self.sp = pc, sp
        self.r = [0] * 8                # B C D E H L - A  (index 6 unused)
        self.f = 0
        self.alt = [0] * 8
        self.af_alt = (0, 0)
        self.us = 0
        self.iff = False
        self.ei_delay = False
        self.next_int = INT_US
        self.pending = False
        self.crtc_sel = 0
        self.crtc = [0] * 18

    # ---- helpers -----------------------------------------------------------
    def rd16(self, a):
        return self.m[a] | self.m[(a + 1) & 0xFFFF] << 8

    def wr16(self, a, v):
        self.m[a] = v & 255
        self.m[(a + 1) & 0xFFFF] = v >> 8 & 255

    def fetch(self):
        v = self.m[self.pc]
        self.pc = (self.pc + 1) & 0xFFFF
        return v

    def fetch16(self):
        v = self.rd16(self.pc)
        self.pc = (self.pc + 2) & 0xFFFF
        return v

    def push(self, v):
        self.sp = (self.sp - 2) & 0xFFFF
        self.wr16(self.sp, v)

    def pop(self):
        v = self.rd16(self.sp)
        self.sp = (self.sp + 2) & 0xFFFF
        return v

    def hl(self):
        return self.r[4] << 8 | self.r[5]

    def rp(self, p):
        return self.sp if p == 3 else self.r[p * 2] << 8 | self.r[p * 2 + 1]

    def set_rp(self, p, v):
        v &= 0xFFFF
        if p == 3:
            self.sp = v
        else:
            self.r[p * 2], self.r[p * 2 + 1] = v >> 8, v & 255

    def get(self, i):
        return self.m[self.hl()] if i == 6 else self.r[i]

    def put(self, i, v):
        if i == 6:
            self.m[self.hl()] = v
        else:
            self.r[i] = v

    def cond(self, y):
        flag = (ZF, CF, 0x04, SF)[y >> 1]
        if y >> 1 == 2:
            raise NotImplementedError("parity condition")
        return bool(self.f & flag) == bool(y & 1)

    def szf(self, v):
        return (v & SF) | (ZF if v == 0 else 0)

    def alu(self, op, v):
        a = self.r[7]
        c = self.f & CF
        if op in (0, 1):
            t = a + v + (c if op == 1 else 0)
            res, cy = t & 255, t > 255
        elif op in (2, 3, 7):
            t = a - v - (c if op == 3 else 0)
            res, cy = t & 255, t < 0
        else:
            res, cy = (a & v if op == 4 else a ^ v if op == 5 else a | v), False
        self.f = self.szf(res) | (CF if cy else 0)
        if op != 7:
            self.r[7] = res

    def rot(self, op, v):
        c = self.f & CF
        if op == 0:                     # rlc
            cy, res = v >> 7, (v << 1 | v >> 7)
        elif op == 1:                   # rrc
            cy, res = v & 1, (v >> 1 | v << 7)
        elif op == 2:                   # rl
            cy, res = v >> 7, (v << 1 | c)
        elif op == 3:                   # rr
            cy, res = v & 1, (v >> 1 | c << 7)
        elif op == 4:                   # sla
            cy, res = v >> 7, v << 1
        elif op == 5:                   # sra
            cy, res = v & 1, (v >> 1 | v & 0x80)
        elif op == 7:                   # srl
            cy, res = v & 1, v >> 1
        else:
            raise NotImplementedError("sll")
        res &= 255
        return res, cy

    # ---- I/O ---------------------------------------------------------------
    def out(self, port, v):
        hi = port >> 8
        if hi == 0xBC:
            self.crtc_sel = v & 31
        elif hi == 0xBD and self.crtc_sel < 18:
            self.crtc[self.crtc_sel] = v

    def inp(self, port):
        if port >> 8 == 0xF5:
            return 1 if self.us % FRAME_US < VSYNC_US else 0
        return 0xFF

    # ---- execution ---------------------------------------------------------
    def step(self):
        if self.us >= self.next_int:
            self.pending = True
            self.next_int += INT_US
        if self.pending and self.iff and not self.ei_delay:
            self.pending = False
            self.iff = False
            self.push(self.pc)
            self.pc = 0x38
            self.us += 5
            return
        self.ei_delay = False
        op = self.fetch()
        x, y, z = op >> 6, op >> 3 & 7, op & 7
        p, q = y >> 1, y & 1
        r = self.r
        t = 1
        if x == 1:
            if op == 0x76:
                raise NotImplementedError("halt")
            self.put(y, self.get(z))
            t = 2 if y == 6 or z == 6 else 1
        elif x == 2:
            self.alu(y, self.get(z))
            t = 2 if z == 6 else 1
        elif x == 0:
            if z == 0:
                if y == 1:
                    now = (r[7], self.f)
                    r[7], self.f = self.af_alt
                    self.af_alt = now
                elif y >= 2:
                    d = self.fetch()
                    d -= 256 if d > 127 else 0
                    if y == 2:
                        r[0] = (r[0] - 1) & 255
                        take, t = r[0] != 0, 3
                    elif y == 3:
                        take, t = True, 2
                    else:
                        take, t = self.cond(y - 4), 2
                    if take:
                        self.pc = (self.pc + d) & 0xFFFF
                        t += 1
            elif z == 1:
                if q == 0:
                    self.set_rp(p, self.fetch16())
                else:
                    v = self.hl() + self.rp(p)
                    self.f = (self.f & ~CF) | (CF if v > 0xFFFF else 0)
                    self.set_rp(2, v)
                t = 3
            elif z == 2:
                if p < 2:
                    a = self.rp(p)
                    if q:
                        r[7] = self.m[a]
                    else:
                        self.m[a] = r[7]
                    t = 2
                else:
                    a = self.fetch16()
                    if p == 2:
                        if q:
                            self.set_rp(2, self.rd16(a))
                        else:
                            self.wr16(a, self.hl())
                        t = 5
                    else:
                        if q:
                            r[7] = self.m[a]
                        else:
                            self.m[a] = r[7]
                        t = 4
            elif z == 3:
                self.set_rp(p, self.rp(p) + (-1 if q else 1))
                t = 2
            elif z in (4, 5):
                v = (self.get(y) + (1 if z == 4 else -1)) & 255
                self.put(y, v)
                self.f = (self.f & CF) | self.szf(v)
                t = 3 if y == 6 else 1
            elif z == 6:
                self.put(y, self.fetch())
                t = 3 if y == 6 else 2
            else:
                if y < 4:               # rlca rrca rla rra: only C changes
                    r[7], cy = self.rot(y, r[7])
                    self.f = (self.f & ~CF) | cy
                elif y == 5:
                    r[7] ^= 255
                elif y == 6:
                    self.f |= CF
                elif y == 7:
                    self.f ^= CF
                else:
                    raise NotImplementedError("daa")
        else:
            if z == 0:
                t = 2
                if self.cond(y):
                    self.pc = self.pop()
                    t = 4
            elif z == 1:
                if q == 0:
                    v = self.pop()
                    if p == 3:
                        r[7], self.f = v >> 8, v & 255
                    else:
                        self.set_rp(p, v)
                    t = 3
                elif p == 0:
                    self.pc = self.pop()
                    t = 3
                elif p == 1:
                    for i in range(6):
                        r[i], self.alt[i] = self.alt[i], r[i]
                elif p == 2:
                    self.pc = self.hl()
                else:
                    self.sp = self.hl()
                    t = 2
            elif z == 2:
                a = self.fetch16()
                if self.cond(y):
                    self.pc = a
                t = 3
            elif z == 3:
                if y == 0:
                    self.pc = self.fetch16()
                    t = 3
                elif y == 1:
                    t = self.step_cb()
                elif y == 2:
                    self.out(r[7] << 8 | self.fetch(), r[7])
                    t = 3
                elif y == 3:
                    r[7] = self.inp(r[7] << 8 | self.fetch())
                    t = 3
                elif y == 5:
                    r[2], r[3], r[4], r[5] = r[4], r[5], r[2], r[3]
                elif y == 6:
                    self.iff = False
                elif y == 7:
                    self.iff = True
                    self.ei_delay = True
                else:
                    raise NotImplementedError("ex (sp),hl")
            elif z == 4:
                a = self.fetch16()
                t = 3
                if self.cond(y):
                    self.push(self.pc)
                    self.pc = a
                    t = 5
            elif z == 5:
                if q == 0:
                    self.push(r[7] << 8 | self.f if p == 3 else self.rp(p))
                    t = 4
                elif p == 0:
                    a = self.fetch16()
                    self.push(self.pc)
                    self.pc = a
                    t = 5
                elif p == 2:
                    t = self.step_ed()
                else:
                    raise NotImplementedError("IX / IY at %04X" % (self.pc - 1))
            elif z == 6:
                self.alu(y, self.fetch())
                t = 2
            else:
                self.push(self.pc)
                self.pc = y * 8
                t = 4
        self.us += t

    def step_cb(self):
        op = self.fetch()
        x, y, z = op >> 6, op >> 3 & 7, op & 7
        v = self.get(z)
        if x == 0:
            v, cy = self.rot(y, v)
            self.put(z, v)
            self.f = self.szf(v) | cy
        elif x == 1:
            bit = v & (1 << y)
            self.f = (self.f & CF) | (0 if bit else ZF) | (bit & SF)
            return 3 if z == 6 else 2
        elif x == 2:
            self.put(z, v & ~(1 << y) & 255)
        else:
            self.put(z, v | 1 << y)
        return 4 if z == 6 else 2

    def step_ed(self):
        op = self.fetch()
        x, y, z = op >> 6, op >> 3 & 7, op & 7
        p, q = y >> 1, y & 1
        r = self.r
        bc = r[0] << 8 | r[1]
        if x == 1:
            if z == 0:
                v = self.inp(bc)
                if y != 6:
                    r[y] = v
                self.f = (self.f & CF) | self.szf(v)
                return 4
            if z == 1:
                self.out(bc, 0 if y == 6 else r[y])
                return 4
            if z == 2:
                c = self.f & CF
                v = self.hl() + self.rp(p) + c if q else self.hl() - self.rp(p) - c
                res = v & 0xFFFF
                self.f = (res >> 8 & SF) | (ZF if res == 0 else 0) | (CF if v < 0 or v > 0xFFFF else 0)
                self.set_rp(2, res)
                return 4
            if z == 3:
                a = self.fetch16()
                if q:
                    self.set_rp(p, self.rd16(a))
                else:
                    self.wr16(a, self.rp(p))
                return 6
            if z == 4:
                a = r[7]
                r[7] = -a & 255
                self.f = self.szf(r[7]) | (CF if a else 0)
                return 2
            if z == 6:
                return 2                # im
        elif op in (0xA0, 0xB0):        # ldi, ldir
            de = r[2] << 8 | r[3]
            self.m[de] = self.m[self.hl()]
            self.set_rp(2, self.hl() + 1)
            self.set_rp(1, de + 1)
            self.set_rp(0, bc - 1)
            if op == 0xB0 and bc != 1:
                self.pc = (self.pc - 2) & 0xFFFF
                return 6
            return 5
        elif op == 0xB1:                # cpir, one pass per step
            v = self.m[self.hl()]
            res = (r[7] - v) & 255
            self.set_rp(2, self.hl() + 1)
            self.set_rp(0, bc - 1)
            self.f = (self.f & CF) | (res & SF) | (ZF if res == 0 else 0)
            if res and bc != 1:
                self.pc = (self.pc - 2) & 0xFFFF
                return 6
            return 4
        raise NotImplementedError("ED %02X" % op)
