#!/usr/bin/env python3
"""The CoCo 3 game logic against the CPC build, side by side (both in their models).

Both machines get the same level, the same state and the same input. After each stage of a game frame
(CrackTick .. HudUpdate) every game variable is compared by name; a difference is
reported and the CPC's state copied over, so one fault does not hide the next. Every few frames both also draw, and the
views are compared pen for pen: this is the build with the CPC's 112 x 160 view (cc3_game.build112). The player is moved to a
random place now and then, so that all rooms, enemies, things and doors of the level are met.

Usage: cc3_diff.py [levels, e.g. 1-8] [frames a level] [seed] [-v]   (build first with cc3_game.py)
The CPC build is a fixed commit (CC3_CPC_REF), built once into cc3/build/cpc-<commit>.
"""
import collections
import io
import os
import random
import re
import shutil
import subprocess
import sys
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401
import cpc_run  # noqa: E402
import cc3_run  # noqa: E402

CPC_REF = os.environ.get("CC3_CPC_REF", "41c8fcb")      # the CPC commit compared with (v1.01.0)
CPC_DIR = os.path.join(ROOT, "cc3", "build", "cpc-" + CPC_REF)
DSK = os.path.join(CPC_DIR, "cpc", "build", "game", "doomcpc.dsk")
STAGES = ("CrackTick", "UpdateMove", "LevelUpdate", "WpnUpdate", "PickupScan", "CombatUpdate", "HudUpdate")
PAIRS = {"wCrackX", "wCrackXL"}                 # indexed by axis
WORDS = {"wElevAcc", "wSplatOrg", "wFxOrg"}

STATE = """
wCamX wCamY wCamZ wYaw wRoom hRnd wMoveDt wDtMs wRawDt wFloorY wFloorYL wFloorSlope wFalling wFallVL wFallVH wFallAcc
wFallY0 wHaveKeys wDoorBlk wCrackMs wCrackFlags wCrackX wCrackXL wCrackY wCrackFace wCrackRoom wItemSpin wThTaken wEnN
wEnX wEnY wEnZ wEnType wEnRoom wEnRot wEnState wEnFrame wEnHp wEnXL wEnZL wEnTimer wEnTimerH wEnStep wEnStepH wEnPainI
wEnDir wEnAtk wKbDp wKbAny wKbAcc wAnimAcc wDoomAnimPh wGunshotWake wEmuzMs wHP wArmor wKills wStItems wStMs wStSec
wStSecrets wHaveWpn wWpnCur wAmmoNone wAmmoBul wAmmoShl wAmmoRkt wWpnTimer wWpnAnim wWpnAnimLen wFlashTimer wFlashSel
wWpnSelPrev wBobPhase wFireEvent wHurtMs wStatusMs wDeadMs wHavePack wArmorKind wPuKind wPuMs wPickupMs wTrigInside
wTrigSeen wKeyUseWas wTrigHurtMs wUhTag wUhLo wUhHi wUhHide wElevY wElevTgt wElevAcc wOnElev wPrevElev wBlast
wBlastRoom wFxMs wBarrelCh wBarrelPend wPrOn wPrFl wPrOwn wPrXL wPrX wPrYL wPrY wPrZL wPrZ wPrVXL wPrVXH wPrVYL
wPrVYH wPrVZL wPrVZH wPrLifeL wPrLifeH wPrAcc wFxNew wFxOrg wBlastFr wSplatMs wSplatFresh wSplatOrg wSplatJx wSplatJy
wSplatCol wTurnFrac wDifficulty wMapHdr wRoomCache wHudRows wBobX wBobY wKick wSawFlip
""".split()
# meaningful only while something else is on
WHEN = {"wSplatOrg": "wSplatMs", "wSplatJx": "wSplatMs", "wSplatJy": "wSplatMs", "wSplatCol": "wSplatMs",
        "wSplatFresh": "wSplatMs", "wFxOrg": "wFxMs", "wFxNew": "wFxMs", "wBlast": "wFxMs", "wBlastFr": "wFxMs", "wBlastRoom": "wFxMs"}


