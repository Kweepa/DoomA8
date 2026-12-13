#!/usr/bin/env python3
"""Checks of the whole CoCo 3 game in the model (tools/cc3_run.py), booted from the disk image.

  menu     every menu, every text page, the options, and starting a game at each skill
  levels   every level change E1M1 -> E1M8 through the intermission, each level loaded from disk and drawn;
           finishing E1M8 -> ending pages -> menu; shots in cc3/build/check/
  doors    every door of every level against the Python world spec (as tools/zx_gamecheck.py)
  border   the border is red while hurt, green in the radsuit, else black
  death    the player dies: the level restarts with a fresh player
  keys     every key and the joystick, alone and with a fire button held
  sound    each effect's tones on the DAC against its table; volume 0 is silent
  music    the player's columns against the generator's, twice round the loop; the sample rate
  quick    quicksave and quickload with the keys: the whole state on every level, after a reboot, while dead; no
           save, a write-protected disk, write errors, a save from another map
  disk     read errors are retried; a level comes out of the loader byte for byte

Usage: cc3_gamecheck.py [names ...]      (default all; build first with cc3_game.py)
"""
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401  (the pinned GBC tools)
import cc3_dsk  # noqa: E402
import cc3_game  # noqa: E402
import cc3_run  # noqa: E402

OUT = os.path.join(os.path.dirname(HERE), "cc3", "build", "check")
IMG = None


def boot():
    global IMG
    if IMG is None:
        IMG = cc3_dsk.make(gen=False, quiet=True)
    return cc3_run.Machine.disk(*IMG)


def to(m, label, limit=6 * 10 ** 7):
    """Run to a label (always at least one instruction)."""
    a = m.sym[label]
    m.step()
    m.run_until(lambda: m.pc == a, limit)


def call(m, name, a=None):
    """From the top of the game loop: one routine, then back there."""
    m.push16(m.sym["Demo"])
    if a is not None:
        m.a = a
    m.pc = m.sym[name]
    to(m, "Demo")


def tap(m, key, n=6, gap=6):
    m.frames(n, key)
    m.frames(gap)


def menu_ready(m):
    to(m, "MenuFrame")
    m.frames(3)


def start(m, skill=1):
    """Boot or menu -> the top of the game loop on E1M1."""
    menu_ready(m)
    for key in ("space", "space"):
        tap(m, key, gap=20)
    for _ in range(abs(skill - 1)):
        tap(m, "up" if skill < 1 else "down")
    m.press("space")
    to(m, "Demo")
    m.press("")
    return m


def shot(m, name):
    os.makedirs(OUT, exist_ok=True)
    m.shot(os.path.join(OUT, name + ".png"))


def surround(m):
    """Both buffers: the ends of the message row in pen 9 or, once a message was drawn, 4. -> 0 if so."""
    for b in (0x30, 0x32):
        s = m.screen(b)
        if any(s[y][x] not in (4, 9) for y in range(160, 168) for x in (0, 159)):
            print("  screen %02X: wrong surround" % b)
            return 1
    return 0


def border():
    m = start(boot())
    bad = 0
    for hurt, suit, want in ((0, 0, "A8_BLACK"), (9999, 0, "COL_HURT_A8"), (0, 1, "COL_SUIT_A8"),
                             (9999, 1, "COL_HURT_A8"), (0, 0, "A8_BLACK")):
        m.pokew("wHurtMs", hurt)
        m.poke("wPuKind", suit)
        m.pokew("wPuMs", 9999 * suit)
        to(m, "Demo"), to(m, "Demo"), to(m, "Demo")
        want = m.peek(m.sym["InkTabR"] + (m.sym[want] >> 1)) & 63
        if m.gime[10] & 63 != want:
            bad += 1
            print("  hurt %d, suit %d: border %d, expected %d" % (hurt, suit, m.gime[10], want))
    print("border: %s" % ("ok" if not bad else "%d WRONG" % bad))
    return bad


