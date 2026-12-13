#!/usr/bin/env python3
"""Build the ZX Spectrum +3 disk: zx/build/disk/doomzx.dsk, copied to the repo root (boot with Loader).

+3 format (40 tracks, one side, 9 x 512 byte sectors, ids 1-9, one reserved track, an empty directory
so CAT shows nothing odd), interleaved 2:1 as the CPC disk so sector-at-a-time reads keep up. No +3DOS
files: the game reads its sectors directly (zx/game/disk.asm). LBA = track * 9 + id - 1.

  LBA 0        boot sector: disk spec, a stub run at &FE10 that pages normally and copies the loader
               block ("diskboot") to its place in bank 2, then the block; checksum 3 (mod 256)
  LBA 9-12     the directory (empty)
  2 sectors    the quicksave slot, zeros (QsLba; cpc/game/qsave.asm)
  elsewhere    banks 2, 5 (from &5A00), 7 (from &DA00), 1, 3, 4 for the loader (BootTable), the levels
               (GB banks 2-9 -> bank 0) and the menu / intermission overlays (GB 13 / 14 -> bank 6)
               (DiskDir), each contiguous

Usage: zx_dsk.py
"""
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import zx_game  # noqa: E402

OUT = os.path.join(zx_game.ROOT, "zx", "build", "disk")
DSK = os.path.join(OUT, "doomzx.dsk")
TRACKS, SECTORS, SECSIZE = 40, 9, 512
INTERLEAVE = [1, 6, 2, 7, 3, 8, 4, 9, 5]
DIR_LBA = range(9, 13)
SPEC = bytes([0, 0, TRACKS, SECTORS, 2, 1, 3, 2, 0x2A, 0x52, 0, 0, 0, 0, 0, 0])   # +3 format, 1K blocks
LEVEL_BANKS = range(2, 10)
OVERLAY_BANKS = (13, 14)
ROM48 = 0x10


def stub(src, dest, length, entry):
    """Run at &FE10 in the boot configuration (banks 4, 7, 6, 3): page normally with bank 3 at &C000 (this
    code stays put), copy the block, jump to it."""
    w = lambda v: bytes([v & 255, v >> 8])  # noqa: E731
    return (b"\xF3" + b"\x31" + w(0x5000) +                     # di; ld sp, &5000 (screen 0 pixels)
            b"\x01" + w(0x7FFD) + b"\x3E" + bytes([ROM48 | 3]) + b"\xED\x79" +   # &7FFD: bank 3
            b"\x06\x1F" + b"\x3E\x0C" + b"\xED\x79" +           # &1FFD: normal paging, motor on
            b"\x21" + w(src) + b"\x11" + w(dest) + b"\x01" + w(length) + b"\xED\xB0" +   # ldir
            b"\xC3" + w(entry))


def boot_sector(block, dest, entry):
    head = 16 + 31
    sec = bytearray(SPEC) + stub(0xFE00 + head, dest, len(block), entry)
    assert len(sec) == head
    sec += block
    if len(sec) > SECSIZE:
        sys.exit("zx_dsk: the loader block is %d bytes, %d fit in the boot sector" % (len(block), SECSIZE - head))
    sec = sec.ljust(SECSIZE, b"\0")
    sec[15] = (3 - sum(sec[:15]) - sum(sec[16:])) & 255
    assert sum(sec) & 255 == 3
    return bytes(sec)


class Alloc:
    """First fit over the free sectors (not the boot sector or the directory)."""

    def __init__(self):
        self.free = [x for x in range(1, TRACKS * SECTORS) if x not in DIR_LBA]

    def take(self, n, name):
        for i in range(len(self.free) - n + 1):
            if self.free[i + n - 1] - self.free[i] == n - 1:
                first = self.free[i]
                del self.free[i:i + n]
                return first
        sys.exit("zx_dsk: disk full at %s (%d sectors, %d free)" % (name, n, len(self.free)))


def dsk_image(data):
    head = bytearray(256)
    head[:34] = b"MV - CPCEMU Disk-File\r\nDisk-Info\r\n"
    head[0x22:0x30] = b"zx_dsk.py".ljust(14, b"\0")
    head[0x30] = TRACKS
    head[0x31] = 1
    head[0x32:0x34] = (256 + SECTORS * SECSIZE).to_bytes(2, "little")
    out = bytearray(head)
    for t in range(TRACKS):
        info = bytearray(256)
        info[:12] = b"Track-Info\r\n"
        info[0x10], info[0x14], info[0x15], info[0x16], info[0x17] = t, 2, SECTORS, 0x52, 0xE5
        body = bytearray()
        for i, sid in enumerate(INTERLEAVE):
            info[0x18 + i * 8:0x18 + i * 8 + 4] = bytes([t, 0, sid, 2])
            lba = t * SECTORS + sid - 1
            body += data[lba * SECSIZE:(lba + 1) * SECSIZE]
        out += info + body
    return bytes(out)


