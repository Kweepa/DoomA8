#!/usr/bin/env python3
"""Build the video-scenario ROMs / disks from video/scenarios.json.

    python tools/video_build.py [a8|bbc|gbc|all ...] [--scenarios FILE] [--run]

  a8   -> dooma8_video.atr     (A8 build with VIDEO = 1 in build/video/tree)
  bbc  -> doombbc_video.ssd    (BBC build in the same tree; it runs the A8 build too)
  gbc  -> doomgbc_video.gbc    (build-gbc.bat video, tables in gbc/build/video.inc)

The A8 / BBC GAME layout feeds the AI bank links, the map relocation and the quicksave symbols,
so the VIDEO build runs in a mirror of the project (build/video/tree), never in the project
itself: the normal dooma8.atr / doombbc.ssd stay exactly what build-a8.bat / build-bbc.bat make.
The mirror takes git's tracked and unignored files, copying only what changed in the project
since the last sync, so its own build products (game.prg, maps, enemy banks) are never
overwritten by the normal build's.

After the A8 / BBC build each scenario is checked against the video build's heap: map plus the
pose banks of the scenario's enemy types must fit (tools/checkheap.py's per-room model).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))

import video_gen as vg  # noqa: E402

VBUILD = ROOT / "build" / "video"
TREE = VBUILD / "tree"
MANIFEST = VBUILD / "sync.json"

# Never copied: the tree writes its own (layout-dependent outputs, the flag, the tables, products).
SKIP = {
    "src/build_flags.asm",
    "src/video_data.asm",
    "src/level_prefix.asm",
    "src/enemy_sizes.asm",
}
SKIP_SUFFIX = (".atr", ".ssd", ".gbc", ".sav", ".atstate2")
SKIP_DIRS = ("gbc/", "screenshots/", ".claude/", ".cursor/", "video/")
# Copied once when missing (the tree's build rewrites them from its own GAME).
SEED_ONLY = ("src/level_prefix.asm", "src/enemy_sizes.asm")
HARDLINK_DIRS = ("ref",)        # large read-only inputs (DOOM.WAD, the SID)

DOS = ["poss", "baron", "pinky", "imp"]


def env_with_setup() -> dict[str, str]:
    """Process env plus setup-env.bat's `set NAME=VALUE` lines for anything not already set."""
    env = dict(os.environ)
    bat = ROOT / "setup-env.bat"
    if bat.is_file():
        for line in bat.read_text(encoding="utf-8", errors="replace").splitlines():
            m = re.match(r'\s*set\s+"?([A-Za-z_][A-Za-z0-9_]*)=([^"]*)"?\s*$', line, re.I)
            if m and m.group(1) not in env:
                env[m.group(1)] = m.group(2)
    return env


def git_files() -> list[str]:
    def ls(*args: str) -> list[str]:
        out = subprocess.run(["git", "ls-files", "-z", *args], cwd=ROOT, check=True,
                             capture_output=True).stdout
        return [p for p in out.decode("utf-8").split("\0") if p]
    return sorted(set(ls()) | set(ls("--others", "--exclude-standard")))


def wanted(rel: str) -> bool:
    if rel in SKIP or rel.endswith(SKIP_SUFFIX):
        return False
    return not rel.startswith(SKIP_DIRS)


def sync_tree() -> int:
    """Mirror the project into TREE. Returns the number of files copied."""
    TREE.mkdir(parents=True, exist_ok=True)
    manifest: dict[str, list[int]] = {}
    if MANIFEST.is_file():
        manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    copied = 0
    seen: dict[str, list[int]] = {}
    for rel in git_files():
        src = ROOT / rel
        if not src.is_file() or not wanted(rel):
            continue
        st = src.stat()
        sig = [st.st_size, st.st_mtime_ns]
        seen[rel] = sig
        dst = TREE / rel
        if dst.is_file() and manifest.get(rel) == sig:
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        copied += 1
    for rel in SEED_ONLY:
        dst = TREE / rel
        if not dst.is_file() and (ROOT / rel).is_file():
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / rel, dst)
            copied += 1
    for d in HARDLINK_DIRS:
        base = ROOT / d
        if not base.is_dir():
            continue
        for src in base.rglob("*"):
            if not src.is_file():
                continue
            dst = TREE / src.relative_to(ROOT)
            if dst.is_file() and dst.stat().st_size == src.stat().st_size:
                continue
            dst.parent.mkdir(parents=True, exist_ok=True)
            try:
                os.link(src, dst)
            except OSError:
                shutil.copy2(src, dst)
            copied += 1
    MANIFEST.write_text(json.dumps(seen, indent=0), encoding="utf-8")
    return copied