def menu_steady(m):
    """Round the Options page: no letter may change shape, even for a moment."""
    left = 2 * m.peek("wMenuTextCol")

    def shape():
        scr = m.ram[0] + m.ram[1]
        return [bytes(v & 0x55 | v >> 1 & 0x55 for v in scr[80 * y + left:80 * y + 80]) for y in range(112, 168)]
    want, wrong, chars = shape(), [0], [0]

    def look(m):
        chars[0] += 1
        wrong[0] += shape() != want
    for v in (0, 1):                                   # RGB / Off, then Composite / On
        m.poke("wMonitor", v)
        m.poke("wJoyOn", v)
        for _ in range(4):
            tap(m, "down")
        want = shape()
        m.hooks[m.sym["MnChar"]] = look
        for k in ("down",) * 4 + ("up",) * 4:
            tap(m, k)
        del m.hooks[m.sym["MnChar"]]
        wrong[0] += shape() != want
    m.poke("wMonitor", 0)
    m.poke("wJoyOn", 0)
    for _ in range(4):
        tap(m, "down")
    if wrong[0] or not chars[0]:
        print("  options: text disturbed at %d of %d letters drawn" % (wrong[0], chars[0]))
    return wrong[0] != 0 or not chars[0]


def menu_joystick(m):
    """The music must be heard, and the logo / text split stay put, with the joystick being read."""
    got = []
    write = m.io_write
    for on in (0, 1):
        m.poke("wJoyOn", on)
        m.frames(4)
        lines = []

        def spy(a, v):
            if a == 0xFF99 and v == m.sym["VRES_TEXT"]:
                lines.append(m.line)
            write(a, v)
        m.io_write = spy
        m.dac, m.log_dac, m.clicks = [], True, 0
        seen = []
        for y in (32, 63, 32, 0, 32):                   # down, up: the cursor ends where it was
            m.joy = [32, y]
            m.frames(12)
            seen.append(m.peek("wPadLive"))
        m.log_dac = False
        m.io_write = write
        gaps = [b[0] - a[0] for a, b in zip(m.dac, m.dac[1:])]
        got.append((len(m.dac), max(gaps, default=0), len({v for _, v in m.dac}), sorted(set(lines))))
    m.poke("wJoyOn", 0)
    m.frames(4)
    print("  samples heard in 60 frames, longest gap, levels, split lines: joystick off %s, on %s" % tuple(got))
    if m.clicks or seen != [0, 8, 0, 4, 0]:
        print("  joystick: %d clicks, pad %s" % (m.clicks, seen))
        return 1
    split = got[0][3] + got[1][3]                       # between the logo's last line and the top skull's first
    return got[1][0] < got[0][0] * .99 or got[1][2] < 4 or min(split) < 84 or max(split) > 90


def menu():
    m = boot()
    menu_ready(m)
    shot(m, "menu")
    bad = 0

    def at(menu, item=None):
        nonlocal bad
        got = m.peek("wMenuId"), m.peek("wMenuItem")
        if got[0] != menu or item is not None and got[1] != item:
            bad += 1
            print("menu: at %s, expected %s" % (got, (menu, item)))
    for n, name in ((2, "controls"), (3, "readthis"), (4, "credits")):
        while m.peek("wMenuItem") != n:
            tap(m, "down")
        m.press("space")
        to(m, "MenuPages")
        m.frames(45)                                    # (a key while the page is drawn does not count)
        pages = m.peek("wMenuPages")
        for p in range(pages):
            bad += m.peek("wMenuPage") != p
            shot(m, "page_%s%d" % (name, p))
            tap(m, "space" if p % 2 else "enter", gap=45)
        at(0, n)
    tap(m, "up"), tap(m, "up"), tap(m, "up"), tap(m, "up")
    at(0, 0)
    tap(m, "up")
    at(0, 5)
    tap(m, "down"), tap(m, "down")
    tap(m, "enter", gap=25)
    at(3, 0)
    for k, v in (("left", 14), ("right", 15), ("right", 0), ("left", 15), ("space", 0), ("enter", 1), ("left", 0),
                 ("left", 15)):
        tap(m, k)
        bad += m.peek("wEffectsVol") != v
    bad += menu_steady(m) + menu_joystick(m)
    tap(m, "down"), tap(m, "right")
    bad += m.peek("wMonitor") != 1
    m.composite = True
    shot(m, "menu_composite")
    m.composite = False
    tap(m, "space")
    bad += m.peek("wMonitor") != 0
    tap(m, "down"), tap(m, "space")
    bad += m.peek("wJoyOn") != 1
    shot(m, "options")
    tap(m, "left")
    bad += m.peek("wJoyOn") != 0
    tap(m, "down"), tap(m, "space", gap=25)
    at(0, 1)
    tap(m, "up"), tap(m, "space", gap=25)
    at(1, 0)
    tap(m, "down"), tap(m, "space", gap=25)            # episode 2: the order pages
    shot(m, "page_order")
    tap(m, "break", gap=25)
    at(1, 1)
    tap(m, "break", gap=25)
    at(0, 0)
    for skill in range(3):
        m = start(boot(), skill)
        bad += m.peek("wDifficulty") != skill or m.peek("wLevel") != 0 or surround(m)
    m = boot()                                         # Quit: the ROM's reset, with the ROMs in
    menu_ready(m)
    tap(m, "up")
    m.press("space")
    m.run_until(lambda: m.pc == 0x8C1B, 10 ** 7)
    bad += m.gime[0] != 0 or m.ram[8][0x71] != 0
    print("menu: %s" % ("ok" if not bad else "%d WRONG" % bad))
    return bad