def load_vars():
    """name -> (size, is a big-endian word array) from cc3/game/vars.asm."""
    out = {}
    t = open(os.path.join(ROOT, "cc3", "game", "vars.asm")).read()
    for m in re.finditer(r"^(\w+)\s+rmb\s+(\d+)", t, re.M):
        n, size = m.group(1), int(m.group(2))
        out[n] = (size, (size == 2 and n not in PAIRS) or n in WORDS)
    out["wRoomCache"] = (0, False)
    return out


def build_cpc():
    """CPC_REF built in cc3/build, so that work in progress on cpc/ cannot break the comparison."""
    if os.path.exists(DSK):
        return
    shutil.rmtree(CPC_DIR, ignore_errors=True)
    os.makedirs(CPC_DIR)
    data = subprocess.run(["git", "archive", CPC_REF], cwd=ROOT, check=True,
                          capture_output=True).stdout
    with tarfile.open(fileobj=io.BytesIO(data)) as t:
        t.extractall(CPC_DIR, filter="data")
    shutil.copytree(cpc_ref.BASE, os.path.join(CPC_DIR, "cpc", "build", "ref"))
    shutil.copytree(os.path.join(cpc_ref.BASE, "ref"), os.path.join(CPC_DIR, "ref"))
    for t in ("cpc_game", "cpc_dsk"):
        r = subprocess.run([sys.executable, os.path.join(CPC_DIR, "tools", t + ".py")], capture_output=True, text=True)
        if r.returncode:
            sys.exit("cc3_diff: building the CPC reference\n" + r.stdout[-2000:] + r.stderr[-4000:])


class Cpc:
    """The CPC side: booted from its disk, then routines called one at a time with interrupts off."""

    def __init__(self):
        build_cpc()
        m = self.m = cpc_run.Machine.disk(DSK)
        m.start_game()
        m.run_to("Demo")
        self.top = m.sym["Demo"][1]
        self.sounds = []
        self.trace = collections.deque(maxlen=100000)
        self.out = None
        self.ps = m.sym["PlaySound"][1]
        self.nl = m.sym["CpcNextLevel"][1]
        self.cs = m.sym["ClearScreens"][1]
        self.fix_melee()

    def fix_melee(self):
        """MeleeShot loads 1 over the rolled damage (`ld a, 1` before saving A); take that out, so the
        roll is compared. The bite flag then holds the roll: only zero / not zero counts."""
        mem = self.m.phys
        a = b"\x3C\x3E\x01\x32"
        hits = [i for i in range(len(mem) - 4) if mem[i:i + 4] == a]
        if not hits:                    # fixed in the CPC since 12 December 2026
            return self.fix_unhide()
        assert len(hits) == 1, hits
        mem[hits[0] + 1:hits[0] + 3] = b"\0\0"
        if hits[0] >> 14 == self.m.page:
            self.m.m[0x4000 + (hits[0] & 0x3FFF) + 1:0x4000 + (hits[0] & 0x3FFF) + 3] = b"\0\0"
        self.fix_unhide()

    def fix_unhide(self):
        """DoorUnhideTick: `add hl, bc` between the two halves of the subtraction loses the borrow, so a
        door shown by a trigger never hides again (the A8's does, after DOOR_UNHIDE_MS)."""
        m = self.m
        hi = m.sym["wUhHi"][1]
        a = bytes((0x21, hi & 255, hi >> 8, 0x09, 0x7E, 0xDE, 0x00))
        assert m.sym["wUhLo"][1] + 4 == hi
        for mem in (m.phys, m.m):
            i = mem.find(a)
            if i >= 0:
                mem[i:i + 4] = b"\x23" * 4

    def call(self, name, a=None, ints=False, limit=40_000_000):
        m = self.m
        bank, addr = m.sym[name]
        m.push(self.top)
        if a is not None:
            m.r[7] = a
        m.pc = addr
        sp = m.sp
        keep = m.next_int
        if not ints:
            m.next_int = 1 << 60
            m.pending = False
        t = m.us
        while m.pc != self.top or m.sp != (sp + 2) & 0xFFFF:
            if m.pc == self.ps:
                self.sounds.append(m.r[7])
            elif m.pc == self.nl and not ints:
                self.out = m.r[7]
                m.pc = m.pop()
                continue
            elif m.pc == self.cs and not ints:      # (waits for a flip)
                m.pc = m.pop()
                continue
            m.step()
            if m.us - t > limit:
                raise RuntimeError("CPC %s stuck at %04X" % (name, m.pc))
        if not ints:
            m.next_int = m.us + 100
        return m.us - t

    def level(self, lv):
        self.call("LoadLevel", lv, ints=True)
        for n in ("ClearScreens", "HudInit", "FaceInit", "WpnInit"):
            if n in self.m.sym:
                self.call(n, ints=True)
        self.call("SetBank", self.m.peek("wLevelBank"), ints=True)

    def get(self, name, n):
        v = self.m.peek(name, n)
        return bytes([v]) if n == 1 else bytes(v)

    def put(self, name, data):
        for i, v in enumerate(data):
            self.m.poke(name, v, i)

    def draw(self):
        self.call("SetBank", self.m.peek("wLevelBank"))
        t = 0
        for n in ("ProjectScene", "ClearView", "DrawScene", "DrawWorldObjects", "WpnDraw"):
            t += self.call(n)
        self.call("SetBank", self.m.peek("wLevelBank"))
        return t

    def view(self):
        import cpc_gamedata as gd
        m = self.m
        base = m.peek("wDrawHi") << 8
        buf = m.m if base >= 0x8000 or m.page == 1 else m.phys
        out = []
        for y in range(160):
            o = base + (y >> 3) * 80 + (y & 7) * 0x800 + 12
            out.append([sum((b >> (bit - s) & 1) << i for i, bit in enumerate(gd.PEN_BITS))
                        for b in buf[o:o + 56] for s in (0, 1)])
        return out


