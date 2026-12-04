#!/usr/bin/env python3
"""Pixel spec for the CPC renderer: tools/gbc_room.py / gbc_entity.py with the CPC's cheaper math.

View: 112 x 160 fat (mode 0) pixels. The pipeline works in square "hires" coordinates 224 x 160,
as the A8 and BBC builds do, and the line routine halves x.

Differences from the GBC:
  view       : VW x VH, FOCAL below (the A8's horizontal field of view)
  projection : 8-bit reciprocal M = round(FOCAL * 256 / zn), p = (|v| * M) >> (8 + s)
  lerp       : 8-bit fraction t = round(|n| * 256 / |d|) capped at 255, (|Y| * t) >> 8
"""
import contextlib

import gbc_entity as ge
import gbc_genlines as gl
import gbc_room as gr

VW, VH = 224, 160           # hires coordinates
BYTES = VW // 4             # screen bytes per row (2 fat pixels each)
CX, CY = VW // 2, VH // 2
FOCAL = 117                 # CX * 100 / 96, as the A8's 96 / 100
RECIP8 = [int(round(FOCAL * 256.0 / zn)) for zn in range(128, 256)]
assert max(RECIP8) <= 255


def project(v, R, s):
    mag = (abs(v) * R) >> (8 + s)
    return -mag if v < 0 else mag


def lerp(Y, n, d):
    sign = (Y < 0) ^ (n < 0) ^ (d < 0)
    an, ad = abs(n), abs(d)
    assert an <= ad, "lerp needs |n| <= |d|"
    while ad > 255:
        an >>= 1
        ad >>= 1
    if ad == 0:
        return 0
    t = min(255, (an * 256 + ad // 2) // ad)
    q = (abs(Y) * t) >> 8
    return -q if sign else q


@contextlib.contextmanager
def cpc_math():
    """Run the shared GBC pipeline with the CPC's view and arithmetic."""
    names = ("FOCAL", "CX", "CY", "VW", "VH", "RECIP", "project", "lerp")
    saved = [getattr(gr, n) for n in names]
    for n, v in zip(names, (FOCAL, CX, CY, VW, VH, RECIP8, project, lerp)):
        setattr(gr, n, v)
    try:
        yield
    finally:
        for n, v in zip(names, saved):
            setattr(gr, n, v)


def segments(sc, yaw, ents):
    """[(edge key, x0, y0, x1, y1)] of the scene (cpc_build.scene()) under the current math."""
    cx, cy, cz = sc["cam"]
    gr.set_scene(*sc["room"])
    out = [(("room", s[0]),) + s[1:] for s in gr.segments(cx, cz, yaw, cy)]
    if ents:
        for i, (_, mv, me, shift, radius, ox, oz, oy, oyaw) in enumerate(sc["ents"]):
            out += [((i, s[0]),) + s[1:] for s in
                    ge.entity_segments(cx, cz, cy, yaw, ox, oz, oy, oyaw, mv, me, shift, radius)]
    return out


def line(fb, x0, y0, x1, y1):
    """drawline: hires ends, fat pixels."""
    gl.ref_line(fb, x0 >> 1, y0, x1 >> 1, y1)


def pixels(segs):
    fb = set()
    for s in segs:
        line(fb, *s[1:])
    return fb
