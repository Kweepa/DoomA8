#!/usr/bin/env python3
"""The CoCo 3 disk: packs the segments of tools/cc3_game.py's build and writes doomcc3.dsk (35 tracks x 18 x
256, no header; also cc3/build/doomcc3.dsk).

  track 17   Disk BASIC directory: DOOM.BAS ("10 DOS"), DOOM.DAT (one file over all the game's sectors)
  track 34   boot track for DOS (cc3/game/boot.asm)
  a granule  QSAVE.DAT, the quicksave slot (cc3/game/qsave.asm), empty
  the rest   granule 0 DOOM.BAS, then the packed images by sector (cc3/game/disk.asm counts 18 sectors a
             track and steps over track 17)

Usage: cc3_dsk.py [--nogen] [out.dsk]
"""
import hashlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import cc3_game  # noqa: E402

TRACKS, SECS, SEC = 35, 18, 256
BASE = 9                                # first data sector: after DOOM.BAS's granule
END = 33 * 18                           # boot track
MAXLEN, MAXDIST = 255, 4095


def pack(d):
    """disk.asm Unpack's format; shortest parse by dynamic programming over the longest match at each place."""
    n = len(d)
    last, prev = {}, [-1] * n
    best = [(0, 0)] * n
    for i in range(n):
        k = bytes(d[i:i + 3])
        j = last.get(k, -1) if len(k) == 3 else -1
        if len(k) == 3:
            prev[i] = j
            last[k] = i
        bl = bd = 0
        while j >= 0 and i - j <= MAXDIST:
            if i + bl >= n:
                break
            ln = 3 if d[j + bl] == d[i + bl] else 0         # else it cannot be longer
            while ln and ln < MAXLEN and i + ln < n and d[j + ln] == d[i + ln]:
                ln += 1
            if ln > bl:
                bl, bd = ln, i - j
                if ln == MAXLEN:
                    break
            j = prev[j]
        best[i] = (bl, bd)
    cost, pick = [0] * (n + 1), [1] * n
    for i in range(n - 1, -1, -1):
        cost[i] = 9 + cost[i + 1]
        for ln in range(3, best[i][0] + 1):
            c = (17 if ln < 18 else 25) + cost[i + ln]
            if c < cost[i]:
                cost[i], pick[i] = c, ln
    out, flags, at = bytearray(), 8, 0

    def flag(b):
        nonlocal flags, at
        if flags == 8:
            at, flags = len(out), 0
            out.append(0)
        out[at] |= b << (7 - flags)
        flags += 1
    i = 0
    while i < n:
        ln = pick[i]
        if ln == 1:
            flag(1)
            out.append(d[i])
        else:
            flag(0)
            v = best[i][1] << 4 | min(ln - 3, 15)
            out += bytes((v >> 8, v & 255))
            if ln >= 18:
                out.append(ln - 18)
        i += ln
    flag(0)
    out += b"\0\0"
    assert unpack(out) == bytes(d)
    return bytes(out)


def packed(d):
    """pack(), kept in cc3/build/pack by content."""
    p = os.path.join(ROOT, "cc3", "build", "pack", hashlib.sha1(b"1" + bytes(d)).hexdigest())
    if not os.path.exists(p):
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "wb") as f:
            f.write(pack(d))
    with open(p, "rb") as f:
        return f.read()


def unpack(p):
    out, i, fl, left = bytearray(), 0, 0, 0
    while True:
        if not left:
            fl, left, i = p[i], 8, i + 1
        b, fl, left = fl >> 7, fl << 1 & 255, left - 1
        if b:
            out.append(p[i])
            i += 1
            continue
        v = p[i] << 8 | p[i + 1]
        i += 2
        if not v >> 4:
            return bytes(out)
        ln = (v & 15) + 3
        if ln == 18:
            ln += p[i]
            i += 1
        for _ in range(ln):
            out.append(out[-(v >> 4)])


def offset(lsn):
    t = lsn // SECS
    return ((t + (t >= 17)) * SECS + lsn % SECS) * SEC


def slot_size(level, sym):
    """Bytes of a level's quicksave: header, the tables of qsave.asm, the columns, wTrigInside."""
    hdr = (level[0] << 8 | level[1]) - 0x2000           # L_PAYLOAD
    doors, trigs, things = (level[hdr + sym[n]] for n in ("H_NDOORS", "H_NTRIGS", "H_NTHINGS"))
    return sym["QS_TABLES"] + 2 * doors + trigs + things


