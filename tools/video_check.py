#!/usr/bin/env python3
"""Headless check of the video scenarios on the GBC build (BGB).

    python tools/video_check.py [--scenarios FILE] [N ...]     (N: 1-based scenario numbers)

Per scenario: build `build-gbc.bat videocheck` (VIDEO + VIDEOCHECK: no menu, per-enemy state
log) with that scenario alone and no start wait, then run BGB headless twice:
  1. break at VideoStepB.entered (scenario applied, room entered): camera, yaw, loadout, room,
     kept / gone enemies and their cells, barrels in the map, hidden things
  2. break at VidTick.done (script ran out): `attack: false` enemies never reached EN_ATTACK,
     awake ones left idle, kept ones never vanished; barrels shot are reported
The A8 / BBC builds share the generator tables and the same apply order (src/video.asm).
"""

from __future__ import annotations

import argparse
import copy
import os
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))

import video_gen as vg  # noqa: E402
from video_build import env_with_setup  # noqa: E402

BUILD = ROOT / "gbc" / "build"
ROM = BUILD / "doomgbc_videocheck.gbc"
SYM = BUILD / "doomgbc_videocheck.sym"
STATE = BUILD / "videocheck.sna"
EN_IDLE, EN_ALERT, EN_APPROACH, EN_ATTACK, EN_GONE = 0, 2, 3, 4, 8


def sna_blocks(data: bytes) -> dict[str, bytes]:
    out, i = {}, 0
    while i < len(data):
        j = data.index(b"\0", i)
        name = data[i:j].decode("latin-1")
        size = struct.unpack_from("<I", data, j + 1)[0]
        out[name] = data[j + 5:j + 5 + size]
        i = j + 5 + size
    return out


class Mem:
    def __init__(self, wram: bytes, sym: dict[str, tuple[int, int]]):
        self.w = wram
        self.sym = sym

    def addr(self, a: int, bank: int = 1) -> int:
        if 0xC000 <= a < 0xD000:
            return a - 0xC000
        return bank * 0x1000 + a - 0xD000

    def at(self, a: int, n: int = 1, bank: int = 1) -> bytes:
        o = self.addr(a, bank)
        return self.w[o:o + n]

    def v(self, name: str, n: int = 1, off: int = 0) -> bytes:
        bank, a = self.sym[name]
        return self.at(a + off, n, bank or 1)

    def b(self, name: str, off: int = 0) -> int:
        return self.v(name, 1, off)[0]


def load_sym() -> dict[str, tuple[int, int]]:
    out = {}
    for line in SYM.read_text(encoding="utf-8", errors="replace").splitlines():
        p = line.split()
        if len(p) == 2 and ":" in p[0] and not line.startswith(";"):
            b, a = p[0].split(":")
            out[p[1]] = (int(b, 16), int(a, 16))
    return out


def build(env: dict[str, str], first: bool) -> None:
    e = dict(env)
    e.pop("GBC_DEFS", None)
    if not first:
        e["GBC_SKIPGEN"] = "1"
    r = subprocess.run(["cmd", "/c", str(ROOT / "build-gbc.bat"), "videocheck"], cwd=ROOT, env=e,
                       capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"build-gbc.bat videocheck failed:\n{r.stdout[-3000:]}{r.stderr[-2000:]}")


def run_to(label: str, sym: dict, env: dict[str, str], timeout: int) -> Mem | None:
    if label not in sym:
        sys.exit(f"{label} not in {SYM.name}")
    bank, addr = sym[label]
    bgb = env.get("GBEMU", r"C:\dev\tools\bgb\bgb64.exe")
    if STATE.exists():
        STATE.unlink()
    try:
        subprocess.run([bgb, "-hf", "-nobatt", "-rom", str(ROM), "-br", f"{bank:02X}:{addr:04X}",
                        "-stateonexit", str(STATE)], timeout=timeout)
    except subprocess.TimeoutExpired:
        return None
    if not STATE.is_file():
        return None
    blocks = sna_blocks(STATE.read_bytes())
    return Mem(blocks["WRAM"], sym)


