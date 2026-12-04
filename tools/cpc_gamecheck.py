#!/usr/bin/env python3
"""Pixel check of the translated renderer in the CPC game build: the E1M1 spawn room from several
positions and yaws against tools/gbc_room.py run with the CPC view and 8-bit projection.

Usage: cpc_gamecheck.py [yaw_step]      (default 8; 1 = every yaw)
Needs a built snapshot (tools/cpc_game.py).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401  (the pinned GBC tools)
import cpc_build  # noqa: E402
import cpc_run  # noqa: E402
import cpc_spec as cs  # noqa: E402
import gbc_room as gr  # noqa: E402


def spec(sc, cam, yaw):
    gr.FOCAL, gr.CX, gr.CY, gr.VW, gr.VH = cs.FOCAL, cs.CX, cs.CY, cs.VW, cs.VH
    gr.RECIP = cs.RECIP8                                    # projection and lerp are gbc_room's own
    gr.set_scene(*sc["room"])
    return cs.pixels([s for s in gr.segments(cam[0], cam[2], yaw, cam[1])])


def view(m):
    """Non-paper pixels of the view in the buffer being drawn."""
    base = m.peek("wDrawHi") << 8
    if base == 0x4000:
        buf = m.m[0x4000:0x8000] if m.page == 1 else m.phys[0x4000:0x8000]
    else:
        buf = m.m[0xC000:0x10000]
    out = set()
    for y in range(160):
        row = (y >> 3) * 80 + (y & 7) * 0x800 + 12
        for bx in range(56):
            b = buf[row + bx]
            if b:
                for p in range(2):
                    if any(b >> (bit - p) & 1 for bit in (7, 3, 5, 1)):
                        out.add((bx * 2 + p, y))
    return out


def main():
    step = int(sys.argv[1]) if len(sys.argv) > 1 else 8
    sc = cpc_build.scene()
    cx, cy, cz = sc["cam"]
    cams = [(cx, cy, cz), (cx + 0x0537, cy, cz + 0x0A11), (cx - 0x0820, cy + 0x0300, cz + 0x0143)]
    m = cpc_run.Machine()
    m.start_game()
    bad = n = 0
    for cam in cams:
        for yaw in range(0, 256, step):
            m.run_to("ProjectScene")
            for name, v in zip(("wCamX", "wCamY", "wCamZ"), cam):
                m.poke(name, v)
                m.poke(name, v >> 8, 1)
            m.poke("wYaw", yaw)
            m.run_to("DrawWorldObjects")
            got, want = view(m), spec(sc, cam, yaw)
            n += 1
            if got != want:
                bad += 1
                if bad <= 5:
                    print("  cam %s yaw %d: %d pixels differ (%d drawn, %d expected)" %
                          (cam, yaw, len(got ^ want), len(got), len(want)))
    print("room render: %d poses, %d wrong" % (n, bad))
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
