#!/usr/bin/env python3
"""Assemble doomc64-krill.d64 or doomc64.d64 via VICE c1541."""
from __future__ import annotations

import argparse
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CAPACITY_BLOCKS = 664


def find_c1541() -> str:
    vbin = os.environ.get("VICE_BIN")
    if vbin:
        cand = Path(vbin) / "c1541.exe"
        if cand.exists():
            return str(cand)
    default = Path(r"C:\app\vice3.10\bin\c1541.exe")
    if default.exists():
        return str(default)
    return "c1541"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--build", required=True, type=Path)
    ap.add_argument("--maps", required=True, type=Path)
    ap.add_argument("--enemies", required=True, type=Path)
    ap.add_argument("--krill", action="store_true")
    args = ap.parse_args()

    c1541 = find_c1541()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    if args.out.exists():
        args.out.unlink()

    files: list[tuple[Path, str]] = [
        (args.build / "boot.prg", "doomc64"),
        (args.build / "splashc.prg", "splashc"),
        (args.build.parent / "splash.prg", "splash"),
    ]
    if args.krill:
        files.extend([
            (ROOT / "krill" / "loader.prg", "loader"),
            (ROOT / "krill" / "install.prg", "install"),
        ])
    files.extend([
        (args.build / "menu.prg", "menu"),
        (args.build.parent / "mus1.prg", "mus1"),
        (args.build.parent / "mus2.prg", "mus2"),
        (args.build.parent / "mus3.prg", "mus3"),
        (args.build.parent / "mus4.prg", "mus4"),
        (args.build.parent / "tab.prg", "tab"),
        (args.build.parent / "fnt.prg", "fnt"),
        (args.build.parent / "scr.prg", "scr"),
        (args.build.parent / "sqt.prg", "sqt"),
        (args.build / "game.prg", "game"),
        (args.build / "inter.prg", "inter"),
        (args.build.parent / "edata.prg", "edata"),
    ])
    for dos in ("poss", "pinky", "baron", "imp"):
        files.append((args.enemies / f"{dos.upper()}.prg", dos))
    for i in range(1, 9):
        files.append((args.maps / f"e1m{i}.prg", f"e1m{i}"))
    if not args.krill:
        files.append((args.build / "qsave.prg", "qsave"))

    total_blocks = 0
    cmds = [f'format "doomc64,64" d64 "{args.out}"']
    for src, dosname in files:
        if not src.is_file():
            raise SystemExit(f"Missing disk input: {src}")
        sz = src.stat().st_size
        total_blocks += (sz + 253) // 254
        cmds.append(f'write "{src}" "{dosname}"')
    cmds.append("list")

    script = "\n".join(cmds) + "\n"
    res = subprocess.run([c1541], input=script.encode("ascii"), capture_output=True)
    if res.returncode != 0:
        raise SystemExit(
            f"c1541 failed:\n{res.stdout.decode('latin1', errors='replace')}\n"
            f"{res.stderr.decode('latin1', errors='replace')}"
        )

    free = CAPACITY_BLOCKS - total_blocks
    print(f"Wrote {args.out.name}: ~{total_blocks}/{CAPACITY_BLOCKS} blocks used (~{free} free)")
    if total_blocks > CAPACITY_BLOCKS:
        raise SystemExit(f"{args.out.name} exceeds 1541 capacity ({total_blocks} > {CAPACITY_BLOCKS})")


if __name__ == "__main__":
    main()
