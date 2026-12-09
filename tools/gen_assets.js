// Procedural meshes and the palette texture. Code is the source of truth:
// change this file and re-run, never edit the outputs by hand.
//
//   node tools/gen_assets.js [--preview captures/palette.png]
//
// Output:
//   assets/textures/palette.png   64 colour cells in one row; cells 32..63 are
//                                 grey levels that the shader multiplies by `tint`
//   assets/meshes/*.gltf          meshes in real metres (game objects stay at scale 1)
//
// Colour is per triangle: every vertex of a triangle samples the centre of one
// palette cell, so there is no bleeding between cells and no UV unwrapping.
const fs = require("fs");
const path = require("path");
const png = require("./png");

const ROOT = path.resolve(__dirname, "..");
const MESH_DIR = path.join(ROOT, "assets", "meshes");
const TEX = path.join(ROOT, "assets", "textures", "palette.png");

// ---------------------------------------------------------------- palette
const CELLS = 64;
const CELL_PX = 4;
const FIXED = {
  skin: "#f0bf98", white: "#f6f3ec", pupil: "#18161d", shoe: "#2b2a33",
  denim: "#3b4c70", belt: "#4e3324", mouth: "#7e2a34", card: "#c39a63",
  tape: "#e6d5aa", metal: "#aeb6bf", metal_d: "#5f6772", tar: "#3d3f47",
  concrete: "#8b8884", brick: "#9d5440", glass: "#87bfe0", orange: "#e7802f",
  sole: "#e8e2d6", yellow: "#f2c230", dark: "#1f2027", red: "#d0423a",
  green: "#4f9a55", wood: "#8a5a36", concrete_l: "#b3aea6", cheek: "#f29a8a",
  lamp: "#fff1c4", tar_l: "#55575f", dust: "#d8cfc2", spark: "#ffe08a",
};
const TINTED = { T: 1.0, T80: 0.78, T60: 0.58, T40: 0.4 };
const PAL = {};
Object.keys(FIXED).forEach((k, i) => { PAL[k] = i; });
Object.keys(TINTED).forEach((k, i) => { PAL[k] = 32 + i; });

function writePalette() {
  const w = CELLS * CELL_PX, h = CELL_PX;
  const buf = Buffer.alloc(w * h * 4);
  for (let c = 0; c < CELLS; c++) {
    let rgb = [255, 0, 255];
    const fixedName = Object.keys(FIXED)[c];
    if (c < 32 && fixedName) rgb = png.hex(FIXED[fixedName]);
    const tintedName = Object.keys(TINTED)[c - 32];
    if (c >= 32 && tintedName) rgb = [0, 0, 0].map(() => Math.round(255 * TINTED[tintedName]));
    if (c >= 32 && !tintedName) rgb = [255, 255, 255];
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < CELL_PX; x++) {
        const o = (y * w + c * CELL_PX + x) * 4;
        buf[o] = rgb[0]; buf[o + 1] = rgb[1]; buf[o + 2] = rgb[2]; buf[o + 3] = 255;
      }
    }
  }
  png.write(TEX, w, h, buf);
  return { w, h, buf };
}

// ---------------------------------------------------------------- vector helpers
const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const mul = (a, s) => [a[0] * s, a[1] * s, a[2] * s];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = (a) => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

