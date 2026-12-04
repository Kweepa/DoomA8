#!/usr/bin/env python3
"""Unit checks for the CPC spike's math and line routines against the Python spec."""
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_build as cb  # noqa: E402
import cpc_check as ck  # noqa: E402
import cpc_spec as cs  # noqa: E402
import cpc_z80 as z  # noqa: E402
import gbc_genlines as gl  # noqa: E402
import gbc_room as gr  # noqa: E402

RET = 0xBF80
sym = None
image = None


def call(name, **regs):
    m = z.CPC(image, sym[name], 0xBF00)
    for k, v in regs.items():
        if k == "a":
            m.r[7] = v & 255
        else:
            m.set_rp({"bc": 0, "de": 1, "hl": 2}[k], v)
    m.push(RET)
    n = 0
    while m.pc != RET:
        m.step()
        n += 1
        assert n < 100000, "%s stuck at %04X" % (name, m.pc)
    return m


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


def main():
    global sym, image
    cb.build(False)
    sym = cb.symbols()
    image = open(cb.SNA, "rb").read()[256:]
    rnd = random.Random(1)
    fails = {}

    def check(name, got, want, args):
        if got != want:
            fails.setdefault(name, []).append((args, got, want))

    for _ in range(2000):
        a, e = rnd.randrange(256), rnd.randrange(256)
        m = call("MUL8", a=a, de=e)
        check("mul8", m.hl(), a * e, (a, e))
        d, t = rnd.randrange(-20000, 20000), rnd.randrange(-127, 128)
        check("smul16", s16(call("SMUL16", de=d, a=t).rp(1)), gr.smul16(d, t), (d, t))
        zz = rnd.randrange(256, 32768)
        v = rnd.randrange(-20000, 20000)
        s, zn = gr.norm(zz)
        R = cs.RECIP8[zn - 128]
        m = call("SETRECIP", de=zz)
        check("setrecip", (m.m[sym["PRJ_R"]], m.m[sym["PRJ_SH"]]), (R, s), zz)
        n = z.CPC(m.m, sym["PROJMUL"], 0xBF00)
        n.set_rp(1, v)
        n.push(RET)
        while n.pc != RET:
            n.step()
        check("projmul", s16(n.rp(1)), cs.project(v, R, s), (v, zz))
        dd = rnd.randrange(1, 20000)
        nn = rnd.randrange(0, dd + 1) * rnd.choice((1, -1))
        dd *= rnd.choice((1, -1))
        check("lerp16", s16(call("LERP16", de=v, bc=nn, hl=dd).rp(1)), cs.lerp(v, nn, dd), (v, nn, dd))

    lines = gl.test_lines() + [(rnd.randrange(cs.VW), rnd.randrange(cs.VH),
                                rnd.randrange(cs.VW), rnd.randrange(cs.VH)) for _ in range(2000)]
    us = px = 0
    for x0, y0, x1, y1 in lines:
        m = call("DRAWLINE", bc=x0 << 8 | y0, de=x1 << 8 | y1)
        want = set()
        cs.line(want, x0, y0, x1, y1)
        got = set(ck.decode(m.m, 0x4000 if m.m[sym["DRAW_HI"] + 1] == 0x40 else 0xC000))
        check("drawline", sorted(got ^ want)[:4], [], (x0, y0, x1, y1))
        us += m.us
        px += len(want)
    # vertical special case: every start row and end row (both directions), all pixel phases
    vus = vpx = 0
    for y0 in range(cs.VH):
        for y1 in range(y0 % 3, cs.VH, 3):
            x = (y0 * 5 + y1 * 3) % cs.VW
            buf = 0x40 if (y0 + y1) & 1 else 0xC0
            blank = bytearray(image)
            blank[sym["DRAW_HI"] + 1] = buf
            m = z.CPC(bytes(blank), sym["DRAWLINE"], 0xBF00)
            m.set_rp(0, x << 8 | y0)
            m.set_rp(1, x << 8 | y1)
            m.push(RET)
            n = 0
            while m.pc != RET:
                m.step()
                n += 1
                assert n < 100000, "vertical stuck: x %d y %d %d" % (x, y0, y1)
            want = {(x >> 1, y) for y in range(min(y0, y1), max(y0, y1) + 1)}
            check("vertical", sorted(set(ck.decode(m.m, buf << 8)) ^ want)[:4], [], (x, y0, y1, buf))
            vus += m.us
            vpx += len(want)
    print("verticals: %d px, %.1f us/px including setup" % (vpx, vus / vpx))
    for name in ("mul8", "smul16", "setrecip", "projmul", "lerp16", "drawline", "vertical"):
        f = fails.get(name, [])
        print("%-9s %s" % (name, "ok" if not f else "%d FAIL, e.g. %s" % (len(f), f[:3])))
    print("lines: %d, %d px, %.1f us/px including setup" % (len(lines), px, us / px))
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