class Cc3:
    def __init__(self, build, lv):
        self.m = cc3_run.direct(lv, build)
        self.m.gime[0] = 0x4C                   # no interrupts
        # The two view fixes the CPC does not have, off: the object cull's margin (lsra -> clra: the bare radius)
        # and vertical edges inside the near plane (bmi -> brn).
        for label, was, now in (("DrawEntity.cone", 0x44, 0x4F), ("DrawEdges.behind", 0x2B, 0x21)):
            at = self.m.sym[label]
            assert self.m.peek(at) == was, label
            self.m.poke(at, now)
        self.sounds = []
        self.trace = collections.deque(maxlen=100000)
        self.out = None

    def call(self, name, a=None, **regs):
        m = self.m
        ps, nl, cs = m.sym["PlaySound"], m.sym["NextLevel"], m.sym["ClearScreens"]
        if a is not None:
            m.a = a
        c = m.cyc
        s = m.s
        self.trace.clear()
        m.push16(cc3_run.DONE)
        m.pc = m.sym[name]
        while m.pc != cc3_run.DONE:
            if m.pc == ps:
                self.sounds.append(m.a)
            elif m.pc == nl:
                self.out = m.a
                m.pc = m.rd16(m.s)
                m.s += 2
                continue
            elif m.pc == cs:
                m.pc = m.rd16(m.s)
                m.s += 2
                continue
            self.trace.append(m.pc)
            m.step()
            if m.cyc - c > 8_000_000:
                raise RuntimeError("cc3 %s stuck at %04X" % (name, m.pc))
        assert m.s == s, "%s: stack" % name
        return m.cyc - c


    def draw(self):
        m = self.m
        m.poke("wDrawBlk", 0x30)
        return sum(self.call(n) for n in ("ProjectScene", "ClearView", "DrawScene", "DrawWorldObjects", "WpnDraw"))

    def view(self):
        return [row[24:136] for row in self.m.screen(0x30)[:160]]


def swap(b):
    return bytes(b[i ^ 1] for i in range(len(b)))


