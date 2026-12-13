#!/usr/bin/env python3
"""Build the CPC 6128 disk: cpc/build/game/doomcpc.dsk (RUN"DOOM).

3" data format, one side. DOOM.BIN is the boot loader (cpc/game/boot.asm); the other files hold the
RAM pages and the levels, each contiguous, and the game reads their sectors directly: this tool patches
the first sector and length of each into BootTable and DiskDir.

Usage: cpc_dsk.py
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_game  # noqa: E402
import cpc_pack  # noqa: E402

DSK = os.path.join(cpc_game.OUT, "doomcpc.dsk")
TRACKS, SECTORS, SECSIZE = 40, 9, 512
INTERLEAVE = [0xC1, 0xC6, 0xC2, 0xC7, 0xC3, 0xC8, 0xC4, 0xC9, 0xC5]
FIXED_PAGES = [(5, 0xC5, [10]), (6, 0xC6, [1]), (7, 0xC7, [11])]   # page, configuration, GB banks
LEVEL_BANKS = range(2, 10)
OVERLAY_BANKS = (13, 14)                                           # menu, intermission
MAP_SLOT = 15                                                      # DiskDir: the intermission's map
MENU_BANK, MENU_DATA = 13, 0x1000                                  # menu.asm MN_DATA - &4000


def bank_ends(map_path, below=0x4000):
    """ROMX bank -> bytes used (highest section end - &4000), of the sections starting under `below`."""
    ends, bank = {}, None
    for line in cpc_game.get(map_path).split("\n"):
        m = re.match(r"(\w+) bank #(\d+):", line)
        if m:
            bank = int(m.group(2)) if m.group(1) == "ROMX" else None
            continue
        m = re.match(r"\s+SECTION: \$([0-9a-f]+)-\$([0-9a-f]+) ", line)
        if m and bank is not None and int(m.group(1), 16) - 0x4000 < below:
            ends[bank] = max(ends.get(bank, 0), int(m.group(2), 16) + 1 - 0x4000)
    return ends


def pack_menu(bank, code_end, data_end, at):
    """The menu overlay's file: its code, then its data packed. menu.asm MnLoadData moves that to the end
    of the page and unpacks it over MENU_DATA; `at` is MnPack's offset, patched here."""
    packed = cpc_pack.pack(bank[MENU_DATA:data_end])
    lead = cpc_pack.unpack(packed)[1]
    if code_end + len(packed) > 0x4000 or MENU_DATA + lead > 0x4000 - len(packed):
        sys.exit("cpc_dsk: the menu's packed data cannot be unpacked in place")
    code = bytearray(bank[:code_end])
    code[at:at + 4] = (0x4000 + code_end).to_bytes(2, "little") + len(packed).to_bytes(2, "little")
    return bytes(code) + packed


def sectors(data):
    return [bytes(data[i:i + SECSIZE]).ljust(SECSIZE, b"\0") for i in range(0, len(data), SECSIZE)]


