import {
  IM_COORD_MIN,
  IM_COORD_MAX,
  IM_MAX_VERTS,
  IM_MAX_LINES,
  IM_MODEL_KEYS,
  IM_ORBIT_DIST_MIN,
  IM_ORBIT_DIST_MAX,
  imClampCoord,
  imClampLayoutPos,
  imClampPitch,
  imFocalForFov,
  imModelShortLabel,
  imTransformVert,
} from "./intermissionModel.js";
import { aabbCenter } from "./model.js";
import {
  BOX_EDGES,
  cornerWorld,
  distPointToSegment2d,
  intersectPlane,
  lookVectors,
  projectLine,
  projectPoint,
  screenRay,
} from "./math3d.js";
import {
  GIZMO_FALLBACK_LEN,
  drawTranslateGizmo,
  gizmoAxisDragDelta,
  hitTranslateGizmo,
} from "./gizmo.js";

const IM_VERT_HIT = 10;
const IM_LINE_HIT = 7;
const IM_BOX_CLICK = 4;
const IM_ZOOM_K = 0.008;

/** Clipboard for intermission model verts/lines. Survives model switches. */
let imClip = null;

function imClampOrbitDist(d) {
  return Math.max(IM_ORBIT_DIST_MIN, Math.min(IM_ORBIT_DIST_MAX, d));
}

function imPlaceholderSegs(placement) {
  const s = 5 * (placement?.scale ?? 1);
  const h = 6 * (placement?.scale ?? 1);
  const pts = [
    { x: -s, y: 0, z: -s },
    { x: s, y: 0, z: -s },
    { x: s, y: 0, z: s },
    { x: -s, y: 0, z: s },
    { x: 0, y: h, z: 0 },
  ].map((p) => imTransformVert(p, { ...placement, scale: 1 }));
  return [
    [pts[0], pts[1]],
    [pts[1], pts[2]],
    [pts[2], pts[3]],
    [pts[3], pts[0]],
    [pts[0], pts[4]],
    [pts[1], pts[4]],
    [pts[2], pts[4]],
    [pts[3], pts[4]],
  ];
}

function imCameraFrustumSegs(cam, depth = 24) {
  const { forward, right, up } = lookVectors(cam.yaw, cam.pitch);
  const rad = ((cam.fov ?? 60) * Math.PI) / 180;
  const halfH = Math.tan(rad * 0.5) * depth;
  const halfW = halfH * (320 / 224);
  const o = { x: cam.x, y: cam.y, z: cam.z };
  const fc = {
    x: o.x + forward.x * depth,
    y: o.y + forward.y * depth,
    z: o.z + forward.z * depth,
  };
  const corner = (sx, sy) => ({
    x: fc.x + right.x * sx * halfW + up.x * sy * halfH,
    y: fc.y + right.y * sx * halfW + up.y * sy * halfH,
    z: fc.z + right.z * sx * halfW + up.z * sy * halfH,
  });
  const c0 = corner(-1, -1);
  const c1 = corner(1, -1);
  const c2 = corner(1, 1);
  const c3 = corner(-1, 1);
  const upTip = {
    x: fc.x + up.x * (halfH * 1.35),
    y: fc.y + up.y * (halfH * 1.35),
    z: fc.z + up.z * (halfH * 1.35),
  };
  const topMid = {
    x: (c2.x + c3.x) * 0.5,
    y: (c2.y + c3.y) * 0.5,
    z: (c2.z + c3.z) * 0.5,
  };
  return [
    [o, c0],
    [o, c1],
    [o, c2],
    [o, c3],
    [c0, c1],
    [c1, c2],
    [c2, c3],
    [c3, c0],
    [topMid, upTip],
  ];
}

export class IntermissionView {
  constructor(canvas, opts) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.opts = opts;
    this.activeKey = "layout"; // "layout" | "craters" | "E1M1".."E1M8"
    this.modelOrbit = { yaw: 0.6, pitch: 0.35, dist: 56, target: { x: 0, y: 0, z: 0 } };
    this.layoutOrbit = { yaw: 0.55, pitch: 0.45, dist: 240, target: { x: 0, y: 0, z: 0 } };
    this.snap = 1;
    this.layoutSnap = 1;
    this.drag = null;
    this.hoverVert = -1;
    this.hoverLine = -1;
    this.hoverGizmo = null;
    this.hoverLayoutKey = null;
    this.selectedVerts = [];
    this.selectedLines = [];
    this.layoutSelected = "camera"; // "camera" | modelKey | null
    this.enabled = false;
    this._scaleSession = null;
    this._scaleTimer = 0;

    this._ro = new ResizeObserver(() => this.resize());
    this._ro.observe(opts.stage || canvas.parentElement);
    this.resize();

    canvas.addEventListener("pointerdown", (e) => this.#onDown(e));
    canvas.addEventListener("pointermove", (e) => this.#onMove(e));
    canvas.addEventListener("pointerup", (e) => this.#onUp(e));
    canvas.addEventListener("pointerleave", (e) => this.#onUp(e));
    canvas.addEventListener("wheel", (e) => this.#onWheel(e), { passive: false });
    canvas.addEventListener("contextmenu", (e) => e.preventDefault());
    canvas.addEventListener("mousedown", (e) => {
      if (e.button === 1) e.preventDefault();
    });
    canvas.addEventListener("auxclick", (e) => {
      if (e.button === 1) e.preventDefault();
    });
  }

  isLayout() {
    return this.activeKey === "layout";
  }

  setActiveKey(key) {
    this.activeKey = key;
    this.clearSelection();
    this.draw();
  }

  orbit() {
    return this.isLayout() ? this.layoutOrbit : this.modelOrbit;
  }

  resize() {
    if (!this.enabled) return;
    const stage = this.opts.stage || this.canvas.parentElement;
    const quad = stage?.classList.contains("im-quad-stage");
    if (quad) {
      this.canvas.style.width = "";
      this.canvas.style.height = "";
    }
    const rect = (quad ? this.canvas : stage).getBoundingClientRect();
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const w = Math.max(64, Math.floor(rect.width));
    const h = Math.max(64, Math.floor(rect.height));
    this.canvas.width = Math.floor(w * dpr);
    this.canvas.height = Math.floor(h * dpr);
    if (!quad) {
      this.canvas.style.width = `${w}px`;
      this.canvas.style.height = `${h}px`;
    }
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    this.cssW = w;
    this.cssH = h;
    this.draw();
    this.opts.onStageResize?.();
  }

  selection() {
    return {
      verts: [...this.selectedVerts],
      lines: [...this.selectedLines],
      layoutSelected: this.layoutSelected,
    };
  }

  clearSelection() {
    this.finishScaleSession();
    this.selectedVerts = [];
    this.selectedLines = [];
    this.hoverVert = -1;
    this.hoverLine = -1;
    this.hoverGizmo = null;
    this.hoverLayoutKey = null;
  }

  finishScaleSession() {
    if (this._scaleTimer) {
      clearTimeout(this._scaleTimer);
      this._scaleTimer = 0;
    }
    if (this._scaleSession) {
      this._scaleSession = null;
      this.opts.endUndo?.();
    }
  }

  /**
   * Scale selected vertices around their 3D centroid via Ctrl + scroll wheel.
   * Tracks original positions across consecutive ticks so grid snap stays smooth
   * and the gesture commits as a single Undo step.
   */
  scaleSelectionByWheel(deltaY, fine = false) {
    if (this.isLayout() || !deltaY) return false;
    const mesh = this.#mesh();
    const sel = [...new Set(this.selectedVerts.filter((i) => mesh.verts[i]))].sort((a, b) => a - b);
    if (sel.length < 2) {
      this.opts.onStatus?.("Select 2+ vertices to scale", true);
      return false;
    }

    const key = `${this.activeKey}:${sel.join(",")}`;
    if (!this._scaleSession || this._scaleSession.key !== key) {
      this.finishScaleSession();
      let cx = 0,
        cy = 0,
        cz = 0;
      for (const i of sel) {
        cx += mesh.verts[i].x;
        cy += mesh.verts[i].y;
        cz += mesh.verts[i].z;
      }
      const n = sel.length;
      this.opts.beginUndo?.();
      this._scaleSession = {
        key,
        center: { x: cx / n, y: cy / n, z: cz / n },
        origs: sel.map((i) => ({ i, ...mesh.verts[i] })),
        factor: 1,
      };
    }

    const step = fine ? 1.02 : 1.08;
    const mult = deltaY < 0 ? step : 1 / step;
    const s = this._scaleSession;
    s.factor = Math.max(0.05, Math.min(20, s.factor * mult));

    for (const o of s.origs) {
      if (!mesh.verts[o.i]) continue;
      mesh.verts[o.i].x = imClampCoord(s.center.x + (o.x - s.center.x) * s.factor, this.snap);
      mesh.verts[o.i].y = imClampCoord(s.center.y + (o.y - s.center.y) * s.factor, this.snap);
      mesh.verts[o.i].z = imClampCoord(s.center.z + (o.z - s.center.z) * s.factor, this.snap);
    }

    if (this._scaleTimer) clearTimeout(this._scaleTimer);
    this._scaleTimer = setTimeout(() => this.finishScaleSession(), 450);

    this.opts.onChange?.();
    this.opts.onStatus?.(`Scale ${Math.round(s.factor * 100)}%`);
    return true;
  }

  #data() {
    return this.opts.getIntermission?.();
  }

  #mesh() {
    const data = this.#data();
    if (!data || this.isLayout()) return { verts: [], lines: [] };
    if (!data.models[this.activeKey]) data.models[this.activeKey] = { verts: [], lines: [] };
    return data.models[this.activeKey];
  }

  #cam() {
    const orb = this.orbit();
    const { forward } = lookVectors(orb.yaw, orb.pitch);
    return {
      x: orb.target.x - forward.x * orb.dist,
      y: orb.target.y - forward.y * orb.dist,
      z: orb.target.z - forward.z * orb.dist,
      yaw: orb.yaw,
      pitch: orb.pitch,
    };
  }

  #canAddLine(mesh, a, b) {
    if (a === b || a < 0 || b < 0 || a >= mesh.verts.length || b >= mesh.verts.length) return false;
    if (mesh.lines.length >= IM_MAX_LINES) return false;
    const lo = Math.min(a, b);
    const hi = Math.max(a, b);
    return !mesh.lines.some(([ia, ib]) => Math.min(ia, ib) === lo && Math.max(ia, ib) === hi);
  }

  #tryAddLine(mesh, a, b) {
    if (!this.#canAddLine(mesh, a, b)) return false;
    mesh.lines.push([Math.min(a, b), Math.max(a, b)]);
    return true;
  }

