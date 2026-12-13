#!/usr/bin/env python3
"""Every door of every level against the Python world spec (gbc_world), for the checks of the CoCo 3 and ZX ports
(tools/cc3_gamecheck.py, tools/zx_gamecheck.py).

Each case reloads the level, starts just inside the room aimed through the door (as gbc_world.world_tests; locked
doors also with all keys) and holds forward. The spec takes the game's frame times and, each frame, the heights of
the lifts and the enemies' places: it has neither of its own. It does run the triggers that unlock or show doors.
Compared every frame: room, position, eye height, floor, falling, and the lock and type of every door.

A port gives run() an object with
  boot()          a fresh machine at the top of the game loop
  load(level)     the level as new, at the top of the game loop
  call(name, a)   one routine, from the top of the game loop
  to(label)       run to a label; RuntimeError if it is not reached
  keys(name)      hold a key ("" for none)
  peek(name, n)   n bytes; word(name); poke(name, v); pokew(name, v)
  column(name, n) n bytes of a map column (F_...)
"""
import gbc_a8const as ac
import gbc_room as gr
import gbc_world as gw

TRIG_END, TRIG_UNLOCK, TRIG_UNHIDE = 1, 6, 7
KEY_REMOTE = 3
H_NSWITCHES, SW_DEST_END, SW_USE_RANGE = 5, 3, 4
EN_DYING = 6
PLACE = ("room", "x", "z", "eye", "floor", "falling")


def level_names():
    gm = gw.gmap.gm
    return [k for k in gm.LEVEL_NAMES
            if any(o.get("kind") == "spawn" for o in (gm.load_level(k).get("objects") or []))]


def triggers_at(P):
    """(purpose, argument) of the armed triggers the player stands in."""
    L = P.lv
    for t in range(L.f("room_trig_o", P.room), L.f("room_trig_o", P.room + 1)):
        x, y, z, sx, sy, sz = (L.f("tr_" + n, t) for n in ("x", "y", "z", "sx", "sy", "sz"))
        if L.f("tr_purpose", t) < 16 and gw.in_box_xz(P.xh, P.zh, x, z, sx, sz, False) and gw.overlaps_y(P, y, sy):
            yield L.f("tr_purpose", t), L.f("tr_arg", t)


def fire_triggers(P):
    """The door triggers (gbc/level.asm DoorUnlockTag, DoorUnhideTag). A shown door hides again only after the test."""
    for purpose, tag in triggers_at(P):
        for d in range(P.lv.p[1]):
            if P.lv.f("door_tag", d) != tag:
                continue
            if purpose == TRIG_UNLOCK and P.door_key[d] == KEY_REMOTE:
                P.door_key[d] = 0
                P.door_type[d] &= ~gw.DOOR_HIDDEN
            elif purpose == TRIG_UNHIDE:
                P.door_type[d] &= ~gw.DOOR_HIDDEN


def at_exit(P):
    """In an end trigger, or at a switch that ends the level (walking into it fires it)."""
    def near(v, lo, size):
        return lo - SW_USE_RANGE <= v <= lo + size + SW_USE_RANGE
    L = P.lv
    return any(p == TRIG_END for p, _ in triggers_at(P)) or any(
        L.f("sw_room", s) == P.room and L.f("sw_kind", s) == SW_DEST_END
        and near(P.xh, L.f("sw_x", s), L.f("sw_sx", s)) and near(P.zh, L.f("sw_z", s), L.f("sw_sz", s))
        for s in range(L.p[H_NSWITCHES]))


def spec_step(P, dt, hold):
    """gbc_world.step, forward held for `hold` quarter ticks (the first frame's is not 4 * dt)."""
    dist = gr.hold_dist
    gr.hold_dist = lambda _: dist(hold)
    try:
        gw.step(P, 4, dt)
    finally:
        gr.hold_dist = dist


