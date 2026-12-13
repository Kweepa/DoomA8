#!/usr/bin/env python3
"""Menu music for the CPC: tools/gbc_genmusic.py (the A8 menu tune) re-targeted to the AY-3-8912.

Same stream and instrument formats. SID voices 1-3 play on AY channels A-C; columns 0-4 are AY tone
periods (12 bits), or the noise period when a voice is in noise class. The player steps at 60 Hz.

Usage: cpc_genmusic.py <outdir> [AY clock Hz]      writes <outdir>/music.inc (clock: 1 MHz; the ZX
build passes 1773400)
"""
import math
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cpc_ref  # noqa: E402,F401  (the pinned GBC tools)
import gbc_genmusic as gm  # noqa: E402

AY_CLOCK = 62500.0                          # 1 MHz / 16


def period(hz, ch):
    return max(1, min(4095, int(round(AY_CLOCK / max(hz, 1.0)))))


def noise(hz):
    return max(1, min(31, int(round(AY_CLOCK / max(hz * 16.0, 1.0)))))


def main():
    global AY_CLOCK
    if len(sys.argv) > 2:
        AY_CLOCK = float(sys.argv[2]) / 16
    out = os.path.join(sys.argv[1], "music.inc")
    if os.path.exists(out):
        os.remove(out)
    gm.GB_VBL_HZ = 60.0
    gm.ORDER = (0, 1, 2)
    gm.SPF_GB = tuple(min(65535, int(round(256.0 * gm.gp.PAL_PHI2 / 60.0 / p))) for p in gm.gp.RATE_PERIOD)
    gm.period, gm.nr43 = period, noise
    gm.main()
    # linear SID level -> logarithmic AY volume (a step is 3 dB)
    vol = [0] + [max(1, min(15, int(round(15 + 2 * math.log2(v / 15.0))))) for v in range(1, 16)]
    with open(out, encoding="ascii") as f:
        text = f.read()
    text, n = re.subn(r"(MusVolTab:.*\n    db ).*", lambda m: m.group(1) + ",".join("$%02X" % v for v in vol), text)
    assert n == 1
    # the packed stream sits beside the AI (the overlay is full); the tables stay with the player
    assert "MusTokens:" in text and "MusTokensEnd:" in text
    text = text.replace("MusTokens:", 'PUSHS\nSECTION "mustokens", ROMX, BANK[11]\nMusTokens::')
    text = text.replace("MusTokensEnd:", 'MusTokensEnd:\nPOPS')
    with open(out, "w", encoding="ascii", newline="\n") as f:
        f.write(text)


if __name__ == "__main__":
    main()
