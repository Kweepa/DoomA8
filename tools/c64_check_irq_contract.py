#!/usr/bin/env python3
"""Fail the build if C64 GAME loaders poke CIA1 / $d01a / $0314 outside the contract.

irq_entry does not ack CIA1. CIA1 Timer A + $0314=irq_entry = IRQ storm.
The only GAME play-IRQ kill is load_irq_off. The only GAME disk entry is LoadPrg
(c64_reboot_game is the reset/reboot exception).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOADER = ROOT / "src" / "loader.asm"
C64_LOADER = ROOT / "src" / "c64" / "c64load.asm"
C64_QS = ROOT / "src" / "c64" / "quicksave.asm"
C64_IRQ = ROOT / "src" / "c64" / "c64irq.asm"

LABEL_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\b")

ALLOW_C64_FILES = {
    "c64load.asm",
    "c64irq.asm",
    "boot.asm",
    "splashc.asm",
    "menu.asm",
    "menu_sfx.asm",
    "menu_music.asm",
    "quicksave.asm",
}

POKE = re.compile(
    r"\b(sta|lda)\s+(\$dc0d|\$d01a|\$0314|\$0315)\b"
    r"|\bjsr\s+(\$ff84|\$ffd5|\$ffd8|\$ffc0|\$ffc3|\$ffc6|\$ffcf|\$ffcc|\$ffe7|\$ffbd|\$ffba)\b",
    re.IGNORECASE,
)

SAVE_ONLY = {
    "jsr $ffd8": {"SavePrg"},
    "jsr $ffe7": {"SavePrg"},
    "jsr $ffc0": {"SavePrg_scratch"},
    "jsr $ffc6": {"SavePrg_scratch"},
    "jsr $ffcf": {"SavePrg_scratch"},
    "jsr $ffcc": {"SavePrg_scratch"},
}


def code_of_line(line: str) -> str:
    if '"' not in line and "'" not in line:
        return line.split(";", 1)[0]
    out = []
    q = None
    for ch in line:
        if q:
            if ch == q:
                q = None
            out.append(ch)
            continue
        if ch in "\"'":
            q = ch
            out.append(ch)
            continue
        if ch == ";":
            break
        out.append(ch)
    return "".join(out)


def code_of(text: str) -> str:
    return "\n".join(code_of_line(line) for line in text.splitlines())


def routines(*paths: Path) -> dict[str, list[str]]:
    found: dict[str, list[str]] = {}
    for path in paths:
        name = None
        buf: list[str] = []
        for line in path.read_text(encoding="utf-8").splitlines():
            m = LABEL_RE.match(line)
            if m and not line[:1].isspace():
                if name is not None:
                    found.setdefault(name, []).append("\n".join(buf))
                name = m.group(1)
                buf = [line]
            elif name is not None:
                buf.append(line)
        if name is not None:
            found.setdefault(name, []).append("\n".join(buf))
    return found


def has(body: str, needle: str) -> bool:
    return needle.lower() in code_of(body).lower()


def fail(msg: str) -> None:
    print(f"c64_check_irq_contract: {msg}", file=sys.stderr)


def check_must_forbid(name: str, bodies: list[str], must: list[str], forbid: list[str]) -> int:
    errs = 0
    if not bodies:
        fail(f"{name}: missing")
        return 1
    for i, body in enumerate(bodies):
        tag = name if len(bodies) == 1 else f"{name}[{i}]"
        for n in must:
            if not has(body, n):
                fail(f"{tag}: missing `{n}`")
                errs += 1
        for n in forbid:
            if has(body, n):
                fail(f"{tag}: must not `{n}`")
                errs += 1
    return errs


def check_loader() -> int:
    r = routines(LOADER, C64_LOADER, C64_QS)
    errs = 0
    errs += check_must_forbid(
        "load_irq_off",
        r.get("load_irq_off", []),
        must=["sta $dc0d", "sta $d01a", "sei"],
        forbid=["sta $0314", "cli"],
    )
    errs += check_must_forbid(
        "LoadPrg",
        r.get("LoadPrg", []),
        must=["jsr load_irq_off"],
        forbid=["sta $dc0d", "sta $d01a", "jsr $ff84"],
    )
    if len(r.get("LoadPrg", [])) != 2:
        fail(f"LoadPrg: want Krill+KERNAL (2), got {len(r.get('LoadPrg', []))}")
        errs += 1
    errs += check_must_forbid(
        "c64_reboot_game",
        r.get("c64_reboot_game", []),
        must=["jsr load_irq_off", "sta $0314", "jsr $ff84", "jsr $ffd5"],
        forbid=["sta $dc0d"],
    )
    errs += check_must_forbid(
        "SavePrg",
        r.get("SavePrg", []),
        must=["jsr load_irq_off", "jsr $ffd8", "jsr $ffe7"],
        forbid=["sta $dc0d", "sta $d01a", "jsr $ff84"],
    )
    for needle, allowed in SAVE_ONLY.items():
        found = [name for name, bodies in r.items() if any(has(b, needle) for b in bodies)]
        extra = [name for name in found if name not in allowed]
        if extra or not found:
            fail(f"{needle}: want {sorted(allowed)}, found {found or 'none'}")
            errs += 1
    return errs


def check_irq_entry() -> int:
    r = routines(C64_IRQ)
    body = "\n".join(r.get("irq_entry", []))
    if not body:
        fail("irq_entry: missing in c64irq.asm")
        return 1
    if has(body, "sta $dc0d") or has(body, "lda $dc0d"):
        fail("irq_entry: must not touch $dc0d")
        return 1
    return 0


def check_other_c64() -> int:
    errs = 0
    for path in sorted((ROOT / "src" / "c64").glob("*.asm")):
        if path.name in ALLOW_C64_FILES:
            continue
        for i, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            m = POKE.search(code_of_line(line))
            if m:
                fail(f"c64/{path.name}:{i}: {m.group(0)} — IRQ/disk poke belongs in c64load/c64irq")
                errs += 1
    return errs


def main() -> int:
    errs = check_loader() + check_irq_entry() + check_other_c64()
    if errs:
        fail(f"{errs} violation(s)")
        return 1
    print("c64_check_irq_contract: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
