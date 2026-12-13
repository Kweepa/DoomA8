#!/usr/bin/env python3
"""Game checks of the ZX disk build in the model (tools/zx_run.py), booted from zx/build/disk/doomzx.dsk.

  levels   every level change E1M1 -> E1M8 through the intermission (stats, map, entering), each level
           loaded from disk and drawn; shots in zx/build/disk/
  doors    every door of every level against the Python world spec, frame by frame (tools/door_check.py)
  save     quicksave / quickload (Caps Shift + S / L) on levels 1, 3 and 8: the state the slot holds, from
           another level, while dead, after a reboot, with no save and with the disk write-protected

Usage: zx_gamecheck.py levels|doors [levels, e.g. 1-3]|save    (needs tools/zx_dsk.py run first)
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402  (the pinned GBC tools)
import zx_run  # noqa: E402

OUT = os.path.join(os.path.dirname(HERE), "zx", "build", "disk")


def call(m, name, a=None):
    """From the top of the game loop: run one routine and come back there."""
    m.push(m.addr("Demo"))
    if a is not None:
        m.r[7] = a
    m.pc = m.addr(name)
    m.run_to("Demo", 200_000_000)


def load_level(m, lv):
    call(m, "LoadLevel", lv)
    for name in ("ClearScreens", "HudInit", "FaceInit"):
        call(m, name)
    call(m, "SetBank", m.peek("wLevelBank"))
    call(m, "InputReset")


def poke16(m, name, v):
    m.poke(name, v & 255)
    m.poke(name, v >> 8 & 255, 1)


def levels():
    m = zx_run.Machine.disk()
    m.start_game()
    m.frames(3)
    ok = True
    for lv in range(1, 8):
        m.run_to("Demo")
        m.push(m.addr("Demo"))
        m.r[7] = lv
        m.pc = m.addr("CpcNextLevel")
        m.run_to("ImRunB", 200_000_000)
        m.ticks(120)
        m.shot(os.path.join(OUT, "im%d_stats.png" % lv))
        m.press("fire")                 # the final numbers
        m.ticks(30)
        m.press("fire")                 # map
        m.ticks(40)
        m.shot(os.path.join(OUT, "im%d_map.png" % lv))
        m.press("fire")                 # entering
        m.ticks(40)
        m.shot(os.path.join(OUT, "im%d_enter.png" % lv))
        m.keys("fire")
        m.run_to("InputReset", 200_000_000)
        m.keys("-")
        m.frames(4, "up")
        m.shot(os.path.join(OUT, "lv%d.png" % (lv + 1)))
        held, level = m.peek("wLevelHeld"), m.peek("wLevel")
        good = held == lv + 2 and level == lv
        ok &= good
        print("E1M%d: bank %d held, wLevel %d, %d sectors read so far%s"
              % (lv + 1, held, level, m.fdc.reads, "" if good else "  WRONG"))
    print("levels:", "ok" if ok else "FAILED", "; lost interrupts", m.lost)


class DoorPort:
    """The model as tools/door_check.py wants it."""

    def __init__(self):
        import gbc_genmap as gmap
        self.fields = ["F_" + n.upper() for n, _ in gmap.parse_bind_table()]

    def boot(self):
        self.m = zx_run.Machine.disk()
        self.m.start_game()
        self.m.run_to("Demo")

    def load(self, level):                  # (a level whose bank is held is not read again)
        load_level(self.m, level)

    def call(self, name, a=None):
        call(self.m, name, a)

    def to(self, label):
        self.m.run_to(label, 200_000_000)

    def keys(self, name):
        self.m.keys(name or "-")

    def peek(self, name, n=1, off=0):
        return bytes(self.m.peek(name, off=off + i) for i in range(n))

    def word(self, name, off=0):
        return int.from_bytes(self.peek(name, 2, off), "little")

    def poke(self, name, v):
        self.m.poke(name, v)

    def pokew(self, name, v):
        poke16(self.m, name, v)

    def column(self, name, n):
        return self.peek("wMap", n, self.word("wFieldPtr", 2 * self.fields.index(name)) - self.m.addr("wMap"))


def doors(levels="1-8"):
    import door_check
    lo, _, hi = levels.partition("-")
    return door_check.run(DoorPort(), levels=range(int(lo), int(hi or lo) + 1))


# (variable, bytes): what the slot holds (cpc/game/qsave.asm QsInv / QsWld); enemies' state / frame / pain
# are reset by a load, so the test leaves them as the level made them
SAVED = [("wHP", 15), ("wHavePack", 5), ("wHaveKeys", 1), ("wCamX", 7), ("wRoom", 1), ("wThTaken", 393),
         ("wElevY", 32), ("wUhTag", 13)]


def state(m):
    return {name: m.peek(name, n) for name, n in SAVED}


def quick(m, key):
    """Hold Caps Shift + key until the save / load is done (InputReset), then let go."""
    m.frames(2, "-")                    # one action per press: the poll has to see the last one released
    m.keys("shift+" + key)
    m.run_to("InputReset", 200_000_000)
    m.keys("-")


def message(m):
    """The HUD's message row as text."""
    row = m.peek("wHudRows", 20)
    return "".join(chr(c + 32) for c in row).strip()


