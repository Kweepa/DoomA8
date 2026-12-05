#!/usr/bin/env python3
"""Run the Apple build (tools/build_a2.py) in the model, from memory, no disk.

    python tools/a2_game.py [--frames 2] [--png build/a2/game.png]

Puts the segments, tables, thunks and level store where the boot loader will, jumps to
the game entry and runs the main loop. Stops with a message when either side runs or
reads outside what is loaded on its side: the usual sign of a call or pointer that
should have crossed the banks.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from a2_run import A2, A2Memory, CPU_HZ, FRAME_CYCLES, hgr_png  # noqa: E402
from mkdsk import offset  # noqa: E402

OUT = ROOT / "build" / "a2" / "game"


def labels() -> dict[str, int]:
    text = (OUT / "game.lbl").read_text()
    return {m.group(2): int(m.group(1), 16) for m in re.finditer(r"al C:([0-9a-fA-F]+) \.(\S+)", text)}


class Checked(A2Memory):
    """Records the first access to memory that holds nothing on the side in use."""

    def __init__(self, lab, store_len):
        super().__init__()
        self.lab = lab
        self.fault = None
        self.pc = lambda: 0
        self.checking = True
        tables = (lab["sqlo"], lab["A2_TABLES_END"])
        self.aux_ok = [tables, (lab["seg_aux"], lab["seg_aux_end"]),
                       (lab["STORE_BASE"], lab["STORE_BASE"] + store_len)]
        self.main_ok = [tables, (lab["seg_lo"], lab["seg_lo_end"]), (lab["seg_main"], lab["seg_main_end"])]

    def __getitem__(self, a):
        if self.checking and isinstance(a, int) and 0x200 <= a < 0xC000 and self.fault is None:
            ok = self.aux_ok if self.ramrd else self.main_ok
            if not any(lo <= a < hi for lo, hi in ok):
                screen = not self.ramrd and 0x2000 <= a < 0x6000 and \
                    (self.lab["seg_lo"] <= self.pc() <= self.lab["seg_lo_end"]
                     or self.lab["blit_scan"] <= self.pc() <= self.lab["a2_blit_lo"])
                if not screen:
                    self.fault = (self.pc(), a, self.ramrd)
        return super().__getitem__(a)


def load(lab) -> A2:
    def read(name):
        return (OUT / name).read_bytes()

    store = read("store.bin")
    a2 = A2()
    a2.mem = Checked(lab, len(store))
    a2.cpu.memory = a2.mem
    a2.mem.cycles = lambda: a2.cpu.processorCycles
    a2.mem.pc = lambda: a2.cpu.pc
    a2.load(lab["sqlo"], read("tables.bin"))
    a2.load(lab["sqlo"], read("tables.bin"), aux=True)
    a2.load(lab["seg_lo"], read("low.bin"))
    a2.load(lab["seg_main"], read("main.bin"))
    a2.load(lab["seg_aux"], read("aux.bin"), aux=True)
    a2.load(lab["STORE_BASE"], store, aux=True)
    mem = a2.mem
    mem.lc_read = mem.lc_write = True

    def poke_lc(at, data):
        for i, b in enumerate(data):
            bank, off = mem._lc_cell(at + i)
            bank[off] = b

    for i, b in enumerate(read("store2.bin")):  # auxiliary language card from $D000
        bank, off = (mem.lc[1][0], i) if i < 0x1000 else (mem.lc[1][2], i - 0x1000)
        bank[off] = b
    poke_lc(lab["THUNK_BASE"], read("thunks.bin"))
    poke_lc(lab["ENEMY_DATA_BASE"], read("edata.bin"))
    a2.cpu.pc = lab["start"]
    return a2


ROM_READ = 0xC65C  # Disk II boot ROM, slot 6: read a sector, then jmp $0801


def boot_disk(lab) -> A2:
    """Boot build/a2/doomapple.dsk: the ROM's sector read is modelled, the loader is real."""
    image = (OUT.parent / "doomapple.dsk").read_bytes()
    store_len = (OUT / "store.bin").stat().st_size
    a2 = A2()
    a2.mem = Checked(lab, store_len)
    a2.cpu.memory = a2.mem
    a2.mem.cycles = lambda: a2.cpu.processorCycles
    cpu, mem = a2.cpu, a2.mem
    mem.checking = False
    for p in range(image[offset(0, 0)]):  # the sectors the ROM loads
        mem.main[0x0800 + 256 * p:0x0900 + 256 * p] = image[offset(0, p):offset(0, p) + 256]
    mem.main[0x2B] = cpu.x = 0x60
    cpu.pc = 0x0801
    reads = 0
    for _ in range(20_000_000):
        if cpu.pc == ROM_READ:
            main = mem.main
            track, sector, buf = main[0x41], main[0x3D], main[0x26] | main[0x27] << 8
            if mem.halftrack != track * 2:
                sys.exit(f"read of track {track} with the head at half track {mem.halftrack}")
            o = offset(track, sector)
            main[buf:buf + 256] = image[o:o + 256]
            main[0x27] += 1
            main[0x3D] += 1
            reads += 1
            cpu.pc = 0x0801 if main[0x3D] >= main[0x800] else ROM_READ
            continue
        cpu.step()
        if cpu.pc == lab["start"] and not mem.ramrd:
            for name, bank, seg in (("low", mem.main, "seg_lo"), ("main", mem.main, "seg_main"),
                                    ("aux", mem.aux, "seg_aux"), ("store", mem.aux, "STORE_BASE")):
                want = (OUT / f"{name}.bin").read_bytes()
                if bytes(bank[lab[seg]:lab[seg] + len(want)]) != want:
                    sys.exit(f"booted, but {name}.bin is not intact in memory")
            want = (OUT / "store2.bin").read_bytes()
            card = bytes(mem.lc[1][0]) + bytes(mem.lc[1][2])  # $D000, then $E000 up
            if card[:len(want)] != want:
                sys.exit("booted, but store2.bin is not intact in the auxiliary language card")
            print(f"booted: {reads} sectors read, segments intact")
            mem.pc = lambda: cpu.pc
            mem.checking = True
            return a2
    sys.exit(f"loader did not reach the game, pc=${cpu.pc:04X}")