def set_video_flag() -> None:
    text = (ROOT / "src" / "build_flags.asm").read_text(encoding="utf-8")
    new, n = re.subn(r"(?m)^(VIDEO\s*=\s*)0\b", r"\g<1>1", text)
    if n != 1:
        raise SystemExit("src/build_flags.asm: no `VIDEO = 0` line")
    vg.write_if_changed(TREE / "src" / "build_flags.asm", new)


def run(cmd: list[str], cwd: Path, env: dict[str, str], what: str) -> None:
    print(f"== {what}", flush=True)
    r = subprocess.run(cmd, cwd=cwd, env=env)
    if r.returncode != 0:
        raise SystemExit(f"{what} failed (exit {r.returncode})")


def lbl(path: Path) -> dict[str, int]:
    out: dict[str, int] = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        p = line.split()
        if len(p) >= 3 and p[0] == "al":
            out[p[2].lstrip(".")] = int(p[1].split(":")[-1], 16)
    return out


def payload_len(prg: Path) -> int:
    return max(0, prg.stat().st_size - 2)


def heap_check_a8(data: dict, env: dict[str, str]) -> list[str]:
    js = VBUILD / "heap-a8.json"
    r = subprocess.run([sys.executable, str(TREE / "tools" / "checkheap.py"), "--labels", "game.lbl",
                        "--json", str(js)], cwd=TREE, env=env, capture_output=True, text=True)
    if not js.is_file():
        return [f"A8 heap check did not run:\n{r.stdout}{r.stderr}"]
    rep = json.loads(js.read_text(encoding="utf-8"))
    avail = int(rep["game"]["heap_available"])
    prefix = int(rep["level_prefix"])
    sizes = rep["enemy_sizes"]
    errs = []
    worst = None
    for i, s in enumerate(data["scenarios"]):
        lv = rep["levels"].get(s["key"])
        if lv is None:
            errs.append(f"A8: scenario {i + 1}: {s['key']} not in the heap report")
            continue
        poses = sum(int(sizes[DOS[t]]) for t in s["types"])
        need = int(lv["map_bytes"]) + max(prefix, poses)
        slack = avail - need
        worst = slack if worst is None else min(worst, slack)
        if slack <= 0:
            errs.append(f"A8: scenario {i + 1} ({s['name']}): {s['key']} map {lv['map_bytes']} + "
                        f"poses {poses} = {need} > heap {avail} by {-slack + 1}")
    print(f"A8 heap: available {avail}, tightest scenario slack {worst}")
    return errs


def heap_check_bbc(data: dict) -> list[str]:
    out = TREE / "build" / "bbc"
    lab = lbl(out / "game.lbl")
    avail = 0x8000 - lab["end_game"]
    prefix = lab.get("LEVEL_PREFIX", 0)
    sizes = {}
    for d in DOS:
        p = out / "enemies" / f"{d}.prg"
        sizes[d] = payload_len(p) if p.is_file() else 0
    js = VBUILD / "heap-a8.json"
    rep = json.loads(js.read_text(encoding="utf-8")) if js.is_file() else {"levels": {}}
    errs = []
    worst = None
    for i, s in enumerate(data["scenarios"]):
        lv = rep["levels"].get(s["key"])
        if lv is None:
            continue
        poses = sum(sizes[DOS[t]] for t in s["types"])
        need = int(lv["map_bytes"]) + max(prefix, poses)
        slack = avail - need
        worst = slack if worst is None else min(worst, slack)
        if slack <= 0:
            errs.append(f"BBC: scenario {i + 1} ({s['name']}): {s['key']} map {lv['map_bytes']} + "
                        f"poses {poses} = {need} > heap {avail} by {-slack + 1}")
    print(f"BBC heap: available {avail}, tightest scenario slack {worst}")
    return errs