class Disk:
    def __init__(self):
        self.data = bytearray(b"\xE5" * (TRACKS * SECTORS * SECSIZE))
        self.entries = []
        self.block = 2                              # blocks 0-1: the directory

    def add(self, name, content):
        """Write a file on the next free 1K block; returns its first sector (LBA)."""
        blocks = (len(content) + 1023) // 1024
        if self.block + blocks > TRACKS * SECTORS // 2:
            sys.exit("cpc_dsk: disk full at %s" % name)
        first = self.block
        start = first * 1024
        self.data[start:start + blocks * 1024] = bytes(content).ljust(blocks * 1024, b"\0")
        stem, ext = name.split(".")
        records = (len(content) + 127) // 128
        for extent in range((blocks + 15) // 16):
            e = bytearray(32)
            e[1:12] = (stem.ljust(8) + ext.ljust(3)).encode()
            e[12] = extent
            e[15] = min(128, records - extent * 128)
            used = range(first + extent * 16, first + min(blocks, extent * 16 + 16))
            e[16:16 + len(used)] = bytes(used)
            self.entries.append(bytes(e))
        self.block += blocks
        return first * 2

    def image(self):
        directory = b"".join(self.entries)
        if len(directory) > 64 * 32:
            sys.exit("cpc_dsk: directory full")
        self.data[:2048] = directory.ljust(2048, b"\xE5")
        head = bytearray(256)
        head[:34] = b"MV - CPCEMU Disk-File\r\nDisk-Info\r\n"
        head[0x22:0x30] = b"cpc_dsk.py".ljust(14, b"\0")
        head[0x30] = TRACKS
        head[0x31] = 1
        head[0x32:0x34] = (256 + SECTORS * SECSIZE).to_bytes(2, "little")
        out = bytearray(head)
        for t in range(TRACKS):
            info = bytearray(256)
            info[:12] = b"Track-Info\r\n"
            info[0x10], info[0x14], info[0x15], info[0x16], info[0x17] = t, 2, SECTORS, 0x4E, 0xE5
            body = bytearray()
            for i, sid in enumerate(INTERLEAVE):
                info[0x18 + i * 8:0x18 + i * 8 + 4] = bytes([t, 0, sid, 2])
                lba = t * SECTORS + sid - 0xC1
                body += self.data[lba * SECSIZE:(lba + 1) * SECSIZE]
            out += info + body
        return bytes(out)


def amsdos(name, load, entry, content):
    h = bytearray(128)
    stem, ext = name.split(".")
    h[1:12] = (stem.ljust(8) + ext.ljust(3)).encode()
    h[18] = 2                                       # binary
    h[21:23] = load.to_bytes(2, "little")
    h[24:26] = len(content).to_bytes(2, "little")
    h[26:28] = entry.to_bytes(2, "little")
    h[64:67] = len(content).to_bytes(3, "little")
    h[67:69] = (sum(h[:67]) & 0xFFFF).to_bytes(2, "little")
    return bytes(h) + bytes(content)


def build():
    rom_path, sym, mp, widened = cpc_game.compile_game(disk=True)
    rom = bytearray(open(rom_path, "rb").read())
    mem = cpc_game.image(rom_path, sym)             # page 0 and the RAM code in page 2
    ends = bank_ends(mp)

    def bank(n):
        return rom[n * 0x4000:(n + 1) * 0x4000]

    def rom_off(label):
        b, a = sym[label]
        return b * 0x4000 + a - (0x4000 if b else 0)

    boot_off = rom_off("BootStub")
    image_off, image_end = rom_off("BootImage"), rom_off("BootImageEnd")
    table_off = image_off + sym["BootTable"][1] - 0xC800
    boot_len = image_end - boot_off

    # lay the files out first (their sectors do not depend on their content), then patch, then write
    pages = {}
    for page, cfg, banks in FIXED_PAGES:
        data = bytearray(0x4000)
        for n in banks:
            data = bytearray(x | y for x, y in zip(data, bank(n).ljust(0x4000, b"\0")))
        pages[page] = (cfg, data, max(ends.get(n, 0) for n in banks))
    levels = {n: bank(n)[:(ends[n] + 511) // 512 * 512] for n in list(LEVEL_BANKS) + list(OVERLAY_BANKS)
              if n in ends}
    levels[MENU_BANK] = pack_menu(bank(MENU_BANK), bank_ends(mp, MENU_DATA)[MENU_BANK], ends[MENU_BANK],
                                  sym["MnPack"][1] - 0x4000)
    with open(os.path.join(cpc_game.GEN, "intermap.bin"), "rb") as f:
        levels[MAP_SLOT] = f.read()
    for n in (MENU_BANK, MAP_SLOT):
        levels[n] = levels[n].ljust((len(levels[n]) + 511) // 512 * 512, b"\0")

    # page 0 up to its last used byte; of page 2 only the sectors that hold code or data
    n0 = (len(mem[:0x4000].rstrip(b"\0")) + 511) // 512 * 512
    used = sorted({s for name in cpc_game.RAM_CODE
                   for s in range(sym["__ram_" + name][1] // SECSIZE, (sym["__end_" + name][1] - 1) // SECSIZE + 1)})
    runs = []                                       # [first address, bytes]
    for s in used:
        if runs and runs[-1][0] + runs[-1][1] == s * SECSIZE:
            runs[-1][1] += SECSIZE
        else:
            runs.append([s * SECSIZE, SECSIZE])
    sizes = [("DOOM.BIN", 128 + boot_len), ("PAGE0.DAT", n0)]
    sizes += [("RAM%d.DAT" % i, n) for i, (_, n) in enumerate(runs)]
    sizes += [("PAGE%d.DAT" % p, (n + 511) // 512 * 512) for p, (_, _, n) in sorted(pages.items())]
    sizes += [("BANK%d.DAT" % n, len(d)) for n, d in sorted(levels.items())]
    lba, block = {}, 2
    for name, size in sizes:
        lba[name] = block * 2
        block += (size + 1023) // 1024

    table = bytearray()
    for name, cfg, dest, size in ([("PAGE0.DAT", 0xC0, 0x0000, n0)] +
                                  [("RAM%d.DAT" % i, 0xC0, a, n) for i, (a, n) in enumerate(runs)] +
                                  [("PAGE%d.DAT" % p, c, 0x4000, (n + 511) // 512 * 512)
                                   for p, (c, _, n) in sorted(pages.items())]):
        table += bytes([cfg]) + dest.to_bytes(2, "little") + lba[name].to_bytes(2, "little") + bytes([size // 512])
    table += b"\0"
    assert len(table) <= 10 * 6 + 1, "BootTable too small"
    rom[table_off:table_off + len(table)] = table

    ddir = sym["DiskDir"][1]
    for n, d in levels.items():
        e = lba["BANK%d.DAT" % n].to_bytes(2, "little") + bytes([len(d) // 512])
        mem[ddir + n * 3:ddir + n * 3 + 3] = e

    # the quicksave slot: an empty 1K file, its first sector patched into qsave.asm's RAM copy
    lba["QSAVE.DAT"] = block * 2
    mem[sym["QsLba"][1]:sym["QsLba"][1] + 2] = lba["QSAVE.DAT"].to_bytes(2, "little")

    disk = Disk()
    files = [("DOOM.BIN", amsdos("DOOM.BIN", 0x4000, 0x4000, rom[boot_off:boot_off + boot_len])),
             ("PAGE0.DAT", mem[0:n0])]
    files += [("RAM%d.DAT" % i, mem[a:a + n]) for i, (a, n) in enumerate(runs)]
    files += [("PAGE%d.DAT" % p, d[:(n + 511) // 512 * 512]) for p, (_, d, n) in sorted(pages.items())]
    files += [("BANK%d.DAT" % n, d) for n, d in sorted(levels.items())]
    files.append(("QSAVE.DAT", bytes(1024)))
    for name, content in files:
        got = disk.add(name, content)
        assert got == lba[name], name
    with open(DSK, "wb") as f:
        f.write(disk.image())
    with open(os.path.join(cpc_game.ROOT, "doomcpc.dsk"), "wb") as f:   # the shipping copy, as dooma8.atr / doombbc.ssd
        f.write(disk.image())
    print("Built %s (%dK free, %d jr widened)" % (DSK, TRACKS * SECTORS // 2 - disk.block, widened))
    return sym


if __name__ == "__main__":
    build()