def levels():
    m = start(boot())
    bad = 0
    segs = cc3_game.build(gen=False, quiet=True)[0]
    for lv in range(1, 8):
        m.poke("wKills", 2 * lv)
        m.pokew("wStSec", 40 * lv)
        m.poke("wNextLevelReq", 1)
        to(m, "ImRunB", 2 * 10 ** 8)
        m.frames(150)
        shot(m, "im%d_stats" % lv)
        tap(m, "space", gap=20)
        tap(m, "space", gap=30)
        shot(m, "im%d_map" % lv)
        tap(m, "space", gap=30)
        shot(m, "im%d_enter" % lv)
        m.press("space")
        to(m, "InputReset", 2 * 10 ** 8)
        m.press("")
        data = segs["level%d" % (lv + 1)][1]
        same = bytes(m.ram[4] + m.ram[5])[:len(data)] == data
        good = same and m.peek("wLevel") == lv and m.peek("wHeld") == lv
        bad += (not good) + surround(m)
        m.frames(30)
        shot(m, "lv%d" % (lv + 1))
        print("  E1M%d: %s, %d sectors read so far" % (lv + 1, "ok" if good else "WRONG", m.fdc.reads))
    m.poke("wNextLevelReq", 1)
    to(m, "MenuPages", 2 * 10 ** 8)
    m.frames(30)
    shot(m, "ending")
    for _ in range(m.peek("wMenuPages")):
        tap(m, "space", gap=30)
    bad += m.peek("wMenuId") != 0 or m.peek("wGameDone") != 0 or not m.peek("wMenuSkullOn")
    start(m)
    bad += surround(m)
    bad += m.peek("wLevel") != 0 or m.peek("wHP") != 100
    print("levels: %s" % ("ok" if not bad else "%d WRONG" % bad))
    return bad


