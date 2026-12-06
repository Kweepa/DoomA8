#!/usr/bin/env python3
"""A small Apple IIe (128K) model on py65, for checking the port headlessly.

Memory and soft switches (main / aux, language cards, display), the VBL flag, the
keyboard latch, and PNG renders of hi-res. No disk drive, no sound, and cycle counts
are py65's (page-cross penalties included, video stretch cycle ignored). AppleWin
remains the test for anything about real behaviour.
"""
from __future__ import annotations

from pathlib import Path

from py65.devices.mpu6502 import MPU

CPU_HZ = 1_020_484
FRAME_CYCLES = 17_030  # 262 lines of 65
VBL_CYCLES = 4_550


class A2Memory:
    def __init__(self):
        self.main = bytearray(0x10000)
        self.aux = bytearray(0x10000)
        # language card per bank (main, aux): $D000 bank 1, $D000 bank 2, $E000-$FFFF
        self.lc = [[bytearray(0x1000), bytearray(0x1000), bytearray(0x2000)] for _ in range(2)]
        self.rom = bytearray(0x3000)
        self.ramrd = self.ramwrt = self.altzp = False
        self.lc_read = self.lc_write = False
        self.lc_bank2 = False
        self.page2 = self.hires = self.store80 = self.text = False
        self.dhires = self.col80 = False
        self.key = 0
        self.key_down = False
        self.buttons = [False, False]
        self.paddles = [None, None]  # 0..255, None = nothing connected (the timer runs on)
        self.trigger = 0
        self.cycles = lambda: 0
        self.halftrack = 0  # slot 6 drive head, from the stepper phases
        self.motor = False
        self.speaker = []  # cycle of every speaker toggle

    # --- soft switches ---------------------------------------------------------
    def _lc_switch(self, a):
        self.lc_bank2 = not a & 8
        self.lc_read = (a & 3) in (0, 3)
        self.lc_write = bool(a & 1)  # hardware wants two reads; one is enough here

    def _disk(self, n):
        """Slot 6 stepper and motor. Sector data comes from the boot ROM trap, not from here."""
        if n < 8 and n & 1:
            phase = n >> 1
            step = (phase - self.halftrack) & 3
            if step == 1:
                self.halftrack += 1
            elif step == 3 and self.halftrack:
                self.halftrack -= 1
        elif n in (8, 9):
            self.motor = n == 9

    def _io(self, a, write):
        if a == 0xC030:
            self.speaker.append(self.cycles())
        elif a == 0xC070:
            self.trigger = self.cycles()
        elif a in (0xC064, 0xC065):
            v = self.paddles[a - 0xC064]
            return 0x80 if v is None or self.cycles() - self.trigger < 2 + 11 * v else 0
        elif 0xC0E0 <= a < 0xC0F0:
            self._disk(a - 0xC0E0)
        elif 0xC080 <= a < 0xC090:
            self._lc_switch(a)
        elif 0xC050 <= a <= 0xC057:
            on = bool(a & 1)
            name = {0: "text", 2: None, 4: "page2", 6: "hires"}[(a & 7) & ~1]
            if name:
                setattr(self, name, on)
        elif a in (0xC05E, 0xC05F):
            self.dhires = a == 0xC05E
        elif write and a in (0xC00C, 0xC00D):
            self.col80 = a == 0xC00D
        elif write and a <= 0xC00F:
            on = bool(a & 1)
            name = {0: "store80", 2: "ramrd", 4: "ramwrt", 8: "altzp"}.get(a & 0xE)
            if name:
                setattr(self, name, on)
        elif not write:
            if a == 0xC000:
                return self.key
            if a == 0xC010:
                v = (0x80 if self.key_down else 0) | (self.key & 0x7F)
                self.key &= 0x7F
                return v
            if a == 0xC019:  # IIe: bit 7 clear during vertical blank
                return 0x00 if self.cycles() % FRAME_CYCLES >= FRAME_CYCLES - VBL_CYCLES else 0x80
            if a in (0xC061, 0xC062):
                return 0x80 if self.buttons[a - 0xC061] else 0
        if write and a == 0xC010:
            self.key &= 0x7F
        return 0

    # --- memory ----------------------------------------------------------------
    def _bank(self, a, write):
        if a < 0x200:
            return self.aux if self.altzp else self.main
        if self.store80 and (0x400 <= a < 0x800 or self.hires and 0x2000 <= a < 0x4000):
            return self.aux if self.page2 else self.main
        return self.aux if (self.ramwrt if write else self.ramrd) else self.main

    def _lc_cell(self, a):
        card = self.lc[1 if self.altzp else 0]
        if a >= 0xE000:
            return card[2], a - 0xE000
        return card[1 if self.lc_bank2 else 0], a - 0xD000

    def __getitem__(self, a):
        if isinstance(a, slice):
            return [self[i] for i in range(*a.indices(0x10000))]
        if a < 0xC000:
            return self._bank(a, False)[a]
        if a < 0xC100:
            return self._io(a, False)
        if a < 0xD000:
            return 0
        if self.lc_read:
            bank, off = self._lc_cell(a)
            return bank[off]
        return self.rom[a - 0xD000]

    def __setitem__(self, a, v):
        if a < 0xC000:
            self._bank(a, True)[a] = v
        elif a < 0xC100:
            self._io(a, True)
        elif a >= 0xD000 and self.lc_write:
            bank, off = self._lc_cell(a)
            bank[off] = v