// ---------------------------------------------------------------- mesh
class Mesh {
  constructor() { this.tris = []; }
  // a, b, c: {p, n}; colour is a palette key or a function(centroid, normal) -> key
  tri(a, b, c, color) {
    const face = cross(sub(b.p, a.p), sub(c.p, a.p));
    if (Math.hypot(...face) < 1e-12) return;
    const avg = add(add(a.n, b.n), c.n);
    // outward winding from the normals, so generators never think about it
    if (dot(face, avg) < 0) { const t = b; b = c; c = t; }
    const centroid = mul(add(add(a.p, b.p), c.p), 1 / 3);
    const key = typeof color === "function" ? color(centroid, norm(avg)) : color;
    if (key === null) return;
    if (PAL[key] === undefined) throw new Error("unknown palette key " + key);
    this.tris.push({ v: [a, b, c], cell: PAL[key] });
  }
  grid(fn, nu, nv, color) {
    const pts = [];
    for (let j = 0; j <= nv; j++) {
      const row = [];
      for (let i = 0; i <= nu; i++) row.push(fn(i / nu, j / nv));
      pts.push(row);
    }
    for (let j = 0; j < nv; j++) {
      for (let i = 0; i < nu; i++) {
        const a = pts[j][i], b = pts[j][i + 1], c = pts[j + 1][i + 1], d = pts[j + 1][i];
        // one colour per quad: colour edges follow grid lines instead of zigzagging
        let key = color;
        if (typeof color === "function") {
          const centre = mul(add(add(a.p, b.p), add(c.p, d.p)), 0.25);
          key = color(centre, norm(add(add(a.n, b.n), add(c.n, d.n))));
        }
        this.tri(a, b, c, key);
        this.tri(a, c, d, key);
      }
    }
    return this;
  }
  add(other, { t = [0, 0, 0], s = [1, 1, 1], rx = 0, ry = 0 } = {}) {
    const rot = (v) => {
      let [x, y, z] = v;
      if (rx) { const c = Math.cos(rx), sn = Math.sin(rx); [y, z] = [y * c - z * sn, y * sn + z * c]; }
      if (ry) { const c = Math.cos(ry), sn = Math.sin(ry); [x, z] = [x * c + z * sn, -x * sn + z * c]; }
      return [x, y, z];
    };
    for (const tr of other.tris) {
      const v = tr.v.map((q) => ({
        p: add(rot([q.p[0] * s[0], q.p[1] * s[1], q.p[2] * s[2]]), t),
        n: norm(rot([q.n[0] / s[0], q.n[1] / s[1], q.n[2] / s[2]])),
      }));
      // scaling by a negative factor would flip winding; tri() fixes it again
      const keyCell = tr.cell;
      const key = Object.keys(PAL).find((k) => PAL[k] === keyCell);
      this.tri(v[0], v[1], v[2], key);
    }
    return this;
  }
  recolor(fn) {
    for (const tr of this.tris) {
      const c = mul(add(add(tr.v[0].p, tr.v[1].p), tr.v[2].p), 1 / 3);
      const n = norm(add(add(tr.v[0].n, tr.v[1].n), tr.v[2].n));
      const cur = Object.keys(PAL).find((k) => PAL[k] === tr.cell);
      const key = fn(c, n, cur);
      if (key) tr.cell = PAL[key];
    }
    return this;
  }
  clip(keep) {
    this.tris = this.tris.filter((tr) => tr.v.every((q) => keep(q.p)));
    return this;
  }
}

// Surface of revolution around Y. profile: [[r, y, nr, ny], ...] from top to bottom.
function lathe(profile, seg, color) {
  const m = new Mesh();
  return m.grid((u, v) => {
    const k = Math.round(v * (profile.length - 1));
    const [r, y, nr, ny] = profile[k];
    const a = u * Math.PI * 2;
    return { p: [r * Math.sin(a), y, r * Math.cos(a)], n: norm([nr * Math.sin(a), ny, nr * Math.cos(a)]) };
  }, seg, profile.length - 1, color);
}

function sphere(R, color, seg = 18, rings = 12) {
  const prof = [];
  for (let i = 0; i <= rings; i++) {
    const th = (i / rings) * Math.PI;
    prof.push([R * Math.sin(th), R * Math.cos(th), Math.sin(th), Math.cos(th)]);
  }
  return lathe(prof, seg, color);
}

