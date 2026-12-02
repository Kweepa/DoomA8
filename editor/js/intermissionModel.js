// Intermission map wireframe models (craters + 8 bases) and 3D layout + camera.
// Pure data & math helpers, no DOM. Saved to editor/intermission.json.

export const IM_FILE_VERSION = 1;
export const IM_MAX_VERTS = 255;
export const IM_MAX_LINES = 255;
export const IM_COORD_MIN = -127;
export const IM_COORD_MAX = 127;
export const IM_LAYOUT_MIN = -512;
export const IM_LAYOUT_MAX = 512;
export const IM_ORBIT_DIST_MIN = 8;
export const IM_ORBIT_DIST_MAX = 600;
export const IM_FOV_MIN = 20;
export const IM_FOV_MAX = 120;

export const IM_BASE_KEYS = [
  "E1M1",
  "E1M2",
  "E1M3",
  "E1M4",
  "E1M5",
  "E1M6",
  "E1M7",
  "E1M8",
];

export const IM_MODEL_KEYS = ["craters", ...IM_BASE_KEYS];

const IM_DEFAULT_PLACEMENTS = {
  craters: { x: 0, y: 0, z: 0, rotY: 0, scale: 1 },
  E1M1: { x: -64, y: 0, z: -40, rotY: 0, scale: 1 },
  E1M2: { x: -24, y: 0, z: -48, rotY: 0, scale: 1 },
  E1M3: { x: 24, y: 0, z: -44, rotY: 0, scale: 1 },
  E1M4: { x: 64, y: 0, z: -24, rotY: 0, scale: 1 },
  E1M5: { x: 52, y: 0, z: 24, rotY: 0, scale: 1 },
  E1M6: { x: 12, y: 0, z: 48, rotY: 0, scale: 1 },
  E1M7: { x: -36, y: 0, z: 40, rotY: 0, scale: 1 },
  E1M8: { x: -64, y: 0, z: 8, rotY: 0, scale: 1 },
};

export const IM_DEFAULT_CAMERA = {
  x: 0,
  y: 90,
  z: -160,
  yaw: 0,
  pitch: -0.5,
  fov: 60,
};

function imRound2(n) {
  return Math.round(n * 100) / 100;
}

export function imClampCoord(n, snap = 0) {
  let v = Number(n);
  if (!Number.isFinite(v)) v = 0;
  if (snap > 0) v = Math.round(v / snap) * snap;
  return imRound2(Math.max(IM_COORD_MIN, Math.min(IM_COORD_MAX, v)));
}

export function imClampLayoutPos(n, snap = 0) {
  let v = Number(n);
  if (!Number.isFinite(v)) v = 0;
  if (snap > 0) v = Math.round(v / snap) * snap;
  return imRound2(Math.max(IM_LAYOUT_MIN, Math.min(IM_LAYOUT_MAX, v)));
}

export function imClampRotDeg(n) {
  let v = Number(n);
  if (!Number.isFinite(v)) return 0;
  v = ((v % 360) + 360) % 360;
  if (v > 180) v -= 360;
  return imRound2(v);
}

export function imClampScale(n) {
  const v = Number(n);
  if (!Number.isFinite(v)) return 1;
  return imRound2(Math.max(0.1, Math.min(8, v)));
}

export function imClampPitch(n) {
  const v = Number(n);
  if (!Number.isFinite(v)) return IM_DEFAULT_CAMERA.pitch;
  return Math.max(-1.45, Math.min(1.45, v));
}

export function imClampFov(n) {
  const v = Number(n);
  if (!Number.isFinite(v)) return IM_DEFAULT_CAMERA.fov;
  return imRound2(Math.max(IM_FOV_MIN, Math.min(IM_FOV_MAX, v)));
}

export function imEmptyMesh() {
  return { verts: [], lines: [] };
}

export function imBlank() {
  const models = {};
  const placements = {};
  for (const key of IM_MODEL_KEYS) {
    models[key] = imEmptyMesh();
    const def = IM_DEFAULT_PLACEMENTS[key] || { x: 0, y: 0, z: 0, rotY: 0, scale: 1 };
    placements[key] = { ...def };
  }
  return {
    version: IM_FILE_VERSION,
    models,
    layout: {
      placements,
      camera: { ...IM_DEFAULT_CAMERA },
    },
  };
}

