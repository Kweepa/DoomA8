#!/usr/bin/env python3
"""Video scenarios: video/scenarios.json -> scenario tables for the VIDEO builds.

    python tools/video_gen.py [scenarios.json] [--a8 OUT.asm] [--gbc OUT.inc] [--summary]

Each scenario places the player in a room of a level, keeps 0..N of that level's enemy slots
(moved, faced, idle or awake, attack held off), turns thing slots of that room into barrels,
hides other things, sets the loadout, then plays a timed input script. Every other enemy slot of
the level is EN_GONE for the scenario.

Tables are SoA, one table per field:
  vs_*  per scenario (VID_N), vs_*_o offsets have VID_N + 1 entries
  ve_*  kept enemies, vt_* placed things, vh_slot hidden things, vp_* script steps

Script bits (A8 / BBC hold slots, in in_fwd order): 1 fwd, 2 back, 4 strafe_l, 8 strafe_r,
16 turn_l, 32 turn_r, 64 fire. GBC gets a pad byte instead (vp_pad).

The format is described in video/README.md.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))

import gbc_genmap as gmap  # noqa: E402
import gbc_world as gw  # noqa: E402

gm = gmap.gm
DEFAULT_SCENARIOS = ROOT / "video" / "scenarios.json"

ENEMY_NAMES = {
    "possessed": 0, "poss": 0, "zombie": 0, "zombieman": 0, "trooper": 0,
    "baron": 1, "baron of hell": 1,
    "pinky": 2, "demon": 2,
    "imp": 3,
}
ENEMY_LABEL = ["possessed", "baron", "pinky", "imp"]

WPN = {
    "fist": 0, "shotgun": 1, "chaingun": 2, "minigun": 2, "rocket": 3, "rocket launcher": 3,
    "launcher": 3, "pistol": 4, "chainsaw": 5, "saw": 5,
}
WPN_LABEL = ["fist", "shotgun", "chaingun", "rocket launcher", "pistol", "chainsaw"]

KEYS = {"yellow": 1, "blue": 2, "red": 4}

TH_BARREL = 18
TH_NAMES = {
    "health bonus": 0, "small health": 0, "stimpack": 0, "health": 0,
    "medikit": 1, "large health": 1,
    "green armor": 2, "green armour": 2, "security armor": 2, "armor": 2, "armour": 2,
    "blue armor": 3, "blue armour": 3, "combat armor": 3,
    "ammo box": 4, "clip": 4, "bullets": 4,
    "shells": 5, "rockets": 6, "box of rockets": 6,
    "shotgun": 7, "chaingun": 8, "chainsaw": 9, "rocket launcher": 10, "launcher": 10,
    "backpack": 11,
    "red key": 12, "red keycard": 12, "yellow key": 13, "yellow keycard": 13,
    "blue key": 14, "blue keycard": 14,
    "soulsphere": 15, "radsuit": 16, "radiation suit": 16,
    "lamp": 17, "lightpost": 17,
}
EN_IDLE = 0
WAKE = {"idle": 0, "awake": 1, "alert": 1}

BIT = {"fwd": 1, "forward": 1, "back": 2, "backward": 2, "strafe_l": 4, "strafe_r": 8,
       "turn_l": 16, "left": 16, "turn_r": 32, "right": 32, "fire": 64}
# GBC pad (gbc/input.asm hJoy): 0 right 1 left 2 up 3 down 4 A 5 B. B + left/right strafes.
JOY_RIGHT, JOY_LEFT, JOY_UP, JOY_DOWN, JOY_A, JOY_B = 1, 2, 4, 8, 16, 32

# A8 mem.asm caps (no backpack).
AMMO_MAX = {"bullets": 200, "shells": 100, "rockets": 100}
AMMO_START = {"bullets": 50, "shells": 25, "rockets": 0}
HP_MAX = 200                    # soulsphere
ARMOUR_MAX = 200

ATK_NEVER = 0xFFFF
MS_STEP_MAX = 0xFFFF


class ScenarioError(SystemExit):
    pass


def fail(where: str, msg: str):
    raise ScenarioError(f"{where}: {msg}")


# ---------------------------------------------------------------------------- level data

_LEVELS: dict[str, "LevelInfo"] = {}


class LevelInfo:
    def __init__(self, key: str):
        self.key = key
        raw = gm.load_level(key)
        objs = raw.get("objects") or []
        if not any(o.get("kind") == "spawn" for o in objs):
            raise SystemExit(f"{key} has no spawn; it is not on the disk")
        self.room_names = [str(o.get("name") or "") for o in objs if o.get("kind") == "room"]
        self.crates = [dict(x=o["x"], y=o["y"], z=o["z"], sx=o["sx"], sy=o["sy"], sz=o["sz"])
                       for o in objs if o.get("kind") == "crate"]
        self.L = gw.Level(gm.cook_one(gm.load_level(key), key))
        L = self.L
        self.nrooms = L.p[0]
        self.rooms = [
            dict(x=L.f("room_x", r), y=L.f("room_y", r), z=L.f("room_z", r),
                 sx=L.f("room_sx", r), sy=L.f("room_sy", r), sz=L.f("room_sz", r))
            for r in range(self.nrooms)
        ]
        self.enemies = [
            dict(type=L.f("en_type", i), room=L.f("en_room", i), x=L.f("en_x", i), z=L.f("en_z", i),
                 tag=L.f("en_tag", i))
            for i in range(L.p[7])
        ]
        self.things = [
            dict(type=L.f("th_type", i), room=L.f("th_room", i), x=L.f("th_x", i), y=L.f("th_y", i),
                 z=L.f("th_z", i))
            for i in range(L.p[9])
        ]

    def room_index(self, where: str, val) -> int:
        if isinstance(val, int):
            if not 0 <= val < self.nrooms:
                fail(where, f"room {val} out of range (0..{self.nrooms - 1})")
            return val
        name = str(val).strip().lower()
        hits = [i for i, n in enumerate(self.room_names) if n.strip().lower() == name]
        if len(hits) == 1:
            return hits[0]
        if not hits:
            names = ", ".join(f"{i} {n!r}" for i, n in enumerate(self.room_names))
            fail(where, f"no room {val!r} in {self.key}. Rooms: {names}")
        fail(where, f"room name {val!r} is ambiguous in {self.key} (indices {hits}); use the index")

    def inside(self, room: int, x: float, z: float) -> bool:
        r = self.rooms[room]
        return r["x"] <= x < r["x"] + r["sx"] and r["z"] <= z < r["z"] + r["sz"]

    def in_crate(self, x: float, z: float, floor: int, pad: float = 0.0):
        """The crate whose footprint (grown by pad) holds (x, z) and whose top is above floor."""
        for c in self.crates:
            if (c["x"] - pad <= x < c["x"] + c["sx"] + pad and c["z"] - pad <= z < c["z"] + c["sz"] + pad
                    and c["y"] + c["sy"] > floor >= c["y"] - 1):
                return c
        return None

    def check_spot(self, where: str, what: str, room: int, x: float, z: float, floor: int, pad: float) -> None:
        r = self.rooms[room]
        name = self.room_names[room] or f"room {room}"
        if not self.inside(room, x, z):
            fail(where, f"{what} ({x}, {z}) is outside {name} "
                        f"x {r['x']}..{r['x'] + r['sx'] - 1} z {r['z']}..{r['z'] + r['sz'] - 1}")
        c = self.in_crate(x, z, floor, pad)
        if c:
            fail(where, f"{what} ({x}, {z}) is inside a crate x {c['x']}..{c['x'] + c['sx'] - 1} "
                        f"z {c['z']}..{c['z'] + c['sz'] - 1} (top y {c['y'] + c['sy']})")


def level_info(key: str) -> LevelInfo:
    if key not in _LEVELS:
        _LEVELS[key] = LevelInfo(key)
    return _LEVELS[key]


def disk_levels() -> list[str]:
    """Levels with a spawn, in order: the GBC LoadLevel index is the position in this list."""
    out = []
    for key in gm.LEVEL_NAMES:
        lv = gm.load_level(key)
        if any(o.get("kind") == "spawn" for o in (lv.get("objects") or [])):
            out.append(key)
    return out


# ---------------------------------------------------------------------------- helpers

def num(where: str, val, lo: float, hi: float, what: str) -> float:
    if isinstance(val, bool) or not isinstance(val, (int, float)):
        fail(where, f"{what} must be a number, got {val!r}")
    if not lo <= val <= hi:
        fail(where, f"{what} {val} out of range {lo}..{hi}")
    return val


def yaw_of_deg(deg: float) -> int:
    """Degrees, 0 = +Z, 90 = +X (editor rot octant * 45) -> yaw byte."""
    return int(round(deg * 256.0 / 360.0)) & 0xFF


def deg_toward(fx: float, fz: float, tx: float, tz: float) -> float:
    return math.degrees(math.atan2(tx - fx, tz - fz)) % 360.0


def fixed88(v: float) -> tuple[int, int]:
    """(integer, fraction byte)."""
    i = int(math.floor(v))
    f = int(round((v - i) * 256))
    if f == 256:
        i, f = i + 1, 0
    return i & 0xFF, f


# ---------------------------------------------------------------------------- one scenario

def build_scenario(si: int, sc: dict, top: dict, disk: list[str]) -> dict:
    name = str(sc.get("name") or f"#{si + 1}")
    where = f"scenario {si + 1} ({name})"
    if not isinstance(sc, dict):
        fail(where, "must be an object")

    lvl = sc.get("level", 1)
    if isinstance(lvl, str):
        key = lvl.strip().upper()
    else:
        key = f"E1M{int(num(where, lvl, 1, 8, 'level'))}"
    if key not in gm.LEVEL_NAMES:
        fail(where, f"unknown level {lvl!r}")
    if key not in disk:
        fail(where, f"{key} has no spawn and is not on the disk")
    info = level_info(key)
    level_num = gm.LEVEL_NAMES.index(key) + 1
    gbc_level = disk.index(key)

    if "room" not in sc:
        fail(where, "needs a room (name or index)")
    room = info.room_index(where, sc["room"])
    rbox = info.rooms[room]
    rname = info.room_names[room] or f"room {room}"

    # ---- things (barrels, pickups) first: the player may face one
    room_things = [i for i, t in enumerate(info.things) if t["room"] == room]
    wanted_th = []                              # (kind label, index in its list, type, spec)
    for lst, label in (("barrels", "barrel"), ("pickups", "pickup")):
        items = sc.get(lst) or []
        if not isinstance(items, list):
            fail(where, f"{lst} must be a list")
        for bi, b in enumerate(items):
            bw = f"{where} {label} {bi}"
            if not isinstance(b, dict):
                fail(bw, "must be an object with x, z")
            if label == "barrel":
                ttype = TH_BARREL
            else:
                tn = str(b.get("type", "")).strip().lower()
                if tn not in TH_NAMES:
                    fail(bw, f"unknown pickup {b.get('type')!r} ({', '.join(sorted(TH_NAMES))})")
                ttype = TH_NAMES[tn]
            wanted_th.append((label, bi, ttype, b, bw))
    if len(wanted_th) > len(room_things):
        fail(where, f"{len(wanted_th)} barrels / pickups asked, {rname} has only {len(room_things)} thing slots "
                    f"(they are drawn from the room's own thing list)")
    free = list(room_things)
    placed_th = []
    for label, bi, ttype, b, bw in wanted_th:
        same = [i for i in free if info.things[i]["type"] == ttype]
        slot = (same or free)[0]
        free.remove(slot)
        bx = num(bw, b.get("x"), 0, 255, "x")
        bz = num(bw, b.get("z"), 0, 255, "z")
        by = num(bw, b.get("y", rbox["y"]), 0, 255, "y")
        info.check_spot(bw, label, room, bx, bz, int(by), 1.0 if ttype == TH_BARREL else 0.5)
        # Thing x/z is the corner of its 2x2 footprint (the draw adds ITEM_BIAS 1): centre - 1.
        placed_th.append(dict(slot=slot, type=ttype, x=int(round(bx)) - 1, y=int(round(by)),
                              z=int(round(bz)) - 1, cx=bx, cz=bz, label=label, n=bi))
    used_th = {t["slot"] for t in placed_th}
    hide = set()
    if sc.get("clear_barrels"):
        hide |= {i for i, t in enumerate(info.things) if t["type"] == TH_BARREL and i not in used_th}
    if sc.get("clear_pickups"):
        hide |= {i for i in room_things if i not in used_th}
    # A re-typed pickup slot that is not used stays as it was.

    # ---- enemies (positions first, facing needs the player)
    en_in = sc.get("enemies") or []
    if not isinstance(en_in, list):
        fail(where, "enemies must be a list")
    want: list[tuple[int, dict]] = []
    for ei, e in enumerate(en_in):
        ew = f"{where} enemy {ei}"
        if not isinstance(e, dict):
            fail(ew, "must be an object")
        tname = str(e.get("type", "")).strip().lower()
        if tname not in ENEMY_NAMES:
            fail(ew, f"unknown type {e.get('type')!r} (possessed, imp, pinky, baron)")
        want.append((ENEMY_NAMES[tname], e))
    types = sorted({t for t, _ in want})
    if len(types) > gm.ROOM_MAX_TYPES:
        fail(where, f"{len(types)} enemy types in one room (max {gm.ROOM_MAX_TYPES}: "
                    "the A8 / BBC stream at most two pose banks)")
    taken: set[int] = set()
    kept = []
    for ei, (t, e) in enumerate(want):
        ew = f"{where} enemy {ei}"
        cands = [i for i, s in enumerate(info.enemies) if s["type"] == t and i not in taken]
        if not cands:
            have = sum(1 for s in info.enemies if s["type"] == t)
            fail(ew, f"{key} has {have} {ENEMY_LABEL[t]} slot(s), all used. "
                     f"Enemies are reused from the level; pick another level or type")
        cands.sort(key=lambda i: (info.enemies[i]["room"] != room, info.enemies[i]["tag"] != 0, i))
        slot = cands[0]
        taken.add(slot)
        ex = num(ew, e.get("x"), 0, 255, "x")
        ez = num(ew, e.get("z"), 0, 255, "z")
        ey = num(ew, e.get("y", rbox["y"]), 0, 255, "y")
        info.check_spot(ew, "enemy", room, ex + 0.5, ez + 0.5, int(ey), 0.5)
        st = str(e.get("state", "idle")).strip().lower()
        if st not in WAKE:
            fail(ew, f"state {st!r}: idle or awake")
        atk = e.get("attack", True)
        if atk is True:
            atk_ms = 0
        elif atk is False:
            atk_ms = ATK_NEVER
        else:
            atk_ms = int(num(ew, atk, 0, ATK_NEVER - 1, "attack ms"))
        hold = e.get("hold", False)
        if hold is True:
            hold_ms = ATK_NEVER
        elif hold is False:
            hold_ms = 0
        else:
            hold_ms = int(num(ew, hold, 0, ATK_NEVER - 1, "hold ms"))
        kept.append(dict(slot=slot, type=t, x=int(round(ex)), y=int(round(ey)), z=int(round(ez)),
                         wake=WAKE[st], atk=atk_ms, hold=hold_ms, face=e.get("face"), src=e, where=ew))

    # ---- player
    pl = sc.get("player") or {}
    if not isinstance(pl, dict):
        fail(where, "player must be an object")
    px = num(where, pl.get("x"), 0, 255.99, "player x")
    pz = num(where, pl.get("z"), 0, 255.99, "player z")
    floor = int(num(where, pl.get("y", rbox["y"]), 0, 255, "player y (floor)"))
    info.check_spot(where, "player", room, px, pz, floor, 1.0)
    if "face" in pl and "face_toward" in pl:
        fail(where, "player has both face and face_toward")
    if "face_toward" in pl:
        tgt = pl["face_toward"]
        if isinstance(tgt, list) and len(tgt) == 2:
            tx, tz = float(tgt[0]), float(tgt[1])
        else:
            s = str(tgt).strip().lower()
            if s.startswith("enemy") and s[5:].isdigit() and int(s[5:]) < len(kept):
                k = kept[int(s[5:])]
                tx, tz = k["x"] + 0.5, k["z"] + 0.5
            elif any(s == f"{b['label']}{b['n']}" for b in placed_th):
                b = next(b for b in placed_th if s == f"{b['label']}{b['n']}")
                tx, tz = b["cx"], b["cz"]
            else:
                fail(where, f"face_toward {tgt!r}: enemyN, barrelN, pickupN or [x, z]")
        face_deg = deg_toward(px, pz, tx, tz)
    elif "face" in pl:
        face_deg = num(where, pl["face"], -360, 720, "player face")
    elif kept:
        face_deg = deg_toward(px, pz, kept[0]["x"] + 0.5, kept[0]["z"] + 0.5)
    else:
        face_deg = 0.0
    xh, xl = fixed88(px)
    zh, zl = fixed88(pz)

    for k in kept:
        if k["face"] is None:
            deg = deg_toward(k["x"] + 0.5, k["z"] + 0.5, px, pz)
        else:
            deg = num(k["where"], k["face"], -360, 720, "face")
        k["rot"] = yaw_of_deg(deg)
        k["dir"] = ((k["rot"] + 16) >> 5) & 7

    # ---- loadout
    hp = int(num(where, sc.get("hp", 100), 1, HP_MAX, "hp"))
    armour = int(num(where, sc.get("armour", sc.get("armor", 0)), 0, ARMOUR_MAX, "armour"))
    kind = str(sc.get("armour_kind", "blue" if armour > 100 else "green")).strip().lower()
    if kind not in ("green", "blue"):
        fail(where, "armour_kind: green or blue")
    keys = 0
    for k in sc.get("keys") or []:
        kk = str(k).strip().lower()
        if kk not in KEYS:
            fail(where, f"unknown key {k!r} (yellow, blue, red)")
        keys |= KEYS[kk]
    have = 0                                    # A8 HAVE_* = 1 << weapon id; fist has no bit
    wl = sc.get("weapons")
    if wl is None:
        wl = ["pistol"]
    for w in wl:
        ww = str(w).strip().lower()
        if ww not in WPN:
            fail(where, f"unknown weapon {w!r} ({', '.join(WPN_LABEL)})")
        if WPN[ww]:
            have |= 1 << WPN[ww]

    def owned(wid: int) -> bool:
        return wid == 0 or bool(have & (1 << wid))

    sel = sc.get("select")
    if sel is None:
        cur = 4 if owned(4) else 0
    else:
        ss = str(sel).strip().lower()
        if ss not in WPN:
            fail(where, f"unknown weapon {sel!r}")
        cur = WPN[ss]
        if not owned(cur):
            fail(where, f"select {sel!r} is not in weapons")
    ammo_in = sc.get("ammo") or {}
    ammo = dict(AMMO_START)
    for k, v in ammo_in.items():
        kk = {"bul": "bullets", "bullets": "bullets", "shl": "shells", "shells": "shells",
              "rkt": "rockets", "rockets": "rockets"}.get(str(k).lower())
        if kk is None:
            fail(where, f"unknown ammo {k!r} (bullets, shells, rockets)")
        ammo[kk] = int(num(where, v, 0, 2 * AMMO_MAX[kk] if kk != "bullets" else 255, kk))
    pack = int(any(ammo[k] > AMMO_MAX[k] for k in ammo) or bool(sc.get("backpack")))
    god = int(bool(sc.get("god", top.get("god", True))))

    # ---- script
    steps = []
    settle = int(num(where, sc.get("settle_ms", 0), 0, MS_STEP_MAX, "settle_ms"))
    if settle:
        steps.append(dict(ms=settle, bits=0, wpn=0xFF))
    script = sc.get("script") or []
    if not isinstance(script, list):
        fail(where, "script must be a list")
    gbc_warn = []
    for pi, st in enumerate(script):
        sw = f"{where} step {pi}"
        if not isinstance(st, dict):
            fail(sw, "must be an object with ms")
        ms = int(num(sw, st.get("ms"), 1, 10 * 60 * 1000, "ms"))
        hold = st.get("hold") or []
        if isinstance(hold, str):
            hold = [hold]
        bits = 0
        for h in hold:
            hh = str(h).strip().lower()
            if hh not in BIT:
                fail(sw, f"unknown hold {h!r} ({', '.join(sorted(set(BIT)))})")
            bits |= BIT[hh]
        if bits & 3 == 3 or bits & 12 == 12 or bits & 48 == 48:
            fail(sw, "opposite directions held together")
        if bits & 12 and bits & 48:
            gbc_warn.append(f"{sw}: GBC strafes and turns in alternate {GBC_SLICE_MS} ms slices (B + d-pad)")
        wpn = 0xFF
        if st.get("weapon") is not None:
            ws = str(st["weapon"]).strip().lower()
            if ws not in WPN:
                fail(sw, f"unknown weapon {st['weapon']!r}")
            wpn = WPN[ws]
            if not owned(wpn):
                fail(sw, f"weapon {st['weapon']!r} is not in weapons")
        while ms > MS_STEP_MAX:
            steps.append(dict(ms=MS_STEP_MAX, bits=bits, wpn=wpn))
            ms -= MS_STEP_MAX
            wpn = 0xFF
        steps.append(dict(ms=ms, bits=bits, wpn=wpn))
    if not steps:
        fail(where, "script is empty (add steps or settle_ms)")

    wait = sc.get("wait_key")
    if wait is None:
        wait = si == 0 and str(top.get("start", "wait_key")).lower() == "wait_key"

    return dict(
        name=name, key=key, level=level_num, gbc_level=gbc_level, room=room, room_name=rname,
        xh=xh, xl=xl, zh=zh, zl=zl, floor=floor, yaw=yaw_of_deg(face_deg),
        hp=hp, armour=armour, armk=1 if kind == "blue" else 0, keys=keys, have=have,
        bul=ammo["bullets"], shl=ammo["shells"], rkt=ammo["rockets"], pack=pack, cur=cur, god=god,
        wait=int(bool(wait)), enemies=kept, things=placed_th, hide=sorted(hide), steps=steps,
        types=types, gbc_warn=gbc_warn, gbc_steps=gbc_steps(steps),
    )


GBC_SLICE_MS = 100


def gbc_steps(steps: list[dict]) -> list[dict]:
    """GBC cannot strafe and turn in one frame (B + d-pad strafes): such a step alternates
    strafe and turn slices, the other holds (fwd, fire) kept in both."""
    out = []
    for p in steps:
        bits = p["bits"]
        if not (bits & 12 and bits & 48):
            out.append(p)
            continue
        ms, wpn, turn = p["ms"], p["wpn"], False
        while ms > 0:
            n = min(GBC_SLICE_MS, ms)
            out.append(dict(ms=n, bits=bits & ~(12 if turn else 48), wpn=wpn))
            ms -= n
            wpn = 0xFF
            turn = not turn
    return out


def gbc_pad(bits: int) -> int:
    pad = 0
    if bits & 1:
        pad |= JOY_UP
    if bits & 2:
        pad |= JOY_DOWN
    if bits & 12:                       # strafe wins over turn
        pad |= JOY_B
        if bits & 4:
            pad |= JOY_LEFT
        if bits & 8:
            pad |= JOY_RIGHT
    else:
        if bits & 16:
            pad |= JOY_LEFT
        if bits & 32:
            pad |= JOY_RIGHT
    if bits & 64:
        pad |= JOY_A
    return pad


def build_all(path: Path) -> dict:
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise SystemExit(f"{path}: {exc}")
    if isinstance(doc, list):
        doc = {"scenarios": doc}
    scs = doc.get("scenarios")
    if not isinstance(scs, list) or not scs:
        raise SystemExit(f"{path}: needs a non-empty scenarios list")
    if len(scs) > 254:
        raise SystemExit(f"{path}: {len(scs)} scenarios (max 254)")
    seed = int(doc.get("seed", 0xA5)) & 0xFF or 0xA5
    disk = disk_levels()
    out = [build_scenario(i, sc, doc, disk) for i, sc in enumerate(scs)]
    for what, n in (("enemy records", sum(len(s["enemies"]) for s in out)),
                    ("barrel / pickup records", sum(len(s["things"]) for s in out)),
                    ("hidden things", sum(len(s["hide"]) for s in out)),
                    ("script steps", sum(len(s["steps"]) for s in out)),
                    ("GBC script steps", sum(len(s["gbc_steps"]) for s in out))):
        if n > 255:
            raise SystemExit(f"{path}: {n} {what} in all (max 255)")
    return dict(seed=seed, scenarios=out)


# ---------------------------------------------------------------------------- emit

def tables(data: dict, gbc: bool = False) -> list[tuple[str, list[int], str]]:
    scs = data["scenarios"]
    t: list[tuple[str, list[int], str]] = []

    def col(name, key, comment=""):
        t.append((name, [s[key] for s in scs], comment))

    col("vs_level", "level", "E1Mn, 1..8 (A8 level_num)")
    col("vs_glevel", "gbc_level", "GBC LoadLevel index")
    col("vs_room", "room")
    col("vs_xh", "xh")
    col("vs_xl", "xl")
    col("vs_zh", "zh")
    col("vs_zl", "zl")
    col("vs_floor", "floor", "feet; eye = floor + EYE_HEIGHT")
    col("vs_yaw", "yaw")
    col("vs_hp", "hp")
    col("vs_arm", "armour")
    col("vs_armk", "armk", "1 blue, 0 green")
    col("vs_keys", "keys")
    col("vs_have", "have", "HAVE_* (1 << weapon id; fist has no bit)")
    col("vs_bul", "bul")
    col("vs_shl", "shl")
    col("vs_rkt", "rkt")
    col("vs_pack", "pack")
    col("vs_cur", "cur", "WPN_*")
    col("vs_god", "god")
    col("vs_wait", "wait", "1 = frozen until fire")

    def offs(name, key):
        o, acc = [], 0
        for s in scs:
            o.append(acc)
            acc += len(s[key])
        o.append(acc)
        t.append((name, o, f"first {key[:-1] if key.endswith('s') else key} record; VID_N + 1 entries"))

    offs("vs_en_o", "enemies")
    offs("vs_th_o", "things")
    offs("vs_hd_o", "hide")
    offs("vs_st_o", "gbc_steps" if gbc else "steps")

    en = [e for s in scs for e in s["enemies"]]
    t.append(("ve_slot", [e["slot"] for e in en], "level enemy slot"))
    t.append(("ve_x", [e["x"] for e in en], ""))
    t.append(("ve_y", [e["y"] for e in en], ""))
    t.append(("ve_z", [e["z"] for e in en], ""))
    t.append(("ve_rot", [e["rot"] for e in en], "heading 0..255 (0 = +Z, 64 = +X)"))
    t.append(("ve_dir", [e["dir"] for e in en], "octant"))
    t.append(("ve_wake", [e["wake"] for e in en], "1 = enter alert after the room streams"))
    t.append(("ve_atk_l", [e["atk"] & 0xFF for e in en], "ms before it may attack; $FFFF never"))
    t.append(("ve_atk_h", [e["atk"] >> 8 for e in en], ""))
    t.append(("ve_hold_l", [e["hold"] & 0xFF for e in en], "ms it stands still (no think, still hurt); $FFFF all scenario"))
    t.append(("ve_hold_h", [e["hold"] >> 8 for e in en], ""))
    th = [x for s in scs for x in s["things"]]
    t.append(("vt_slot", [x["slot"] for x in th], "thing slot in the scenario room"))
    t.append(("vt_type", [x["type"] for x in th], ""))
    t.append(("vt_x", [x["x"] for x in th], ""))
    t.append(("vt_y", [x["y"] for x in th], ""))
    t.append(("vt_z", [x["z"] for x in th], ""))
    t.append(("vh_slot", [h for s in scs for h in s["hide"]], "thing slots hidden (th_taken = 1)"))
    st = [p for s in scs for p in s["gbc_steps" if gbc else "steps"]]
    t.append(("vp_ms_l", [p["ms"] & 0xFF for p in st], "step length ms"))
    t.append(("vp_ms_h", [p["ms"] >> 8 for p in st], ""))
    t.append(("vp_bits", [p["bits"] for p in st], "1 fwd 2 back 4 strafe_l 8 strafe_r 16 turn_l 32 turn_r 64 fire"))
    t.append(("vp_pad", [gbc_pad(p["bits"]) for p in st], "GBC hJoy"))
    t.append(("vp_wpn", [p["wpn"] for p in st], "WPN_* at step start, $FF none"))
    return t


def rows(vals: list[int], per: int = 16) -> list[list[int]]:
    if not vals:
        return [[0]]                     # labels must exist; never read
    return [vals[i:i + per] for i in range(0, len(vals), per)]


def emit_acme(data: dict, src_name: str) -> str:
    scs = data["scenarios"]
    out = [f"; Generated by tools/video_gen.py from {src_name}. Do not edit.",
           f"VID_N\t\t= {len(scs)}", f"VID_SEED\t= ${data['seed']:02X}", ""]
    for i, s in enumerate(scs):
        out.append(f"; {i:3} {s['key']} {s['room_name']}: {s['name']}")
    out.append("")
    for name, vals, comment in tables(data):
        if comment:
            out.append(f"; {comment}")
        for i, r in enumerate(rows(vals)):
            lab = name if i == 0 else ""
            out.append(f"{lab}\t!byte " + ",".join(f"${v:02X}" for v in r))
    return "\n".join(out) + "\n"


def emit_rgbds(data: dict, src_name: str) -> str:
    scs = data["scenarios"]
    out = [f"; Generated by tools/video_gen.py from {src_name}. Do not edit.",
           f"DEF VID_N EQU {len(scs)}", f"DEF VID_SEED EQU ${data['seed']:02X}", ""]
    for i, s in enumerate(scs):
        out.append(f"; {i:3} {s['key']} {s['room_name']}: {s['name']}")
    out.append("")
    for name, vals, comment in tables(data, gbc=True):
        if comment:
            out.append(f"; {comment}")
        for i, r in enumerate(rows(vals)):
            if i == 0:
                out.append(f"{name}:")
            out.append("    db " + ", ".join(f"${v:02X}" for v in r))
    return "\n".join(out) + "\n"


def summary(data: dict) -> str:
    lines = []
    for i, s in enumerate(data["scenarios"]):
        ms = sum(p["ms"] for p in s["steps"])
        def en_text(e):
            atk = e["atk"]
            tail = " no-attack" if atk == ATK_NEVER else (f" attack@{atk}ms" if atk else "")
            if e["hold"]:
                tail += " held" if e["hold"] == ATK_NEVER else f" held {e['hold']}ms"
            return f"{ENEMY_LABEL[e['type']]}#{e['slot']}{' awake' if e['wake'] else ''}{tail}"

        ens = ", ".join(en_text(e) for e in s["enemies"]) or "no enemies"
        lines.append(f"{i + 1:3} {s['key']} {s['room_name']!r:20} {ms / 1000:5.1f}s  "
                     f"{WPN_LABEL[s['cur']]:15} {ens}"
                     f"{f', {len(s["things"])} thing(s)' if s['things'] else ''}"
                     f"{' [wait]' if s['wait'] else ''}  {s['name']}")
        for w in s["gbc_warn"]:
            lines.append(f"      warning: {w}")
    return "\n".join(lines)


def write_if_changed(path: Path, text: str) -> bool:
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_file() and path.read_text(encoding="utf-8") == text:
        return False
    path.write_text(text, encoding="utf-8")
    return True


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("scenarios", nargs="?", type=Path, default=DEFAULT_SCENARIOS)
    ap.add_argument("--a8", type=Path, help="write the ACME tables (A8 / BBC) here")
    ap.add_argument("--gbc", type=Path, help="write the RGBDS tables here")
    ap.add_argument("--summary", action="store_true", help="print one line per scenario")
    a = ap.parse_args()
    data = build_all(a.scenarios)
    if a.a8:
        write_if_changed(a.a8, emit_acme(data, a.scenarios.name))
    if a.gbc:
        write_if_changed(a.gbc, emit_rgbds(data, a.scenarios.name))
    if a.summary or not (a.a8 or a.gbc):
        print(summary(data))
    print(f"{len(data['scenarios'])} scenario(s) OK")


if __name__ == "__main__":
    main()