// Capsule along Y: cylinder half length h, radius R.
function capsule(R, h, color, seg = 16, cap = 6) {
  const prof = [];
  for (let i = 0; i <= cap; i++) {
    const th = (i / cap) * Math.PI / 2;
    prof.push([R * Math.sin(th), h + R * Math.cos(th), Math.sin(th), Math.cos(th)]);
  }
  const body = 8;
  for (let i = 1; i < body; i++) prof.push([R, h - (2 * h * i) / body, 1, 0]);
  for (let i = 0; i <= cap; i++) {
    const th = Math.PI / 2 + (i / cap) * Math.PI / 2;
    prof.push([R * Math.sin(th), -h + R * Math.cos(th), Math.sin(th), Math.cos(th)]);
  }
  return lathe(prof, seg, color);
}

// Closed cylinder along Y with flat caps.
function cylinder(R, h, color, seg = 20) {
  const m = new Mesh();
  m.add(lathe([[R, h, 1, 0], [R, -h, 1, 0]], seg, color));
  m.add(lathe([[0, h, 0, 1], [R, h, 0, 1]], seg, color));
  m.add(lathe([[R, -h, 0, -1], [0, -h, 0, -1]], seg, color));
  return m;
}

// Rounded box: a subdivided cube pushed onto the Minkowski sum of an inner box and a sphere.
function roundedBox(hx, hy, hz, r, color, n = 6) {
  const m = new Mesh();
  const h = [hx, hy, hz];
  const inner = h.map((v) => Math.max(v - r, 0));
  const faces = [[0, 1], [0, -1], [1, 1], [1, -1], [2, 1], [2, -1]];
  for (const [axis, sign] of faces) {
    const ua = (axis + 1) % 3, va = (axis + 2) % 3;
    m.grid((u, v) => {
      const p = [0, 0, 0];
      p[axis] = sign * h[axis];
      p[ua] = (u * 2 - 1) * h[ua];
      p[va] = (v * 2 - 1) * h[va];
      const c = p.map((x, i) => clamp(x, -inner[i], inner[i]));
      let d = sub(p, c);
      if (Math.hypot(...d) < 1e-9) { d = [0, 0, 0]; d[axis] = sign; }
      const nn = norm(d);
      return { p: add(c, mul(nn, r)), n: nn };
    }, n, n, color);
  }
  return m;
}

// Flat-shaded box (hard edges), for blocks that are scaled in the collection.
function box(hx, hy, hz, color) {
  const m = new Mesh();
  const h = [hx, hy, hz];
  for (const [axis, sign] of [[0, 1], [0, -1], [1, 1], [1, -1], [2, 1], [2, -1]]) {
    const ua = (axis + 1) % 3, va = (axis + 2) % 3;
    const nn = [0, 0, 0]; nn[axis] = sign;
    m.grid((u, v) => {
      const p = [0, 0, 0];
      p[axis] = sign * h[axis];
      p[ua] = (u * 2 - 1) * h[ua];
      p[va] = (v * 2 - 1) * h[va];
      return { p, n: nn };
    }, 1, 1, color);
  }
  return m;
}