def start_of(L, d):
    """x, z, yaw of the start: a step or two inside the room, aimed through door d."""
    dx, dz, sx, sz, face = (L.f("door_" + n, d) for n in ("x", "z", "sx", "sz", "face"))
    px, pz = [(dx + sx // 2, dz + sz + 1), (dx + sx // 2, dz - 2),
              (dx + sx + 1, dz + sz // 2), (dx - 2, dz + sz // 2)][face & 3]
    return (px & 255) * 256 + 100, (pz & 255) * 256 + 100, (gw.THRU_YAW[face & 3] + (d * 7) % 24 - 12) & 255


def case(t, L, li, r, d, keys, frames, block_r):
    """One door -> what went wrong, or None."""
    nd, ne = L.p[1], L.p[6]
    cx, cz, yaw = start_of(L, d)
    fy = L.f("door_y", d)
    cy = ((fy + gw.EYE) & 255) << 8
    P = gw.Player(L, r, cx, cz, cy, yaw, fy)
    P.keys = keys
    t.load(li)                                      # fresh doors, triggers and enemies
    for name, v in (("wCamX", cx), ("wCamZ", cz), ("wCamY", cy)):
        t.pokew(name, v)
    for name, v in (("wYaw", yaw), ("wFloorY", fy), ("wFloorYL", 0), ("wFloorSlope", 0), ("wFalling", 0),
                    ("wFallVL", 0), ("wFallVH", 0), ("wFallAcc", 0), ("wOnElev", 255), ("wTurnFrac", 0),
                    ("wHaveKeys", keys), ("wHP", 100)):
        t.poke(name, v)
    t.call("EnterRoom", r)
    t.call("InputReset")
    t.keys("up")
    for f in range(frames):
        t.to("ApplyMove")
        for name, want in (("F_DOOR_KEY", P.door_key), ("F_DOOR_TYPE", P.door_type)):
            got = list(t.column(name, nd))
            if got != want:
                return "frame %d: %s of doors %s" % (f, name, [i for i in range(nd) if got[i] != want[i]])
        dt, hold = t.peek("wMoveDt")[0], t.peek("wHoldF")[0]
        P.keys = t.peek("wHaveKeys")[0]
        n = t.peek("wEnN")[0]
        x, y, z, room, state, kind = (t.peek(v, n) if n else b"" for v in
                                      ("wEnX", "wEnY", "wEnZ", "wEnRoom", "wEnState", "wEnType"))
        L.enemies = [dict(x=x[i], y=y[i], z=z[i], room=room[i], r=block_r[kind[i]]) for i in range(n)
                     if state[i] < EN_DYING]
        t.to("LevelUpdate")                         # moved; the triggers come next
        if ne:
            L.p[L.o["elev_y0"]:L.o["elev_y0"] + ne] = t.peek("wElevY", ne)
        spec_step(P, dt, hold)
        got = (t.peek("wRoom")[0], t.word("wCamX"), t.word("wCamZ"), t.word("wCamY"), t.peek("wFloorY")[0],
               t.peek("wFalling")[0])
        want = (P.room, P.cam_x, P.cam_z, P.cam_y, P.floor_y, P.falling)
        if got != want:
            return "frame %d: %s" % (f, ", ".join("%s %X, spec %X" % (n, a, b) for n, a, b in zip(PLACE, got, want)
                                                  if a != b))
        fire_triggers(P)
        try:
            t.to("Demo")
        except RuntimeError:                        # waiting in an intermission
            t.boot()
            return None if at_exit(P) else "frame %d: stuck" % f
    return None


def run(t, frames=20, levels=range(1, 9)):
    """-> cases that differ."""
    gm = gw.gmap.gm
    block_r = [row[33] for _, row in ac.enemy_rows()]
    total = bad = 0
    t.boot()
    for li, key in enumerate(level_names()):
        if li + 1 not in levels:
            continue
        cooked = gm.cook_one(gm.load_level(key), key)
        wrong = n = 0
        L = gw.Level(cooked)
        for r in range(L.nrooms):
            lo = L.f("room_door_o", r)
            for d in range(lo, lo + L.f("room_ndoor", r)):
                for keys in ((0, 7) if L.f("door_key", d) else (0,)):
                    what = case(t, gw.Level(bytearray(cooked)), li, r, d, keys, frames, block_r)
                    t.keys("")
                    n += 1
                    if what:
                        wrong += 1
                        print("  E1M%d door %d keys %d, from room %d: %s" % (li + 1, d, keys, r, what))
        total, bad = total + n, bad + wrong
        print("  E1M%d: %d cases, %d differ" % (li + 1, n, wrong), flush=True)
    print("doors: %d cases, %d differ from the spec" % (total, bad))
    return bad
