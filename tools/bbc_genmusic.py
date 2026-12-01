#!/usr/bin/env python3
"""Menu music for the BBC port: the A8 menu tune (tools/genpokey.py front end) re-targeted to the SN76489.

Same SID emulation, voice model, pitch grid, (AD, SR) instrument table, LZ packing and player envelope as the A8
(tools/genpokey.py, src/a8music.asm); only the column values change. SID voice n -> SN tone channel n.
A tone is a 10-bit period N = 125000 / f (4 MHz / 32); notes below 122 Hz go up octaves. A voice in noise class
plays on the noise channel (white noise, nearest of the three fixed rates) and its tone channel is silent.

Columns (7, like the A8, so genpokey.sparse_encode / pack_stream are reused unchanged):
    0 lo tone 0   1 lo tone 1   2 lo tone 2     (period low byte; the noise rate code NF 0..2 when the voice is noise)
    3 hi 0 | hi 1 << 2 | hi 2 << 4              (period bits 9-8)
    4 E 0   5 E 1   6 E 2                       (retrig<<7 | gate<<6 | class<<4 | inst; class 0 tone, 1 periodic-noise bass (voice 1 below 122 Hz), 2 noise, 3 silent)

Writes <out> (default build/bbc/music_bbc.asm): mus_rate_*, mus_spf_*, mus_inst, mus_tokens (labels as the A8
data file). Skipped when it is newer than the tune and both generator scripts.
"""
import os
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import genpokey as gp  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
BBC_VBI_HZ = 1000000.0 / (312 * 64)          # 50.08 Hz: 312 lines of 64 us
SN_HZ = 125000.0                              # 4 MHz / 32
NOISE_HZ = (7812.5, 3906.25, 1953.125)        # NF 0..2: 4 MHz / (32 * 16 / 32 / 64)
BUDGET = 12000
RING_BYTES = 2048                             # LZ window = the player's ring (src/bbc/bbcmusic.asm MUS_RING_PAGES)
UP = [int(v) for v in os.environ.get("BBC_UP", "1,1,0").split(",")]   # extra octaves up per voice. Default bass +1 and riff +1: the 122 Hz tone floor folds the riff (E2) onto the lead's
# pitch (E3), which turns the original's octave jump into a repeated note (an echo); +1 keeps them an octave apart
ECHO_MAX = int(os.environ.get("BBC_ECHO", "0"))      # drop notes whose sustain nibble is 1..ECHO_MAX (the tune's quiet echo voice)
PBASS = os.environ.get("BBC_PBASS") == "1"      # periodic-noise bass (grating on the BBC; off)

SPF_BBC = tuple(min(65535, int(round(256.0 * gp.PAL_PHI2 / BBC_VBI_HZ / p))) for p in gp.RATE_PERIOD)


def die(msg):
    raise SystemExit("bbc_genmusic: " + msg)


def period(hz):
    hz = max(hz, 1.0)
    while SN_HZ / hz > 1023:
        hz *= 2.0
    return max(1, min(1023, int(round(SN_HZ / hz))))


def bass_period(hz):
    # periodic noise: the 15-bit register rotates one set bit, one shift per tone-2 cycle -> f = 125000 / (15 N)
    return max(1, min(1023, int(round(SN_HZ / (15.0 * hz)))))


def noise_code(hz):
    rate = max(hz * 16.0, 1.0)                # SID noise LFSR clock (genpokey noise_div)
    return min(range(3), key=lambda i: abs(NOISE_HZ[i] - rate) / rate)


def build_columns(frames, insts):
    cols = []
    dropped = [0]
    st = [0, 0, 0]                            # per channel: period, or the noise rate code
    for row in frames:
        e = [0, 0, 0]
        for vi, (wc, hz, lvl, gate, rt, ad, sr) in enumerate(row):
            cls = 3
            if wc and wc != "noise" and hz < gp.MIN_TONE_HZ:
                wc = None
            if wc and wc != "noise" and 1 <= (sr >> 4) <= ECHO_MAX:
                wc = None
                dropped[0] += 1
            if wc:
                audible = lvl >= gp.AUDIBLE_LEVEL or rt
                if wc == "noise":
                    cls = 2
                    if audible:
                        st[vi] = noise_code(hz)
                elif PBASS and vi == 0 and gp.quant_pitch(hz) < SN_HZ / 1023:
                    cls = 1                   # bass below the tone floor: periodic noise clocked by tone 2
                    if audible:
                        st[vi] = bass_period(gp.quant_pitch(hz))
                else:
                    cls = 0
                    if audible:
                        st[vi] = period(gp.quant_pitch(hz) * (1 << UP[vi]))
            e[vi] = (rt << 7) | (gate << 6) | (cls << 4) | insts[(ad, sr)]
        cols.append((st[0] & 255, st[1] & 255, st[2] & 255,
                     (st[0] >> 8) | ((st[1] >> 8) << 2) | ((st[2] >> 8) << 4), e[0], e[1], e[2]))
    if dropped[0]:
        print("bbc_genmusic: %d quiet-echo voice ticks dropped" % dropped[0])
    return cols


