#!/usr/bin/env python3
"""Runs doomcc3.dsk in XRoar and looks inside through its GDB port.

XRoar(disk): starts the emulator; .regs(), .read(addr, n), .go(seconds), .stop(), .shot(path) (its own
window), .close().

Usage: cc3_xroar.py play [composite]     type RUN"DOOM" and leave it to you (run-cc3.bat)
       cc3_xroar.py shot [seconds] [out.png]
XROAR: path of xroar.exe, else C:\\app\\xroar\\xroar.exe. Its folder needs coco3.rom and disk11.rom (or disk.rom).
"""
import os
import socket
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EXE = os.environ.get("XROAR", r"C:\app\xroar\xroar.exe")


def rom(*names):
    """The first of these files in XRoar's folder."""
    have = {n.lower(): n for n in os.listdir(os.path.dirname(EXE))}
    for n in names:
        if n in have:
            return os.path.join(os.path.dirname(EXE), have[n])
    sys.exit("cc3_xroar: none of %s in %s" % (", ".join(names), os.path.dirname(EXE)))


def coco3_rom():
    """A whole 32K ROM. Dumps made for other emulators stop at $FEFF (some after a 2-byte header): those get
    the CoCo 3's vectors, in a copy in cc3/build."""
    src = rom("coco3.rom")
    with open(src, "rb") as f:
        d = f.read()
    if len(d) == 0x8000:
        return src
    d = d[len(d) % 256:]
    if len(d) != 0x7F00:
        sys.exit("cc3_xroar: %s: %d bytes is not a CoCo 3 ROM" % (src, len(d)))
    out = os.path.join(ROOT, "cc3", "build", "coco3.rom")
    with open(out, "wb") as f:
        f.write(d.ljust(0x7FF0, b"\xff") + bytes.fromhex("0000feeefef1fef4fef7fefafefd8c1b"))
    return out


def machine(disk=None):
    a = [EXE, "-machine", "coco3", "-ram", "128", "-force-crc-match", "-extbas", coco3_rom(), "-machine-cart",
         "rsdos", "-cart", "rsdos", "-cart-type", "rsdos", "-cart-rom", rom("disk11.rom", "disk.rom")]
    return a + (["-load-fd0", disk] if disk else [])


