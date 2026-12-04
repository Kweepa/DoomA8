#!/usr/bin/env python3
"""Build the CPC rendering spike: cpc/build/doomcpc.sna.

Data comes from the GBC generators' Python modules (same tables, room mesh, object meshes and
camera as the GBC build). The pixel spec is tools/cpc_spec.py.

Usage: cpc_build.py [--no-ents]
RASM: env RASM, else C:\\dev\\tools\\rasm\\rasm_w64.exe
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import cpc_genlines  # noqa: E402
import cpc_spec as cs  # noqa: E402
import gbc_entity as ge  # noqa: E402
import gbc_genmap as gmap  # noqa: E402
import gbc_hudfont  # noqa: E402
import gbc_genobj as go  # noqa: E402
import gbc_room as gr  # noqa: E402
import gbc_world as gw  # noqa: E402

CPC = os.path.join(ROOT, "cpc")
OUT = os.path.join(CPC, "build")
SNA = os.path.join(OUT, "doomcpc.sna")
EYE_HEIGHT = 3              # gbc/hw.inc
TH_BARREL = 18
YAW_STEP = 3
VIEW_BYTE_X = 4             # viewport is bytes 4..59 of each 64-byte row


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
            raise SystemExit("cpc_build: elevator / platform in the spawn room is not handled")
        if edges:
            ents.append(("static%d" % kind, m.verts, edges, m.shift, m.radius, ox, oz, oy, oyaw))
    for (_, ty, x, y, z) in things[room]:
        if ty != TH_BARREL:
            raise SystemExit("cpc_build: only a barrel is expected in the spawn room, got type %d" % ty)
        m = items["barrel"]
        ents.append(("barrel", m.verts, m.edges, m.shift, m.radius, (x + 1) << 8, (z + 1) << 8, y << 8, 0))
    return dict(cam=cam, yaw=yaw, room=gmap.room_mesh(rooms[room]), ents=ents)


def rows(vals, kind="db", per=16):
    return "\n".join("        %s " % kind + ",".join(str(v) for v in vals[i:i + per])
                     for i in range(0, len(vals), per))


def mesh_record(ux, uz, uy, cols, verts, edges):
    """cpc/render.asm mesh record, indices pre-scaled to offsets."""
    assert max(len(cols), len(verts), len(ux), len(uz), len(uy)) <= 16
    return [rows([len(ux), len(uz), len(uy), len(cols), len(verts), len(edges)]),
            rows([c & 255 for c in list(ux) + list(uz) + list(uy)]),
            rows([v for (a, b) in cols for v in (a * 4, b * 4)]),
            rows([v for (c, y) in verts for v in (c * 16, y * 2)]),
            rows([v * 16 for e in edges for v in e])]


MS_GLYPHS = "0123456789ms"     # cpc/hud.asm


def ms_font():
    """The A8 UI glyphs as mode 0 bytes, ink on black: 8 rows x 4 bytes, one fat pixel per bit."""
    pen_bits = (7, 3, 5, 1)

    def byte(left, right):
        return sum((left >> i & 1) << b | (right >> i & 1) << (b - 1) for i, b in enumerate(pen_bits))

    glyphs = gbc_hudfont.load_glyphs()
    out = []
    for ch in MS_GLYPHS:
        for row in glyphs[ord(ch)]:
            pens = [1 if row & 0x80 >> x else 15 for x in range(8)]
            out += [byte(pens[x], pens[x + 1]) for x in range(0, 8, 2)]
    return out


def gen_data(sc):
    o = ["; Generated by tools/cpc_build.py - do not edit.", "        align 256"]
    o += ["SinTab", rows([v & 255 for v in gr.SIN])]
    o += ["RecipTab", rows([0] * 128 + cs.RECIP8)]
    sq = [(i * i) // 4 for i in range(512)]
    o += ["SqLo", rows([v & 255 for v in sq]), "SqHi", rows([v >> 8 for v in sq])]
    off = [((y >> 3) * 64 + (y & 7) * 0x800 + VIEW_BYTE_X) for y in range(cs.VH)] + [0] * (256 - cs.VH)
    o += ["RowLo", rows([v & 255 for v in off]), "RowHi", rows([v >> 8 for v in off])]

    o += ["MsFont", rows(ms_font())]
    ux, uz, cols, verts, edges = sc["room"]
    uy = gmap.unique([y for (_, y) in verts])
    o += ["RoomMesh"] + mesh_record(ux, uz, uy, cols, [(c, uy.index(y)) for (c, y) in verts], edges)
    o.append("Instances")
    for i, (name, _, _, _, _, ox, oz, oy, oyaw) in enumerate(sc["ents"]):
        o.append("        dw Mesh%d,%d,%d,%d" % (i, ox, oy, oz))
        o.append("        db %d                    ; %s" % (oyaw, name))
    for i, (_, mv, me, shift, radius, *_) in enumerate(sc["ents"]):
        assert shift >= 2
        ux = gmap.unique([v[0] for v in mv])
        uz = gmap.unique([v[2] for v in mv])
        uy = gmap.unique([v[1] for v in mv])
        cols = gmap.unique([(ux.index(v[0]), uz.index(v[2])) for v in mv])
        verts = [(cols.index((ux.index(v[0]), uz.index(v[2]))), uy.index(v[1])) for v in mv]
        o += ["Mesh%d" % i, rows([shift, radius])] + mesh_record(ux, uz, uy, cols, verts, me)
    return "\n".join(o) + "\n"


def write_sna(binary, org, pc, path):
    """Version 1 CPC snapshot, 64K. The program sets up CRTC / Gate Array itself."""
    mem = bytearray(0x10000)
    mem[org:org + len(binary)] = binary
    h = bytearray(256)
    h[:8] = b"MV - SNA"
    h[0x10] = 1
    h[0x21:0x23] = (0xBF00).to_bytes(2, "little")
    h[0x23:0x25] = pc.to_bytes(2, "little")
    h[0x25] = 1                                     # IM 1
    h[0x2E] = 0
    h[0x2F:0x40] = bytes([0x14] * 17)               # all pens black until the program runs
    h[0x40] = 0x8C                                  # mode 0, ROMs off
    h[0x43:0x43 + 14] = bytes([63, 40, 46, 0x8E, 38, 0, 25, 30, 0, 7, 0, 0, 0x30, 0])
    h[0x59] = 0x82                                  # PPI: port B in
    h[0x6B] = 64
    open(path, "wb").write(bytes(h) + bytes(mem))


def symbols():
    out = {}
    for line in open(os.path.join(OUT, "doomcpc.sym")):
        p = line.split()
        if len(p) >= 2 and p[1].startswith("#"):
            out[p[0].upper()] = int(p[1][1:], 16)
    return out


def build(draw_ents=True):
    os.makedirs(OUT, exist_ok=True)
    sc = scene()

    def put(name, text):
        with open(os.path.join(OUT, name), "w", newline="\n") as f:
            f.write(text)

    cam = sc["cam"]
    put("gen_const.asm", "SPAWN_X equ %d\nSPAWN_Y equ %d\nSPAWN_Z equ %d\nSPAWN_YAW equ %d\n"
        "SPIN_STEP equ %d\nDRAW_ENTS equ %d\n"
        "VIEW_W equ %d\nVIEW_H equ %d\nNEAR_MUL equ %d\nVIEW_BYTES equ %d\nVIEW_X equ %d\n" %
        (cam[0], cam[1], cam[2], sc["yaw"], YAW_STEP, len(sc["ents"]) if draw_ents else 0,
         cs.VW, cs.VH, cs.FOCAL // 2, cs.BYTES, VIEW_BYTE_X))
    put("gen_data.asm", gen_data(sc))
    put("gen_lines.asm", cpc_genlines.gen_bodies())
    rasm = os.environ.get("RASM", r"C:\dev\tools\rasm\rasm_w64.exe")
    binary = os.path.join(OUT, "doomcpc.bin")
    if os.path.exists(binary):
        os.remove(binary)
    r = subprocess.run([rasm, os.path.join(CPC, "main.asm"), "-ob", binary,
                        "-os", os.path.join(OUT, "doomcpc.sym"), "-s", "-sl"])
    if r.returncode or not os.path.exists(binary):
        sys.exit("cpc_build: assembly failed")
    data = open(binary, "rb").read()
    org = 0x0038
    if org + len(data) > 0x4000:
        sys.exit("cpc_build: program runs into the &4000 screen buffer (%d bytes)" % len(data))
    write_sna(data, org, symbols()["START"], SNA)
    print("Built %s (%d bytes, %d entities)" % (SNA, len(data), len(sc["ents"]) if draw_ents else 0))
    return sc


if __name__ == "__main__":
    build("--no-ents" not in sys.argv)
