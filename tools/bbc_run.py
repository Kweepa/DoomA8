#!/usr/bin/env python3
"""Boot a binary on a BeebEm Master 128 and collect the result it prints to the printer.

    bbc_run.py --boot prog.bin@1100 --result R1 [--timeout 10] [--out r1.bin] [--keep]
    bbc_run.py --play image.ssd      (just boot an existing image and return)

Builds a DFS .ssd (boot option 2: *RUN !BOOT) and runs BeebEm on a private data dir
(%TEMP%\\da8m_beebem_data: BeebEm\\UserData without DiscIms, Master128, no tube, no freeze,
printer -> file). The program reports with VDU 2 and prints one line
"<NAME>:" + hex byte pairs + " END". The harness waits for that line, prints the bytes and
kills BeebEm. --keep leaves it running.

Results don't go through the disc: BeebEm 4.23 write-protects discs given on the command
line whatever WriteProtectOnLoad says. Its arg parser also skips the token after
"-CustomData <dir>", so the dir is passed twice.
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mkssd import SsdFile, write_ssd  # noqa: E402

BEEBEM = Path(os.environ.get("BEEBEM", r"C:\app\BeebEm\BeebEm.exe"))
PRISTINE = BEEBEM.parent / "UserData"
CACHE = Path(tempfile.gettempdir()) / "da8m_beebem_data"

PREF_OVERRIDES = {
    "MachineType": "Master128",
    "TubeType": "None",
    "WriteProtectOnLoad": "0",
    "FreezeWhenInactive": "0",
    "Timing": "FixedSpeed",
    "Speed": "100",
    "PrinterEnabled": "1",
    "PrinterPort": "File",
}


def make_prefs(dst: Path, src: Path, extra: dict[str, str]) -> None:
    want = {**PREF_OVERRIDES, **extra}
    lines = src.read_text(encoding="latin-1").splitlines() if src.is_file() else []
    seen = set()
    out = []
    for ln in lines:
        m = re.match(r"([^=]+)=(.*)", ln)
        if m and m.group(1) in want:
            out.append(f"{m.group(1)}={want[m.group(1)]}")
            seen.add(m.group(1))
        else:
            out.append(ln)
    out += [f"{k}={v}" for k, v in want.items() if k not in seen]
    dst.write_text("\n".join(out) + "\n", encoding="latin-1")


def copy_missing(src: str, dst: str) -> str:
    return dst if os.path.exists(dst) else shutil.copy2(src, dst)


def data_dir(printer_file: Path) -> Path:
    # Every time: Windows' temp cleanup deletes the files a Master 128 never opens, and BeebEm then asks to
    # copy them back.
    shutil.copytree(PRISTINE, CACHE, dirs_exist_ok=True, ignore=shutil.ignore_patterns("DiscIms"),
                    copy_function=copy_missing)
    (CACHE / "DiscIms").mkdir(exist_ok=True)
    make_prefs(CACHE / "Preferences.cfg", PRISTINE / "Preferences.cfg", {"PrinterFile": str(printer_file)})
    return CACHE


WRITE_PROTECT_0 = 40064  # BeebEm 4.23 menu command "Write Protect 0" (Disc menu)


def unprotect_drive0(pid: int, timeout: float = 10.0) -> bool:
    """Clear BeebEm's write protect on drive 0 (it protects command-line discs
    whatever WriteProtectOnLoad says), so quicksave can write QSLOT."""
    if sys.platform != "win32":
        return False
    import ctypes
    from ctypes import wintypes
    user32 = ctypes.windll.user32
    found: list[int] = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def enum(hwnd, _):
        p = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(p))
        if p.value == pid and user32.IsWindowVisible(hwnd) and user32.GetMenu(hwnd):
            found.append(hwnd)
        return True

    # BeebEm sets the protect when it mounts the disc, a moment after the window
    # appears, so keep clearing it until it has stayed clear for a while.
    t0 = time.monotonic()
    clear_since = None
    while time.monotonic() - t0 < timeout:
        found.clear()
        user32.EnumWindows(enum, 0)
        if found:
            hwnd = found[0]
            state = user32.GetMenuState(user32.GetMenu(hwnd), WRITE_PROTECT_0, 0)  # MF_BYCOMMAND
            if state == 0xFFFFFFFF:
                return False
            if state & 0x8:  # MF_CHECKED
                user32.PostMessageW(hwnd, 0x0111, WRITE_PROTECT_0, 0)  # WM_COMMAND
                clear_since = None
            elif clear_since is None:
                clear_since = time.monotonic()
            elif time.monotonic() - clear_since > 3.0:
                return True
        time.sleep(0.25)
    return False


def parse_spec(spec: str) -> tuple[Path, int]:
    p, _, a = spec.partition("@")
    return Path(p), int(a, 16) if a else 0x1100


def find_result(text: str, name: str) -> bytes | None:
    m = re.search(re.escape(name) + r":([0-9A-Fa-f ]*?)\s*END", text)
    if not m:
        return None
    return bytes.fromhex(m.group(1).replace(" ", ""))


def run(boot: str, result: str, timeout: float = 10.0, files: list[str] | None = None,
        keep: bool = False, ssd: Path | None = None, kbd: str | None = None) -> tuple[bytes | None, str]:
    work = Path(tempfile.mkdtemp(prefix="bbcrun_"))
    ssd = ssd or work / "run.ssd"
    path, load = parse_spec(boot)
    disc = [SsdFile("!BOOT", path.read_bytes(), load, load)]
    for spec in files or []:
        name, rest = spec.split("=", 1)
        fp, fl = parse_spec(rest)
        disc.append(SsdFile(name, fp.read_bytes(), fl, fl))
    write_ssd(ssd, disc, title="DA8M", boot_opt=2)
    prn = work / "printer.txt"
    data = data_dir(prn)
    cmd = [str(BEEBEM)]
    if kbd:
        cmd += ["-KbdCmd", kbd]  # BeebEm syntax: "\n" Return, "\s"/"\S" Shift down/up
    cmd += ["-CustomData", str(data), str(data), str(ssd)]
    proc = subprocess.Popen(cmd, cwd=str(BEEBEM.parent))
    t0 = time.monotonic()
    res = None
    text = ""
    try:
        while time.monotonic() - t0 < timeout:
            time.sleep(0.25)
            if proc.poll() is not None:
                break
            if prn.is_file():
                text = prn.read_text(encoding="latin-1", errors="replace")
                res = find_result(text, result)
                if res is not None:
                    break
    finally:
        if not keep and proc.poll() is None:
            proc.kill()
    return res, text


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--boot", help="binary@hexload (exec = load)")
    ap.add_argument("--play", help="boot this .ssd and return (run-bbc.bat)")
    ap.add_argument("--file", action="append", default=[], help="NAME=path@hexload extra files")
    ap.add_argument("--result")
    ap.add_argument("--timeout", type=float, default=10.0)
    ap.add_argument("--out")
    ap.add_argument("--keep", action="store_true")
    ap.add_argument("--kbd", help="keys BeebEm types after boot (-KbdCmd)")
    a = ap.parse_args()
    if a.play:
        img = Path(a.play).resolve()
        if not img.is_file():
            print(f"{img} missing - run build-bbc.bat first", file=sys.stderr)
            return 1
        data = data_dir(Path(tempfile.gettempdir()) / "da8m_bbc_printer.txt")
        proc = subprocess.Popen([str(BEEBEM), "-CustomData", str(data), str(data), str(img)],
                                cwd=str(BEEBEM.parent))
        if not unprotect_drive0(proc.pid):
            print("note: drive 0 is write-protected (BeebEm Disc menu) - quicksave needs it off")
        return 0
    if not a.boot or not a.result:
        ap.error("--boot and --result are required (or --play)")
    t0 = time.monotonic()
    res, text = run(a.boot, a.result, a.timeout, a.file, a.keep, kbd=a.kbd)
    if res is None:
        tail = text[-200:].replace("\r", "\\r")
        print(f"timeout: no '{a.result}: ... END' after {a.timeout:.0f}s; printer tail: {tail!r}", file=sys.stderr)
        return 1
    print(f"{a.result}: {len(res)} bytes after {time.monotonic() - t0:.1f}s")
    for i in range(0, len(res), 16):
        print(f"  +{i:02X}: " + " ".join(f"{b:02X}" for b in res[i:i + 16]))
    if a.out:
        Path(a.out).write_bytes(res)
    return 0


if __name__ == "__main__":
    sys.exit(main())