  #occupied(mesh, x, y, z) {
    return mesh.verts.some((v) => v.x === x && v.y === y && v.z === z);
  }

  // ---- Model editing actions ----

  addVertAtOrigin() {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    if (mesh.verts.length >= IM_MAX_VERTS) {
      this.opts.onStatus?.(`Vertex cap (${IM_MAX_VERTS})`, true);
      return false;
    }
    const step = this.snap > 0 ? this.snap : 1;
    let cell = { x: 0, y: 0, z: 0 };
    if (this.#occupied(mesh, 0, 0, 0)) {
      // Find a nearby free spot along X/Y/Z so repeated V presses work effortlessly.
      let found = null;
      for (let d = 1; d <= 16 && !found; d++) {
        const candidates = [
          { x: d * step, y: 0, z: 0 },
          { x: -d * step, y: 0, z: 0 },
          { x: 0, y: d * step, z: 0 },
          { x: 0, y: 0, z: d * step },
        ];
        for (const c of candidates) {
          const cx = imClampCoord(c.x, this.snap);
          const cy = imClampCoord(c.y, this.snap);
          const cz = imClampCoord(c.z, this.snap);
          if (!this.#occupied(mesh, cx, cy, cz)) {
            found = { x: cx, y: cy, z: cz };
            break;
          }
        }
      }
      if (found) cell = found;
    }
    this.opts.beginUndo?.();
    mesh.verts.push(cell);
    this.opts.endUndo?.();
    this.selectedVerts = [mesh.verts.length - 1];
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    return true;
  }

  addLineFromSelection() {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    const sel = this.selectedVerts.filter((i) => mesh.verts[i]);
    if (sel.length < 2) {
      this.opts.onStatus?.("Select 2 or more vertices", true);
      return false;
    }
    const pairs = [];
    for (let k = 0; k < sel.length - 1; k++) {
      pairs.push([sel[k], sel[k + 1]]);
    }
    const valid = pairs.filter(([a, b]) => this.#canAddLine(mesh, a, b));
    if (!valid.length) {
      this.opts.onStatus?.(
        mesh.lines.length >= IM_MAX_LINES ? `Line cap (${IM_MAX_LINES})` : "Line(s) already exist",
        true
      );
      return false;
    }
    this.opts.beginUndo?.();
    let added = 0;
    for (const [a, b] of valid) {
      if (this.#tryAddLine(mesh, a, b)) added++;
    }
    this.opts.endUndo?.();
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.(`Added ${added} line${added === 1 ? "" : "s"}`);
    return true;
  }

  extrudeSelection() {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    const sel = [...new Set(this.selectedVerts.filter((i) => mesh.verts[i]))].sort((a, b) => a - b);
    if (!sel.length) {
      this.opts.onStatus?.("Select vertices to extrude", true);
      return false;
    }
    const selSet = new Set(sel);
    const internalEdges = mesh.lines.filter(([a, b]) => selSet.has(a) && selSet.has(b));
    const needVerts = sel.length;
    const needLines = sel.length + internalEdges.length;
    if (mesh.verts.length + needVerts > IM_MAX_VERTS) {
      this.opts.onStatus?.(`Would exceed vertex cap (${IM_MAX_VERTS})`, true);
      return false;
    }
    if (mesh.lines.length + needLines > IM_MAX_LINES) {
      this.opts.onStatus?.(`Would exceed line cap (${IM_MAX_LINES})`, true);
      return false;
    }
    const dy = this.snap > 0 ? Math.max(2, this.snap * 2) : 2;
    this.opts.beginUndo?.();
    const map = new Map();
    const newVerts = [];
    for (const idx of sel) {
      const v = mesh.verts[idx];
      const ni = mesh.verts.length;
      mesh.verts.push({
        x: v.x,
        y: imClampCoord(v.y + dy, this.snap),
        z: v.z,
      });
      map.set(idx, ni);
      newVerts.push(ni);
      this.#tryAddLine(mesh, idx, ni);
    }
    for (const [a, b] of internalEdges) {
      this.#tryAddLine(mesh, map.get(a), map.get(b));
    }
    this.opts.endUndo?.();
    this.selectedVerts = newVerts;
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.(`Extruded ${newVerts.length} vert${newVerts.length === 1 ? "" : "s"}`);
    return true;
  }

  subdivideSelection() {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    const lines = [...new Set(this.selectedLines)]
      .filter((i) => i >= 0 && i < mesh.lines.length)
      .sort((a, b) => b - a);
    if (!lines.length) {
      this.opts.onStatus?.("Select lines to subdivide", true);
      return false;
    }
    if (mesh.verts.length + lines.length > IM_MAX_VERTS) {
      this.opts.onStatus?.(`Would exceed vertex cap (${IM_MAX_VERTS})`, true);
      return false;
    }
    if (mesh.lines.length + lines.length > IM_MAX_LINES) {
      this.opts.onStatus?.(`Would exceed line cap (${IM_MAX_LINES})`, true);
      return false;
    }
    this.opts.beginUndo?.();
    const addedVerts = [];
    for (const li of lines) {
      const [ia, ib] = mesh.lines[li];
      const a = mesh.verts[ia];
      const b = mesh.verts[ib];
      if (!a || !b) continue;
      const mi = mesh.verts.length;
      mesh.verts.push({
        x: imClampCoord((a.x + b.x) * 0.5, this.snap),
        y: imClampCoord((a.y + b.y) * 0.5, this.snap),
        z: imClampCoord((a.z + b.z) * 0.5, this.snap),
      });
      mesh.lines.splice(li, 1);
      this.#tryAddLine(mesh, ia, mi);
      this.#tryAddLine(mesh, mi, ib);
      addedVerts.push(mi);
    }
    this.opts.endUndo?.();
    this.selectedVerts = addedVerts;
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.(`Subdivided ${lines.length} line${lines.length === 1 ? "" : "s"}`);
    return true;
  }

  addRing(sides = 8, radius = 16, y = 0) {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    const n = Math.max(3, Math.min(32, sides | 0));
    const r = Math.max(1, Math.min(120, Number(radius) || 16));
    if (mesh.verts.length + n > IM_MAX_VERTS) {
      this.opts.onStatus?.(`Would exceed vertex cap (${IM_MAX_VERTS})`, true);
      return false;
    }
    if (mesh.lines.length + n > IM_MAX_LINES) {
      this.opts.onStatus?.(`Would exceed line cap (${IM_MAX_LINES})`, true);
      return false;
    }
    this.opts.beginUndo?.();
    const base = mesh.verts.length;
    const added = [];
    for (let i = 0; i < n; i++) {
      const a = (i / n) * Math.PI * 2;
      mesh.verts.push({
        x: imClampCoord(Math.cos(a) * r, this.snap),
        y: imClampCoord(y, this.snap),
        z: imClampCoord(Math.sin(a) * r, this.snap),
      });
      added.push(base + i);
    }
    for (let i = 0; i < n; i++) {
      this.#tryAddLine(mesh, base + i, base + ((i + 1) % n));
    }
    this.opts.endUndo?.();
    this.selectedVerts = added;
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.(`Added ${n}-sided ring`);
    return true;
  }

  addBox(sx = 16, sy = 10, sz = 16) {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    if (mesh.verts.length + 8 > IM_MAX_VERTS) {
      this.opts.onStatus?.(`Would exceed vertex cap (${IM_MAX_VERTS})`, true);
      return false;
    }
    if (mesh.lines.length + 12 > IM_MAX_LINES) {
      this.opts.onStatus?.(`Would exceed line cap (${IM_MAX_LINES})`, true);
      return false;
    }
    const hx = sx * 0.5;
    const hz = sz * 0.5;
    const corners = [
      { x: -hx, y: 0, z: -hz },
      { x: hx, y: 0, z: -hz },
      { x: hx, y: sy, z: -hz },
      { x: -hx, y: sy, z: -hz },
      { x: -hx, y: 0, z: hz },
      { x: hx, y: 0, z: hz },
      { x: hx, y: sy, z: hz },
      { x: -hx, y: sy, z: hz },
    ];
    this.opts.beginUndo?.();
    const base = mesh.verts.length;
    const added = [];
    for (const c of corners) {
      mesh.verts.push({
        x: imClampCoord(c.x, this.snap),
        y: imClampCoord(c.y, this.snap),
        z: imClampCoord(c.z, this.snap),
      });
      added.push(mesh.verts.length - 1);
    }
    for (const [a, b] of BOX_EDGES) {
      this.#tryAddLine(mesh, base + a, base + b);
    }
    this.opts.endUndo?.();
    this.selectedVerts = added;
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.("Added wireframe box");
    return true;
  }

  mirrorSelection(axis = "x") {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    const clip = this.#gatherSelection();
    if (!clip) {
      this.opts.onStatus?.("Select vertices or lines to mirror", true);
      return false;
    }
    // Map original indices to mirrored indices (weld verts on axis === 0).
    const selVerts = new Set();
    for (const i of this.selectedVerts) if (mesh.verts[i]) selVerts.add(i);
    for (const li of this.selectedLines) {
      const e = mesh.lines[li];
      if (!e) continue;
      if (mesh.verts[e[0]]) selVerts.add(e[0]);
      if (mesh.verts[e[1]]) selVerts.add(e[1]);
    }
    const indices = [...selVerts].sort((a, b) => a - b);
    const toCreate = indices.filter((i) => mesh.verts[i][axis] !== 0);
    if (mesh.verts.length + toCreate.length > IM_MAX_VERTS) {
      this.opts.onStatus?.(`Would exceed vertex cap (${IM_MAX_VERTS})`, true);
      return false;
    }
    const edges = mesh.lines.filter(([a, b]) => selVerts.has(a) && selVerts.has(b));
    if (mesh.lines.length + edges.length > IM_MAX_LINES) {
      this.opts.onStatus?.(`Would exceed line cap (${IM_MAX_LINES})`, true);
      return false;
    }
    this.opts.beginUndo?.();
    const map = new Map();
    const created = [];
    for (const i of indices) {
      const v = mesh.verts[i];
      if (v[axis] === 0) {
        map.set(i, i);
      } else {
        const mv = { x: v.x, y: v.y, z: v.z };
        mv[axis] = imClampCoord(-v[axis], this.snap);
        const ni = mesh.verts.length;
        mesh.verts.push(mv);
        map.set(i, ni);
        created.push(ni);
      }
    }
    for (const [a, b] of edges) {
      this.#tryAddLine(mesh, map.get(a), map.get(b));
    }
    this.opts.endUndo?.();
    this.selectedVerts = created.length ? created : indices;
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.(`Mirrored across ${axis.toUpperCase()}=0`);
    return true;
  }

  /** Select all vertices connected via lines to the current selection (BFS). */
  selectConnectedGroup() {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    const seeds = new Set();
    for (const i of this.selectedVerts) if (mesh.verts[i]) seeds.add(i);
    for (const li of this.selectedLines) {
      const e = mesh.lines[li];
      if (!e) continue;
      if (mesh.verts[e[0]]) seeds.add(e[0]);
      if (mesh.verts[e[1]]) seeds.add(e[1]);
    }
    if (!seeds.size) {
      this.opts.onStatus?.("Select a vertex first", true);
      return false;
    }
    const adj = Array.from({ length: mesh.verts.length }, () => []);
    for (const [a, b] of mesh.lines) {
      if (adj[a] && adj[b]) {
        adj[a].push(b);
        adj[b].push(a);
      }
    }
    const visited = new Set(seeds);
    const queue = [...seeds];
    while (queue.length) {
      const cur = queue.shift();
      for (const next of adj[cur]) {
        if (!visited.has(next)) {
          visited.add(next);
          queue.push(next);
        }
      }
    }
    this.selectedVerts = [...visited].sort((a, b) => a - b);
    this.selectedLines = [];
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.(`Selected group (${this.selectedVerts.length} vert${this.selectedVerts.length === 1 ? "" : "s"})`);
    return true;
  }

  deleteSelection() {
    if (this.isLayout()) return false;
    const mesh = this.#mesh();
    const lines = [...this.selectedLines]
      .filter((i) => i >= 0 && i < mesh.lines.length)
      .sort((a, b) => b - a);
    const verts = [...this.selectedVerts]
      .filter((i) => i >= 0 && i < mesh.verts.length)
      .sort((a, b) => b - a);
    if (!lines.length && !verts.length) return false;
    this.opts.beginUndo?.();
    for (const i of lines) mesh.lines.splice(i, 1);
    for (const i of verts) {
      mesh.verts.splice(i, 1);
      mesh.lines = mesh.lines
        .filter(([a, b]) => a !== i && b !== i)
        .map(([a, b]) => [a > i ? a - 1 : a, b > i ? b - 1 : b]);
    }
    this.opts.endUndo?.();
    this.clearSelection();
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    return true;
  }

  hasClipboard() {
    return !!(imClip && imClip.verts.length);
  }

  copySelection() {
    if (this.isLayout()) return false;
    const clip = this.#gatherSelection();
    if (!clip) {
      this.opts.onStatus?.("Nothing selected", true);
      return false;
    }
    imClip = clip;
    this.opts.onSelect?.();
    const nv = clip.verts.length;
    const ne = clip.lines.length;
    this.opts.onStatus?.(`Copied ${nv} vert${nv === 1 ? "" : "s"}, ${ne} line${ne === 1 ? "" : "s"}`);
    return true;
  }

  pasteSelection() {
    if (this.isLayout()) return false;
    if (!imClip?.verts.length) {
      this.opts.onStatus?.("Nothing to paste", true);
      return false;
    }
    const mesh = this.#mesh();
    const addV = imClip.verts.length;
    const addE = imClip.lines.length;
    if (mesh.verts.length + addV > IM_MAX_VERTS) {
      this.opts.onStatus?.(`Vertex cap (${IM_MAX_VERTS})`, true);
      return false;
    }
    if (mesh.lines.length + addE > IM_MAX_LINES) {
      this.opts.onStatus?.(`Line cap (${IM_MAX_LINES})`, true);
      return false;
    }
    const offset = this.snap > 0 ? Math.max(2, this.snap * 2) : 2;
    this.opts.beginUndo?.();
    const base = mesh.verts.length;
    const newVerts = [];
    for (const v of imClip.verts) {
      mesh.verts.push({
        x: imClampCoord(v.x + offset, this.snap),
        y: imClampCoord(v.y, this.snap),
        z: imClampCoord(v.z, this.snap),
      });
      newVerts.push(mesh.verts.length - 1);
    }
    for (const [a, b] of imClip.lines) {
      this.#tryAddLine(mesh, base + a, base + b);
    }
    this.opts.endUndo?.();
    this.selectedVerts = newVerts;
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.draw();
    this.opts.onStatus?.(`Pasted ${addV} vert${addV === 1 ? "" : "s"}, ${addE} line${addE === 1 ? "" : "s"}`);
    return true;
  }

  #gatherSelection() {
    const mesh = this.#mesh();
    const vset = new Set();
    const edgeKeys = new Set();
    const addEdge = (a, b) => {
      if (a === b || !mesh.verts[a] || !mesh.verts[b]) return;
      edgeKeys.add(`${Math.min(a, b)},${Math.max(a, b)}`);
    };
    for (const i of this.selectedVerts) if (mesh.verts[i]) vset.add(i);
    for (const i of this.selectedLines) {
      const e = mesh.lines[i];
      if (!e) continue;
      if (mesh.verts[e[0]]) vset.add(e[0]);
      if (mesh.verts[e[1]]) vset.add(e[1]);
      addEdge(e[0], e[1]);
    }
    if (!vset.size) return null;
    for (const [a, b] of mesh.lines) {
      if (vset.has(a) && vset.has(b)) addEdge(a, b);
    }
    const indices = [...vset].sort((a, b) => a - b);
    const imap = new Map(indices.map((i, j) => [i, j]));
    return {
      verts: indices.map((i) => ({ ...mesh.verts[i] })),
      lines: [...edgeKeys].map((k) => {
        const [a, b] = k.split(",").map(Number);
        return [imap.get(a), imap.get(b)];
      }),
    };
  }

  // ---- Layout camera helpers ----

  setCameraFromViewport() {
    const data = this.#data();
    if (!data) return;
    const cam = this.#cam();
    this.opts.beginUndo?.();
    data.layout.camera.x = imClampLayoutPos(cam.x);
    data.layout.camera.y = imClampLayoutPos(cam.y);
    data.layout.camera.z = imClampLayoutPos(cam.z);
    data.layout.camera.yaw = Math.round(cam.yaw * 1000) / 1000;
    data.layout.camera.pitch = Math.round(imClampPitch(cam.pitch) * 1000) / 1000;
    this.opts.endUndo?.();
    this.opts.onChange?.();
    this.draw();
    this.opts.onStatus?.("Intermission camera set from viewport");
  }

  lookCameraAt(target = { x: 0, y: 0, z: 0 }) {
    const data = this.#data();
    if (!data) return;
    const c = data.layout.camera;
    const dx = target.x - c.x;
    const dy = target.y - c.y;
    const dz = target.z - c.z;
    const horiz = Math.hypot(dx, dz);
    if (horiz < 1e-4 && Math.abs(dy) < 1e-4) return;
    this.opts.beginUndo?.();
    c.yaw = Math.round(Math.atan2(dx, dz) * 1000) / 1000;
    c.pitch = Math.round(imClampPitch(Math.atan2(dy, horiz)) * 1000) / 1000;
    this.opts.endUndo?.();
    this.opts.onChange?.();
    this.draw();
  }

  focusObject() {
    const orb = this.orbit();
    const points = [];
    if (this.isLayout()) {
      const data = this.#data();
      if (data) {
        if (this.layoutSelected === "camera") {
          const c = data.layout.camera;
          orb.target = { x: c.x, y: c.y, z: c.z };
          this.opts.onViewChanged?.();
          this.draw();
          return true;
        }
        const keys =
          this.layoutSelected && IM_MODEL_KEYS.includes(this.layoutSelected)
            ? [this.layoutSelected]
            : IM_MODEL_KEYS;
        for (const key of keys) {
          const pl = data.layout.placements[key];
          const m = data.models[key];
          if (m?.verts?.length) {
            for (const v of m.verts) points.push(imTransformVert(v, pl));
          } else if (pl) {
            points.push({ x: pl.x - 6, y: pl.y, z: pl.z - 6 });
            points.push({ x: pl.x + 6, y: pl.y + 6, z: pl.z + 6 });
          }
        }
      }
    } else {
      const mesh = this.#mesh();
      const sel = this.selectedVerts.filter((i) => mesh.verts[i]);
      const src = sel.length ? sel.map((i) => mesh.verts[i]) : mesh.verts;
      for (const v of src) points.push(v);
    }

    if (!points.length) {
      orb.target = { x: 0, y: 0, z: 0 };
      this.opts.onViewChanged?.();
      this.draw();
      return true;
    }

    let minx = Infinity,
      miny = Infinity,
      minz = Infinity;
    let maxx = -Infinity,
      maxy = -Infinity,
      maxz = -Infinity;
    for (const v of points) {
      minx = Math.min(minx, v.x);
      miny = Math.min(miny, v.y);
      minz = Math.min(minz, v.z);
      maxx = Math.max(maxx, v.x);
      maxy = Math.max(maxy, v.y);
      maxz = Math.max(maxz, v.z);
    }
    const box = {
      x: minx,
      y: miny,
      z: minz,
      sx: Math.max(4, maxx - minx),
      sy: Math.max(4, maxy - miny),
      sz: Math.max(4, maxz - minz),
    };
    const center = aabbCenter(box);
    const { forward, right, up } = lookVectors(orb.yaw, orb.pitch);
    const w = this.cssW;
    const h = this.cssH;
    const focal = Math.min(w, h) * 0.9;
    const pad = 0.8;
    const halfW = Math.max(1, w * 0.5 * pad);
    const halfH = Math.max(1, h * 0.5 * pad);

    let frameDist = 16;
    for (let i = 0; i < 8; i++) {
      const c = cornerWorld(box, i);
      const rx = c.x - center.x;
      const ry = c.y - center.y;
      const rz = c.z - center.z;
      const cx = rx * right.x + ry * right.y + rz * right.z;
      const cy = rx * up.x + ry * up.y + rz * up.z;
      const cz = rx * forward.x + ry * forward.y + rz * forward.z;
      frameDist = Math.max(frameDist, (Math.abs(cx) * focal) / halfW - cz);
      frameDist = Math.max(frameDist, (Math.abs(cy) * focal) / halfH - cz);
      frameDist = Math.max(frameDist, 4 - cz);
    }

    orb.target = { x: center.x, y: center.y, z: center.z };
    orb.dist = imClampOrbitDist(frameDist);
    this.opts.onViewChanged?.();
    this.draw();
    return true;
  }

  // ---- Input & Hit Testing ----

  #eventPos(e) {
    const rect = this.canvas.getBoundingClientRect();
    return {
      x: ((e.clientX - rect.left) / rect.width) * this.cssW,
      y: ((e.clientY - rect.top) / rect.height) * this.cssH,
    };
  }

  #selectionAnchor() {
    if (this.isLayout()) {
      const data = this.#data();
      if (!data || !this.layoutSelected) return null;
      if (this.layoutSelected === "camera") {
        const c = data.layout.camera;
        return { v: { x: c.x, y: c.y, z: c.z }, layoutKey: "camera" };
      }
      const pl = data.layout.placements[this.layoutSelected];
      if (!pl) return null;
      return { v: { x: pl.x, y: pl.y, z: pl.z }, layoutKey: this.layoutSelected };
    }
    const mesh = this.#mesh();
    const selected = this.selectedVerts.filter((i) => mesh.verts[i]);
    if (!selected.length) return null;
    if (selected.length === 1) {
      const i = selected[0];
      return { v: mesh.verts[i], indices: selected };
    }
    let x = 0,
      y = 0,
      z = 0;
    for (const i of selected) {
      x += mesh.verts[i].x;
      y += mesh.verts[i].y;
      z += mesh.verts[i].z;
    }
    const n = selected.length;
    return { v: { x: x / n, y: y / n, z: z / n }, indices: selected };
  }

  #hitVert(mx, my, verts) {
    const cam = this.#cam();
    let best = -1;
    let bestD = IM_VERT_HIT;
    verts.forEach((v, i) => {
      const p = projectPoint(v, cam, this.cssW, this.cssH);
      if (!p.ok) return;
      const d = Math.hypot(mx - p.sx, my - p.sy);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    });
    return best;
  }

  #hitLine(mx, my, mesh) {
    const cam = this.#cam();
    let best = -1;
    let bestD = IM_LINE_HIT;
    mesh.lines.forEach(([ia, ib], i) => {
      const a = mesh.verts[ia];
      const b = mesh.verts[ib];
      if (!a || !b) return;
      const pl = projectLine(a, b, cam, this.cssW, this.cssH);
      if (!pl) return;
      const d = distPointToSegment2d(mx, my, pl.ax, pl.ay, pl.bx, pl.by);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    });
    return best;
  }

  #hitLayoutTarget(mx, my) {
    const data = this.#data();
    if (!data) return null;
    const cam = this.#cam();
    let bestKey = null;
    let bestD = 12;

    // Check camera origin & frustum segments
    const ic = data.layout.camera;
    const cp = projectPoint(ic, cam, this.cssW, this.cssH);
    if (cp.ok) {
      const d = Math.hypot(mx - cp.sx, my - cp.sy);
      if (d < bestD) {
        bestD = d;
        bestKey = "camera";
      }
    }
    for (const [a, b] of imCameraFrustumSegs(ic)) {
      const pl = projectLine(a, b, cam, this.cssW, this.cssH);
      if (!pl) continue;
      const d = distPointToSegment2d(mx, my, pl.ax, pl.ay, pl.bx, pl.by);
      if (d < bestD) {
        bestD = d;
        bestKey = "camera";
      }
    }

    // Check each model (origin, lines, or placeholder)
    for (const key of IM_MODEL_KEYS) {
      const pl = data.layout.placements[key];
      const m = data.models[key];
      if (!pl) continue;
      const op = projectPoint(pl, cam, this.cssW, this.cssH);
      if (op.ok) {
        const d = Math.hypot(mx - op.sx, my - op.sy);
        if (d < bestD) {
          bestD = d;
          bestKey = key;
        }
      }
      if (m?.verts?.length && m?.lines?.length) {
        const worldV = m.verts.map((v) => imTransformVert(v, pl));
        for (const [ia, ib] of m.lines) {
          const a = worldV[ia];
          const b = worldV[ib];
          if (!a || !b) continue;
          const seg = projectLine(a, b, cam, this.cssW, this.cssH);
          if (!seg) continue;
          const d = distPointToSegment2d(mx, my, seg.ax, seg.ay, seg.bx, seg.by);
          if (d < bestD) {
            bestD = d;
            bestKey = key;
          }
        }
      } else {
        for (const [a, b] of imPlaceholderSegs(pl)) {
          const seg = projectLine(a, b, cam, this.cssW, this.cssH);
          if (!seg) continue;
          const d = distPointToSegment2d(mx, my, seg.ax, seg.ay, seg.bx, seg.by);
          if (d < bestD) {
            bestD = d;
            bestKey = key;
          }
        }
      }
    }
    return bestKey;
  }

  #onWheel(e) {
    if (!this.enabled) return;
    e.preventDefault();
    if (!this.isLayout() && (e.ctrlKey || e.metaKey)) {
      this.scaleSelectionByWheel(e.deltaY, e.shiftKey);
      return;
    }
    const orb = this.orbit();
    orb.dist = imClampOrbitDist(orb.dist * (e.deltaY > 0 ? 1.1 : 1 / 1.1));
    this.opts.onViewChanged?.();
    this.draw();
  }

  #selectVert(i, additive) {
    if (i < 0) this.selectedVerts = [];
    else if (additive) {
      const idx = this.selectedVerts.indexOf(i);
      if (idx >= 0) this.selectedVerts.splice(idx, 1);
      else this.selectedVerts.push(i);
    } else {
      this.selectedVerts = [i];
    }
    this.selectedLines = [];
    this.opts.onSelect?.();
  }

  #selectVerts(indices, additive) {
    if (additive) {
      for (const i of indices) {
        if (!this.selectedVerts.includes(i)) this.selectedVerts.push(i);
      }
    } else {
      this.selectedVerts = [...indices];
    }
    this.selectedLines = [];
    this.opts.onSelect?.();
  }

  #selectLine(i, additive) {
    if (i < 0) this.selectedLines = [];
    else if (additive) {
      const idx = this.selectedLines.indexOf(i);
      if (idx >= 0) this.selectedLines.splice(idx, 1);
      else this.selectedLines.push(i);
    } else {
      this.selectedLines = [i];
    }
    this.selectedVerts = [];
    this.opts.onSelect?.();
  }

  #spawnExtrudeForDrag(sourceIndices, targetPos2d = null, axes = null) {
    const mesh = this.#mesh();
    const sel = [...new Set(sourceIndices.filter((i) => mesh.verts[i]))].sort((a, b) => a - b);
    if (!sel.length) return null;
    const selSet = new Set(sel);
    const internalEdges = mesh.lines.filter(([a, b]) => selSet.has(a) && selSet.has(b));
    if (mesh.verts.length + sel.length > IM_MAX_VERTS) {
      this.opts.onStatus?.(`Would exceed vertex cap (${IM_MAX_VERTS})`, true);
      return null;
    }
    if (mesh.lines.length + sel.length + internalEdges.length > IM_MAX_LINES) {
      this.opts.onStatus?.(`Would exceed line cap (${IM_MAX_LINES})`, true);
      return null;
    }
    this.opts.beginUndo?.();
    const map = new Map();
    const newVerts = [];
    for (const idx of sel) {
      const v = mesh.verts[idx];
      const nv = { x: v.x, y: v.y, z: v.z };
      if (targetPos2d && axes && sel.length === 1) {
        nv[axes.u] = imClampCoord(targetPos2d.u, this.snap);
        nv[axes.v] = imClampCoord(targetPos2d.v, this.snap);
      }
      const ni = mesh.verts.length;
      mesh.verts.push(nv);
      map.set(idx, ni);
      newVerts.push(ni);
      this.#tryAddLine(mesh, idx, ni);
    }
    for (const [a, b] of internalEdges) {
      this.#tryAddLine(mesh, map.get(a), map.get(b));
    }
    this.selectedVerts = newVerts;
    this.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
    return newVerts;
  }

  /** Called by ortho panes for Ctrl-drag vertex+line creation. */
  ctrlExtrudeForOrtho(sourceIndices, targetPos2d = null, axes = null) {
    return this.#spawnExtrudeForDrag(sourceIndices, targetPos2d, axes);
  }

  /**
   * Merge any dragged vertices that land on another vertex (same 3D coords).
   * Remaps lines to the surviving vertex, removes self-loops (including any
   * connecting line between merged vertices), and deduplicates lines.
   */
  mergeCoincidentVerts(draggedIndices) {
    if (this.isLayout()) return 0;
    const mesh = this.#mesh();
    const nv = mesh.verts.length;
    if (nv < 2 || !draggedIndices?.length) return 0;

    const dragged = new Set(draggedIndices.filter((i) => i >= 0 && i < nv));
    if (!dragged.size) return 0;

    const EPS = 0.01;
    const samePos = (a, b) =>
      Math.abs(a.x - b.x) < EPS && Math.abs(a.y - b.y) < EPS && Math.abs(a.z - b.z) < EPS;

    const remap = new Array(nv);
    for (let i = 0; i < nv; i++) remap[i] = i;

    const removed = new Set();
    for (const i of dragged) {
      const vi = mesh.verts[i];
      let target = -1;
      for (let j = 0; j < nv; j++) {
        if (j === i || dragged.has(j) || removed.has(j)) continue;
        if (samePos(vi, mesh.verts[j])) {
          target = j;
          break;
        }
      }
      if (target < 0) {
        for (let j = 0; j < i; j++) {
          if (removed.has(j)) continue;
          if (samePos(vi, mesh.verts[j])) {
            target = j;
            break;
          }
        }
      }
      if (target >= 0) {
        remap[i] = target;
        removed.add(i);
      }
    }

    if (!removed.size) return 0;

    const newVerts = [];
    const oldToNew = new Array(nv).fill(-1);
    for (let i = 0; i < nv; i++) {
      if (!removed.has(i)) {
        oldToNew[i] = newVerts.length;
        newVerts.push(mesh.verts[i]);
      }
    }
    const resolve = (idx) => {
      let cur = idx;
      while (remap[cur] !== cur) cur = remap[cur];
      return oldToNew[cur];
    };

    const newLines = [];
    const seen = new Set();
    for (const [a, b] of mesh.lines) {
      const na = resolve(a);
      const nb = resolve(b);
      if (na < 0 || nb < 0 || na === nb) continue;
      const lo = Math.min(na, nb);
      const hi = Math.max(na, nb);
      const key = `${lo},${hi}`;
      if (seen.has(key)) continue;
      seen.add(key);
      newLines.push([lo, hi]);
    }

    mesh.verts = newVerts;
    mesh.lines = newLines;
    this.selectedVerts = [
      ...new Set(this.selectedVerts.map(resolve).filter((i) => i >= 0 && i < newVerts.length)),
    ];
    this.selectedLines = [];
    this.hoverVert = -1;
    this.hoverLine = -1;

    const count = removed.size;
    this.opts.onChange?.();
    this.opts.onSelect?.();
    this.opts.onStatus?.(`Merged ${count} vert${count === 1 ? "" : "s"}`);
    return count;
  }

  #startGizmoDrag(gizmoHit, prim, p, ctrlExtrude = false) {
    if (this.isLayout()) {
      this.opts.beginUndo?.();
      this.drag = {
        kind: gizmoHit.kind,
        axis: gizmoHit.axis,
        plane: gizmoHit.plane,
        planeN: gizmoHit.planeN,
        grab: gizmoHit.world,
        gizmoAxisLen: gizmoHit.gizmoAxisLen ?? GIZMO_FALLBACK_LEN,
        layoutKey: prim.layoutKey,
        orig: { x: prim.v.x, y: prim.v.y, z: prim.v.z },
        start: p,
      };
    } else {
      let indices = prim.indices;
      if (ctrlExtrude) {
        const created = this.#spawnExtrudeForDrag(prim.indices);
        if (!created) return false;
        indices = created;
      } else {
        this.opts.beginUndo?.();
      }
      const mesh = this.#mesh();
      this.drag = {
        kind: gizmoHit.kind,
        axis: gizmoHit.axis,
        plane: gizmoHit.plane,
        planeN: gizmoHit.planeN,
        grab: gizmoHit.world,
        gizmoAxisLen: gizmoHit.gizmoAxisLen ?? GIZMO_FALLBACK_LEN,
        origs: indices.map((i) => ({
          i,
          x: mesh.verts[i].x,
          y: mesh.verts[i].y,
          z: mesh.verts[i].z,
        })),
        orig: { x: prim.v.x, y: prim.v.y, z: prim.v.z },
        start: p,
      };
    }
    return true;
  }

  #onDown(e) {
    if (!this.enabled) return;
    this.finishScaleSession();
    this.canvas.focus();
    const p = this.#eventPos(e);

    if (e.button === 2 && e.altKey) {
      this.drag = { kind: "zoom", last: p };
      this.canvas.setPointerCapture(e.pointerId);
      return;
    }
    if (e.button === 1) {
      this.drag = { kind: "pan", last: p };
      this.canvas.setPointerCapture(e.pointerId);
      return;
    }
    if (e.button === 2) {
      this.drag = { kind: "orbit", last: p };
      this.canvas.setPointerCapture(e.pointerId);
      return;
    }
    if (e.button !== 0) return;
    if (e.altKey) {
      e.preventDefault();
      this.drag = { kind: "orbit", last: p };
      this.canvas.setPointerCapture(e.pointerId);
      return;
    }

    const prim = this.#selectionAnchor();
    const cam = this.#cam();
    const ctrl = e.ctrlKey || e.metaKey;
    if (prim) {
      const gizmoHit = hitTranslateGizmo(prim.v, cam, this.cssW, this.cssH, p.x, p.y);
      if (gizmoHit) {
        if (this.#startGizmoDrag(gizmoHit, prim, p, !this.isLayout() && ctrl)) {
          this.canvas.setPointerCapture(e.pointerId);
        }
        return;
      }
    }

    if (this.isLayout()) {
      const hit = this.#hitLayoutTarget(p.x, p.y);
      this.layoutSelected = hit;
      this.drag = { kind: "select" };
      this.canvas.setPointerCapture(e.pointerId);
      this.opts.onSelect?.();
      this.draw();
      return;
    }

    const mesh = this.#mesh();
    const vi = this.#hitVert(p.x, p.y, mesh.verts);
    if (vi >= 0) {
      if (ctrl) {
        const sources = this.selectedVerts.includes(vi) ? this.selectedVerts : [vi];
        const created = this.#spawnExtrudeForDrag(sources);
        if (created) {
          const { forward } = lookVectors(cam.yaw, cam.pitch);
          const anchor = { ...mesh.verts[created[0]] };
          this.drag = {
            kind: "plane",
            plane: "free",
            planeN: forward,
            grab: anchor,
            origs: created.map((i) => ({ i, ...mesh.verts[i] })),
            orig: anchor,
            start: p,
          };
          this.canvas.setPointerCapture(e.pointerId);
          this.draw();
        }
        return;
      }
      this.#selectVert(vi, e.shiftKey);
      this.drag = { kind: "select" };
      this.canvas.setPointerCapture(e.pointerId);
      this.draw();
      return;
    }

    const li = this.#hitLine(p.x, p.y, mesh);
    if (li >= 0) {
      this.#selectLine(li, e.shiftKey);
      this.drag = { kind: "select" };
      this.canvas.setPointerCapture(e.pointerId);
      this.draw();
      return;
    }

    this.drag = { kind: "box", start: p, end: p, additive: e.shiftKey };
    this.canvas.setPointerCapture(e.pointerId);
  }

  #onMove(e) {
    if (!this.enabled) return;
    const p = this.#eventPos(e);
    const cam = this.#cam();

    if (!this.drag) {
      const prim = this.#selectionAnchor();
      if (this.isLayout()) {
        this.hoverGizmo = prim ? hitTranslateGizmo(prim.v, cam, this.cssW, this.cssH, p.x, p.y) : null;
        this.hoverLayoutKey = this.hoverGizmo ? null : this.#hitLayoutTarget(p.x, p.y);
        this.hoverVert = -1;
        this.hoverLine = -1;
      } else {
        const mesh = this.#mesh();
        this.hoverVert = this.#hitVert(p.x, p.y, mesh.verts);
        this.hoverGizmo =
          prim && this.hoverVert < 0
            ? hitTranslateGizmo(prim.v, cam, this.cssW, this.cssH, p.x, p.y)
            : null;
        this.hoverLine = this.hoverGizmo || this.hoverVert >= 0 ? -1 : this.#hitLine(p.x, p.y, mesh);
        this.hoverLayoutKey = null;
      }
      this.draw();
      return;
    }

    const orb = this.orbit();
    if (this.drag.kind === "orbit") {
      const dx = p.x - this.drag.last.x;
      const dy = p.y - this.drag.last.y;
      this.drag.last = p;
      orb.yaw += dx * 0.01;
      orb.pitch = Math.max(-1.4, Math.min(1.4, orb.pitch - dy * 0.01));
      this.opts.onViewChanged?.();
      this.draw();
      return;
    }
    if (this.drag.kind === "pan") {
      const dx = p.x - this.drag.last.x;
      const dy = p.y - this.drag.last.y;
      this.drag.last = p;
      const focal = Math.min(this.cssW, this.cssH) * 0.9;
      const scale = orb.dist / focal;
      const { right, up } = lookVectors(orb.yaw, orb.pitch);
      const t = orb.target;
      t.x += (-right.x * dx + up.x * dy) * scale;
      t.y += (-right.y * dx + up.y * dy) * scale;
      t.z += (-right.z * dx + up.z * dy) * scale;
      this.opts.onViewChanged?.();
      this.draw();
      return;
    }
    if (this.drag.kind === "zoom") {
      const dx = p.x - this.drag.last.x;
      const dy = p.y - this.drag.last.y;
      this.drag.last = p;
      const delta = dx + dy;
      if (delta) orb.dist = imClampOrbitDist(orb.dist * Math.exp(-delta * IM_ZOOM_K));
      this.opts.onViewChanged?.();
      this.draw();
      return;
    }
    if (this.drag.kind === "box") {
      this.drag.end = p;
      this.draw();
      return;
    }
    if (this.drag.kind === "axis") {
      const delta = gizmoAxisDragDelta(
        p,
        this.drag.grab,
        this.drag.axis,
        this.drag.start,
        this.drag.gizmoAxisLen ?? GIZMO_FALLBACK_LEN,
        cam,
        this.cssW,
        this.cssH,
        false
      );
      if (delta == null) return;
      if (this.isLayout()) {
        const data = this.#data();
        const obj =
          this.drag.layoutKey === "camera"
            ? data?.layout?.camera
            : data?.layout?.placements?.[this.drag.layoutKey];
        if (!obj) return;
        obj[this.drag.axis] = imClampLayoutPos(this.drag.orig[this.drag.axis] + delta, this.layoutSnap);
        this.opts.onChange?.();
        this.draw();
      } else {
        const mesh = this.#mesh();
        for (const o of this.drag.origs) {
          mesh.verts[o.i][this.drag.axis] = imClampCoord(o[this.drag.axis] + delta, this.snap);
        }
        this.opts.onChange?.();
        this.draw();
      }
      return;
    }
    if (this.drag.kind === "plane") {
      const ray = screenRay(p.x, p.y, cam, this.cssW, this.cssH);
      const hit = intersectPlane(ray.origin, ray.dir, this.drag.grab, this.drag.planeN);
      if (!hit) return;
      let dx = hit.point.x - this.drag.grab.x;
      let dy = hit.point.y - this.drag.grab.y;
      let dz = hit.point.z - this.drag.grab.z;
      if (this.drag.plane === "xy") dz = 0;
      else if (this.drag.plane === "xz") dy = 0;
      else if (this.drag.plane === "yz") dx = 0;

      if (this.isLayout()) {
        const data = this.#data();
        const obj =
          this.drag.layoutKey === "camera"
            ? data?.layout?.camera
            : data?.layout?.placements?.[this.drag.layoutKey];
        if (!obj) return;
        obj.x = imClampLayoutPos(this.drag.orig.x + dx, this.layoutSnap);
        obj.y = imClampLayoutPos(this.drag.orig.y + dy, this.layoutSnap);
        obj.z = imClampLayoutPos(this.drag.orig.z + dz, this.layoutSnap);
        this.opts.onChange?.();
        this.draw();
      } else {
        const mesh = this.#mesh();
        for (const o of this.drag.origs) {
          mesh.verts[o.i].x = imClampCoord(o.x + dx, this.snap);
          mesh.verts[o.i].y = imClampCoord(o.y + dy, this.snap);
          mesh.verts[o.i].z = imClampCoord(o.z + dz, this.snap);
        }
        this.opts.onChange?.();
        this.draw();
      }
    }
  }

  #boxRect() {
    const a = this.drag.start;
    const b = this.drag.end;
    const x0 = Math.min(a.x, b.x);
    const y0 = Math.min(a.y, b.y);
    const x1 = Math.max(a.x, b.x);
    const y1 = Math.max(a.y, b.y);
    return { x0, y0, x1, y1, w: x1 - x0, h: y1 - y0 };
  }

  #vertsInBox(rect) {
    const mesh = this.#mesh();
    const cam = this.#cam();
    const hits = [];
    mesh.verts.forEach((v, i) => {
      const p = projectPoint(v, cam, this.cssW, this.cssH);
      if (!p.ok) return;
      if (p.sx >= rect.x0 && p.sx <= rect.x1 && p.sy >= rect.y0 && p.sy <= rect.y1) hits.push(i);
    });
    return hits;
  }

  #finishBox() {
    const rect = this.#boxRect();
    const additive = this.drag.additive;
    if (rect.w < IM_BOX_CLICK && rect.h < IM_BOX_CLICK) {
      if (!additive) {
        this.selectedVerts = [];
        this.selectedLines = [];
        this.opts.onSelect?.();
      }
      return;
    }
    this.#selectVerts(this.#vertsInBox(rect), additive);
  }

  #onUp(e) {
    if (!this.enabled) return;
    const orbitEnded =
      this.drag?.kind === "orbit" || this.drag?.kind === "zoom" || this.drag?.kind === "pan";
    if (this.drag?.kind === "box") this.#finishBox();
    if (this.drag?.kind === "axis" || this.drag?.kind === "plane") {
      if (!this.isLayout() && this.drag.origs?.length) {
        this.mergeCoincidentVerts(this.drag.origs.map((o) => o.i));
      }
      this.opts.endUndo?.();
    }
    this.drag = null;
    if (orbitEnded) this.opts.onViewChanged?.();
    try {
      this.canvas.releasePointerCapture(e.pointerId);
    } catch {
      /* ignore */
    }
    this.draw();
  }

  // ---- Drawing ----

  #strokeSeg(ctx, cam, w, h, p0, p1, col, width = 1) {
    const seg = projectLine(p0, p1, cam, w, h);
    if (!seg) return;
    ctx.strokeStyle = col;
    ctx.lineWidth = width;
    ctx.beginPath();
    ctx.moveTo(seg.ax, seg.ay);
    ctx.lineTo(seg.bx, seg.by);
    ctx.stroke();
  }

  #drawGrid(ctx, cam, w, h, halfExtent, step) {
    for (let i = -halfExtent; i <= halfExtent; i += step) {
      const isAxis = i === 0;
      const col = isAxis ? "#465066" : "#222834";
      this.#strokeSeg(ctx, cam, w, h, { x: i, y: 0, z: -halfExtent }, { x: i, y: 0, z: halfExtent }, col);
      this.#strokeSeg(ctx, cam, w, h, { x: -halfExtent, y: 0, z: i }, { x: halfExtent, y: 0, z: i }, col);
    }
    // Forward (+Z) arrow
    const tipZ = halfExtent * 0.25;
    const col = "#d4a017";
    this.#strokeSeg(ctx, cam, w, h, { x: 0, y: 0.1, z: 0 }, { x: 0, y: 0.1, z: tipZ }, col, 1.5);
    const lbl = projectPoint({ x: 0, y: 0.5, z: tipZ + step * 0.3 }, cam, w, h);
    if (lbl.ok) {
      ctx.fillStyle = col;
      ctx.font = "11px Segoe UI, sans-serif";
      ctx.fillText("+Z", lbl.sx - 8, lbl.sy);
    }
  }

  #drawLayout(ctx, cam, w, h) {
    const data = this.#data();
    if (!data) return;
    this.#drawGrid(ctx, cam, w, h, 128, 16);

    const doc = this.opts.getDoc?.();

    for (const key of IM_MODEL_KEYS) {
      const pl = data.layout.placements[key];
      const m = data.models[key];
      if (!pl) continue;
      const sel = this.layoutSelected === key;
      const ho = this.hoverLayoutKey === key;
      const isCrater = key === "craters";
      const baseCol = isCrater ? "#c79e6b" : "#6ec4a8";
      const col = sel ? "#f2d36b" : ho ? "#ffffff" : baseCol;
      const lw = sel ? 2.2 : ho ? 1.8 : 1.3;

      if (m?.verts?.length && m?.lines?.length) {
        const worldV = m.verts.map((v) => imTransformVert(v, pl));
        for (const [ia, ib] of m.lines) {
          const a = worldV[ia];
          const b = worldV[ib];
          if (!a || !b) continue;
          this.#strokeSeg(ctx, cam, w, h, a, b, col, lw);
        }
      } else {
        ctx.setLineDash([4, 3]);
        for (const [a, b] of imPlaceholderSegs(pl)) {
          this.#strokeSeg(ctx, cam, w, h, a, b, col, sel ? 1.8 : 1.1);
        }
        ctx.setLineDash([]);
      }

      // Origin dot & label
      const op = projectPoint(pl, cam, w, h);
      if (op.ok) {
        ctx.fillStyle = col;
        ctx.beginPath();
        ctx.arc(op.sx, op.sy, sel ? 4.5 : 3, 0, Math.PI * 2);
        ctx.fill();
        ctx.font = sel ? "bold 11px Segoe UI, sans-serif" : "11px Segoe UI, sans-serif";
        ctx.fillText(imModelShortLabel(key, doc), op.sx + 6, op.sy - 5);
      }
    }

    // Draw intermission camera frustum
    const ic = data.layout.camera;
    const camSel = this.layoutSelected === "camera";
    const camHo = this.hoverLayoutKey === "camera";
    const camCol = camSel ? "#f2d36b" : camHo ? "#ffffff" : "#5cb8ff";
    for (const [a, b] of imCameraFrustumSegs(ic, 28)) {
      this.#strokeSeg(ctx, cam, w, h, a, b, camCol, camSel ? 2.2 : 1.5);
    }
    const cp = projectPoint(ic, cam, w, h);
    if (cp.ok) {
      ctx.fillStyle = camCol;
      ctx.beginPath();
      ctx.arc(cp.sx, cp.sy, camSel ? 5.5 : 4, 0, Math.PI * 2);
      ctx.fill();
      ctx.font = camSel ? "bold 11px Segoe UI, sans-serif" : "11px Segoe UI, sans-serif";
      ctx.fillText("CAMERA", cp.sx + 7, cp.sy - 6);
    }

    const prim = this.#selectionAnchor();
    if (prim) {
      drawTranslateGizmo(ctx, prim.v, cam, w, h, { hoverGizmo: this.hoverGizmo, drag: this.drag });
    }
  }

  #drawModel(ctx, cam, w, h) {
    const mesh = this.#mesh();
    this.#drawGrid(ctx, cam, w, h, 32, 4);

    let shownVerts = this.selectedVerts;
    if (this.drag?.kind === "box") {
      const r = this.#boxRect();
      if (r.w >= IM_BOX_CLICK || r.h >= IM_BOX_CLICK) {
        const hits = this.#vertsInBox(r);
        shownVerts = this.drag.additive ? [...new Set([...this.selectedVerts, ...hits])] : hits;
      }
    }

    mesh.lines.forEach(([ia, ib], i) => {
      const a = mesh.verts[ia];
      const b = mesh.verts[ib];
      if (!a || !b) return;
      const sel = this.selectedLines.includes(i);
      const ho = i === this.hoverLine;
      const col = sel ? "#f2d36b" : ho ? "#ffffff" : "#c8ccd4";
      this.#strokeSeg(ctx, cam, w, h, a, b, col, sel ? 2.5 : ho ? 2 : 1.4);
    });

    mesh.verts.forEach((v, i) => {
      const pr = projectPoint(v, cam, w, h);
      if (!pr.ok) return;
      const sel = shownVerts.includes(i);
      const ho = i === this.hoverVert;
      ctx.fillStyle = sel ? "#d4a017" : ho ? "#fff" : "#6ec4a8";
      const r = sel || ho ? 5 : 3.5;
      ctx.beginPath();
      ctx.arc(pr.sx, pr.sy, r, 0, Math.PI * 2);
      ctx.fill();
    });

    const prim = this.#selectionAnchor();
    if (prim) {
      drawTranslateGizmo(ctx, prim.v, cam, w, h, { hoverGizmo: this.hoverGizmo, drag: this.drag });
    }

    if (this.drag?.kind === "box") {
      const r = this.#boxRect();
      ctx.fillStyle = "rgba(212, 160, 23, 0.12)";
      ctx.fillRect(r.x0, r.y0, r.w, r.h);
      ctx.strokeStyle = "#d4a017";
      ctx.lineWidth = 1;
      ctx.setLineDash([4, 3]);
      ctx.strokeRect(r.x0 + 0.5, r.y0 + 0.5, r.w, r.h);
      ctx.setLineDash([]);
    }

    ctx.fillStyle = "#8b91a0";
    ctx.font = "11px Segoe UI, sans-serif";
    ctx.fillText("Perspective", 8, 16);
  }

  draw() {
    if (!this.enabled) return;
    const ctx = this.ctx;
    const w = this.cssW;
    const h = this.cssH;
    if (!w || !h) return;
    ctx.fillStyle = "#0a0a0c";
    ctx.fillRect(0, 0, w, h);
    const cam = this.#cam();
    if (this.isLayout()) this.#drawLayout(ctx, cam, w, h);
    else this.#drawModel(ctx, cam, w, h);
  }
}