def ends(secs):
    """GB ROMX bank -> bytes used from &4000 (bank 17: from &4000 too)."""
    out = {}
    for kind, bank, addr, size in secs.values():
        if kind == "ROMX" and size:
            out[bank] = max(out.get(bank, 0), addr + size - 0x4000)
    return out


def build():
    zx_game.OUT = OUT
    zx_game.GEN = os.path.join(OUT, "gen")
    rom, sym, secs, widened, nrel = zx_game.compile_game(("DISK=1",))
    rom = bytearray(rom)
    used = ends(secs)
    rom0_end = max(a + s for k, b, a, s in secs.values() if k == "ROM0")

    def gb(n, start=0, end=0x4000):
        return bytes(rom[n * 0x4000 + start:n * 0x4000 + end]).ljust(end - start, b"\0")

    def nsec(n):
        return (n + SECSIZE - 1) // SECSIZE

    def rom0_off(label):
        bank, addr = sym[label]
        assert bank == 0 and addr < 0x4000, label
        return addr

    # the loader's loads: (name, &7FFD, destination, bytes source)
    def boot_loads():
        b1 = bytearray(0x4000)
        for n in zx_game.SNA_BANKS[3]:
            b1 = bytearray(x | y for x, y in zip(b1, gb(n)))
        b3_end = max(used.get(n, 0) for n in zx_game.SNA_BANKS[3])
        return [
            ("bank 2", ROM48 | 3, 0x8000, bytes(rom[:rom0_end])),
            ("bank 5", ROM48 | 3, 0x5A00, gb(zx_game.VAR_BANK, 0x1A00, used[zx_game.VAR_BANK])),
            ("bank 7", ROM48 | 7, 0xDA00, gb(zx_game.B7_BANK, 0x1A00, used[zx_game.B7_BANK])),
            ("bank 1", ROM48 | 1, 0xC000, gb(10, 0, used[10])),
            ("bank 4", ROM48 | 4, 0xC000, gb(11, 0, used[11])),
            ("bank 3", ROM48 | 3, 0xC000, bytes(b1[:b3_end])),
        ]

    alloc = Alloc()
    loads = boot_loads()
    place = {}
    for name, _, _, data in sorted(loads, key=lambda e: len(e[3])):     # small first: bank 3 into track 0
        place[name] = alloc.take(nsec(len(data)), name)
    table = bytearray()
    for name, port, dest, data in loads:
        table += bytes([port]) + dest.to_bytes(2, "little") + place[name].to_bytes(2, "little") + bytes([nsec(len(data))])
    table += b"\0"
    t0 = rom0_off("BootTable")
    assert len(table) <= rom0_off("BootEnd") - t0, "BootTable too small"
    rom[t0:t0 + len(table)] = table

    files = {}
    for n in list(LEVEL_BANKS) + list(OVERLAY_BANKS):
        data = gb(n, 0, used[n])
        first = alloc.take(nsec(len(data)), "GB bank %d" % n)
        files[first] = data
        d = rom0_off("DiskDir") + n * 3
        rom[d:d + 3] = first.to_bytes(2, "little") + bytes([nsec(len(data))])

    # the quicksave slot; its buffer is the top of ZX bank 3 (qsave.asm qsBuf)
    assert max(used.get(n, 0) for n in zx_game.SNA_BANKS[3]) <= 0x3800, "bank 3 reaches the quicksave buffer"
    qs = alloc.take(2, "quicksave slot")
    d = rom0_off("QsLba")
    rom[d:d + 2] = qs.to_bytes(2, "little")

    # bank 2 is read from the patched ROM (tables and all)
    loads = [(nm, p, d, bytes(rom[:rom0_end]) if nm == "bank 2" else data) for nm, p, d, data in loads]
    data = bytearray(b"\xE5" * (TRACKS * SECTORS * SECSIZE))
    for nm, _, _, d in loads:
        files[place[nm]] = d
    files[qs] = bytes(1024)
    for first, d in files.items():
        d = d.ljust(nsec(len(d)) * SECSIZE, b"\0")
        data[first * SECSIZE:first * SECSIZE + len(d)] = d
    b0, b1 = rom0_off("BootLoader"), rom0_off("BootEnd")
    data[:SECSIZE] = boot_sector(bytes(rom[b0:b1]), zx_game.zx_addr(0, b0), zx_game.zx_addr(0, b0))
    image = dsk_image(data)
    with open(DSK, "wb") as f:
        f.write(image)
    shutil.copyfile(DSK, os.path.join(zx_game.ROOT, "doomzx.dsk"))     # the shipping copy, as doomcpc.dsk
    print("Built %s: %d sectors free, loader block %d bytes, %d jr widened" %
          (DSK, len(alloc.free), b1 - b0, widened))
    return sym


if __name__ == "__main__":
    build()
