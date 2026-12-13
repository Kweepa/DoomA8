#!/usr/bin/env python3
"""Menu music for the CoCo 3: tools/gbc_genmusic.py (the A8 menu tune) for cc3/game/music.asm, which mixes
three square waves and noise in software at 7867 Hz (one sample every two scan lines).

Same stream and instrument formats. A voice's column is an index into MusInc, the phase steps of the
pitches the tune uses; a voice in noise class is the mixer's noise at its volume. 60 Hz player.

Usage: cc3_genmusic.py <outdir>      writes <outdir>/cc3music.inc
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cpc_ref  # noqa: E402,F401  (the pinned GBC tools)
import gbc_genmusic as gm  # noqa: E402

LINE_HZ = 3579545.0 / 227.5
RATE = LINE_HZ / 2


def main():
    tmp = os.path.join(sys.argv[1], "music.inc")
    out = os.path.join(sys.argv[1], "cc3music.inc")
    if os.path.exists(tmp):
        os.remove(tmp)
    steps = []

    def period(hz, ch):
        n = min(32767, max(1, int(round(hz * 65536 / RATE))))
        if n not in steps:
            steps.append(n)
        return steps.index(n)
    gm.GB_VBL_HZ = LINE_HZ / 262
    gm.ORDER = (0, 1, 2)
    gm.SPF_GB = tuple(min(65535, int(round(256.0 * gm.gp.PAL_PHI2 / gm.GB_VBL_HZ / p))) for p in gm.gp.RATE_PERIOD)
    gm.period, gm.nr43 = period, lambda hz: 0
    gm.main()
    assert len(steps) <= 256, "%d pitches" % len(steps)
    with open(tmp, encoding="ascii") as f:
        text = f.read()
    os.remove(tmp)
    i, j = text.index("MusVolTab:"), text.index("MusInst:")
    text = text[:i] + text[j:] + "MusInc:   ; phase step a sample, 0.16\n"
    for k in range(0, len(steps), 12):
        text += "    dw " + ",".join(str(v) for v in steps[k:k + 12]) + "\n"
    with open(out, "w", encoding="ascii", newline="\n") as f:
        f.write(text)
    print("cc3_genmusic: %d pitches" % len(steps))


if __name__ == "__main__":
    main()