class XRoar:
    def __init__(self, disk=None, extra=(), quiet=True):
        with socket.socket() as s:                      # a free port: another XRoar may be running
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        args = machine(disk) + ["-gdb", "-gdb-ip", "127.0.0.1", "-gdb-port", str(port)] + (["-ao", "null"] if quiet else []) + list(extra)
        self.p = subprocess.Popen(args, cwd=os.path.dirname(EXE), stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
        for _ in range(50):
            try:
                self.s = socket.create_connection(("127.0.0.1", port), 2)
                break
            except OSError:
                time.sleep(.1)
        self.s.settimeout(5)
        self.buf = b""

    def send(self, p):
        self.s.sendall(b"$" + p.encode() + b"#%02x" % (sum(p.encode()) & 255))

    def recv(self):
        while True:
            i = self.buf.find(b"$")
            j = self.buf.find(b"#", i)
            if i >= 0 and j >= 0 and len(self.buf) >= j + 3:
                r = self.buf[i + 1:j].decode()
                self.buf = self.buf[j + 3:]
                self.s.sendall(b"+")
                return r
            self.buf += self.s.recv(4096)

    def ask(self, p):
        self.send(p)
        return self.recv()

    def stop(self):
        self.s.sendall(b"\x03")
        return self.recv()

    def go(self, seconds):
        self.send("c")
        time.sleep(seconds)
        return self.stop()

    def regs(self):
        r = self.ask("g")
        out, i = {}, 0
        for n, w in (("cc", 2), ("a", 2), ("b", 2), ("dp", 2), ("x", 4), ("y", 4), ("u", 4), ("s", 4), ("pc", 4)):
            out[n] = r[i:i + w]
            i += w
        return out

    def type(self, text):
        """Hand BASIC a string: at each call of POLCAT (through $A000), return the next character. (XRoar's own
        -type does nothing with these ROMs.) Leaves it running."""
        polcat = int.from_bytes(self.read(0xA000, 2), "big")
        assert self.ask("Z0,%x,1" % polcat) == "OK"
        for ch in text.encode() + b"\0":
            r = self.ask("c")
            assert r[0] in "ST", r
            if not ch:
                break
            g = self.ask("g")
            s = int(g[20:24], 16)
            pc = self.read(s, 2).hex()
            # cc a b dp x y u s pc
            assert self.ask("G" + "80%02x" % ch + g[4:20] + "%04x" % (s + 2) + pc + g[28:]) == "OK"
        assert self.ask("z0,%x,1" % polcat) == "OK"
        self.send("c")

    def read(self, a, n):
        out = b""
        while len(out) < n:
            k = min(256, n - len(out))
            out += bytes.fromhex(self.ask("m%x,%x" % (a + len(out), k)))
        return out

    def shot(self, path):
        """The emulator's own window."""
        import ctypes
        from ctypes import wintypes as w
        from PIL import Image
        u, g = ctypes.windll.user32, ctypes.windll.gdi32
        u.SetProcessDPIAware()
        for f in (u.GetDC, g.CreateCompatibleDC, g.CreateCompatibleBitmap, g.SelectObject):
            f.restype = ctypes.c_void_p
        found = []

        def each(h, _):
            pid = w.DWORD()
            u.GetWindowThreadProcessId(w.HWND(h), ctypes.byref(pid))
            r = w.RECT()
            u.GetWindowRect(w.HWND(h), ctypes.byref(r))
            if pid.value == self.p.pid and u.IsWindowVisible(w.HWND(h)) and r.bottom - r.top > 200:
                found.append((h, r.right - r.left, r.bottom - r.top))
            return True
        u.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)(each), 0)
        if not found:
            return False
        h, wd, ht = found[0]
        dc = ctypes.c_void_p(u.GetDC(None))
        mem = ctypes.c_void_p(g.CreateCompatibleDC(dc))
        bmp = ctypes.c_void_p(g.CreateCompatibleBitmap(dc, wd, ht))
        g.SelectObject(mem, bmp)
        u.PrintWindow(w.HWND(h), mem, 2)
        hdr = (ctypes.c_uint32 * 10)(40, wd, (-ht) & 0xFFFFFFFF, 1 | 32 << 16)
        data = ctypes.create_string_buffer(wd * ht * 4)
        g.GetDIBits(mem, bmp, 0, ht, data, ctypes.byref(hdr), 0)
        Image.frombuffer("RGB", (wd, ht), data, "raw", "BGRX", 0, 1).save(path)
        g.DeleteObject(bmp)
        g.DeleteDC(mem)
        u.ReleaseDC(None, dc)
        return True

    def pad(self, sym, bits, strafe=0):
        """The game's KeyScan replaced by these JOY_* bits. Leaves it running."""
        self.stop()
        code = bytes((0x86, bits, 0xB7)) + sym["wKsPad"].to_bytes(2, "big") + \
            bytes((0x86, strafe, 0xB7)) + sym["wKsStr"].to_bytes(2, "big") + b"\x39"
        assert self.ask("M%x,%x:%s" % (sym["KeyScan"], len(code), code.hex())) == "OK"
        self.send("c")

    def tap(self, sym, bits, after=.4):
        self.pad(sym, bits)
        time.sleep(.12)
        self.pad(sym, 0)
        time.sleep(after)

    def close(self):
        self.s.close()
        self.p.kill()
        self.p.wait()


def play(composite):
    """BASIC's prompt, RUN"DOOM", then let go of the emulator."""
    x = XRoar(os.path.join(ROOT, "doomcc3.dsk"), ("-tv-input", "cmp-br" if composite else "rgb"), quiet=False)
    x.go(4)
    x.type('RUN"DOOM"\r')
    time.sleep(.3)
    x.stop()
    x.send("D")
    time.sleep(.2)
    x.s.close()


def main(argv):
    if argv[:1] == ["play"]:
        play("composite" in argv)
    elif argv[:1] == ["shot"]:
        x = XRoar(os.path.join(ROOT, "doomcc3.dsk"), ("-tv-input", "rgb"))
        try:
            x.go(4)
            x.type('RUN"DOOM"\r')
            time.sleep(float(argv[1]) if len(argv) > 1 else 20)
            x.shot(argv[2] if len(argv) > 2 else os.path.join(ROOT, "cc3", "build", "xroar.png"))
            print(x.stop(), x.regs())
        finally:
            x.close()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
