#!/usr/bin/env python3
"""Build the CPC spike, run it headless on tools/cpc_z80.py, compare pixels with the Python spec
and print timings.

Usage: cpc_check.py [yaw_step_between_test_poses]   (default 8: 32 poses)
"""
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_build as cb  # noqa: E402
import cpc_spec as cs  # noqa: E402
import cpc_z80 as z  # noqa: E402

PHASES = ("clear", "room", "ents", "hud", "flip")


def spec_pixels(sc, yaw, ents):
    with cs.cpc_math():
        return cs.pixels(cs.segments(sc, yaw, ents))


def decode(mem, base):
    """{(x, y): pen} for the non-paper pixels of the viewport."""
    out = {}
    for y in range(cs.VH):
        row = base + (y >> 3) * 64 + (y & 7) * 0x800 + cb.VIEW_BYTE_X
        for bx in range(cs.BYTES):
            b = mem[row + bx]
            if not b:
                continue
            for p in range(2):
                pen = sum((b >> (bit - p) & 1) << i for i, bit in enumerate((7, 3, 5, 1)))
                if pen:
                    out[(bx * 2 + p, y)] = pen
    return out


def run_to(m, addr, limit=20_000_000):
    end = m.us + limit
    m.step()
    while m.pc != addr:
        m.step()
        if m.us > end:
            sys.exit("cpc_check: stuck, PC=%04X" % m.pc)


def run(sc, sym, yaws, ents):
    data = open(cb.SNA, "rb").read()
    m = z.CPC(data[256:], sym["START"], 0xBF00)
    run_to(m, sym["MARK_CLEAR"])
    m.m[sym["YAW_STEP"]] = 0
    marks = [sym["MARK_" + p.upper()] for p in PHASES] + [sym["MARK_END"]]
    totals = [0] * len(PHASES)
    frames = []
    bad = 0
    for yaw in yaws:
        if m.pc != sym["MARK_CLEAR"]:
            run_to(m, sym["MARK_CLEAR"])
        m.m[sym["CAM_YAW"]] = yaw
        stamps = [m.us]
        for a in marks[1:]:
            run_to(m, a)
            stamps.append(m.us)
        for i in range(len(PHASES)):
            totals[i] += stamps[i + 1] - stamps[i]
        frames.append(stamps[-1] - stamps[0])
        base = (m.m[sym["DRAW_BUF"]] ^ 0x80) << 8       # flip has already toggled it
        got = decode(m.m, base)
        want = spec_pixels(sc, yaw, ents)
        wrong = {k for k, v in got.items() if v != 1} | (set(got) ^ want)
        if wrong:
            bad += 1
            if bad <= 5:
                print("  yaw %3d: %d pixels differ (%d drawn, %d expected), e.g. %s" %
                      (yaw, len(wrong), len(got), len(want), sorted(wrong)[:4]))
    n = len(yaws)
    print("%s: %d poses, %d wrong" % ("room + objects" if ents else "room only", n, bad))
    for i, p in enumerate(PHASES):
        print("   %-6s %7.2f ms" % (p, totals[i] / n / 1000))
    work = sum(totals[:4]) / n
    print("   work (no vsync wait) %.1f ms = %.1f fps; with the wait %.1f ms = %.1f fps  (worst %.1f ms)" %
          (work / 1000, 1e6 / work, sum(frames) / n / 1000, 1e6 / (sum(frames) / n), max(frames) / 1000))
    return bad


def spawn_pose(sc, sym):
    m = z.CPC(open(cb.SNA, "rb").read()[256:], sym["START"], 0xBF00)
    run_to(m, sym["MARK_CLEAR"])
    m.m[sym["YAW_STEP"]] = 0
    m.m[sym["CAM_YAW"]] = sc["yaw"]
    t = [m.us]
    for a in ("MARK_ROOM", "MARK_ENTS", "MARK_HUD", "MARK_FLIP"):
        run_to(m, sym[a])
        t.append(m.us)
    print("spawn pose: clear %.1f room %.1f objects %.1f hud %.1f ms, work %.1f ms = %.1f fps" %
          tuple([(t[i + 1] - t[i]) / 1000 for i in range(4)] + [(t[4] - t[0]) / 1000, 1e6 / (t[4] - t[0])]))


def shown_ms(mem, base, font):
    """The "msNNN" readout of a screen buffer -> NNN, or None if it is not one."""
    at = 22 * 64 + cb.VIEW_BYTE_X + (cs.BYTES - 20) // 2
    text = ""
    for col in range(5):
        cell = [mem[base + at + col * 4 + x + line * 0x800] for line in range(8) for x in range(4)]
        for i, ch in enumerate(cb.MS_GLYPHS):
            if cell == font[i * 32:i * 32 + 32]:
                text += ch
    return int(text[2:]) if len(text) == 5 and text[:2] == "ms" else None


def readout(sym, frames=100):
    """Spin the camera; the number on screen must be the previous frame's length, in vsyncs."""
    m = z.CPC(open(cb.SNA, "rb").read()[256:], sym["START"], 0xBF00)
    run_to(m, sym["MARK_CLEAR"])
    font = cb.ms_font()
    starts, shown, bad = [m.us], [], 0
    for _ in range(frames):
        run_to(m, sym["MARK_FLIP"])
        shown.append(shown_ms(m.m, m.m[sym["DRAW_BUF"]] << 8, font))
        run_to(m, sym["MARK_CLEAR"])
        starts.append(m.us)
    for i in range(1, frames):
        want = round((starts[i] - starts[i - 1]) / 19968) * 20
        bad += shown[i] != want
    seen = sorted(set(shown[1:]), key=lambda v: v or 0)
    print("readout: %d frames, %d wrong; values shown %s, mean %.1f ms" %
          (frames - 1, bad, seen, sum(v or 0 for v in shown[1:]) / (frames - 1)))
    return bad


def main():
    step = int(sys.argv[1]) if len(sys.argv) > 1 else 8
    yaws = list(range(0, 256, step))
    bad = 0
    for ents in (False, True):
        sc = cb.build(ents)
        sym = cb.symbols()
        t = time.time()
        bad += run(sc, sym, yaws, ents)
        print("   (%.0f s)" % (time.time() - t))
    spawn_pose(sc, sym)
    bad += readout(sym)
    sizes()
    sys.exit(1 if bad else 0)


def sizes():
    s = cb.symbols()
    print("program %d bytes; code and variables %d, data %d" %
          (s["MOD_END"] - s["START"], s["MOD_DATA"] - s["START"], s["MOD_END"] - s["MOD_DATA"]))


if __name__ == "__main__":
    main()