class Pair:
    def __init__(self, cpc, build, lv, verbose=False):
        self.c, self.k = cpc, Cc3(build, lv)
        self.vars = load_vars()
        s = self.k.m.sym
        self.vars["wRoomCache"] = (s["wRoomCacheEnd"] - s["wRoomCache"], False)
        self.state = [n for n in STATE if n in cpc.m.sym and n in s]
        self.diffs = collections.Counter()
        self.first = {}
        self.verbose = verbose
        self.lv = lv
        self.where = ""

    def cc3(self, n):
        size, word = self.vars[n]
        b = self.k.m.peek(n, size)
        return swap(b) if word else b

    def put3(self, n, data):
        size, word = self.vars[n]
        self.k.m.poke(n, *(swap(data) if word else data))

    def sync(self, names=None):
        for n in names or self.state:
            self.put3(n, self.c.get(n, self.vars[n][0]))
        size = self.k.m.sym["wMapEnd"] - self.k.m.sym["wMap"]
        self.k.m.poke("wMap", *self.c.get("wMap", size))

    def both(self, name, value):
        size, word = self.vars[name]
        data = value.to_bytes(size, "little")
        self.c.put(name, data)
        self.put3(name, data)

    def get(self, name):
        return int.from_bytes(self.c.get(name, self.vars[name][0]), "little")

    def compare(self, stage):
        bad = []
        for n in self.state:
            a, b = self.c.get(n, self.vars[n][0]), self.cc3(n)
            if a != b:
                w = WHEN.get(n)
                if w and not self.get(w):
                    continue
                bad.append(n)
                key = (stage, n)
                self.diffs[key] += 1
                if key not in self.first:
                    i = next(i for i in range(len(a)) if a[i] != b[i])
                    self.first[key] = "E1M%d %s [%d]: CPC %s, cc3 %s" % (
                        self.lv, self.where, i, a[i:i + 8].hex(), b[i:i + 8].hex())
                    if self.verbose:
                        print(stage, n, self.first[key])
        if self.c.sounds != self.k.sounds:
            self.diffs[stage, "sounds"] += 1
            self.first.setdefault((stage, "sounds"), "E1M%d %s: CPC %s, cc3 %s" % (
                self.lv, self.where, self.c.sounds, self.k.sounds))
        if self.c.out != self.k.out:
            self.diffs[stage, "next level"] += 1
            self.first.setdefault((stage, "next level"), "%s %s" % (self.c.out, self.k.out))
        size = self.k.m.sym["wMapEnd"] - self.k.m.sym["wMap"]
        if self.c.get("wMap", self.maplen) != self.k.m.peek("wMap", self.maplen):
            self.diffs[stage, "wMap"] += 1
            a, b = self.c.get("wMap", self.maplen), self.k.m.peek("wMap", self.maplen)
            i = next(i for i in range(len(a)) if a[i] != b[i])
            self.first.setdefault((stage, "wMap"), "E1M%d %s +%d: %02X %02X" % (self.lv, self.where, i, a[i], b[i]))
            bad.append("wMap")
        self.c.sounds, self.k.sounds = [], []
        if bad:
            self.sync()
        return bad

    def stage(self, name, a=None):
        if self.c.out is not None:
            return
        self.us = self.c.call(name, a)
        try:
            self.cyc = self.k.call(name, a)
        except (RuntimeError, AssertionError):
            names = sorted((v, n) for n, v in self.k.m.sym.items() if v >= 0x6000)
            print(self.where, name)
            last = None
            for a in self.k.trace:
                here = [n for v, n in names if v <= a and "." not in n][-1]
                if here != last and "Proj" not in here:
                    print("%04X %s" % (a, here), end=", ")
                last = here
            raise
        self.compare(name)

    def draw(self):
        if self.c.out is not None:
            return
        us, cyc = self.c.draw(), self.k.draw()
        self.compare("draw")
        a, b = self.c.view(), self.k.view()
        bad = [(x, y) for y in range(160) for x in range(112) if a[y][x] != b[y][x]]
        if bad and not self.get("wEmuzMs"):         # (the CPC build never stamps the enemy muzzle flash)
            self.diffs["draw", "view"] += 1
            if ("draw", "view") not in self.first:
                x, y = bad[0]
                self.first["draw", "view"] = "E1M%d %s: %d pixels, x %d-%d y %d-%d, first %d,%d pens %d %d" % (
                    self.lv, self.where, len(bad), min(b[0] for b in bad), max(b[0] for b in bad), bad[0][1],
                    bad[-1][1], x, y, a[y][x], b[y][x])
                self.save(a, b)
        return us, cyc

    def save(self, a, b):
        from PIL import Image
        pal = [(230, 230, 230), (0, 0, 0), (255, 0, 0), (200, 0, 90)] + [(16 * i, 255 - 16 * i, 90) for i in range(4, 16)]
        im = Image.new("RGB", (112 * 3, 160))
        for y in range(160):
            for x in range(112):
                im.putpixel((x, y), pal[a[y][x]])
                im.putpixel((x + 112, y), pal[b[y][x]])
                im.putpixel((x + 224, y), (0, 0, 0) if a[y][x] == b[y][x] else (255, 255, 0))
        im.resize((112 * 3 * 4, 160 * 2), 0).save(os.path.join(ROOT, "cc3", "build", "diff%d.png" % self.lv))

    def start(self):
        """Level loaded on both sides by their own code; the state must agree, then is made equal."""
        k = self.k
        ram_end = k.m.sym["__ramend"]
        k.m.poke(0, *bytes(0x100))
        k.m.poke("wVerts", *bytes(ram_end - k.m.sym["wVerts"]))
        k.m.poke("wBank", 0x3A)
        self.put3("wDifficulty", self.c.get("wDifficulty", 1))
        self.sync()                             # what the last level left over
        self.c.level(self.lv - 1)
        self.put3("hRnd", self.c.get("hRnd", 1))
        k.m.poke("wHeld", self.lv - 1)          # the level is in its blocks: no disk
        k.call("LoadLevel", self.lv - 1)
        k.m.poke("wDrawBlk", 0x30)
        for n in ("WpnInit", "HudInit"):
            k.call(n)
        self.maplen = k.m.rd16(k.m.sym["L_LEN"])
        self.c.sounds, k.sounds = [], []
        self.where = "start"
        self.compare("LoadLevel")
        self.sync()
        self.both("wHaveKeys", 0)