// ---------------------------------------------------------------- glTF
function writeGltf(name, mesh) {
  const verts = mesh.tris.length * 3;
  if (verts > 65535) throw new Error(name + ": too many vertices " + verts);
  const pos = new Float32Array(verts * 3), nrm = new Float32Array(verts * 3), uv = new Float32Array(verts * 2);
  const idx = new Uint16Array(verts);
  const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
  let k = 0;
  for (const tr of mesh.tris) {
    for (const q of tr.v) {
      for (let i = 0; i < 3; i++) {
        pos[k * 3 + i] = q.p[i];
        nrm[k * 3 + i] = q.n[i];
        // the validator compares against float32 values exactly
        min[i] = Math.min(min[i], Math.fround(q.p[i]));
        max[i] = Math.max(max[i], Math.fround(q.p[i]));
      }
      uv[k * 2] = (tr.cell + 0.5) / CELLS;
      uv[k * 2 + 1] = 0.5;
      idx[k] = k;
      k++;
    }
  }
  const parts = [pos, nrm, uv, idx].map((a) => Buffer.from(a.buffer));
  const pad = (b) => (b.length % 4 ? Buffer.concat([b, Buffer.alloc(4 - (b.length % 4))]) : b);
  const views = [];
  let off = 0;
  const bufs = [];
  parts.forEach((b, i) => {
    views.push({ buffer: 0, byteOffset: off, byteLength: b.length, target: i === 3 ? 34963 : 34962 });
    const p = pad(b);
    bufs.push(p);
    off += p.length;
  });
  const data = Buffer.concat(bufs);
  const gltf = {
    asset: { version: "2.0", generator: "Ragdoll-Rumble tools/gen_assets.js" },
    scene: 0,
    scenes: [{ nodes: [0] }],
    nodes: [{ mesh: 0, name }],
    materials: [{ name: "default", pbrMetallicRoughness: { baseColorFactor: [1, 1, 1, 1], metallicFactor: 0, roughnessFactor: 1 } }],
    meshes: [{ name, primitives: [{ attributes: { POSITION: 0, NORMAL: 1, TEXCOORD_0: 2 }, indices: 3, material: 0 }] }],
    accessors: [
      { bufferView: 0, componentType: 5126, count: verts, type: "VEC3", min, max },
      { bufferView: 1, componentType: 5126, count: verts, type: "VEC3" },
      { bufferView: 2, componentType: 5126, count: verts, type: "VEC2" },
      { bufferView: 3, componentType: 5123, count: verts, type: "SCALAR" },
    ],
    bufferViews: views,
    buffers: [{ byteLength: data.length, uri: "data:application/octet-stream;base64," + data.toString("base64") }],
  };
  fs.mkdirSync(MESH_DIR, { recursive: true });
  const file = path.join(MESH_DIR, name + ".gltf");
  fs.writeFileSync(file, JSON.stringify(gltf));
  return { name, tris: mesh.tris.length, bytes: fs.statSync(file).size };
}

// ---------------------------------------------------------------- the cast
// Sizes match the colliders in tools/gen_level.js (forward is -Z).
function head() {
  const m = new Mesh();
  m.add(sphere(0.25, "skin", 20, 14));
  // beanie: cap over the top of the skull, rolled brim, pompom
  m.add(sphere(0.262, "T", 20, 14).clip((p) => p[1] > 0.045));
  m.add(lathe([[0.27, 0.105, 1, 0], [0.272, 0.07, 1, 0], [0.27, 0.035, 1, 0]], 20, "T60"));
  m.add(lathe([[0.0, 0.105, 0, 1], [0.27, 0.105, 0, 1]], 20, "T60"));
  m.add(sphere(0.065, "T80", 10, 7), { t: [0, 0.285, 0] });
  for (const sx of [-1, 1]) {
    m.add(sphere(1, "white", 12, 8), { t: [sx * 0.088, -0.005, -0.222], s: [0.064, 0.078, 0.036] });
    m.add(sphere(1, "pupil", 10, 6), { t: [sx * 0.082, -0.012, -0.252], s: [0.031, 0.04, 0.02] });
    m.add(sphere(1, "cheek", 8, 6), { t: [sx * 0.15, -0.085, -0.185], s: [0.045, 0.03, 0.02] });
  }
  m.add(sphere(1, "mouth", 10, 6), { t: [0, -0.112, -0.222], s: [0.05, 0.017, 0.018] });
  return m;
}

function torso() {
  return roundedBox(0.36, 0.5, 0.22, 0.16, (c, n) => {
    const y = c[1];
    if (y > 0.42 && Math.abs(c[0]) < 0.14 && c[2] < 0) return "T60"; // collar
    if (y > 0.1 && y < 0.2) return "T80"; // chest stripe
    if (y > -0.2) return "T";
    if (y > -0.3) return Math.abs(c[0]) < 0.08 && c[2] < 0 ? "yellow" : "belt";
    return "denim";
  }, 10);
}

function arm() {
  const m = capsule(0.095, 0.305, (c) => (c[1] > 0.06 ? "T" : c[1] > 0.0 ? "T60" : "skin"), 14, 5);
  m.add(sphere(0.118, "skin", 12, 8), { t: [0, -0.35, -0.01] });
  return m;
}