def check_one(n: int, s: dict, env: dict[str, str], first: bool) -> int:
    data = {"seed": 0xA5, "scenarios": [dict(copy.deepcopy(s), wait=0)]}
    vg.write_if_changed(BUILD / "video.inc", vg.emit_rgbds(data, "video_check"))
    build(env, first)
    sym = load_sym()
    fails = 0

    def ok(cond: bool, what: str) -> None:
        nonlocal fails
        print(f"    {'ok  ' if cond else 'FAIL'} {what}")
        if not cond:
            fails += 1

    print(f"  [{n}] {s['key']} {s['room_name']}: {s['name']}")
    m = run_to("VideoStepB.entered", sym, env, 20)
    if m is None:
        print("    FAIL setup breakpoint never reached")
        return 1
    ok(m.b("wLevel") == s["gbc_level"], f"level {m.b('wLevel')} (want {s['gbc_level']})")
    ok(m.b("wRoom") == s["room"], f"room {m.b('wRoom')} (want {s['room']})")
    cx, cz, cy = (struct.unpack("<H", m.v(k, 2))[0] for k in ("wCamX", "wCamZ", "wCamY"))
    ok(cx == s["xh"] << 8 | s["xl"] and cz == s["zh"] << 8 | s["zl"],
       f"camera x {cx / 256:.2f} z {cz / 256:.2f} (want {s['xh'] + s['xl'] / 256:.2f}, {s['zh'] + s['zl'] / 256:.2f})")
    ok(cy >> 8 == s["floor"] + 3, f"eye y {cy >> 8} (floor {s['floor']} + 3)")
    ok(m.b("wYaw") == s["yaw"], f"yaw {m.b('wYaw')} (want {s['yaw']})")
    got = dict(hp=m.b("wHP"), armour=m.b("wArmor"), armk=m.b("wArmorKind"), keys=m.b("wHaveKeys"),
               have=m.b("wHaveWpn"), bul=m.b("wAmmoBul"), shl=m.b("wAmmoShl"), rkt=m.b("wAmmoRkt"),
               cur=m.b("wWpnCur"), god=m.b("wVidGod"))
    want = dict(hp=s["hp"], armour=s["armour"], armk=s["armk"], keys=s["keys"], have=s["have"] | 1,
                bul=s["bul"], shl=s["shl"], rkt=s["rkt"], cur=s["cur"], god=s["god"])
    ok(got == want, f"loadout {got}" + ("" if got == want else f" (want {want})"))
    nen = m.b("wEnN")
    kept = {e["slot"]: e for e in s["enemies"]}
    states = [m.b("wEnState", i) for i in range(nen)]
    ok(all((st == EN_IDLE) if i in kept else (st == EN_GONE) for i, st in enumerate(states)),
       f"enemy states {states} (kept {sorted(kept)} idle, rest gone)")
    for i, e in kept.items():
        pos = (m.b("wEnX", i), m.b("wEnY", i), m.b("wEnZ", i), m.b("wEnRoom", i), m.b("wEnRot", i))
        ok(pos == (e["x"], e["y"], e["z"], s["room"], e["rot"]),
           f"enemy {i} x,y,z,room,rot {pos} (want {(e['x'], e['y'], e['z'], s['room'], e['rot'])})")
    L = vg.level_info(s["key"]).L
    wmap = sym["wMap"][1]
    for t in s["things"]:
        fld = {f: m.at(wmap + L.o[f] + t["slot"], 1, 2)[0] for f in ("th_type", "th_x", "th_y", "th_z")}
        want_t = dict(th_type=t["type"], th_x=t["x"], th_y=t["y"], th_z=t["z"])
        ok(fld == want_t and m.b("wThTaken", t["slot"]) == 0, f"barrel in thing {t['slot']} {fld}")
    if s["hide"]:
        ok(all(m.b("wThTaken", h) == 1 for h in s["hide"]), f"hidden things {s['hide']}")

    total = sum(p["ms"] for p in s["steps"])
    m = run_to("VidTick.done", sym, env, 30 + total // 250)
    if m is None:
        print(f"    FAIL script end ({total} ms) never reached")
        return fails + 1
    seen = [m.b("wVidSeen", i) for i in range(nen)]
    for i, e in kept.items():
        lab = f"enemy {i} ({vg.ENEMY_LABEL[e['type']]})"
        states_seen = [k for k in range(8) if seen[i] >> k & 1]
        if e["atk"] == vg.ATK_NEVER:
            ok(not seen[i] >> EN_ATTACK & 1, f"{lab} attack:false, states seen {states_seen}")
        if e["wake"]:
            ok(bool(seen[i] & (1 << EN_ALERT | 1 << EN_APPROACH | 1 << EN_ATTACK)) or seen[i] >> 5,
               f"{lab} awake, states seen {states_seen}")
        ok(m.b("wEnState", i) != EN_GONE, f"{lab} still there at the end (state {m.b('wEnState', i)})")
        if e["hold"] == vg.ATK_NEVER:
            at = (m.b("wEnX", i), m.b("wEnZ", i))
            ok(at == (e["x"], e["z"]), f"{lab} held: still at {at}")
    for t in s["things"]:
        gone = m.b("wThTaken", t["slot"])
        what = ("exploded" if gone else "still standing") if t["label"] == "barrel" else ("taken" if gone else "not taken")
        print(f"    info {t['label']}{t['n']} (thing {t['slot']}, type {t['type']}): {what}")
    cx, cz, cy = (struct.unpack("<H", m.v(k, 2))[0] for k in ("wCamX", "wCamZ", "wCamY"))
    print(f"    info player end: x {cx / 256:.1f} z {cz / 256:.1f} eye {cy / 256:.1f} yaw {m.b('wYaw')} "
          f"room {m.b('wRoom')} radsuit {m.b('wPuKind')}")
    print(f"    info end: hp {m.b('wHP')}, weapon {vg.WPN_LABEL[m.b('wWpnCur')]}, "
          f"bullets {m.b('wAmmoBul')} shells {m.b('wAmmoShl')} rockets {m.b('wAmmoRkt')}; enemies "
          + ", ".join(f"{i} state {m.b('wEnState', i)} hp {m.b('wEnHp', i)} at ({m.b('wEnX', i)},{m.b('wEnZ', i)})"
                      for i in kept))
    return fails


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("which", nargs="*", type=int)
    ap.add_argument("--scenarios", type=Path, default=vg.DEFAULT_SCENARIOS)
    a = ap.parse_args()
    data = vg.build_all(a.scenarios)
    env = env_with_setup()
    picks = a.which or list(range(1, len(data["scenarios"]) + 1))
    fails = 0
    for k, n in enumerate(picks):
        fails += check_one(n, data["scenarios"][n - 1], env, first=k == 0)
    print(f"{len(picks)} scenario(s), {fails} failure(s)")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
