#!/usr/bin/env python3
"""CoCo 3 checks against the Python specs: math, lines, rooms of all eight levels, entity meshes.

Usage: cc3_check.py [112] [math|lines|rooms|ents|crates ...]      (default all; build first with cc3_game.py)
112: the build with the CPC's view width instead of the game's.
"""
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cpc_ref  # noqa: E402,F401
import cc3_game  # noqa: E402
import cc3_run  # noqa: E402
import gbc_room as gr  # noqa: E402
import gbc_entity as ge  # noqa: E402

gr.FOCAL = 117
gr.RECIP = [int(round(117 * 256.0 / z)) for z in range(128, 256)]
FAT = 112 if "112" in sys.argv[1:] else 160     # view width in fat pixels
LEFT = (160 - FAT) // 2
gr.VW, gr.VH, gr.CX, gr.CY = 2 * FAT, 160, FAT, 80
BUILD = None


def culled(Z0, X0, radius):
    """gbc_entity.culled with the margin a 45 degree view edge needs: radius * 1.5 for radius * sqrt 2; and at the
    full width the edge at 11 / 8."""
    zt = Z0 + ((radius + radius // 2) << 8)
    return zt < gr.ZCLIP or abs(X0) > (zt if FAT == 112 else zt + (zt >> 2) + (zt >> 3))


def edge_segments(verts, edges, base=gr.edge_segments):
    """gbc_room.edge_segments, but vertical edges 1/8 to 1 unit ahead limited to +-512: its +-256 is on screen here."""
    out = base(verts, edges)
    for ei, (a, b) in enumerate(edges):
        (X, Y0, Z), (Xb, Y1, Zb) = verts[a][:3], verts[b][:3]
        if X == Xb and Z == Zb and 32 <= Z < gr.ZCLIP:
            out = [s for s in out if s[0] != ei]
            s, zn = gr.norm(Z * 8)
            x, y0, y1 = (gr.project(max(-512, min(512, v)) * 8, gr.RECIP[zn - 128], s) for v in (X, Y0, Y1))
            r = gr.clip_line(gr.CX + x, gr.CY - y0, gr.CX + x, gr.CY - y1)
            if r is not None:
                out.append((ei,) + r)
    return out


ge.culled = culled
gr.edge_segments = edge_segments


def s16(v):
    return v - 65536 if v & 0x8000 else v


def line_px(x0, y0, x1, y1):
    """Fat pixels of DrawLine (square coordinates in)."""
    x0, x1 = x0 >> 1, x1 >> 1
    if x1 < x0:
        x0, y0, x1, y1 = x1, y1, x0, y0
    dx, dy = x1 - x0, abs(y1 - y0)
    sy = 1 if y1 >= y0 else -1
    out = set()
    if dx == 0:
        return {(x0, y) for y in range(min(y0, y1), max(y0, y1) + 1)}
    M, m = max(dx, dy), min(dx, dy)
    e = M // 2
    x, y = x0, y0
    for _ in range(M + 1):
        out.add((x, y))
        e -= m
        st = e < 0
        if st:
            e += M
        if dx >= dy:
            x += 1
            y += sy if st else 0
        else:
            y += sy
            x += st
    return out


def view(m, block=0x30):
    """Fat pixels of pen != 0 in the view; asserts nothing outside it."""
    s = m.screen(block)
    for y in range(192):
        for x in range(160):
            if s[y][x] and not (LEFT <= x < LEFT + FAT and y < 160):
                raise AssertionError("pixel outside the view at %d,%d" % (x, y))
    return {(x - LEFT, y) for y in range(160) for x in range(LEFT, LEFT + FAT) if s[y][x]}


def wipe(m):
    for b in (0, 1):
        m.ram[b][:] = bytes(0x2000)


def check_math():
    m = cc3_run.direct(1, BUILD)
    R = random.Random(1)
    n = 0
    for i in range(4000):
        v = R.choice([R.randrange(-32767, 32768), R.randrange(-600, 600)])
        k = R.randrange(-127, 128)
        m.poke("wSin", k, abs(k))
        m.call("SMul16", d=v & 0xFFFF, x=m.sym["wSin"])
        assert s16(m.d) == gr.smul16(v, k), (v, k, s16(m.d))
        z = R.choice([R.randrange(256, 32768), R.randrange(256, 2000)])
        m.call("SetRecip", d=z)
        s, zn = gr.norm(z)
        m.call("ProjectMul", d=v & 0xFFFF)
        assert s16(m.d) == gr.project(v, gr.RECIP[zn - 128], s), (v, z, s16(m.d))
        d = R.choice([R.randrange(-32767, 32768), R.randrange(-300, 300)])
        nn = R.randrange(-abs(d), abs(d) + 1)
        m.pokew("zN", nn)
        m.pokew("zD", d)
        m.call("LerpT")
        m.call("LerpMul", d=v & 0xFFFF)
        want = gr.lerp(v, nn, d)
        assert s16(m.d) == want, (v, nn, d, s16(m.d), want)
        c = R.randrange(1, 256)
        num = R.randrange(0, c) << 16 | R.choice([R.randrange(65536), R.randrange(256)])
        m.poke("hT0", num >> 16, num >> 8, num, c)
        m.call("Div24x8")
        assert (m.d, m.peek("hT0")) == divmod(num, c), (num, c)
        n += 4
    print("math: %d cases ok" % n)


def check_lines():
    m = cc3_run.direct(1, BUILD)
    R = random.Random(2)
    cyc = []
    for i in range(3000):
        small = i % 3 == 0
        x0, y0 = R.randrange(gr.VW), R.randrange(160)
        x1 = max(0, min(gr.VW - 1, x0 + R.randrange(-9, 10))) if small else R.randrange(gr.VW)
        y1 = max(0, min(159, y0 + R.randrange(-9, 10))) if small or i % 7 == 1 else R.randrange(160)
        wipe(m)
        m.poke("zX0", x0 >> 1, y0, x1 >> 1, y1)
        c = m.call("DrawLine")
        want = line_px(x0, y0, x1, y1)
        got = view(m)
        assert got == want, (x0, y0, x1, y1, sorted(got ^ want)[:6])
        cyc.append(c / len(want))
    print("lines: 3000 ok, %.1f cycles a pixel" % (sum(cyc) / len(cyc)))


def meshes():
    import gbc_genmap
    import genmap as gm
    for li, key in enumerate("E1M%d" % n for n in range(1, 9)):
        lv = gm.load_level(key)
        yield li, [gbc_genmap.room_mesh(o) for o in lv["objects"] if o.get("kind") == "room"]


def check_rooms():
    import gbc_genmap
    tests = gbc_genmap.map_tests()
    total = []
    for li, rooms in meshes():
        m = cc3_run.direct(li + 1, BUILD)
        n = 0
        for (l, r, cx, cz, cy, yaw) in tests:
            if l != li:
                continue
            ux, uz, cols, verts, edges = rooms[r]
            tab = m.peekw(0x2000 + 6)
            m.call("LoadMesh", x=m.rd16(tab + 2 * r))
            m.pokew("wCamX", cx)
            m.pokew("wCamY", cy)
            m.pokew("wCamZ", cz)
            m.poke("wYaw", yaw)
            wipe(m)
            c = m.call("ProjectScene") + m.call("DrawScene")
            gr.set_scene(ux, uz, cols, verts, edges)
            want = set()
            for s in gr.segments(cx, cz, yaw, cy):
                want |= line_px(*s[1:])
            got = view(m)
            assert got == want, ("E1M%d" % (li + 1), r, yaw, len(got), len(want), sorted(got ^ want)[:8])
            total.append(c)
            n += 1
        print("rooms: E1M%d %d views ok" % (li + 1, n))
    print("rooms: %d cycles mean, %d worst (%.1f / %.1f ms)" % (
        sum(total) / len(total), max(total), sum(total) / len(total) / 1790, max(total) / 1790))


def check_ents():
    import gbc_genent as gn
    m = cc3_run.direct(1, BUILD)
    cyc = {0: [], 1: []}
    for (kind, idx, frame, cx, cz, cy, cyaw, ox, oz, oy, oyaw) in gn.enttests():
        verts, edges, shift, radius = gn.mesh_of(kind, idx, frame)
        wipe(m)
        for n, v in (("wCamX", cx), ("wCamY", cy), ("wCamZ", cz), ("wEntOX", ox), ("wEntOY", oy), ("wEntOZ", oz)):
            m.pokew(n, v)
        m.poke("wYaw", cyaw)
        m.poke("wEntYaw", oyaw)
        if kind == 0:
            m.call("EntSetMesh", x=m.peekw(m.sym["ItemTab"] + 2 * idx))
        else:
            m.call("EntSetEnemyMesh", b=idx, a=frame)
        c = m.call("DrawEntity")
        want = set()
        for s in ge.entity_segments(cx, cz, cy, cyaw, ox, oz, oy, oyaw, verts, edges, shift, radius):
            want |= line_px(*s[1:])
        got = view(m)
        assert got == want, (kind, idx, frame, sorted(got ^ want)[:8])
        cyc[kind].append(c)
    print("entities: %d ok; items %.1f ms, enemies %.1f ms mean" % (
        sum(map(len, cyc.values())), sum(cyc[0]) / len(cyc[0]) / 1790, sum(cyc[1]) / len(cyc[1]) / 1790))


def check_crates(each=60):
    """The eye beside the corners of every crate, anywhere collision lets it stand, through the game's own object
    list: a corner edge of a face the eye can see, on screen by exact projection, must be drawn top to bottom."""
    import genmap as gm
    R = random.Random(5)
    n = edges = close = 0
    for li in range(8):
        objs = gm.load_level("E1M%d" % (li + 1))["objects"]
        rooms = [o["id"] for o in objs if o.get("kind") == "room"]
        m = cc3_run.direct(li + 1, BUILD)
        m.poke("wBank", 0x3A)
        m.call("LoadLevel", a=li)               # the crate fields
        m.poke("wDrawBlk", 0x30)
        m.poke("wEnN", 0)
        for b in (o for o in objs if o.get("kind") == "crate"):
            lo, hi = (b["x"], b["z"]), (b["x"] + b["sx"], b["z"] + b["sz"])
            m.poke("wRoom", rooms.index(b["roomId"]))
            got = 0
            while got < each:
                at = [R.choice([lo[k], hi[k]]) + R.uniform(-5, 5) for k in (0, 1)]
                cell = [int(math.floor(v)) for v in at]
                if min(cell) < 0 or max(cell) > 255 or all(lo[k] <= cell[k] < hi[k] for k in (0, 1)):
                    continue
                yaw = R.randrange(256)
                sn, cs = math.sin(yaw * math.pi / 128), math.cos(yaw * math.pi / 128)
                want = []
                for c in ((lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1])):
                    if not any(cell[k] < lo[k] if c[k] == lo[k] else cell[k] >= hi[k] for k in (0, 1)):
                        continue                # both its faces point away
                    dx, dz = c[0] - at[0], c[1] - at[1]
                    X, Z = dx * cs - dz * sn, dx * sn + dz * cs
                    if Z > 0.2 and 8 <= FAT + 117 * X / Z < gr.VW - 8:
                        y0, y1 = (80 - 117 * v / Z for v in (b["sy"] - 3, -3))
                        want.append(((FAT + 117 * X / Z) / 2, max(0, int(y0) + 3), min(160, int(y1) - 2), Z))
                if not want:
                    continue
                got += 1
                m.pokew("wCamX", int(at[0] * 256))
                m.pokew("wCamZ", int(at[1] * 256))
                m.pokew("wCamY", (b["y"] + 3) * 256)
                m.poke("wYaw", yaw)
                wipe(m)
                m.call("DrawWorldObjects")
                px = view(m)
                for (u, y0, y1, Z) in want:
                    gap = [y for y in range(y0, y1) if not any((int(u) + d, y) in px for d in (-2, -1, 0, 1, 2))]
                    assert not gap, ("E1M%d" % (li + 1), b["x"], b["z"], at, yaw, "x %.1f z %.2f" % (u, Z), len(gap))
                    edges += 1
                    close += Z < 1
            n += got
    print("crates: %d views, %d corner edges drawn (%d under 1 unit away)" % (n, edges, close))


if __name__ == "__main__":
    BUILD = cc3_game.build(gen=False, quiet=True) if FAT == 160 else cc3_game.build112()
    for name in [a for a in sys.argv[1:] if a != "112"] or ("math", "lines", "rooms", "ents", "crates"):
        globals()["check_" + name]()