// Legs are two bodies (thigh + shin) joined at the knee; the capsules overlap
// past the joint so a bent knee stays closed.
function thigh() {
  return capsule(0.115, 0.23, "denim", 14, 5);
}

function shin() {
  const m = capsule(0.107, 0.2, "denim", 14, 5);
  m.recolor((c) => (c[1] < -0.12 ? "T40" : null)); // sock line
  m.add(roundedBox(0.13, 0.085, 0.2, 0.07, (c) => (c[1] < -0.045 ? "sole" : "shoe"), 4), { t: [0, -0.255, -0.055] });
  return m;
}

function crate() {
  return roundedBox(0.3, 0.3, 0.3, 0.035, (c) => {
    const tapeX = Math.abs(c[0]) < 0.065;
    if (tapeX && (Math.abs(c[1]) > 0.26 || Math.abs(c[2]) > 0.26)) return "tape";
    return "card";
  }, 5);
}

function acUnit() {
  const m = roundedBox(0.6, 0.45, 0.5, 0.05, "metal", 5);
  // grille slats on both long faces
  for (const z of [-1, 1]) {
    for (let k = 0; k < 6; k++) m.add(box(0.48, 0.022, 0.02, "metal_d"), { t: [0, -0.3 + k * 0.11, z * 0.505] });
  }
  m.add(cylinder(0.32, 0.02, "metal_d", 20), { t: [0, 0.46, 0] });
  m.add(cylinder(0.08, 0.025, "dark", 10), { t: [0, 0.47, 0] });
  return m;
}

function vent() {
  const m = new Mesh();
  m.add(cylinder(0.14, 0.45, "metal", 14), { t: [0, 0.45, 0] });
  m.add(lathe([[0.0, 1.12, 0, 1], [0.3, 0.98, 0.4, 0.9], [0.3, 0.95, 1, 0], [0.12, 0.95, 0, -1]], 14, "metal_d"));
  return m;
}

function waterTank() {
  const m = new Mesh();
  m.add(cylinder(1.5, 1.2, (c) => (Math.abs(((c[1] + 1.2) % 0.8) - 0.4) < 0.05 ? "metal_d" : "wood"), 24), { t: [0, 3.6, 0] });
  m.add(lathe([[0.0, 5.7, 0, 1], [1.62, 4.8, 0.5, 0.8], [1.62, 4.78, 0, -1], [0, 4.78, 0, -1]], 24, "tar_l"));
  for (const [x, z] of [[1, 1], [1, -1], [-1, 1], [-1, -1]]) {
    m.add(box(0.1, 1.2, 0.1, "metal_d"), { t: [x * 1.0, 1.2, z * 1.0] });
  }
  return m;
}

function lampPost() {
  const m = new Mesh();
  m.add(cylinder(0.06, 1.3, "dark", 10), { t: [0, 1.3, 0] });
  m.add(roundedBox(0.12, 0.12, 0.12, 0.04, "lamp", 3), { t: [0, 2.68, 0] });
  m.add(cylinder(0.18, 0.03, "dark", 12), { t: [0, 2.82, 0] });
  return m;
}

function puff() {
  return sphere(0.5, "dust", 10, 7);
}

function spark() {
  const m = new Mesh();
  // three crossed spikes: reads as a "pow" star from any angle
  for (const [rx, ry] of [[0, 0], [Math.PI / 2, 0], [Math.PI / 2, Math.PI / 2]]) {
    m.add(capsule(0.12, 0.38, "spark", 6, 2), { rx, ry });
  }
  return m;
}

// Floating arrow over a human player; tinted with the player colour.
function marker() {
  const m = new Mesh();
  m.add(lathe([[0.0, 0.0, -0.8, -0.6], [0.17, 0.26, 0.85, -0.5], [0.17, 0.3, 1, 0], [0.0, 0.3, 0, 1]], 16, "T"));
  return m;
}

