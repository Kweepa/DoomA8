"""140K 5.25" disk images (.dsk, DOS 3.3 sector order) for the Apple IIe port."""

from __future__ import annotations

from pathlib import Path

TRACKS, SECTORS, SECTOR = 35, 16, 256
# .dsk logical sector -> physical sector on the track
PHYSICAL = [0, 13, 11, 9, 7, 5, 3, 1, 14, 12, 10, 8, 6, 4, 2, 15]
LOGICAL = [PHYSICAL.index(p) for p in range(SECTORS)]


def offset(track: int, physical: int) -> int:
    """Byte offset in the image of a sector as the drive numbers it."""
    return (track * SECTORS + LOGICAL[physical]) * SECTOR


def write_boot_track(path: Path | str, program: bytes) -> None:
    """A disk whose boot ROM loads `program` at $0800 and jumps to $0801.

    Byte 0 is the sector count the ROM reads (track 0, physical 0 up), one page each.
    """
    pages = (len(program) + SECTOR - 1) // SECTOR
    if pages > SECTORS:
        raise SystemExit(f"{len(program)} bytes do not fit the boot track ({SECTORS * SECTOR})")
    if program[0] != pages:
        program = bytes([pages]) + program[1:]
    program = program.ljust(pages * SECTOR, b"\0")
    image = bytearray(TRACKS * SECTORS * SECTOR)
    for p in range(pages):
        o = offset(0, p)
        image[o:o + SECTOR] = program[p * SECTOR:(p + 1) * SECTOR]
    Path(path).write_bytes(image)


def write_boot_disk(path, boot: bytes, data: bytes) -> None:
    """`boot` (up to a track) at track 0, `data` from track 1 on, page i of a track in sector i."""
    if len(boot) > SECTORS * SECTOR or len(data) > (TRACKS - 1) * SECTORS * SECTOR:
        raise SystemExit("does not fit the disk")
    image = bytearray(TRACKS * SECTORS * SECTOR)
    for p in range((len(boot) + SECTOR - 1) // SECTOR):
        part = boot[p * SECTOR:(p + 1) * SECTOR]
        image[offset(0, p):offset(0, p) + len(part)] = part
    for i in range(0, len(data), SECTOR):
        n = i // SECTOR
        o = offset(1 + n // SECTORS, n % SECTORS)
        part = data[i:i + SECTOR]
        image[o:o + len(part)] = part
    Path(path).write_bytes(image)
