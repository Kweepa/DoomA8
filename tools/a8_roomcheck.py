#!/usr/bin/env python3
"""Enter every room of every level on the built A8 disk and check its enemy banks load.

    a8_roomcheck.py [disk.atr] [--labels game.lbl]

Runs the disk's own GAME (py65): start's low-RAM copy, then restart_level's LoadLevel and
world_init, then maybe_stream_room for each room with the level's full enemy set, coming from
an empty cache. LoadPrg is served from the ATR; video, sound and NMI setup are stubbed. A room
that reaches load_fail_hang locks the machine up in play. Exit code 1 if any room fails.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from py65.devices.mpu6502 import MPU

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mkreloc import parse_labels, parse_mem_const  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
SECTOR, DIR_SEC, DIR_SECS, ENTRY = 128, 20, 4, 16
RETURN = 0x01F0			# jsr lands here: the harness stops
MAX_STEPS = 20_000_000

# display, sound and interrupt set-up: no effect on the heap
STUBS = ("load_irq_off", "blank_screen", "apply_room_palette", "setup_weapon", "a8_nmi_on")


def atr_files(path: Path) -> dict[str, bytes]:
    disk = path.read_bytes()[16:]
    out = {}
    for i in range(DIR_SECS * SECTOR // ENTRY):
        e = disk[(DIR_SEC - 1) * SECTOR + i * ENTRY:][:ENTRY]
        if e[0]:
            start = e[8] | e[9] << 8
            size = e[12] | e[13] << 8
            out[e[:8].rstrip(b"\0").decode("ascii")] = disk[(start - 1) * SECTOR:][:size]
    return out


class Game:
    def __init__(self, files: dict[str, bytes], lab: dict[str, int]):
        self.files, self.lab = files, lab
        self.mpu = MPU()
        self.mem = self.mpu.memory
        prg = files["GAME"]
        base = prg[0] | prg[1] << 8
        self.mem[base:base + len(prg) - 2] = list(prg[2:])
        edata = files["EDATA"]
        base = edata[0] | edata[1] << 8
        self.mem[base:base + len(edata) - 2] = list(edata[2:])
        self.stubs = {lab[n] for n in STUBS}
        self.loads: list[str] = []

    def load_prg(self) -> None:
        m, p = self.mem, self.mpu
        at, name = p.x | p.y << 8, ""
        while m[at]:
            name += chr(m[at])
            at += 1
        data = self.files[name.upper()][2:]
        dest = self.word("load_dest")
        m[dest:dest + len(data)] = list(data)
        self.loads.append(name.upper())
        p.p &= ~p.CARRY

    def word(self, name: str) -> int:
        at = self.lab[name]
        return self.mem[at] | self.mem[at + 1] << 8

    def call(self, name: str, **regs: int) -> bool:
        """jsr name. False if it ended in load_fail_hang."""
        p = self.mpu
        p.sp = 0xFF
        p.stPushWord(RETURN - 1)
        p.pc = self.lab[name]
        for _ in range(MAX_STEPS):
            if p.pc == RETURN:
                return True
            if p.pc == self.lab["load_fail_hang"]:
                return False
            if p.pc == self.lab["LoadPrg"]:
                self.load_prg()
            elif p.pc not in self.stubs:
                p.step()
                continue
            p.pc = (p.stPopWord() + 1) & 0xFFFF
        raise SystemExit(f"{name}: no return after {MAX_STEPS} steps, pc=${p.pc:04x}")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("disk", nargs="?", type=Path, default=ROOT / "dooma8.atr")
    ap.add_argument("--labels", type=Path, default=ROOT / "game.lbl")
    args = ap.parse_args()

    lab = parse_labels(args.labels)
    files = atr_files(args.disk)
    end_game = lab["end_game"]
    bad = []
    for level in range(1, 9):
        g = Game(files, lab)
        g.call("a8_low_init")
        g.mem[lab["level_num"]] = level
        if not g.call("LoadLevel") or g.mpu.p & g.mpu.CARRY:
            bad.append(f"E1M{level}: the level itself does not load")
            continue
        g.call("world_init")
        tight = None
        for room in range(g.mem[lab["map_nrooms"]]):
            g.call("clear_pose_ptrs")
            g.mem[lab["stream_room"]] = 0xFF
            g.mem[lab["room_idx"]] = room
            g.loads = []
            if not g.call("maybe_stream_room"):
                bad.append(f"E1M{level} room {room}: locks up (load_fail_hang), loaded {g.loads}")
                continue
            if g.loads:
                free = g.word("heap_top") - end_game
                if tight is None or free < tight[0]:
                    tight = (free, room, "+".join(g.loads))
        print(f"E1M{level}: " + (f"{g.mem[lab['map_nrooms']]} rooms, tightest {tight[0]} B free "
                                 f"(room {tight[1]}: {tight[2]})" if tight else "no enemies"))
    for line in bad:
        print("FAIL", line)
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