function normalizeImMesh(raw) {
  if (!raw || typeof raw !== "object") return imEmptyMesh();
  const verts = [];
  if (Array.isArray(raw.verts)) {
    for (const v of raw.verts) {
      if (verts.length >= IM_MAX_VERTS) break;
      if (!v || typeof v !== "object") continue;
      verts.push({
        x: imClampCoord(v.x),
        y: imClampCoord(v.y),
        z: imClampCoord(v.z),
      });
    }
  }
  const lines = [];
  const seen = new Set();
  if (Array.isArray(raw.lines)) {
    for (const e of raw.lines) {
      if (lines.length >= IM_MAX_LINES) break;
      if (!Array.isArray(e) || e.length < 2) continue;
      const a = Number(e[0]) | 0;
      const b = Number(e[1]) | 0;
      if (a === b || a < 0 || b < 0 || a >= verts.length || b >= verts.length) continue;
      const lo = Math.min(a, b);
      const hi = Math.max(a, b);
      const k = `${lo},${hi}`;
      if (seen.has(k)) continue;
      seen.add(k);
      lines.push([lo, hi]);
    }
  }
  return { verts, lines };
}

export function normalizeIntermission(raw) {
  const out = imBlank();
  if (!raw || typeof raw !== "object") return out;
  const srcModels = raw.models && typeof raw.models === "object" ? raw.models : {};
  for (const key of IM_MODEL_KEYS) {
    out.models[key] = normalizeImMesh(srcModels[key]);
  }
  const srcLayout = raw.layout && typeof raw.layout === "object" ? raw.layout : {};
  const srcPlacements =
    srcLayout.placements && typeof srcLayout.placements === "object" ? srcLayout.placements : {};
  for (const key of IM_MODEL_KEYS) {
    const p = srcPlacements[key];
    if (!p || typeof p !== "object") continue;
    out.layout.placements[key] = {
      x: imClampLayoutPos(p.x),
      y: imClampLayoutPos(p.y),
      z: imClampLayoutPos(p.z),
      rotY: imClampRotDeg(p.rotY),
      scale: imClampScale(p.scale),
    };
  }
  const c = srcLayout.camera;
  if (c && typeof c === "object") {
    out.layout.camera = {
      x: imClampLayoutPos(c.x),
      y: imClampLayoutPos(c.y),
      z: imClampLayoutPos(c.z),
      yaw: Number.isFinite(Number(c.yaw)) ? Number(c.yaw) : IM_DEFAULT_CAMERA.yaw,
      pitch: imClampPitch(c.pitch),
      fov: imClampFov(c.fov),
    };
  }
  return out;
}

export function imFromJson(text) {
  const raw = JSON.parse(text);
  if (!raw || typeof raw !== "object") {
    throw new Error("expected an object");
  }
  return normalizeIntermission(raw);
}

export function imToJson(data) {
  const norm = normalizeIntermission(data);
  return JSON.stringify(norm, null, 2) + "\n";
}

export function imModelStats(mesh) {
  const nv = mesh?.verts?.length || 0;
  const ne = mesh?.lines?.length || 0;
  return { nv, ne, over: nv > IM_MAX_VERTS || ne > IM_MAX_LINES };
}

export function imTotalStats(data) {
  let nv = 0;
  let ne = 0;
  let nonEmpty = 0;
  if (!data?.models) return { nv: 0, ne: 0, nonEmpty: 0 };
  for (const key of IM_MODEL_KEYS) {
    const m = data.models[key];
    if (!m) continue;
    nv += m.verts.length;
    ne += m.lines.length;
    if (m.verts.length) nonEmpty++;
  }
  return { nv, ne, nonEmpty };
}

export function imModelLabel(key, doc) {
  if (key === "craters") return "Craters";
  const name = doc?.maps?.[key]?.name?.trim();
  return name ? `${key} · ${name}` : key;
}

export function imModelShortLabel(key, doc) {
  if (key === "craters") return "Craters";
  const name = doc?.maps?.[key]?.name?.trim();
  return name || key;
}

/** Transform a local model vertex into intermission layout world space. */
export function imTransformVert(v, placement) {
  const s = placement?.scale ?? 1;
  const rad = ((placement?.rotY ?? 0) * Math.PI) / 180;
  const c = Math.cos(rad);
  const sn = Math.sin(rad);
  const lx = v.x * s;
  const ly = v.y * s;
  const lz = v.z * s;
  return {
    x: (placement?.x ?? 0) + lx * c + lz * sn,
    y: (placement?.y ?? 0) + ly,
    z: (placement?.z ?? 0) - lx * sn + lz * c,
  };
}

/** Compute vertical focal length in pixels for a canvas of height h and vertical FOV (degrees). */
export function imFocalForFov(fovDeg, h) {
  const rad = (imClampFov(fovDeg) * Math.PI) / 180;
  return (h * 0.5) / Math.tan(rad * 0.5);
}