class A2:
    def __init__(self):
        self.mem = A2Memory()
        self.cpu = MPU(memory=self.mem, pc=0)
        self.mem.cycles = lambda: self.cpu.processorCycles

    def load(self, addr: int, data: bytes, aux: bool = False):
        bank = self.mem.aux if aux else self.mem.main
        bank[addr:addr + len(data)] = data

    def call(self, addr: int, limit: int = 5_000_000) -> int:
        """jsr addr; returns the cycles used, including the jsr and rts."""
        cpu = self.cpu
        sentinel = 0xFFF0
        cpu.sp = 0xFF
        for b in ((sentinel - 1) >> 8, (sentinel - 1) & 0xFF):
            self.mem[0x100 + cpu.sp] = b
            cpu.sp -= 1
        cpu.pc = addr
        start = cpu.processorCycles
        while cpu.pc != sentinel:
            cpu.step()
            if cpu.processorCycles - start > limit:
                raise RuntimeError(f"call ${addr:04X} did not return, pc=${cpu.pc:04X}")
        return cpu.processorCycles - start + 6


def hgr_line_addr(y: int) -> int:
    return (y & 7) * 0x400 + ((y >> 3) & 7) * 0x80 + (y >> 6) * 0x28


# (high bit, column parity) -> colour of a lone lit dot
HUES = {(0, 0): (255, 68, 253), (0, 1): (20, 245, 60), (1, 0): (20, 207, 253), (1, 1): (255, 106, 60)}


# the sixteen colours as tools/a2_menu.py takes them
DHGR_RGB = [(0, 0, 0), (221, 0, 51), (0, 0, 153), (221, 34, 221), (0, 119, 34), (85, 85, 85), (34, 34, 255),
            (102, 170, 255), (136, 85, 0), (255, 102, 0), (170, 170, 170), (255, 153, 136), (17, 221, 0),
            (255, 255, 0), (68, 255, 153), (255, 255, 255)]


def dhgr_png(mem: A2Memory, path: Path | str, scale: int = 2):
    """Colour render of double hi-res page 1: each four dots (column aligned) are one pixel."""
    from PIL import Image

    img = Image.new("RGB", (560, 192))
    for y in range(192):
        at = 0x2000 + hgr_line_addr(y)
        dots = [bank[at + col] >> i & 1 for col in range(40) for bank in (mem.aux, mem.main) for i in range(7)]
        for x in range(0, 560, 4):
            c = 0
            for d in range(x, x + 4):
                c |= dots[d] << ((d + 1) & 3)
            for d in range(x, x + 4):
                img.putpixel((d, y), DHGR_RGB[c])
    img.resize((280 * scale, 192 * scale), Image.BOX).save(path)


def hgr_png(mem: A2Memory, path: Path | str, page2: bool = False, scale: int = 3):
    """Colour render of a hi-res page: each dot pair (even, odd column) is one pixel."""
    from PIL import Image

    base = 0x4000 if page2 else 0x2000
    img = Image.new("RGB", (280, 192))
    for y in range(192):
        row = mem.main[base + hgr_line_addr(y): base + hgr_line_addr(y) + 40]
        dots = [(b >> i & 1, b >> 7) for b in row for i in range(7)]
        for x in range(0, 280, 2):
            (e, he), (o, ho) = dots[x], dots[x + 1]
            if e and o:
                c = (255, 255, 255)
            elif e:
                c = HUES[he, 0]
            elif o:
                c = HUES[ho, 1]
            else:
                c = (0, 0, 0)
            img.putpixel((x, y), c)
            img.putpixel((x + 1, y), c)
    img.resize((280 * scale, 192 * scale), Image.NEAREST).save(path)