/** Preview screen heights. The BBC picture sets the focal length; a shorter one sees less. */
const IM_PREVIEW_H = { bbc: 224, cpc: 168, a2e: 160, zx: 160, c64: 168 };
/**
 * Per machine: picture width in pixels, pixel aspect (width/height), and the scale of the BBC picture
 * (160 wide pixels by 224 lines) onto it. The CPC cuts the BBC view; the Apple IIe card squeezes the
 * whole BBC picture into 140 fat pixels (a fat pixel is 1.83 lines wide) by 160 lines under its caption.
 * The ZX Spectrum map is the BBC picture at 0.8 in square pixels: 256 x 160 (192 - 32 lines under the
 * caption), 1bpp (tools/zx_genmenu.py).
 * The C64 map is 160 x 168 wide MCM pixels (200 - 32 lines under the caption), matching the CPC crop.
 */
const IM_PREVIEW_GEOM = {
  bbc: { w: 160, par: 2, sx: 1, sy: 1 },
  cpc: { w: 160, par: 2, sx: 1, sy: 1 },
  a2e: { w: 140, par: 256 / 140, sx: 140 / 160, sy: 160 / 224 },
  zx: { w: 256, par: 1, sx: 1.6, sy: 0.8 },
  c64: { w: 160, par: 2, sx: 1, sy: 1 },
};

