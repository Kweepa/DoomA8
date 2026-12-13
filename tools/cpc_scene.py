#!/usr/bin/env python3
"""The scene the renderer checks draw (tools/cpc_gamecheck.py, tools/zx_check.py): the E1M1 spawn room.
Its own module: the pinned tools (tools/cpc_ref.py) have an older cpc_spec.py, which import order can
put ahead of this directory's.
"""
import gbc_entity as ge
import gbc_genmap as gmap
import gbc_genobj as go
import gbc_world as gw

EYE_HEIGHT = 3              # gbc/hw.inc
TH_BARREL = 18


def face_front(face, box, cam):
    """gbc/objects.asm FaceFront. box = (x, z, sx, sz), cam = (cx, cz) whole units."""
    x, z, sx, sz = box
    cx, cz = cam
    return {0: cz >= z + sz, 1: cz <= z, 2: cx >= x + sx, 3: cx <= x}[face]


def crate_edges(L, x, cam):
    """gbc/objects.asm CrateFaceBits + CullCrateEdges."""
    bits = 0
    for c, lo, size, bit in ((cam[0], "crate_x", "crate_sx", 1), (cam[1], "crate_y", "crate_sy", 4),
                             (cam[2], "crate_z", "crate_sz", 16)):
        if c < L.f(lo, x):
            bits |= bit
        elif c - L.f(lo, x) >= L.f(size, x):
            bits |= bit * 2
    faces = [0x14, 0x06, 0x24, 0x05, 0x18, 0x0A, 0x28, 0x09, 0x11, 0x12, 0x22, 0x21]
    return [e for e, f in zip(go.BOX_EDGES, faces) if f & bits]


def scene():
    """The E1M1 spawn room: dict(cam, yaw, room=(ux, uz, cols, verts, edges), ents=[...]).
    An entity is (name, mesh_verts, edges, shift, radius, ox, oz, oy, yaw)."""
    key = gmap.gm.LEVEL_NAMES[0]
    lv = gmap.gm.load_level(key)
    payload = gmap.gm.cook_one(lv, key)
    sx, sy, sz, rot, room = payload[17:22]
    cam = ((sx + 1) << 8, (sy + EYE_HEIGHT) << 8, (sz + 1) << 8)      # x, y, z (8.8)
    yaw = ((((rot << 4) | (rot >> 4)) & 255) * 2) & 255              # gbc/world.asm: swap a / add a
    whole = (cam[0] >> 8, cam[1] >> 8, cam[2] >> 8)
    rooms = [o for o in lv["objects"] if o.get("kind") == "room"]
    L = gw.Level(payload)
    items = ge.load_items()
    pool = go.Pool("p")
    static, things = go.level_objects(L, lv["objects"], pool, items)

    ents = []
    for (label, ox, oy, oz, oyaw, kind, aux) in static[room]:
        m = pool.meshes[int(label.rsplit("_M", 1)[1])]
        edges = list(m.edges)
        if kind in (1, 4):
            p = "door" if kind == 1 else "sw"
            box = tuple(L.f(p + n, aux) for n in ("_x", "_z", "_sx", "_sz"))
            if kind == 1 and L.f("door_type", aux) & 0x80:
                continue
            front = face_front(L.f(p + "_face", aux), box, (whole[0], whole[2]))
            if front != (kind == 1):
                continue
        elif kind == 3 and not L.f("crate_flags", aux):
            edges = crate_edges(L, aux, whole)
        elif kind in (2, 5):
            raise SystemExit("cpc_scene: elevator / platform in the spawn room is not handled")
        if edges:
            ents.append(("static%d" % kind, m.verts, edges, m.shift, m.radius, ox, oz, oy, oyaw))
    for (_, ty, x, y, z) in things[room]:
        if ty != TH_BARREL:
            raise SystemExit("cpc_scene: only a barrel is expected in the spawn room, got type %d" % ty)
        m = items["barrel"]
        ents.append(("barrel", m.verts, m.edges, m.shift, m.radius, (x + 1) << 8, (z + 1) << 8, y << 8, 0))
    return dict(cam=cam, yaw=yaw, room=gmap.room_mesh(rooms[room]), ents=ents)
