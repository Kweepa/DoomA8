#!/usr/bin/env python3
"""Acorn DFS single-sided disc images (.ssd): write and read.

Library use:
    files = [SsdFile("!BOOT", b"*RUN SPIKE\r", 0, 0), SsdFile("SPIKE", code, 0x1100, 0x1100)]
    write_ssd(path, files, title="DOOM", boot_opt=3)
    for f in read_ssd(path): ...

CLI:
    mkssd.py out.ssd [--title T] [--boot N] NAME=path[@load[,exec]] ...
    mkssd.py --list img.ssd
    mkssd.py --extract img.ssd NAME out.bin

Names may carry a directory ("$.NAME", "D.NAME"); default "$". Load/exec are 18-bit
DFS addresses; host addresses are written with bits 16-17 set (&FFxxxx), as *SAVE does.
"""

from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass
from pathlib import Path

SECTOR = 256
TRACKS_80 = 80
SECTORS_PER_TRACK = 10
MAX_FILES = 31
HOST_HI = 0x30000  # bits 16-17 set: I/O processor address


@dataclass
class SsdFile:
    name: str
    data: bytes
    load: int = 0
    exec_: int = 0
    locked: bool = False

    def split_name(self) -> tuple[str, str]:
        if len(self.name) > 2 and self.name[1] == ".":
            return self.name[0], self.name[2:]
        return "$", self.name


def _addr18(a: int) -> int:
    return (a & 0xFFFF) | HOST_HI if a <= 0xFFFF else a & 0x3FFFF


def write_ssd(path: Path | str, files: list[SsdFile], title: str = "", boot_opt: int = 0,
              tracks: int = TRACKS_80) -> bytes:
    if len(files) > MAX_FILES:
        raise ValueError(f"DFS holds {MAX_FILES} files, got {len(files)}")
    total = tracks * SECTORS_PER_TRACK
    img = bytearray(total * SECTOR)
    seen: set[tuple[str, str]] = set()
    placed: list[tuple[SsdFile, int]] = []
    sec = 2
    for f in files:
        d, n = f.split_name()
        if not 1 <= len(n) <= 7:
            raise ValueError(f"bad DFS name {f.name!r}")
        key = (d.upper(), n.upper())
        if key in seen:
            raise ValueError(f"duplicate file {f.name!r}")
        seen.add(key)
        nsec = (len(f.data) + SECTOR - 1) // SECTOR
        if sec + nsec > total:
            raise ValueError(f"disc full at {f.name!r}")
        img[sec * SECTOR: sec * SECTOR + len(f.data)] = f.data
        placed.append((f, sec))
        sec += nsec
    # Catalogue lists the highest start sector first.
    placed.sort(key=lambda t: -t[1])
    t = title.encode("ascii")[:12].ljust(12, b"\0")
    img[0:8] = t[:8]
    img[256:260] = t[8:12]
    img[256 + 4] = 0  # cycle
    img[256 + 5] = len(placed) * 8
    img[256 + 6] = ((boot_opt & 3) << 4) | ((total >> 8) & 3)
    img[256 + 7] = total & 0xFF
    for i, (f, s) in enumerate(placed):
        d, n = f.split_name()
        o0 = 8 + i * 8
        img[o0:o0 + 7] = n.encode("ascii").ljust(7, b" ")
        img[o0 + 7] = ord(d) | (0x80 if f.locked else 0)
        ld, ex, ln = _addr18(f.load), _addr18(f.exec_), len(f.data)
        o1 = 256 + 8 + i * 8
        img[o1 + 0] = ld & 0xFF
        img[o1 + 1] = (ld >> 8) & 0xFF
        img[o1 + 2] = ex & 0xFF
        img[o1 + 3] = (ex >> 8) & 0xFF
        img[o1 + 4] = ln & 0xFF
        img[o1 + 5] = (ln >> 8) & 0xFF
        img[o1 + 6] = (((ex >> 16) & 3) << 6) | (((ln >> 16) & 3) << 4) \
            | (((ld >> 16) & 3) << 2) | ((s >> 8) & 3)
        img[o1 + 7] = s & 0xFF
    out = bytes(img)
    Path(path).write_bytes(out)
    return out


def read_ssd(path: Path | str) -> list[SsdFile]:
    img = Path(path).read_bytes()
    n = img[256 + 5] // 8
    out: list[SsdFile] = []
    for i in range(n):
        o0 = 8 + i * 8
        o1 = 256 + 8 + i * 8
        name = img[o0:o0 + 7].decode("ascii", "replace").rstrip(" \0")
        d = chr(img[o0 + 7] & 0x7F)
        mix = img[o1 + 6]
        ld = img[o1] | img[o1 + 1] << 8 | ((mix >> 2) & 3) << 16
        ex = img[o1 + 2] | img[o1 + 3] << 8 | ((mix >> 6) & 3) << 16
        ln = img[o1 + 4] | img[o1 + 5] << 8 | ((mix >> 4) & 3) << 16
        s = img[o1 + 7] | (mix & 3) << 8
        out.append(SsdFile(f"{d}.{name}", img[s * SECTOR: s * SECTOR + ln], ld & 0xFFFF,
                           ex & 0xFFFF, bool(img[o0 + 7] & 0x80)))
    return out


def find_file(path: Path | str, name: str) -> SsdFile | None:
    want = name.upper() if "." in name[:2] else "$." + name.upper()
    for f in read_ssd(path):
        if f.name.upper() == want:
            return f
    return None


def _num(s: str) -> int:
    s = s.strip()
    if s.startswith(("&", "$")):
        return int(s[1:], 16)
    return int(s, 0)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("image")
    ap.add_argument("files", nargs="*")
    ap.add_argument("--title", default="")
    ap.add_argument("--boot", type=int, default=0)
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--extract", nargs=2, metavar=("NAME", "OUT"))
    a = ap.parse_args()
    if a.list:
        for f in read_ssd(a.image):
            print(f"{f.name:10} load {f.load:04X} exec {f.exec_:04X} len {len(f.data):5}")
        return 0
    if a.extract:
        f = find_file(a.image, a.extract[0])
        if f is None:
            print(f"{a.extract[0]}: not on {a.image}", file=sys.stderr)
            return 1
        Path(a.extract[1]).write_bytes(f.data)
        return 0
    files = []
    for spec in a.files:
        name, rest = spec.split("=", 1)
        src, _, addrs = rest.partition("@")
        load = exe = 0
        if addrs:
            parts = addrs.split(",")
            load = _num(parts[0])
            exe = _num(parts[1]) if len(parts) > 1 else load
        files.append(SsdFile(name, Path(src).read_bytes(), load, exe))
    write_ssd(a.image, files, a.title, a.boot)
    return 0


if __name__ == "__main__":
    sys.exit(main())