/**
 * Live perspective preview from the positioned intermission camera.
 * Renders 160 wide pixels (2:1 PAR = 320 display) by 224 (BBC) or 168 (CPC)
 * lines, non-AA Bresenham: red craters, green bases on black, as in the game.
 * CPC is the BBC view with equal strips cut from the top and bottom.
 */
export class IntermissionPreviewView {
  constructor(canvas, opts) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.opts = opts;
    this.w = 160;
    this.geom = IM_PREVIEW_GEOM.bbc;
    this.drag = null;
    this.setMachine("bbc");

    canvas.addEventListener("pointerdown", (e) => {
      if (e.button !== 0) return;
      const data = this.opts.getIntermission?.();
      if (!data) return;
      this.opts.beginUndo?.();
      this.drag = {
        x: e.clientX,
        y: e.clientY,
        yaw: data.layout.camera.yaw,
        pitch: data.layout.camera.pitch,
      };
      canvas.setPointerCapture(e.pointerId);
    });
    canvas.addEventListener("pointermove", (e) => {
      if (!this.drag) return;
      const data = this.opts.getIntermission?.();
      if (!data) return;
      const dx = e.clientX - this.drag.x;
      const dy = e.clientY - this.drag.y;
      data.layout.camera.yaw = Math.round((this.drag.yaw + dx * 0.008) * 1000) / 1000;
      data.layout.camera.pitch = Math.round(imClampPitch(this.drag.pitch - dy * 0.008) * 1000) / 1000;
      this.opts.onChange?.();
    });
    const end = (e) => {
      if (!this.drag) return;
      this.drag = null;
      this.opts.endUndo?.();
      try {
        canvas.releasePointerCapture(e.pointerId);
      } catch {
        /* ignore */
      }
    };
    canvas.addEventListener("pointerup", end);
    canvas.addEventListener("pointerleave", end);
  }

  /** "bbc", "cpc", "a2e", "zx" or "c64". Resizes the picture; call draw() after. */
  setMachine(machine) {
    this.machine = IM_PREVIEW_H[machine] ? machine : "bbc";
    this.h = IM_PREVIEW_H[this.machine];
    this.geom = IM_PREVIEW_GEOM[this.machine];
    this.w = this.geom.w;
    this.canvas.width = this.w;
    this.canvas.height = this.h;
    this.canvas.style.aspectRatio = `${this.w * this.geom.par} / ${this.h}`;
    this.canvas.classList.toggle("cpc", this.machine === "cpc");
    this.canvas.classList.toggle("a2e", this.machine === "a2e");
    this.canvas.classList.toggle("zx", this.machine === "zx");
    this.canvas.classList.toggle("c64", this.machine === "c64");
    this.img = this.ctx.createImageData(this.w, this.h);
  }

  #plotLine(data, x0, y0, x1, y1, r, g, b) {
    const w = this.w;
    const h = this.h;
    x0 = Math.round(x0);
    y0 = Math.round(y0);
    x1 = Math.round(x1);
    y1 = Math.round(y1);
    // Clip to viewport bounds (Cohen-Sutherland) so off-screen segments don't iterate wildly.
    const INSIDE = 0,
      LEFT = 1,
      RIGHT = 2,
      BOTTOM = 4,
      TOP = 8;
    const code = (x, y) =>
      (x < 0 ? LEFT : x >= w ? RIGHT : INSIDE) | (y < 0 ? TOP : y >= h ? BOTTOM : INSIDE);
    let c0 = code(x0, y0);
    let c1 = code(x1, y1);
    while (true) {
      if (!(c0 | c1)) break;
      if (c0 & c1) return;
      const out = c0 || c1;
      let x = 0,
        y = 0;
      if (out & TOP) {
        x = x0 + ((x1 - x0) * (0 - y0)) / (y1 - y0);
        y = 0;
      } else if (out & BOTTOM) {
        x = x0 + ((x1 - x0) * (h - 1 - y0)) / (y1 - y0);
        y = h - 1;
      } else if (out & RIGHT) {
        y = y0 + ((y1 - y0) * (w - 1 - x0)) / (x1 - x0);
        x = w - 1;
      } else {
        y = y0 + ((y1 - y0) * (0 - x0)) / (x1 - x0);
        x = 0;
      }
      if (out === c0) {
        x0 = Math.round(x);
        y0 = Math.round(y);
        c0 = code(x0, y0);
      } else {
        x1 = Math.round(x);
        y1 = Math.round(y);
        c1 = code(x1, y1);
      }
    }

    let dx = Math.abs(x1 - x0);
    let dy = Math.abs(y1 - y0);
    const sx = x0 < x1 ? 1 : -1;
    const sy = y0 < y1 ? 1 : -1;
    let err = dx - dy;
    while (true) {
      if (x0 >= 0 && x0 < w && y0 >= 0 && y0 < h) {
        const idx = (y0 * w + x0) * 4;
        data[idx] = r;
        data[idx + 1] = g;
        data[idx + 2] = b;
        data[idx + 3] = 255;
      }
      if (x0 === x1 && y0 === y1) break;
      const e2 = err * 2;
      if (e2 > -dy) {
        err -= dy;
        x0 += sx;
      }
      if (e2 < dx) {
        err += dx;
        y0 += sy;
      }
    }
  }

  draw() {
    const im = this.opts.getIntermission?.();
    if (!im) return;
    const w = this.w;
    const h = this.h;
    const buf = this.img.data;
    // Clear to opaque black
    for (let i = 0; i < buf.length; i += 4) {
      buf[i] = 0;
      buf[i + 1] = 0;
      buf[i + 2] = 0;
      buf[i + 3] = 255;
    }

    const cam = im.layout.camera;
    // Wide pixels (2:1 PAR): horizontal focal is half vertical focal. Same focal on both machines.
    const fyBbc = imFocalForFov(cam.fov, IM_PREVIEW_H.bbc);
    const fy = fyBbc * this.geom.sy;
    const fx = fyBbc * 0.5 * this.geom.sx;
    const NEAR_Z = 0.15;
    const { forward, right, up } = lookVectors(cam.yaw, cam.pitch);

    const toCam = (p) => {
      const dx = p.x - cam.x;
      const dy = p.y - cam.y;
      const dz = p.z - cam.z;
      return {
        x: dx * right.x + dy * right.y + dz * right.z,
        y: dx * up.x + dy * up.y + dz * up.z,
        z: dx * forward.x + dy * forward.y + dz * forward.z,
      };
    };

    const drawSeg = (a, b, r, g, bl) => {
      let ca = toCam(a);
      let cb = toCam(b);
      if (ca.z < NEAR_Z && cb.z < NEAR_Z) return;
      if (ca.z < NEAR_Z || cb.z < NEAR_Z) {
        const t = (NEAR_Z - ca.z) / (cb.z - ca.z);
        const clip = {
          x: ca.x + t * (cb.x - ca.x),
          y: ca.y + t * (cb.y - ca.y),
          z: NEAR_Z,
        };
        if (ca.z < NEAR_Z) ca = clip;
        else cb = clip;
      }
      const ax = w * 0.5 + (ca.x / ca.z) * fx;
      const ay = h * 0.5 - (ca.y / ca.z) * fy;
      const bx = w * 0.5 + (cb.x / cb.z) * fx;
      const by = h * 0.5 - (cb.y / cb.z) * fy;
      this.#plotLine(buf, ax, ay, bx, by, r, g, bl);
    };

    // Draw craters first (red), then bases (green) so bases sit cleanly over craters.
    for (const key of IM_MODEL_KEYS) {
      const pl = im.layout.placements[key];
      const m = im.models[key];
      if (!pl) continue;
      const isCrater = key === "craters";
      if (m?.verts?.length && m?.lines?.length) {
        const r = isCrater ? 255 : 0;
        const g = isCrater ? 0 : 255;
        const worldV = m.verts.map((v) => imTransformVert(v, pl));
        for (const [ia, ib] of m.lines) {
          const a = worldV[ia];
          const b = worldV[ib];
          if (!a || !b) continue;
          drawSeg(a, b, r, g, 0);
        }
      } else {
        const r = isCrater ? 96 : 0;
        const g = isCrater ? 0 : 96;
        for (const [a, b] of imPlaceholderSegs(pl)) {
          drawSeg(a, b, r, g, 0);
        }
      }
    }

    this.ctx.putImageData(this.img, 0, 0);
  }
}