def decode_ticks(tokens):
    it = gp.lz_decode(tokens)
    col = [0] * 7
    ticks = []
    for m in it:
        if isinstance(m, tuple):
            continue
        for i in range(7):
            if m >> i & 1:
                v = next(it)
                col[i] = v & 0x7F if i >= 4 else v
        ticks.append(tuple(col))
    return ticks


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "bbc" / "music_bbc.asm"
    srcs = [gp.TUNE, Path(gp.__file__), Path(__file__)]
    if not PBASS and UP == [1, 1, 0] and not ECHO_MAX and out.exists() and all(out.stat().st_mtime >= s.stat().st_mtime for s in srcs):
        print("bbc_genmusic: %s up to date" % out.name)
        return
    tick_hz, init_writes, ticks, loop_start, loop_len = gp.emulate(gp.TUNE)
    ni, nl = loop_start + 1, loop_len
    total = ni + 3 * nl
    frames = gp.render_voices(tick_hz, init_writes, ticks, total, [k / tick_hz for k in range(total)])
    intro, body = frames[:ni], frames[ni + nl:ni + 2 * nl]
    insts = {}
    for row in intro + body:
        for r in row:
            insts.setdefault((r[5], r[6]), len(insts))
    if len(insts) > 16:
        die("%d envelope pairs (max 16)" % len(insts))
    cols = build_columns(intro + body, insts)
    s_intro = gp.sparse_encode(cols[:ni])
    s_loop = gp.sparse_encode(cols[ni:], full_first=True)
    tokens = gp.pack_stream(s_intro, s_loop, RING_BYTES - 1)
    got = decode_ticks(tokens)
    norm = lambda c: tuple(c[:4]) + tuple(x & 0x7F for x in c[4:])
    want = [norm(c) for c in cols] + [norm(c) for c in cols[ni:]]
    if got != want:
        die("LZ round trip mismatch")
    if len(tokens) + 2 * len(insts) > BUDGET:
        die("packed %d > budget %d" % (len(tokens), BUDGET))
    rate = min(65535, int(round(tick_hz / BBC_VBI_HZ * 65536.0)))
    low = sum(1 for c in cols for i in range(3) if (c[4 + i] >> 4) & 3 == 0 and ((c[i] | ((c[3] >> (2 * i)) & 3) << 8) > 1023))
    print("bbc_genmusic: %s %.2f Hz, intro %d loop %d ticks, %d envelope pairs, %d stream bytes -> %d packed"
          % (gp.TUNE.name, tick_hz, ni, nl, len(insts), len(s_intro) + len(s_loop), len(tokens)))
    o = ["; Generated by tools/bbc_genmusic.py from %s - do not edit." % gp.TUNE.name,
         "mus_rate_lo\t!byte $%02x,$%02x" % (rate & 255, rate & 255),
         "mus_rate_hi\t!byte $%02x,$%02x" % (rate >> 8, rate >> 8),
         "mus_spf_lo\t!byte " + ",".join("$%02x" % (v & 255) for v in SPF_BBC + SPF_BBC),
         "mus_spf_hi\t!byte " + ",".join("$%02x" % (v >> 8) for v in SPF_BBC + SPF_BBC),
         "mus_inst",
         "\t!byte " + ",".join("$%02x" % b for k in insts for b in k),
         "mus_tokens"]
    for i in range(0, len(tokens), 16):
        o.append("\t!byte " + ",".join("$%02x" % b for b in tokens[i:i + 16]))
    o.append("mus_data_end")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(o) + "\n", encoding="ascii", newline="\n")
    print("bbc_genmusic: wrote %s" % out)


if __name__ == "__main__":
    main()