function skyQuad() {
  const m = new Mesh();
  const n = [0, 0, 1];
  m.tri({ p: [-1, -1, 0], n }, { p: [1, -1, 0], n }, { p: [1, 1, 0], n }, "white");
  m.tri({ p: [-1, -1, 0], n }, { p: [1, 1, 0], n }, { p: [-1, 1, 0], n }, "white");
  return m;
}

// ---------------------------------------------------------------- ui
// White shapes; the hud tints them. Panel is 9-slice safe (20 px corners).
function writeUi() {
  const dir = path.join(ROOT, "assets", "ui");
  const W = [255, 255, 255];
  const files = {
    panel: new png.Canvas(64, 64).draw(png.SDF.rect(32, 32, 31, 31, 18), W),
    circle: new png.Canvas(64, 64).draw(png.SDF.circle(32, 32, 31), W),
    ring: new png.Canvas(64, 64).draw(png.SDF.ring(32, 32, 27, 7), W),
    star: new png.Canvas(64, 64).draw(png.SDF.star(32, 33, 30, 13, 5), W),
  };
  // soft radial glow for banners and the vignette
  const glow = new png.Canvas(64, 64);
  for (let y = 0; y < 64; y++) for (let x = 0; x < 64; x++) {
    const d = Math.hypot(x + 0.5 - 32, y + 0.5 - 32) / 32;
    const a = Math.max(0, 1 - d);
    const i = (y * 64 + x) * 4;
    glow.data[i] = glow.data[i + 1] = glow.data[i + 2] = 255;
    glow.data[i + 3] = Math.round(255 * a * a);
  }
  files.glow = glow;
  fs.mkdirSync(dir, { recursive: true });
  for (const [name, c] of Object.entries(files)) c.save(path.join(dir, name + ".png"));
  const atlas = Object.keys(files).map((n) => `images {\n  image: "/assets/ui/${n}.png"\n}\n`).join("") +
    "margin: 2\nextrude_borders: 2\ninner_padding: 0\n";
  fs.writeFileSync(path.join(ROOT, "assets", "ui.atlas"), atlas);
}

const BLOCKS = ["tar", "tar_l", "concrete", "concrete_l", "brick", "metal", "metal_d", "dark", "glass", "yellow", "wood", "white", "orange", "red"];

function main() {
  const preview = process.argv.includes("--preview") ? process.argv[process.argv.indexOf("--preview") + 1] : null;
  const pal = writePalette();
  writeUi();
  const out = [];
  out.push(writeGltf("head", head()));
  out.push(writeGltf("torso", torso()));
  out.push(writeGltf("arm", arm()));
  out.push(writeGltf("thigh", thigh()));
  out.push(writeGltf("shin", shin()));
  out.push(writeGltf("crate", crate()));
  out.push(writeGltf("ac_unit", acUnit()));
  out.push(writeGltf("vent", vent()));
  out.push(writeGltf("water_tank", waterTank()));
  out.push(writeGltf("lamp_post", lampPost()));
  out.push(writeGltf("puff", puff()));
  out.push(writeGltf("spark", spark()));
  out.push(writeGltf("sky_quad", skyQuad()));
  out.push(writeGltf("marker", marker()));
  for (const b of BLOCKS) out.push(writeGltf("block_" + b, box(0.5, 0.5, 0.5, b)));
  // every file in the folder must come from this run
  const names = new Set(out.map((o) => o.name + ".gltf"));
  for (const f of fs.readdirSync(MESH_DIR)) if (!names.has(f)) fs.unlinkSync(path.join(MESH_DIR, f));
  let total = 0;
  for (const o of out) { total += o.bytes; console.log(`${o.name.padEnd(18)} ${String(o.tris).padStart(5)} tris  ${(o.bytes / 1024).toFixed(1)} KB`); }
  console.log(`total ${(total / 1024).toFixed(1)} KB, palette ${pal.w}x${pal.h}`);
  if (preview) png.write(path.resolve(preview), pal.w, pal.h, pal.buf);
}

main();