const IM_ORTHO_AXES = {
  top: {
    u: "x",
    v: "z",
    uSign: 1,
    vSign: 1,
    uCol: "#7a3838",
    vCol: "#384e7a",
    uGizmo: "#e55",
    vGizmo: "#55e",
    planeCol: "#5e5",
    planeFill: "rgba(85,238,85,0.28)",
  },
  front: {
    u: "x",
    v: "y",
    uSign: 1,
    vSign: 1,
    uCol: "#7a3838",
    vCol: "#387a45",
    uGizmo: "#e55",
    vGizmo: "#5e5",
    planeCol: "#55e",
    planeFill: "rgba(85,85,238,0.28)",
  },
  left: {
    u: "z",
    v: "y",
    uSign: 1,
    vSign: 1,
    uCol: "#384e7a",
    vCol: "#387a45",
    uGizmo: "#55e",
    vGizmo: "#5e5",
    planeCol: "#e55",
    planeFill: "rgba(238,85,85,0.28)",
  },
};

const IM_ORTHO_GIZMO_LEN = 46;
const IM_ORTHO_GIZMO_PLANE = 15;
const IM_ORTHO_GIZMO_HIT = 8;

/**
 * Interactive orthographic pane (Top X/Z, Front X/Y, or Left Z/Y) for the
 * 4-view intermission model editor. Shares selection & snap with IntermissionView.
 */
