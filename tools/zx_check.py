#!/usr/bin/env python3
"""Pixel check of the ZX game build: the E1M1 spawn room from several positions and yaws against
tools/gbc_room.py with the CPC's view and 8-bit projection (tools/cpc_spec.py), drawn at full x
resolution (224 x 160, gbc_genlines.ref_line). Also times the frames.

Usage: zx_check.py [yaw_step]      (default 8; 1 = every yaw)
Needs a built snapshot (tools/zx_game.py).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401
import cpc_scene  # noqa: E402
import cpc_spec as cs  # noqa: E402
import gbc_genlines as gl  # noqa: E402
import gbc_room as gr  # noqa: E402
import zx_gamedata  # noqa: E402
import zx_run  # noqa: E402


def spec(sc, cam, yaw):
    gr.FOCAL, gr.CX, gr.CY, gr.VW, gr.VH = cs.FOCAL, cs.CX, cs.CY, cs.VW, cs.VH
    gr.RECIP = cs.RECIP8
    gr.set_scene(*sc["room"])
    fb = set()
    for s in gr.segments(cam[0], cam[2], yaw, cam[1]):
        gl.ref_line(fb, *s[1:])
    return fb


def view(m):
    """Set pixels of the view in the buffer being drawn."""
    scr = m.bank(7 if m.peek("wDrawHi") == 0xC0 else 5)
    out = set()
    for y in range(160):
        off = zx_gamedata.row_offset(y) + 2
        for bx in range(28):
            b = scr[off + bx]
            if b:
                for i in range(8):
                    if b >> (7 - i) & 1:
                        out.add((bx * 8 + i, y))
    return out


def main():
    step = int(sys.argv[1]) if len(sys.argv) > 1 else 8
    sc = cpc_scene.scene()
    cx, cy, cz = sc["cam"]
    cams = [(cx, cy, cz), (cx + 0x0537, cy, cz + 0x0A11), (cx - 0x0820, cy + 0x0300, cz + 0x0143)]
    m = zx_run.Machine()
    m.start_game()
    bad = n = 0
    room_us = 0
    for cam in cams:
        for yaw in range(0, 256, step):
            m.run_to("ProjectScene")
            for name, v in zip(("wCamX", "wCamY", "wCamZ"), cam):
                m.poke(name, v)
                m.poke(name, v >> 8, 1)
            m.poke("wYaw", yaw)
            m.run_to("DrawScene")
            t = m.us
            m.run_to("DrawWorldObjects")
            room_us += m.us - t
            got, want = view(m), spec(sc, cam, yaw)
            n += 1
            if got != want:
                bad += 1
                if bad <= 5:
                    print("  cam %s yaw %d: %d pixels differ (%d drawn, %d expected)" %
                          (cam, yaw, len(got ^ want), len(got), len(want)))
                    if bad == 1:
                        m.shot(os.path.join(zx_run.zx_game.OUT, "check_bad.png"), 1 - m.scr)
    print("room render: %d poses, %d wrong; room drawing %.1f ms average (model)" % (n, bad, room_us / n / 1000))
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