def where(lab, pc, aux) -> str:
    lo, hi = (lab["seg_aux"], lab["seg_aux_end"]) if aux else (0, 0x10000)
    best = max(((a, n) for n, a in lab.items() if a <= pc and lo <= a < hi
                and not n.startswith(("smc_", ".", "mod_", "seg_"))), default=(0, "?"))
    if not aux and lab["seg_aux"] <= best[0] < lab["seg_aux_end"] and pc >= lab["seg_main"]:
        best = max((a, n) for n, a in lab.items() if lab["seg_main"] <= a <= pc and not n.startswith("smc_"))
    return f"{best[1]}+{pc - best[0]}"


def run_to(a2, lab, target, limit=60_000_000):
    start = a2.cpu.processorCycles
    recent = []
    while True:
        recent.append((a2.cpu.pc, a2.mem.ramrd))
        del recent[:-12]
        a2.cpu.step()
        fault = a2.mem.fault
        stuck = a2.cpu.processorCycles - start > limit
        if fault or stuck:
            trail = "\n  ".join(f"${pc:04X} {'aux ' if x else 'main'} {where(lab, pc, x)}" for pc, x in recent)
            what = (f"{'aux' if fault[2] else 'main'}-side access to ${fault[1]:04X}" if fault
                    else "main loop not reached")
            sys.exit(f"{what}; last instructions:\n  {trail}")
        if a2.cpu.pc == target and not a2.mem.ramrd:
            return a2.cpu.processorCycles - start


KEYS = {"up": 0x0B, "down": 0x0A, "left": 0x08, "right": 0x15, "none": 0, "fire": 0x20}


def walk(a2, lab, script):
    """script: "up:20,left+closed:5,jup+jleft:8": held key, Apple keys and stick for N frames.

    jc is a centred stick, jup / jdown / jleft / jright deflect it; without any j name
    no joystick is connected.
    """
    mem, cpu = a2.mem, a2.cpu

    def peek(name, n=1):
        at = lab[name]
        if at < 0xC000:
            return int.from_bytes(bytes(mem.main[at:at + n]), "little")
        out = 0
        for i in range(n):
            bank, off = mem._lc_cell(at + i)
            out |= bank[off] << (8 * i)
        return out

    for step in filter(None, script.split(",")):
        what, count = step.split(":")
        names = what.split("+")
        keys = [n for n in names if n not in ("open", "closed") and not n.startswith("j")]
        code = KEYS.get(keys[0], ord(keys[0][0].upper())) if keys else 0
        if any(n.startswith("j") for n in names):
            mem.paddles = [0 if "jleft" in names else 255 if "jright" in names else 127,
                           0 if "jup" in names else 255 if "jdown" in names else 127]
        else:
            mem.paddles = [None, None]
        mem.buttons = ["open" in names, "closed" in names]
        mem.key_down = bool(code)
        mem.key = code | 0x80 if code else 0
        c0, v0, total = cpu.processorCycles, peek("vbi_count_l", 2), 0
        for _ in range(int(count)):
            total += run_to(a2, lab, lab["main"])
        real = (cpu.processorCycles - c0) / FRAME_CYCLES
        seen = (peek("vbi_count_l", 2) - v0) & 0xFFFF
        print(f"{step:>14}: x {peek('cam_xh')}.{peek('cam_xl'):03d} z {peek('cam_zh')}.{peek('cam_zl'):03d} "
              f"yaw {peek('yaw'):3d}  {total / int(count) / CPU_HZ * 1000:5.1f} ms/frame  "
              f"blanks seen {seen} of {real:.0f}")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--disk", action="store_true", help="boot doomapple.dsk instead of loading directly")
    ap.add_argument("--frames", type=int, default=3)
    ap.add_argument("--keys", default="", help='held keys by frame, e.g. "up:20,right:5,x:4"')
    ap.add_argument("--png", type=Path, default=ROOT / "build" / "a2" / "game.png")
    a = ap.parse_args()
    lab = labels()
    a2 = boot_disk(lab) if a.disk else load(lab)
    t = run_to(a2, lab, lab["main"])
    print(f"start to main loop: {t} cycles ({t / CPU_HZ:.2f} s)")
    for i in range(a.frames):
        t = run_to(a2, lab, lab["main"])
        print(f"frame {i + 1}: {t} cycles, {t / CPU_HZ * 1000:.1f} ms")
    walk(a2, lab, a.keys)
    hgr_png(a2.mem, a.png, page2=a2.mem.page2)
    print(f"Wrote {a.png}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