export class IntermissionOrtho {
  constructor(canvas, opts) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.opts = opts;
    this.axes = IM_ORTHO_AXES[opts.view] || IM_ORTHO_AXES.top;
    this.drag = null;
    this.hoverVert = -1;
    this.hoverLine = -1;
    this.hoverGizmo = null;
    this.enabled = false;
    this.cssW = 64;
    this.cssH = 64;

    canvas.addEventListener("pointerdown", (e) => this.#onDown(e));
    canvas.addEventListener("pointermove", (e) => this.#onMove(e));
    canvas.addEventListener("pointerup", (e) => this.#onUp(e));
    canvas.addEventListener("pointerleave", (e) => this.#onUp(e));
    canvas.addEventListener("wheel", (e) => this.#onWheel(e), { passive: false });
    canvas.addEventListener("dblclick", (e) => this.#onDblClick(e));
    canvas.addEventListener("contextmenu", (e) => e.preventDefault());
    canvas.addEventListener("mousedown", (e) => {
      if (e.button === 1) e.preventDefault();
    });
    canvas.addEventListener("auxclick", (e) => {
      if (e.button === 1) e.preventDefault();
    });
  }

  resize() {
    if (!this.enabled) return;
    const rect = this.canvas.getBoundingClientRect();
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const w = Math.max(32, Math.floor(rect.width));
    const h = Math.max(32, Math.floor(rect.height));
    this.canvas.width = Math.floor(w * dpr);
    this.canvas.height = Math.floor(h * dpr);
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    this.cssW = w;
    this.cssH = h;
    this.draw();
  }

  #view() {
    return this.opts.mainView;
  }

  #mesh() {
    const data = this.opts.getIntermission?.();
    const key = this.#view()?.activeKey;
    if (!data || !key || key === "layout") return { verts: [], lines: [] };
    if (!data.models[key]) data.models[key] = { verts: [], lines: [] };
    return data.models[key];
  }

  #px() {
    const dist = this.#view()?.modelOrbit?.dist || 56;
    return Math.max(0.05, (Math.min(this.cssW, this.cssH) * 0.9) / dist);
  }

  #target() {
    return this.#view()?.modelOrbit?.target || { x: 0, y: 0, z: 0 };
  }

  #toScreen(pt) {
    const px = this.#px();
    const t = this.#target();
    const { u, v, uSign, vSign } = this.axes;
    return {
      x: this.cssW * 0.5 + uSign * (pt[u] - t[u]) * px,
      y: this.cssH * 0.5 - vSign * (pt[v] - t[v]) * px,
    };
  }

