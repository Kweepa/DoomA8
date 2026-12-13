#!/usr/bin/env python3
"""Relocate 4 Doom SID tracks from music/c64/ to $9000/$9003 (ZP $f0-$ff)
as build/c64/mus1.prg..mus4.prg, patching master volume ($d418) loads to read
effects_vol ($08FD).
"""
from __future__ import annotations

import os
import struct
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MUSIC_DIR = ROOT / "music" / "c64"
OUT_DIR = ROOT / "build" / "c64"

TRACKS = [
    ("MUS1", "MK_DOOM_21_REFERENCE.sid"),
    ("MUS2", "MK_DOOM_5_REFERENCE.sid"),
    ("MUS3", "e1m1.sid"),
    ("MUS4", "At_Dooms_Gate_E1M1.sid"),
]

LOAD_BASE = 0x9000
EFFECTS_VOL = 0x08FD
ZP_SPEC = "f0-ff"


def find_sidreloc() -> str:
    env = os.environ.get("SIDRELOC")
    if env and Path(env).exists():
        return env
    default = Path(r"C:\app\sidreloc\Release\sidreloc.exe")
    if default.exists():
        return str(default)
    return "sidreloc"


def patch_master_vol(buf: bytearray) -> int:
    """Route every STA/STX/STY $D418 through a trampoline that keeps the
    player's filter mode (high nibble) and takes the volume from effects_vol.
    A track that routes voices to the filter is silent without the mode bits.
    """
    # opcode -> instruction that brings the stored value into A
    to_a = {0x8D: 0xEA, 0x8E: 0x8A, 0x8C: 0x98}  # NOP, TXA, TYA
    tramps: dict[int, int] = {}
    patches = 0
    i = 0
    n = len(buf)
    while i <= n - 3:
        op = buf[i]
        if op in to_a and buf[i + 1] == 0x18 and buf[i + 2] == 0xD4:
            if op not in tramps:
                addr = LOAD_BASE + len(buf)
                tramps[op] = addr
                ora = addr + 14  # operand byte of the ORA #imm below
                buf.extend([
                    0x08,                       # php
                    0x48,                       # pha
                    to_a[op],
                    0x29, 0xF0,                 # and #$f0
                    0x8D, ora & 0xFF, ora >> 8,  # sta into the ora operand
                    0xAD, EFFECTS_VOL & 0xFF, EFFECTS_VOL >> 8,
                    0x29, 0x0F,                 # and #$0f
                    0x09, 0x00,                 # ora #imm
                    0x8D, 0x18, 0xD4,           # sta $d418
                    0x68,                       # pla
                    0x28,                       # plp
                    0x60,                       # rts
                ])
            buf[i] = 0x20  # jsr
            buf[i + 1] = tramps[op] & 0xFF
            buf[i + 2] = tramps[op] >> 8
            patches += 1
            i += 3
        else:
            i += 1
    return patches


def relocate_sid(sidreloc: str, sid_path: Path, prg_out: Path) -> None:
    tmp_sid = prg_out.with_suffix(".reloc.sid")
    cmd = [
        sidreloc,
        "-p", f"{LOAD_BASE >> 8:02x}",
        "-z", ZP_SPEC,
        "-f",
        str(sid_path),
        str(tmp_sid),
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if not tmp_sid.exists() or tmp_sid.stat().st_size == 0:
        raise SystemExit(f"sidreloc failed for {sid_path.name}:\n{res.stdout}\n{res.stderr}")

    raw = tmp_sid.read_bytes()
    tmp_sid.unlink()

    data_off = struct.unpack(">H", raw[6:8])[0]
    load_addr = struct.unpack(">H", raw[8:10])[0]
    init_addr = struct.unpack(">H", raw[10:12])[0]
    play_addr = struct.unpack(">H", raw[12:14])[0]
    payload = raw[data_off:]
    if load_addr == 0:
        load_addr = struct.unpack("<H", payload[:2])[0]
        payload = payload[2:]

    if load_addr != LOAD_BASE:
        raise SystemExit(f"{sid_path.name}: unexpected relocated load=${load_addr:04X}")

    buf = bytearray(payload)
    if (init_addr, play_addr) != (LOAD_BASE, LOAD_BASE + 3):
        # Relocate to $9100 instead so a 6-byte jmp table fits cleanly at $9000
        cmd91 = [
            sidreloc,
            "-p", f"{(LOAD_BASE + 0x100) >> 8:02x}",
            "-z", ZP_SPEC,
            "-f",
            str(sid_path),
            str(tmp_sid),
        ]
        res91 = subprocess.run(cmd91, capture_output=True, text=True)
        if res91.returncode != 0 or not tmp_sid.exists():
            raise SystemExit(f"sidreloc $9100 failed for {sid_path.name}:\n{res91.stdout}\n{res91.stderr}")
        raw = tmp_sid.read_bytes()
        tmp_sid.unlink()
        data_off = struct.unpack(">H", raw[6:8])[0]
        load_addr = struct.unpack(">H", raw[8:10])[0]
        init_addr = struct.unpack(">H", raw[10:12])[0]
        play_addr = struct.unpack(">H", raw[12:14])[0]
        payload = raw[data_off:]
        if load_addr == 0:
            load_addr = struct.unpack("<H", payload[:2])[0]
            payload = payload[2:]
        gap = load_addr - LOAD_BASE
        if gap < 6:
            raise SystemExit(f"{sid_path.name}: gap {gap} too small for jmp stub")
        stub = bytearray([
            0x4C, init_addr & 0xFF, init_addr >> 8,
            0x4C, play_addr & 0xFF, play_addr >> 8,
        ]) + bytearray(gap - 6)
        buf = stub + bytearray(payload)

    n_patch = patch_master_vol(buf)
    prg_out.write_bytes(struct.pack("<H", LOAD_BASE) + bytes(buf))
    print(f"Wrote {prg_out.name}: ${LOAD_BASE:04X}..${LOAD_BASE+len(buf):04X} ({len(buf)} B, init=${init_addr:04X}, play=${play_addr:04X}, vol patches={n_patch})")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sidreloc = find_sidreloc()
    for i, (_, fname) in enumerate(TRACKS, 1):
        sid = MUSIC_DIR / fname
        if not sid.exists():
            raise SystemExit(f"Missing SID file: {sid}")
        relocate_sid(sidreloc, sid, OUT_DIR / f"mus{i}.prg")


if __name__ == "__main__":
    main()