def save():
    bad = []

    def check(what, good):
        print("%-60s %s" % (what, "ok" if good else "WRONG"))
        if not good:
            bad.append(what)

    m = zx_run.Machine.disk()
    m.start_game()
    m.frames(3)
    quick(m, "l")
    check("load with an empty slot: says no quicksave", message(m) == "no quicksave")
    m.fdc.protect = True
    quick(m, "s")
    check("save on a protected disk: says save failed", message(m) == "save failed" and not m.fdc.writes)
    m.fdc.protect = False
    m.frames(2)
    for lv in (0, 2, 7):
        m.run_to("Demo")
        load_level(m, lv)
        m.frames(3)
        m.frames(3, "up")
        m.frames(2, "-")
        for name, v in (("wHP", 37), ("wArmor", 55), ("wAmmoBul", 99), ("wHaveKeys", 5)):
            m.poke(name, v)
        m.poke("wThTaken", 1, 2)
        w = m.fdc.writes
        quick(m, "s")
        want = state(m)
        check("E1M%d save: two sectors written, message" % (lv + 1),
              m.fdc.writes == w + 2 and message(m) == "quicksaved")
        m.frames(2)
        m.shot(os.path.join(OUT, "qs%d.png" % (lv + 1)))
        m.run_to("Demo")
        load_level(m, (lv + 1) % 8)         # somewhere else: the load reads the saved level back
        m.frames(3, "up")
        m.keys("-")
        quick(m, "l")
        got = state(m)
        diff = [n for n in want if want[n] != got[n]]
        check("E1M%d load from another level: state back %s" % (lv + 1, diff or ""),
              not diff and m.peek("wLevel") == lv and message(m) == "quickloaded")
        m.frames(4)
        m.shot(os.path.join(OUT, "ql%d.png" % (lv + 1)))
        check("E1M%d plays on after the load" % (lv + 1), m.peek("wHP") > 0)

    w = m.fdc.writes
    m.poke("wHP", 0)
    m.frames(2)
    m.keys("shift+s")
    m.frames(3)
    m.keys("-")
    m.frames(1)
    check("no save while dead", m.fdc.writes == w)
    quick(m, "l")
    check("load while dead", state(m) == want)

    sectors = m.fdc.sectors
    m = zx_run.Machine.disk()
    m.fdc.sectors = sectors                 # the same disk, rebooted
    m.start_game()
    m.frames(3)
    quick(m, "l")
    check("load after a reboot", state(m) == want and m.peek("wLevel") == 7)
    print("save:", "ok" if not bad else "FAILED", "; lost interrupts", m.lost)


def main(argv):
    what = argv[0] if argv else "levels"
    if what == "levels":
        levels()
    elif what == "save":
        save()
    elif what == "doors":
        sys.exit(1 if doors(*argv[1:2]) else 0)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