  #toWorld2d(sx, sy) {
    const px = this.#px();
    const t = this.#target();
    const { u, v, uSign, vSign } = this.axes;
    return {
      u: t[u] + ((sx - this.cssW * 0.5) / px) * uSign,
      v: t[v] + ((this.cssH * 0.5 - sy) / px) * vSign,
    };
  }

  #eventPos(e) {
    const rect = this.canvas.getBoundingClientRect();
    return {
      x: ((e.clientX - rect.left) / rect.width) * this.cssW,
      y: ((e.clientY - rect.top) / rect.height) * this.cssH,
    };
  }

  #selectionCenterScreen() {
    const mv = this.#view();
    const mesh = this.#mesh();
    if (!mv || !mesh) return null;
    const sel = mv.selectedVerts.filter((i) => mesh.verts[i]);
    if (!sel.length) return null;
    let x = 0,
      y = 0,
      z = 0;
    for (const i of sel) {
      x += mesh.verts[i].x;
      y += mesh.verts[i].y;
      z += mesh.verts[i].z;
    }
    const n = sel.length;
    return {
      screen: this.#toScreen({ x: x / n, y: y / n, z: z / n }),
      indices: sel,
    };
  }

  #hitGizmo(mx, my) {
    const anchor = this.#selectionCenterScreen();
    if (!anchor) return null;
    const { x: cx, y: cy } = anchor.screen;
    const len = IM_ORTHO_GIZMO_LEN;
    const pl = IM_ORTHO_GIZMO_PLANE;
    // Plane square: [cx, cx + pl] x [cy - pl, cy]
    if (mx >= cx && mx <= cx + pl && my >= cy - pl && my <= cy) {
      return { part: "uv", anchor };
    }
    // Horizontal (+u) arrow: (cx, cy) -> (cx + len, cy)
    if (distPointToSegment2d(mx, my, cx + 6, cy, cx + len, cy) < IM_ORTHO_GIZMO_HIT) {
      return { part: "u", anchor };
    }
    // Vertical (+v) arrow: (cx, cy) -> (cx, cy - len)
    if (distPointToSegment2d(mx, my, cx, cy - 6, cx, cy - len) < IM_ORTHO_GIZMO_HIT) {
      return { part: "v", anchor };
    }
    return null;
  }

  #drawGizmo(ctx) {
    const anchor = this.#selectionCenterScreen();
    if (!anchor) return;
    const { x: cx, y: cy } = anchor.screen;
    const len = IM_ORTHO_GIZMO_LEN;
    const pl = IM_ORTHO_GIZMO_PLANE;
    const activePart = this.drag?.kind === "vert" ? this.drag.axisLock : null;
    const hiUv = this.hoverGizmo === "uv" || activePart === "uv";
    const hiU = this.hoverGizmo === "u" || activePart === "u";
    const hiV = this.hoverGizmo === "v" || activePart === "v";

    // 2D plane handle
    ctx.fillStyle = hiUv ? "rgba(255,255,255,0.35)" : this.axes.planeFill;
    ctx.fillRect(cx, cy - pl, pl, pl);
    ctx.strokeStyle = hiUv ? "#fff" : this.axes.planeCol;
    ctx.lineWidth = hiUv ? 2 : 1.25;
    ctx.strokeRect(cx + 0.5, cy - pl + 0.5, pl, pl);

    // +u axis arrow (right)
    const uCol = hiU ? "#fff" : this.axes.uGizmo;
    ctx.strokeStyle = uCol;
    ctx.fillStyle = uCol;
    ctx.lineWidth = hiU ? 3 : 2;
    ctx.beginPath();
    ctx.moveTo(cx, cy);
    ctx.lineTo(cx + len - 7, cy);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(cx + len, cy);
    ctx.lineTo(cx + len - 8, cy - 4);
    ctx.lineTo(cx + len - 8, cy + 4);
    ctx.closePath();
    ctx.fill();

    // +v axis arrow (up)
    const vCol = hiV ? "#fff" : this.axes.vGizmo;
    ctx.strokeStyle = vCol;
    ctx.fillStyle = vCol;
    ctx.lineWidth = hiV ? 3 : 2;
    ctx.beginPath();
    ctx.moveTo(cx, cy);
    ctx.lineTo(cx, cy - len + 7);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(cx, cy - len);
    ctx.lineTo(cx - 4, cy - len + 8);
    ctx.lineTo(cx + 4, cy - len + 8);
    ctx.closePath();
    ctx.fill();
  }

  #hitVert(mx, my, verts) {
    let best = -1;
    let bestD = IM_VERT_HIT;
    for (let i = 0; i < verts.length; i++) {
      const p = this.#toScreen(verts[i]);
      const d = Math.hypot(mx - p.x, my - p.y);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  #hitLine(mx, my, mesh) {
    let best = -1;
    let bestD = IM_LINE_HIT;
    for (let i = 0; i < mesh.lines.length; i++) {
      const [ia, ib] = mesh.lines[i];
      const a = mesh.verts[ia];
      const b = mesh.verts[ib];
      if (!a || !b) continue;
      const sa = this.#toScreen(a);
      const sb = this.#toScreen(b);
      const d = distPointToSegment2d(mx, my, sa.x, sa.y, sb.x, sb.y);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  focusObject() {
    // Follows shared IntermissionView.modelOrbit (target, dist).
    this.draw();
  }

  #onDblClick(e) {
    if (!this.enabled) return;
    const mv = this.#view();
    const mesh = this.#mesh();
    if (!mv || !mesh) return;
    if (mesh.verts.length >= IM_MAX_VERTS) {
      this.opts.onStatus?.(`Vertex cap (${IM_MAX_VERTS})`, true);
      return;
    }
    const p = this.#eventPos(e);
    if (this.#hitVert(p.x, p.y, mesh.verts) >= 0) return;
    const w = this.#toWorld2d(p.x, p.y);
    const t = this.#target();
    const pt = {
      x: imClampCoord(t.x, mv.snap),
      y: imClampCoord(t.y, mv.snap),
      z: imClampCoord(t.z, mv.snap),
    };
    pt[this.axes.u] = imClampCoord(w.u, mv.snap);
    pt[this.axes.v] = imClampCoord(w.v, mv.snap);
    this.opts.beginUndo?.();
    mesh.verts.push(pt);
    this.opts.endUndo?.();
    mv.selectedVerts = [mesh.verts.length - 1];
    mv.selectedLines = [];
    this.opts.onChange?.();
    this.opts.onSelect?.();
  }

  #onWheel(e) {
    if (!this.enabled) return;
    e.preventDefault();
    const mv = this.#view();
    if (!mv) return;
    if (e.ctrlKey || e.metaKey) {
      mv.scaleSelectionByWheel(e.deltaY, e.shiftKey);
      return;
    }
    mv.modelOrbit.dist = imClampOrbitDist(mv.modelOrbit.dist * (e.deltaY > 0 ? 1.1 : 1 / 1.1));
    this.opts.onViewChanged?.();
  }

  #onDown(e) {
    if (!this.enabled) return;
    const mv = this.#view();
    mv?.finishScaleSession();
    const p = this.#eventPos(e);
    if (e.button === 2 && e.altKey) {
      this.drag = { kind: "zoom", last: p };
      this.canvas.setPointerCapture(e.pointerId);
      return;
    }
    if (e.button === 1 || e.button === 2) {
      const t = this.#target();
      this.drag = { kind: "pan", start: p, origTarget: { x: t.x, y: t.y, z: t.z } };
      this.canvas.setPointerCapture(e.pointerId);
      return;
    }
    if (e.button !== 0) return;
    const mesh = this.#mesh();
    if (!mv || !mesh) return;
    const ctrl = e.ctrlKey || e.metaKey;

    const gHit = this.#hitGizmo(p.x, p.y);
    if (gHit) {
      let indices = gHit.anchor.indices;
      let undoStarted = false;
      if (ctrl) {
        const created = mv.ctrlExtrudeForOrtho(indices);
        if (!created) return;
        indices = created;
        undoStarted = true;
      }
      this.drag = {
        kind: "vert",
        axisLock: gHit.part,
        start: p,
        indices,
        origs: indices.map((i) => ({ i, ...mesh.verts[i] })),
        undo: undoStarted,
      };
      this.canvas.setPointerCapture(e.pointerId);
      this.draw();
      return;
    }

    const vi = this.#hitVert(p.x, p.y, mesh.verts);
    if (vi >= 0) {
      if (ctrl) {
        const sources = mv.selectedVerts.includes(vi) ? mv.selectedVerts : [vi];
        const created = mv.ctrlExtrudeForOrtho(sources);
        if (created) {
          this.drag = {
            kind: "vert",
            start: p,
            indices: created,
            origs: created.map((i) => ({ i, ...mesh.verts[i] })),
            undo: true,
          };
          this.canvas.setPointerCapture(e.pointerId);
        }
        return;
      }
      if (e.shiftKey) {
        const idx = mv.selectedVerts.indexOf(vi);
        if (idx >= 0) mv.selectedVerts.splice(idx, 1);
        else mv.selectedVerts.push(vi);
      } else if (!mv.selectedVerts.includes(vi)) {
        mv.selectedVerts = [vi];
      }
      mv.selectedLines = [];
      this.opts.onSelect?.();
      const indices = mv.selectedVerts.filter((i) => mesh.verts[i]);
      this.drag = {
        kind: "vert",
        start: p,
        indices,
        origs: indices.map((i) => ({ i, ...mesh.verts[i] })),
        undo: false,
      };
      this.canvas.setPointerCapture(e.pointerId);
      return;
    }

    if (ctrl && mv.selectedVerts.length) {
      const w = this.#toWorld2d(p.x, p.y);
      const created = mv.ctrlExtrudeForOrtho(mv.selectedVerts, w, this.axes);
      if (created) {
        this.drag = {
          kind: "vert",
          start: p,
          indices: created,
          origs: created.map((i) => ({ i, ...mesh.verts[i] })),
          undo: true,
        };
        this.canvas.setPointerCapture(e.pointerId);
      }
      return;
    }

    const li = this.#hitLine(p.x, p.y, mesh);
    if (li >= 0) {
      if (e.shiftKey) {
        const idx = mv.selectedLines.indexOf(li);
        if (idx >= 0) mv.selectedLines.splice(idx, 1);
        else mv.selectedLines.push(li);
      } else {
        mv.selectedLines = [li];
      }
      mv.selectedVerts = [];
      this.drag = { kind: "select" };
      this.canvas.setPointerCapture(e.pointerId);
      this.opts.onSelect?.();
      return;
    }

    this.drag = { kind: "box", start: p, end: p, additive: e.shiftKey };
    this.canvas.setPointerCapture(e.pointerId);
  }

  #onMove(e) {
    if (!this.enabled) return;
    const p = this.#eventPos(e);
    const mesh = this.#mesh();
    if (!this.drag) {
      const gh = this.#hitGizmo(p.x, p.y);
      const hg = gh ? gh.part : null;
      const hv = hg ? -1 : this.#hitVert(p.x, p.y, mesh.verts);
      const hl = hg || hv >= 0 ? -1 : this.#hitLine(p.x, p.y, mesh);
      if (hg !== this.hoverGizmo || hv !== this.hoverVert || hl !== this.hoverLine) {
        this.hoverGizmo = hg;
        this.hoverVert = hv;
        this.hoverLine = hl;
        this.draw();
      }
      return;
    }
    if (this.drag.kind === "pan") {
      const px = this.#px();
      const t = this.#target();
      const { u, v, uSign, vSign } = this.axes;
      t[u] = this.drag.origTarget[u] - ((p.x - this.drag.start.x) / px) * uSign;
      t[v] = this.drag.origTarget[v] + ((p.y - this.drag.start.y) / px) * vSign;
      this.opts.onViewChanged?.();
      return;
    }
    if (this.drag.kind === "zoom") {
      const mv = this.#view();
      const dx = p.x - this.drag.last.x;
      const dy = p.y - this.drag.last.y;
      this.drag.last = p;
      const delta = dx + dy;
      if (mv && delta) {
        mv.modelOrbit.dist = imClampOrbitDist(mv.modelOrbit.dist * Math.exp(-delta * IM_ZOOM_K));
        this.opts.onViewChanged?.();
      }
      return;
    }
    if (this.drag.kind === "box") {
      this.drag.end = p;
      this.draw();
      return;
    }
    if (this.drag.kind === "vert") {
      const mv = this.#view();
      if (!mv || !this.drag.origs.length) return;
      const dx = p.x - this.drag.start.x;
      const dy = p.y - this.drag.start.y;
      if (!this.drag.undo && Math.hypot(dx, dy) < 2) return;
      if (!this.drag.undo) {
        this.opts.beginUndo?.();
        this.drag.undo = true;
      }
      const px = this.#px();
      const { u, v, uSign, vSign } = this.axes;
      const lock = this.drag.axisLock;
      const du = lock === "v" ? 0 : (dx / px) * uSign;
      const dv = lock === "u" ? 0 : (-dy / px) * vSign;
      for (const o of this.drag.origs) {
        if (!mesh.verts[o.i]) continue;
        mesh.verts[o.i][u] = imClampCoord(o[u] + du, mv.snap);
        mesh.verts[o.i][v] = imClampCoord(o[v] + dv, mv.snap);
      }
      this.opts.onChange?.();
    }
  }

  #boxRect() {
    const a = this.drag.start;
    const b = this.drag.end;
    const x0 = Math.min(a.x, b.x);
    const y0 = Math.min(a.y, b.y);
    const x1 = Math.max(a.x, b.x);
    const y1 = Math.max(a.y, b.y);
    return { x0, y0, x1, y1, w: x1 - x0, h: y1 - y0 };
  }

  #vertsInBox(rect) {
    const mesh = this.#mesh();
    const hits = [];
    mesh.verts.forEach((v, i) => {
      const s = this.#toScreen(v);
      if (s.x >= rect.x0 && s.x <= rect.x1 && s.y >= rect.y0 && s.y <= rect.y1) hits.push(i);
    });
    return hits;
  }

  #onUp(e) {
    if (!this.enabled || !this.drag) return;
    const mv = this.#view();
    if (this.drag.kind === "box" && mv) {
      const r = this.#boxRect();
      if (r.w < IM_BOX_CLICK && r.h < IM_BOX_CLICK) {
        if (!this.drag.additive) {
          mv.selectedVerts = [];
          mv.selectedLines = [];
          this.opts.onSelect?.();
        }
      } else {
        const hits = this.#vertsInBox(r);
        if (this.drag.additive) {
          for (const i of hits) if (!mv.selectedVerts.includes(i)) mv.selectedVerts.push(i);
        } else {
          mv.selectedVerts = hits;
        }
        mv.selectedLines = [];
        this.opts.onSelect?.();
      }
    }
    if (this.drag.kind === "vert" && this.drag.undo) {
      mv?.mergeCoincidentVerts(this.drag.indices);
      this.opts.endUndo?.();
    }
    this.drag = null;
    try {
      this.canvas.releasePointerCapture(e.pointerId);
    } catch {
      /* ignore */
    }
    this.draw();
  }

  draw() {
    if (!this.enabled) return;
    const ctx = this.ctx;
    const w = this.cssW;
    const h = this.cssH;
    if (!w || !h) return;

    ctx.fillStyle = "#0a0a0c";
    ctx.fillRect(0, 0, w, h);

    const px = this.#px();
    const o = this.#toScreen({ x: 0, y: 0, z: 0 });
    const step = px < 2.2 ? 16 : px < 6 ? 8 : 4;
    const uMin = Math.floor(-o.x / px / step) * step - step;
    const uMax = Math.ceil((w - o.x) / px / step) * step + step;
    const vMin = Math.floor((o.y - h) / px / step) * step - step;
    const vMax = Math.ceil(o.y / px / step) * step + step;

    ctx.lineWidth = 1;
    for (let u = uMin; u <= uMax; u += step) {
      const x = Math.round(o.x + u * px) + 0.5;
      ctx.strokeStyle = u === 0 ? this.axes.vCol : u % 16 === 0 ? "#242b38" : "#181d26";
      ctx.beginPath();
      ctx.moveTo(x, 0);
      ctx.lineTo(x, h);
      ctx.stroke();
    }
    for (let v = vMin; v <= vMax; v += step) {
      const y = Math.round(o.y - v * px) + 0.5;
      ctx.strokeStyle = v === 0 ? this.axes.uCol : v % 16 === 0 ? "#242b38" : "#181d26";
      ctx.beginPath();
      ctx.moveTo(0, y);
      ctx.lineTo(w, y);
      ctx.stroke();
    }

    const mv = this.#view();
    const mesh = this.#mesh();
    if (!mv || !mesh) return;

    let shownVerts = mv.selectedVerts;
    if (this.drag?.kind === "box") {
      const r = this.#boxRect();
      if (r.w >= IM_BOX_CLICK || r.h >= IM_BOX_CLICK) {
        const hits = this.#vertsInBox(r);
        shownVerts = this.drag.additive ? [...new Set([...mv.selectedVerts, ...hits])] : hits;
      }
    }

    mesh.lines.forEach(([ia, ib], i) => {
      const a = mesh.verts[ia];
      const b = mesh.verts[ib];
      if (!a || !b) return;
      const sa = this.#toScreen(a);
      const sb = this.#toScreen(b);
      const sel = mv.selectedLines.includes(i);
      const ho = i === this.hoverLine;
      ctx.strokeStyle = sel ? "#f2d36b" : ho ? "#ffffff" : "#c8ccd4";
      ctx.lineWidth = sel ? 2.4 : ho ? 2 : 1.3;
      ctx.beginPath();
      ctx.moveTo(sa.x, sa.y);
      ctx.lineTo(sb.x, sb.y);
      ctx.stroke();
    });

    mesh.verts.forEach((v, i) => {
      const s = this.#toScreen(v);
      const sel = shownVerts.includes(i);
      const ho = i === this.hoverVert;
      ctx.fillStyle = sel ? "#d4a017" : ho ? "#fff" : "#6ec4a8";
      ctx.beginPath();
      ctx.arc(s.x, s.y, sel || ho ? 4.8 : 3.2, 0, Math.PI * 2);
      ctx.fill();
    });

    this.#drawGizmo(ctx);

    if (this.drag?.kind === "box") {
      const r = this.#boxRect();
      ctx.fillStyle = "rgba(212, 160, 23, 0.12)";
      ctx.fillRect(r.x0, r.y0, r.w, r.h);
      ctx.strokeStyle = "#d4a017";
      ctx.lineWidth = 1;
      ctx.setLineDash([4, 3]);
      ctx.strokeRect(r.x0 + 0.5, r.y0 + 0.5, r.w, r.h);
      ctx.setLineDash([]);
    }
  }
}