def make(gen=True, quiet=False):
    """-> (disk image, symbols)."""
    segs, sym, _ = cc3_game.build(gen=gen, quiet=quiet)
    img = bytearray(b"\xff" * (TRACKS * SECS * SEC))
    res = bytearray(segs["res"][1])
    pos = BASE
    rows = []

    def place(name, data, limit):
        nonlocal pos
        p = packed(data)
        assert unpack(p) == bytes(data)
        n = (len(p) + SEC - 1) // SEC
        if n * SEC > limit:
            sys.exit("cc3_dsk: %s: %d bytes packed, buffer %d" % (name, len(p), limit))
        if pos + n > END:
            sys.exit("cc3_dsk: disk full at %s" % name)
        for k in range(n):
            o = offset(pos + k)
            img[o:o + SEC] = p[k * SEC:(k + 1) * SEC].ljust(SEC, b"\0")
        rows.append((name, len(data), len(p), pos, n))
        pos += n
        return pos - n, n

    boot = bytearray(segs["boot"][1])
    ld = sym["LdDir"] - segs["boot"][0]
    where = {}

    def entry(i, name, data):
        where[i] = place(name, data, 0x4000)

    entry(0, "mesh", segs["mesh"][1])
    entry(1, "logic", segs["logic"][1])
    entry(2, "low", segs["low"][1])
    entry(5, "ai", segs["ai"][1])
    d = sym["DiskDir"] - 0xA000
    for i, name in enumerate(["level%d" % n for n in range(1, 9)] + ["menu", "inter", "map"]):
        if name == "map":                               # a screen, from tools/cc3_genmenu.py
            with open(os.path.join(cc3_game.GEN, "cc3map.bin"), "rb") as f:
                data = f.read()
        else:
            data = segs[name][1]
        at, n = place(name, data, 192 * 80)
        res[d + 3 * i:d + 3 * i + 3] = bytes((at >> 8, at & 255, n))
    # the quicksave slot, in a granule of its own
    pos = qs = (pos + 8) // 9 * 9
    pos += 9
    for k in range(9):
        o = offset(qs + k)
        img[o:o + SEC] = bytes(SEC)
    o = sym["QsLsn"] - 0xA000
    res[o:o + 2] = bytes((qs >> 8, qs & 255))
    for n in range(1, 9):
        need = slot_size(segs["level%d" % n][1], sym)
        if need > sym["QS_BYTES"]:
            sys.exit("cc3_dsk: E1M%d: a quicksave takes %d bytes, slot %d" % (n, need, sym["QS_BYTES"]))
    entry(3, "res 1", res[:0x4000])
    entry(4, "res 2", res[0x4000:] or b"\0")
    for i, (at, n) in where.items():
        boot[ld + 7 * i + 4:ld + 7 * i + 7] = bytes((at >> 8, at & 255, n))
    assert boot[:2] == b"OS" and len(boot) <= SECS * SEC
    img[34 * SECS * SEC:] = boot.ljust(SECS * SEC, b"\0")

    # Disk BASIC: granule table (sector 2) and directory (sector 3)
    grans = (pos + 8) // 9
    fat = bytearray(b"\xff" * 68 + b"\0" * (SEC - 68))
    basic = b"10 DOS\r"
    fat[0] = 0xC0 | 1
    # (and the boot track, so that nothing overwrites it)
    chain = [g for g in range(1, grans) if g != qs // 9] + [66, 67]
    for a, b in zip(chain, chain[1:]):
        fat[a] = b
    fat[67] = 0xC0 | 9
    fat[qs // 9] = 0xC0 | sym["QS_SECTORS"]
    img[:SEC] = basic.ljust(SEC, b"\0")
    t17 = 17 * SECS * SEC
    img[t17 + SEC:t17 + 2 * SEC] = fat
    dirs = bytearray(b"\xff" * SEC)
    dirs[:32] = b"DOOM    BAS" + bytes((0, 0xFF, 0, 0, len(basic))) + bytes(16)
    dirs[32:64] = b"DOOM    DAT" + bytes((1, 0, 1, 1, 0)) + bytes(16)
    dirs[64:96] = b"QSAVE   DAT" + bytes((1, 0, qs // 9, 1, 0)) + bytes(16)
    img[t17 + 2 * SEC:t17 + 3 * SEC] = dirs
    if not quiet:
        for r in rows:
            print("  %-7s %6d -> %6d bytes, sectors %d+%d" % r)
        print("  boot track %d of %d bytes; %d of %d sectors free" % (len(boot), SECS * SEC, END - pos, END))
    return bytes(img), sym


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    img, _ = make(gen="--nogen" not in sys.argv)
    for p in [os.path.join(ROOT, "cc3", "build", "doomcc3.dsk")] + (args or [os.path.join(ROOT, "doomcc3.dsk")]):
        with open(p, "wb") as f:
            f.write(img)
        print("cc3_dsk: wrote", os.path.relpath(p, ROOT))


if __name__ == "__main__":
    main()
