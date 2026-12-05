#!/usr/bin/env python3
"""Cycle-count the BBC game in py65, as the baseline for the Apple IIe port.

    python tools/bbc_prof.py [--levels 1,2] [--frames 6] [--lines out.json]

Needs a built doombbc.ssd and the listing symbols in build/bbc/game.lbl (build-bbc.bat).
Loads the disc's segments as bbcboot.asm leaves them, runs from the game entry with no
keys held, and times the main loop at each level's spawn, turning the view a quarter
turn between samples. A model, not BeebEm: the IRQ is not run (only its frame and
VBI counters advance), vsync waits are skipped, and every cycle is 2 MHz.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from py65.devices.mpu6502 import MPU

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from mkssd import read_ssd  # noqa: E402

CPU_HZ = 2_000_000
VSYNC = CPU_HZ // 50
ACC_X = 0x04  # ACCCON X: CPU $3000-$7FFF is shadow RAM


class BbcMemory:
    def __init__(self):
        self.ram = bytearray(0x10000)
        self.shadow = bytearray(0x10000)
        self.swr = [bytearray(0x4000) for _ in range(16)]
        self.bank = 4
        self.acccon = 0

    def __getitem__(self, a):
        if isinstance(a, slice):
            return [self[i] for i in range(*a.indices(0x10000))]
        if 0x3000 <= a < 0x8000 and self.acccon & ACC_X:
            return self.shadow[a]
        if 0x8000 <= a < 0xC000:
            return self.swr[self.bank][a - 0x8000]
        if 0xFE00 <= a < 0xFF00:
            return 0
        return self.ram[a]

    def __setitem__(self, a, v):
        if 0x3000 <= a < 0x8000 and self.acccon & ACC_X:
            self.shadow[a] = v
        elif 0x8000 <= a < 0xC000:
            self.swr[self.bank][a - 0x8000] = v
        elif 0xFE00 <= a < 0xFF00:
            if a == 0xFE30:
                self.bank = v & 15
            elif a == 0xFE34:
                self.acccon = v
        else:
            self.ram[a] = v


def labels() -> dict[str, int]:
    text = (ROOT / "build" / "bbc" / "game.lbl").read_text()
    return {m.group(2): int(m.group(1), 16) for m in re.finditer(r"al C:([0-9a-fA-F]+) \.(\S+)", text)}


def boot(lab) -> BbcMemory:
    files = {f.name.split(".")[-1]: bytes(f.data) for f in read_ssd(ROOT / "doombbc.ssd")}
    if len(files["GMN"]) != lab["seg_main_end"] - lab["seg_main"]:
        sys.exit("doombbc.ssd and build/bbc/game.lbl are from different builds")
    m = BbcMemory()
    m.ram[0x0E00:0x0E00 + len(files["GLO"])] = files["GLO"]
    m.ram[0x3600:0x3600 + len(files["GMN"])] = files["GMN"]
    m.ram[0x0701:0x0701 + len(files["EDATA"])] = files["EDATA"]
    m.ram[0xC000:0xE000] = files["HZL"]
    m.swr[4][:len(files["GSW"])] = files["GSW"]
    for bank, name in ((5, "DAT5"), (6, "DAT6"), (7, "DAT7")):
        m.swr[bank][:len(files[name])] = files[name]
    return m


class Run:
    def __init__(self, lab, level: int):
        self.lab = lab
        self.mem = boot(lab)
        self.cpu = MPU(memory=self.mem, pc=0x0E00)
        self.level = level
        self.vsyncs = 0
        self.lines: list[tuple[int, int, int, int]] = []
        self.buckets: dict[str, int] = {}
        self.open: list[tuple[str, int, int]] = []  # name, sp at entry, cycles at entry
        self.watch = {lab[n]: n for n in ("clear_draw", "draw_line", "stamp_view", "hud_flush")}

    def step(self):
        cpu, lab, ram = self.cpu, self.lab, self.mem.ram
        pc = cpu.pc
        if pc == lab["wait_draw_free"]:
            cpu.pc = ((ram[0x101 + cpu.sp] | ram[0x102 + cpu.sp] << 8) + 1) & 0xFFFF
            cpu.sp = (cpu.sp + 2) & 0xFF
            return
        if pc == lab["LoadLevel"]:
            ram[lab["level_num"]] = self.level
        name = self.watch.get(pc)
        if name:
            if name == "draw_line":
                self.lines.append((ram[lab["x0"]], ram[lab["y0"]], ram[lab["x1"]], ram[lab["y1"]]))
            self.open.append((name, cpu.sp, cpu.processorCycles))
        cpu.step()
        while self.open and cpu.sp > self.open[-1][1]:
            n, _, c = self.open.pop()
            self.buckets[n] = self.buckets.get(n, 0) + cpu.processorCycles - c
        while cpu.processorCycles >= (self.vsyncs + 1) * VSYNC:
            self.vsyncs += 1
            ram[lab["frame_flag"]] = (ram[lab["frame_flag"]] + 1) & 0xFF
            for a in (lab["vbi_count_l"],):
                ram[a] = (ram[a] + 1) & 0xFF
                if ram[a] == 0:
                    ram[a + 1] = (ram[a + 1] + 1) & 0xFF

    def to_main(self, limit=40_000_000):
        start = self.cpu.processorCycles
        self.step()
        while self.cpu.pc != self.lab["main"]:
            self.step()
            if self.cpu.processorCycles - start > limit:
                sys.exit(f"level {self.level}: no main loop, pc=${self.cpu.pc:04X}")

    def frame(self):
        self.lines, self.buckets = [], {}
        c = self.cpu.processorCycles
        self.to_main()
        return self.cpu.processorCycles - c


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--levels", default="1,2,3,4,5,6,7,8")
    ap.add_argument("--frames", type=int, default=3, help="frames run at each heading before the timed one")
    ap.add_argument("--lines", type=Path, help="write each sample's draw_line endpoints as JSON")
    a = ap.parse_args()
    lab = labels()
    samples = []
    print("level yaw   total   clear   lines  stamp    hud  other  n    ms  fps")
    for level in (int(v) for v in a.levels.split(",")):
        r = Run(lab, level)
        r.to_main()
        spawn_yaw = r.mem.ram[lab["yaw"]]
        for turn in range(4):
            yaw = (spawn_yaw + 64 * turn) & 0xFF
            for _ in range(a.frames):
                r.mem.ram[lab["yaw"]] = yaw
                r.frame()
            r.mem.ram[lab["yaw"]] = yaw
            total = r.frame()
            b = r.buckets
            parts = [b.get(k, 0) for k in ("clear_draw", "draw_line", "stamp_view", "hud_flush")]
            other = total - sum(parts)
            ms = total * 1000 / CPU_HZ
            print(f"E1M{level} {yaw:4} {total:7} {parts[0]:7} {parts[1]:7} {parts[2]:6} {parts[3]:6} "
                  f"{other:6} {len(r.lines):2} {ms:5.1f} {1000 / ms:4.1f}")
            samples.append({"level": level, "yaw": yaw, "total": total, "clear": parts[0], "line": parts[1],
                            "stamp": parts[2], "hud": parts[3], "lines": r.lines})
    n = len(samples)
    avg = sum(s["total"] for s in samples) / n
    print("mean cycles: " + "  ".join(f"{k} {sum(s[k] for s in samples) / n:.0f}"
                                     for k in ("total", "clear", "line", "stamp", "hud")))
    print(f"mean frame {avg * 1000 / CPU_HZ:.1f} ms = {CPU_HZ / avg:.1f} fps (before the 50 Hz flip wait)")
    if a.lines:
        a.lines.write_text(json.dumps(samples), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