def payload(p):
    """The level's spec object (gbc_world.Level) from the CPC's own map payload."""
    import gbc_world as gw
    gm = gw.gmap.gm
    names = [n for n in gm.LEVEL_NAMES
             if any(o.get("kind") == "spawn" for o in (gm.load_level(n).get("objects") or []))]
    return gw.Level(gm.cook_one(gm.load_level(names[p.lv - 1]), names[p.lv - 1]))


def places(L):
    """Places worth standing at: (room, x, z, feet y)."""
    out = []
    for r in range(L.nrooms):
        lo = L.f("room_door_o", r)
        for d in range(lo, lo + L.f("room_ndoor", r)):
            dx, dy, dz = L.f("door_x", d), L.f("door_y", d), L.f("door_z", d)
            sx, sz = L.f("door_sx", d), L.f("door_sz", d)
            x, z = [(dx + sx // 2, dz + sz + 1), (dx + sx // 2, dz - 2),
                    (dx + sx + 1, dz + sz // 2), (dx - 2, dz + sz // 2)][L.f("door_face", d) & 3]
            out.append((r, x, z, dy))
    for i in range(L.p[7]):
        out += [(L.f("en_room", i), L.f("en_x", i) + dx, L.f("en_z", i) + dz, L.f("en_y", i))
                for dx, dz in ((5, 0), (0, -6), (-9, 3), (2, 2))]
    for i in range(L.p[9]):
        out += [(L.f("th_room", i), L.f("th_x", i) + dx, L.f("th_z", i) + dz, L.f("th_y", i))
                for dx, dz in ((0, 0), (-4, 3))]
    return [(r, x & 255, z & 255, y) for r, x, z, y in out if r < L.nrooms]


def run(cpc, build, lv, frames, seed, verbose=False):
    R = random.Random(seed * 100 + lv)
    p = Pair(cpc, build, lv, verbose)
    p.start()
    L = payload(p)
    spots = places(L)
    stats = collections.Counter()
    cost = collections.defaultdict(list)
    joy = 0
    for f in range(frames):
        if f % 40 == 0 or cpc.out is not None or (p.get("wHP") == 0 and R.random() < .05):
            if cpc.out is not None or R.random() < .04:
                cpc.out = p.k.out = None
                p.both("wNextLevelReq", 0)
            r, x, z, y = R.choice(spots)
            p.where = "f%d room %d" % (f, r)
            for n, v in (("wCamX", x << 8 | R.randrange(256)), ("wCamZ", z << 8 | R.randrange(256)),
                         ("wCamY", (y + 3 & 255) << 8), ("wYaw", R.randrange(256)), ("wFloorY", y), ("wFloorYL", 0),
                         ("wFloorSlope", 0), ("wFalling", 0), ("wFallVL", 0), ("wFallVH", 0), ("wFallAcc", 0),
                         ("wOnElev", 255), ("wHP", R.choice((100, 100, 30, 5))), ("wArmor", R.choice((0, 50, 100))),
                         ("wHaveKeys", R.choice((0, 7, 7))), ("wHaveWpn", 63), ("wWpnCur", R.randrange(6)),
                         ("wAmmoBul", 50), ("wAmmoShl", 50), ("wAmmoRkt", 50), ("wDeadMs", 0),
                         ("wDifficulty", R.randrange(3))):
                p.both(n, v)
            p.stage("EnterRoom", r)
            if R.random() < .6:                 # face an enemy of the room
                es = [i for i in range(p.get("wEnN")) if cpc.get("wEnRoom", 24)[i] == r]
                if es:
                    import math
                    i = R.choice(es)
                    dx = cpc.get("wEnX", 24)[i] - x
                    dz = cpc.get("wEnZ", 24)[i] - z
                    p.both("wYaw", int(math.atan2(dx, dz) * 128 / math.pi) & 255)
        dt = R.choice((2, 4, 5, 6, 7, 9, 13))
        if R.random() < .2:
            joy = R.choice((4, 4, 4, 8, 5, 6, 1, 2, 0, 0x24, 0x22)) | R.choice((0, 0x10, 0x10))
            if R.random() < .1:
                joy |= 0x40
        hold = [0] * 6
        for bit, i in ((4, 0), (8, 1)):
            hold[i] = 4 * dt if joy & bit else 0
        for bit, i in ((1, 2), (2, 3)):
            hold[i + (2 if joy & 0x20 else 0)] = 4 * dt if joy & bit else 0
        fr = R.randrange(256)
        for side in (cpc.put, lambda n, d: p.k.m.poke(n, *d)):
            side("hLastFrame", [fr])
            side("hFrame", [fr + dt & 255])
            side("wPadLive", [joy])
            side("wPadLatch", [0])
            side("wAccF", hold)
        for s in STAGES:
            p.stage(s)
            cost[s].append((p.us, p.cyc))
        if f % 5 == 0:
            d = p.draw()
            if d:
                cost["draw"].append(d)
        for i, s in enumerate(cpc.get("wEnState", 24)[:p.get("wEnN")]):
            stats["en state %d" % s] += 1
        stats["shots"] += any(cpc.get("wPrOn", 4))
        stats["dead"] += p.get("wHP") == 0
    return p, stats, cost


def main(argv):
    import cc3_game
    verbose = "-v" in argv
    argv = [a for a in argv if a != "-v"]
    lo, _, hi = (argv[0] if argv else "1-8").partition("-")
    frames = int(argv[1]) if len(argv) > 1 else 400
    seed = int(argv[2]) if len(argv) > 2 else 1
    build = cc3_game.build112()
    cpc = Cpc()
    total = 0
    for lv in range(int(lo), int(hi or lo) + 1):
        p, stats, cost = run(cpc, build, lv, frames, seed, verbose)
        n = sum(p.diffs.values())
        total += n
        print("E1M%d: %d frames, %d differences; %s" % (
            lv, frames, n, ", ".join("%s %d" % kv for kv in sorted(stats.items()))))
        for k, v in sorted(p.first.items()):
            print("   %-12s %-12s x%d  first: %s" % (k[0], k[1], p.diffs[k], v))
        a = [sum(c[s][i][0] for s in STAGES) / 1000 for c in (cost,) for i in range(len(cost["UpdateMove"]))]
        b = [sum(c[s][i][1] for s in STAGES) / 1790 for c in (cost,) for i in range(len(cost["UpdateMove"]))]
        print("   logic ms a frame: CPC %.1f mean %.1f worst, cc3 %.1f mean %.1f worst" % (
            sum(a) / len(a), max(a), sum(b) / len(b), max(b)))
        a, b = [c[0] / 1000 for c in cost["draw"]], [c[1] / 1790 for c in cost["draw"]]
        print("   draw ms: CPC %.1f mean %.1f worst, cc3 %.1f mean %.1f worst" % (
            sum(a) / len(a), max(a), sum(b) / len(b), max(b)))
    print("total: %d differences" % total)
    return total != 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