def build_6502(data: dict, src_name: str, a8: bool, bbc: bool, env: dict[str, str]) -> list[str]:
    n = sync_tree()
    print(f"video tree: {n} file(s) synced into {TREE.relative_to(ROOT)}")
    set_video_flag()
    vg.write_if_changed(TREE / "src" / "video_data.asm", vg.emit_acme(data, src_name))
    errs: list[str] = []
    if bbc:
        run([sys.executable, "tools/build_bbc.py"], TREE, env, "BBC + A8 VIDEO build (build/video/tree)")
    else:
        run([sys.executable, "tools/build.py"], TREE, env, "A8 VIDEO build (build/video/tree)")
    if a8:
        shutil.copy2(TREE / "dooma8.atr", ROOT / "dooma8_video.atr")
        print("Wrote dooma8_video.atr")
    errs += heap_check_a8(data, env)
    if bbc:
        shutil.copy2(TREE / "doombbc.ssd", ROOT / "doombbc_video.ssd")
        print("Wrote doombbc_video.ssd")
        errs += heap_check_bbc(data)
    if not a8:
        errs = [e for e in errs if not e.startswith("A8")]
    return errs


def build_gbc(data: dict, src_name: str, env: dict[str, str]) -> None:
    vg.write_if_changed(ROOT / "gbc" / "build" / "video.inc", vg.emit_rgbds(data, src_name))
    run(["cmd", "/c", str(ROOT / "build-gbc.bat"), "video"], ROOT, env, "GBC VIDEO build")
    shutil.copy2(ROOT / "gbc" / "build" / "doomgbc_video.gbc", ROOT / "doomgbc_video.gbc")
    print("Wrote doomgbc_video.gbc")


def launch(what: str, env: dict[str, str]) -> None:
    if what == "a8":
        exe = env.get("ALTIRRA", r"C:\app\altirra\Altirra64.exe")
        subprocess.Popen([exe, "/hardware:800xl", "/ntsc", "/nobasic", "/memsize:64K", "/w",
                          "/diskemu:1050", "/disk", str(ROOT / "dooma8_video.atr")])
    elif what == "bbc":
        subprocess.Popen([sys.executable, str(HERE / "bbc_run.py"), "--play", str(ROOT / "doombbc_video.ssd")],
                         cwd=ROOT, env=env)
    elif what == "gbc":
        exe = env.get("GBEMU", r"C:\dev\tools\bgb\bgb64.exe")
        subprocess.Popen([exe, str(ROOT / "doomgbc_video.gbc")])


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("targets", nargs="*", default=["all"], help="a8, bbc, gbc or all")
    ap.add_argument("--scenarios", type=Path, default=vg.DEFAULT_SCENARIOS)
    ap.add_argument("--run", action="store_true", help="launch the emulator(s) after building")
    a = ap.parse_args()
    targets = set()
    for t in a.targets:
        t = t.lower()
        if t == "all":
            targets |= {"a8", "bbc", "gbc"}
        elif t in ("a8", "bbc", "gbc"):
            targets.add(t)
        else:
            ap.error(f"unknown target {t!r}")

    data = vg.build_all(a.scenarios)
    print(vg.summary(data))
    env = env_with_setup()
    errs: list[str] = []
    if targets & {"a8", "bbc"}:
        errs += build_6502(data, a.scenarios.name, "a8" in targets, "bbc" in targets, env)
    if "gbc" in targets:
        build_gbc(data, a.scenarios.name, env)
    for e in errs:
        print(f"HEAP: {e}", file=sys.stderr)
    if errs:
        print("Some scenarios will not load on that machine (heap). Fewer enemy types, or another room / level.",
              file=sys.stderr)
        return 1
    if a.run:
        for t in sorted(targets):
            launch(t, env)
    return 0


if __name__ == "__main__":
    sys.exit(main())