def doors(frames=20):
    import gbc_world as gw
    gm = gw.gmap.gm
    m = start(boot())
    li = total = bad = 0

    def load(lv):
        call(m, "LoadLevel", lv)
        for name in ("ClearScreens", "HudInit", "InputReset"):
            call(m, name)
    for key in gm.LEVEL_NAMES:
        lvdata = gm.load_level(key)
        if not any(o.get("kind") == "spawn" for o in (lvdata.get("objects") or [])):
            continue
        L = gw.Level(gm.cook_one(lvdata, key))
        wrong = n = 0
        for r in range(L.nrooms):
            lo = L.f("room_door_o", r)
            for d in range(lo, lo + L.f("room_ndoor", r)):
                dx, dy, dz = L.f("door_x", d), L.f("door_y", d), L.f("door_z", d)
                dsx, dsz, face = L.f("door_sx", d), L.f("door_sz", d), L.f("door_face", d)
                px, pz = [(dx + dsx // 2, dz + dsz + 1), (dx + dsx // 2, dz - 2),
                          (dx + dsx + 1, dz + dsz // 2), (dx - 2, dz + dsz // 2)][face & 3]
                yaw = (gw.THRU_YAW[face & 3] + (d * 7) % 24 - 12) & 255
                for keys in ((0, 7) if L.f("door_key", d) else (0,)):
                    cx, cz, cy = (px & 255) * 256 + 100, (pz & 255) * 256 + 100, ((dy + gw.EYE) & 255) << 8
                    P = gw.Player(L, r, cx, cz, cy, yaw, dy)
                    P.keys = keys
                    load(li)                    # fresh doors, triggers and enemies
                    for name, v in (("wCamX", cx), ("wCamZ", cz), ("wCamY", cy)):
                        m.pokew(name, v)
                    for name, v in (("wYaw", yaw), ("wFloorY", dy), ("wFloorYL", 0), ("wFloorSlope", 0),
                                    ("wFalling", 0), ("wFallVL", 0), ("wFallVH", 0), ("wFallAcc", 0),
                                    ("wOnElev", 255), ("wTurnFrac", 0), ("wHaveKeys", keys), ("wHP", 100)):
                        m.poke(name, v)
                    call(m, "EnterRoom", r)
                    call(m, "InputReset")
                    try:
                        m.press("up")
                        for _ in range(frames):
                            to(m, "ApplyMove")
                            gw.step(P, 4, m.peek("wMoveDt"))
                            to(m, "Demo")
                        got, pos = m.peek("wRoom"), (m.peekw("wCamX"), m.peekw("wCamZ"))
                    except RuntimeError:                # waiting in an intermission: the door was an exit
                        got, pos = "stalled", (0, 0)
                        m = start(boot())
                    m.press("")
                    n += 1
                    if got != P.room:
                        wrong += 1
                        print("  E1M%d door %d keys %d: room %s at %04X,%04X, spec %d at %04X,%04X (from %d)"
                              % (li + 1, d, keys, got, pos[0], pos[1], P.room, P.cam_x, P.cam_z, r))
        li += 1
        total, bad = total + n, bad + wrong
        print("  E1M%d: %d cases, %d differ" % (li, n, wrong), flush=True)
    print("doors: %d cases, %d differ from the spec" % (total, bad))
    return bad


def death():
    m = start(boot())
    bad = 0
    m.frames(20, "w")
    to(m, "Demo")
    moved = m.peekw("wCamX"), m.peekw("wCamZ")
    m.poke("wHP", 1)
    m.poke("wAmmoShl", 9)
    call(m, "ClearScreens")
    reads = m.fdc.reads
    m.poke("wDmg", 50)
    call(m, "PlayerDamage", 50)
    bad += m.peek("wHP") != 0
    m.frames(30)
    shot(m, "dead")
    eye = m.peekw("wCamY")
    m.run_until(lambda: m.peek("wHP") == 100, 4 * 10 ** 7)
    to(m, "Demo")
    bad += (m.peekw("wCamX"), m.peekw("wCamZ")) == moved or m.peekw("wCamY") <= eye or m.peek("wAmmoShl") != 25
    bad += m.fdc.reads != reads
    print("death: %s" % ("ok" if not bad else "%d WRONG" % bad))
    return bad


def keys():
    m = start(boot())
    R, L, U, D, A, B, ST = 1, 2, 4, 8, 16, 32, 128
    want = {"w": (U, 0), "s": (D, 0), "a": (0, 0x80), "d": (0, 0x40), "up": (U, 0), "down": (D, 0), "left": (L, 0),
            "right": (R, 0), "o": (L, 0), "p": (R, 0), "space": (A, 0), "enter": (A, 0), "break": (ST, 0),
            "": (0, 0), "w+d": (U, 0x40), "w+left+space": (U | L | A, 0), "q": (0, 0), "shift": (0, 0)}
    bad = 0

    def look(what, pad, strafe):
        nonlocal bad
        m.frames(4, m_keys)
        got = m.peek("wPadLive"), m.peek("wKsStr")
        if got != (pad, strafe):
            bad += 1
            print("  %s: %02X %02X, expected %02X %02X" % ((what,) + got + (pad, strafe)))
    for k, (pad, st) in want.items():
        m_keys = k
        look(k or "nothing", pad, st)
    for n in range(1, 6):
        m.poke("wWpnLatch", 0)
        m.press(str(n))
        m.run_until(lambda: m.peek("wWpnLatch") == n, 200000)
    m.poke("wJoyOn", 1)
    for x in (0, 10, 32, 50, 63):
        for y in (0, 32, 63):
            m.clicks = 0
            for b in range(4):
                for k in ("", "w", "up"):
                    m.joy, m.buttons, m_keys = [x, y], (b & 1) | (b & 2) << 1, k
                    pad = (L if x < 16 else R if x >= 47 else 0) | (U if y < 16 else D if y >= 47 else 0)
                    pad |= (A if b & 1 else 0) | (B if b & 2 else 0)
                    # button 2 pulls the row of W
                    pad |= U if k == "up" or k == "w" and not b & 2 else 0
                    look("stick %d,%d buttons %d key %r" % (x, y, b, k), pad, 0)
            if m.clicks:
                bad += 1
                print("  stick %d,%d: %d clicks" % (x, y, m.clicks))
    print("keys: %s" % ("ok" if not bad else "%d WRONG" % bad))
    return bad


def sound():
    m = start(boot())
    m.hooks[m.sym["EnemiesUpdate"]] = lambda m: setattr(m, "pc", m.pull16())
    bad = tones = 0
    table = m.sym["SndTable"]
    m.frames(40)
    for sid in range(m.sym["SND_COUNT"]):
        block = m.rd16(table + 2 * sid)
        n = m.rd(block)
        data = [m.rd(block + 3 + i) for i in range(n)]
        to(m, "Demo")
        call(m, "SndInit")
        m.dac, m.log_dac = [], True
        ticks = []
        # (a FIRQ on SndTick's first instruction comes back to it: one tick, not two)
        m.hooks[m.sym["SndTick"]] = lambda m: ticks and m.cyc - ticks[-1] < 1000 or ticks.append(m.cyc)
        m.a = sid
        call(m, "PlaySound", sid)
        t0 = len(ticks)
        m.frames(n + 6)
        m.log_dac = False
        del m.hooks[m.sym["SndTick"]]
        # runs of one byte: edges a run against the table
        i = 0
        while i < n:
            j = i
            while j < n and data[j] == data[i]:
                j += 1
            a, b = ticks[t0 + i], ticks[t0 + j] if t0 + j < len(ticks) else m.cyc
            edges = sum(1 for (_, o), (c, v) in zip(m.dac, m.dac[1:]) if a + 400 < c <= b + 400 and v != o)
            want = (b - a) / (data[i] * 45.0) if data[i] else 0
            if abs(edges - want) > 2 + want * .03:
                bad += 1
                print("  effect %d tick %d..%d byte %d: %d edges, expected %.1f" % (sid, i, j, data[i], edges, want))
            tones += 1
            i = j
    m.poke("hSndVol", 0)
    to(m, "Demo")
    m.dac, m.log_dac = [], True
    call(m, "PlaySound", 1)
    m.frames(20)
    bad += any(v for _, v in m.dac)
    print("sound: %d tones of %d effects: %s" % (tones, m.sym["SND_COUNT"], "ok" if not bad else "%d WRONG" % bad))
    return bad


def music():
    import cc3_genmusic
    import gbc_genmusic as gm
    kept = []
    make = gm.build_columns
    gm.build_columns = lambda f, i: kept.append(make(f, i)) or kept[-1]
    argv, sys.argv = sys.argv, ["", tempfile.mkdtemp()]
    cc3_genmusic.main()
    sys.argv = argv
    cols = kept[0]
    m = boot()
    menu_ready(m)
    d = m.dac
    m.log_dac = True
    m.frames(120)
    m.log_dac = False
    rate = (d[-1][0] - d[0][0]) / (len(d) - 1)
    peak = max(v for _, v in d)
    gaps = max(b[0] - a[0] for a, b in zip(d, d[1:]))
    call_at = m.sym["MusStep"]
    m.mmu[4] = m.sym["MUS_BLK"]
    m.remap()
    m.cc |= 0x50
    m.timer_on = False
    m.gime[0] &= ~0x30
    m.irqs()
    m.call("MusStart")
    m.timer_on = False
    m.cc |= 0x50
    body = int(gm.gp.emulate(gm.gp.TUNE)[3]) + 1
    seq = cols + cols[body:]
    bad = 0
    for n, want in enumerate(seq):
        m.call(call_at)
        got = m.peek("wMusCol", 8)
        if got != bytes(want[:5]) + bytes(v & 0x7F for v in want[5:]):
            bad += 1
            if bad < 4:
                print("  tick %d: %s, expected %s" % (n, got.hex(), want))
    print("music: %d ticks: %s; a sample every %.1f cycles (longest gap %d), peak level %d of 63"
          % (len(seq), "ok" if not bad else "%d WRONG" % bad, rate, gaps, peak))
    return bad


def disk():
    segs = cc3_game.build(gen=False, quiet=True)[0]
    m = boot()
    m.fdc.fail = 3
    start(m)
    bad = 0
    for lv in (5, 1, 7, 2):
        m.fdc.fail = 2
        call(m, "LoadLevel", lv)
        data = segs["level%d" % (lv + 1)][1]
        bad += bytes(m.ram[4] + m.ram[5])[:len(data)] != data or m.fdc.latch != 0 or m.slow
    for name, blk in (("mesh", 6), ("logic", 10)):
        data = segs[name][1]
        bad += bytes(m.ram[blk] + m.ram[blk + 1])[:len(data)] != data
    print("disk: %s" % ("ok" if not bad else "%d WRONG" % bad))
    return bad


QS_STATE = """wHP wArmor wKills wStItems wStMs wStSec wStSecrets wHaveWpn wWpnCur wAmmoBul wAmmoShl wAmmoRkt wHavePack
wArmorKind wPuKind wPuMs wHaveKeys wCamX wCamY wCamZ wYaw wRoom wTrigSeen wKeyUseWas wThTaken wEnN wEnX wEnY wEnZ wEnType
wEnRoom wEnRot wEnHp wEnXL wEnZL wEnDir wKbDp wElevY wElevTgt wElevAcc wUhTag wUhLo wUhHi wUhHide wTrigInside wLevel
wMapHdr wMap wRoomCache wSceneNC wSceneNV wSceneNE""".split()


def quick():
    import re
    with open(os.path.join(cc3_game.SRCDIR, "vars.asm")) as f:
        size = {n: int(k) for n, k in re.findall(r"^(\w+)\s+rmb\s+(\d+)", f.read(), re.M)}
    m = start(boot())
    size["wRoomCache"] = m.sym["wRoomCacheEnd"] - m.sym["wRoomCache"]
    bad = 0

    def check(what, ok):
        nonlocal bad
        if not ok:
            bad += 1
            print("  quick: %s WRONG" % what)

    def said():
        return "".join(chr(c + 32) for c in m.peek("wHudRows", 20)).strip()

    def press(key, says):
        """Shift + key at the top of a frame; -> the state as QuickPoll left it."""
        to(m, "Demo")
        m.press("")
        to(m, "Demo")
        m.press("shift+" + key)
        to(m, "QuickPoll")
        to(m, "UpdateMove", 3 * 10 ** 8)
        check("%s: says %r, not %r" % (key, said(), says), said() == says)
        check("latch, speed or bank after " + key, m.fdc.latch == 0 and not m.slow and not m.cc & 0x50)
        s = {n: m.peek(n, size[n]) for n in QS_STATE}
        s["wMap"] = s["wMap"][:m.rd(0x2002) << 8 | m.rd(0x2003)]        # L_LEN: the rest is other levels'
        m.press("")
        return s
    press("l", "no quicksave")
    m.fdc.protect = True
    press("s", "save failed")
    m.fdc.protect = False
    press("l", "no quicksave")
    for lv in range(8):
        call(m, "LoadLevel", lv)
        for name in ("ClearScreens", "HudInit", "InputReset"):
            call(m, name)
        m.poke("wHP", 100)
        # play a little, then change what a save has to carry
        m.press("up+space")
        for _ in range(12):
            to(m, "Demo")
            m.poke("wHP", 100)
        m.press("")
        for n, v in (("wArmor", 150), ("wArmorKind", 1), ("wHaveKeys", 5), ("wAmmoRkt", 7 + lv), ("wHaveWpn", 0x1F),
                     ("wKills", 3), ("wStSec", 1), ("wThTaken", 1), ("wHavePack", 1)):
            m.poke(n, v)
        nd, nt, nh = (m.peek(m.sym["wMapHdr"] + m.sym[n]) for n in ("H_NDOORS", "H_NTRIGS", "H_NTHINGS"))

        def col(f):
            return m.peekw(m.sym["wFieldPtr"] + 2 * m.sym[f])
        for f, n in (("F_DOOR_KEY", nd), ("F_DOOR_TYPE", nd), ("F_TR_PURPOSE", nt), ("F_TH_Y", nh)):
            if n:
                m.poke(col(f) + n - 1, m.peek(col(f) + n - 1) ^ 0x10)
        if lv == 3:
            m.fdc.fail = 2                              # two write errors
        a = press("s", "quicksaved")
        shot(m, "quick%d" % lv)
        # somewhere else, or dead, or after switching off
        if lv == 5:
            img = m.fdc.img
            m = start(cc3_run.Machine.disk(img, m.sym))
        elif lv == 6:
            m.poke("wHP", 0)
            m.frames(8)
            before = m.fdc.writes
            to(m, "Demo")
            m.press("shift+s")                          # no saving a corpse
            to(m, "Demo"), to(m, "Demo")
            check("save while dead", m.fdc.writes == before)
        else:
            call(m, "LoadLevel", (lv + 3) % 8 if lv % 2 else lv)
            m.press("down+right")
            for _ in range(5):
                to(m, "Demo")
        b = press("l", "quickloaded")
        for n in QS_STATE:
            diff = [(i, v, w) for i, (v, w) in enumerate(zip(a[n], b[n])) if v != w]
            check("E1M%d %s (offset, saved, loaded) %s" % (lv + 1, n, diff[:8]), not diff)
        for _ in range(3):
            to(m, "Demo")
        bad += surround(m)
        shot(m, "quick%db" % lv)
    # the slot of a map with other counts: inventory only
    to(m, "Demo")
    o = cc3_dsk.offset(m.rd16(m.sym["QsLsn"]))
    d = bytearray(m.fdc.img)
    d[o + 4] += 1
    d[o + 2] = d[o + 2] - 1 & 255
    m.fdc.img = bytes(d)
    m.poke("wAmmoRkt", 0)
    b = press("l", "quickloaded")
    check("other map", b["wAmmoRkt"][0] == 14 and b["wThTaken"][0] == 0 and b["wArmor"][0] == 150)
    d[o + 9] ^= 1                                       # a damaged slot
    m.fdc.img = bytes(d)
    press("l", "no quicksave")
    # held: once, and no step back
    to(m, "Demo")
    to(m, "Demo")
    n, at = m.fdc.writes, (m.peekw("wCamX"), m.peekw("wCamZ"))
    m.press("shift+s")
    for _ in range(8):
        to(m, "Demo")
    m.press("")
    for _ in range(3):
        to(m, "Demo")
    check("held", m.fdc.writes == n + 4 and at == (m.peekw("wCamX"), m.peekw("wCamZ")))
    print("quick: %s" % ("ok" if not bad else "%d WRONG" % bad))
    return bad


ALL = {"menu": menu, "border": border, "levels": levels, "death": death, "keys": keys, "sound": sound, "music": music, "disk": disk, "quick": quick,
       "doors": doors}

if __name__ == "__main__":
    names = sys.argv[1:] or list(ALL)
    for a in names:
        if a not in ALL:
            sys.exit(__doc__)
    sys.exit(1 if sum(ALL[a]() for a in names) else 0)
