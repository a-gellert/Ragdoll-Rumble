// Builds main/main.collection (puppets, camera, hud, skyline, street), one
// collection per arena in main/arenas/ (spawned by game.script through a
// collectionfactory at the start of every round), the fx prototypes and
// game/arena.lua. Code is the source of truth: re-run after edits.
//
//   node tools/gen_level.js
//
// Notes that cost time to learn (see README):
// - 3D collision shapes ignore game object scale: every collider GO stays at
//   scale 1 and its half extents are written explicitly. Only visual-only
//   objects are scaled.
// - Collision masks are repeated `mask:` fields, never a comma list.
// - Each puppet has its own group (p1..p4) so its parts do not collide with
//   each other but do collide with the other puppets.
// - Every arena floor is at y = 0 and fits inside x +-10, z +-8: the sun's
//   shadow box and the near skyline ring are built around that.
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const PUPPET_GROUPS = ["p1", "p2", "p3", "p4"];
const PARAPET = { h: 0.35, t: 0.3 };

// Seeded RNG for the skyline, so the level file is byte-identical on every run.
function rng(seed) {
  let s = seed % 2147483647;
  if (s <= 0) s += 2147483646;
  return () => (s = (s * 16807) % 2147483647) / 2147483647;
}

// ---------------------------------------------------------------- text format helpers
const q = (s) => '"' + s.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n") + '"';
const v3 = (name, [x, y, z]) => `${name} {\n  x: ${num(x)}\n  y: ${num(y)}\n  z: ${num(z)}\n}\n`;
const quat = (name, [x, y, z, w]) => `${name} {\n  x: ${num(x)}\n  y: ${num(y)}\n  z: ${num(z)}\n  w: ${num(w)}\n}\n`;
function num(v) {
  const r = Math.round(v * 10000) / 10000;
  return Number.isInteger(r) ? r.toFixed(1) : String(r);
}
const yawQuat = (a) => [0, Math.sin(a / 2), 0, Math.cos(a / 2)];

function model(mesh, material, { id = "model", textures = true } = {}) {
  let d = `mesh: "/assets/meshes/${mesh}.gltf"\nname: "${id}"\nmaterials {\n  name: "default"\n  material: "/assets/materials/${material}.material"\n`;
  if (textures) d += `  textures {\n    sampler: "tex0"\n    texture: "/assets/textures/palette.png"\n  }\n`;
  d += "}\n";
  return `embedded_components {\n  id: "${id}"\n  type: "model"\n  data: ${q(d)}\n}\n`;
}

function collider({ type = "STATIC", mass = 0, friction = 0.8, restitution = 0, group, masks, half, ld = 0.1, ad = 0.3, at = [0, 0, 0] }) {
  let d = `collision_shape: ""\ntype: COLLISION_OBJECT_TYPE_${type}\nmass: ${num(mass)}\nfriction: ${num(friction)}\nrestitution: ${num(restitution)}\ngroup: "${group}"\n`;
  for (const m of masks) d += `mask: "${m}"\n`;
  d += `embedded_collision_shape {\n  shapes {\n    shape_type: TYPE_BOX\n    position { x: ${num(at[0])} y: ${num(at[1])} z: ${num(at[2])} }\n    rotation { x: 0.0 y: 0.0 z: 0.0 w: 1.0 }\n    index: 0\n    count: 3\n  }\n`;
  d += `  data: ${num(half[0])}\n  data: ${num(half[1])}\n  data: ${num(half[2])}\n}\n`;
  d += `linear_damping: ${num(ld)}\nangular_damping: ${num(ad)}\nlocked_rotation: false\nbullet: false\n`;
  return `embedded_components {\n  id: "co"\n  type: "collisionobject"\n  data: ${q(d)}\n}\n`;
}

const script = (p, id = "script") => `components {\n  id: "${id}"\n  component: "${p}"\n}\n`;

// ---------------------------------------------------------------- collection builder
let out = [];
let blockN = 0;
function begin() {
  out = [];
  blockN = 0;
}
function save(file, name) {
  const text = `name: "${name}"\nscale_along_z: 0\n` + out.join("");
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text);
  return text;
}
function inst(id, data, { p = [0, 0, 0], r = [0, 0, 0, 1], s = [1, 1, 1], children = [] } = {}) {
  let t = `embedded_instances {\n  id: "${id}"\n`;
  for (const c of children) t += `  children: "${c}"\n`;
  t += `  data: ${q(data)}\n`;
  t += v3("position", p).replace(/^/gm, "  ").replace(/^  $/gm, "");
  t += quat("rotation", r).replace(/^/gm, "  ").replace(/^  $/gm, "");
  t += v3("scale3", s).replace(/^/gm, "  ").replace(/^  $/gm, "");
  t += "}\n";
  out.push(t.replace(/\n\n/g, "\n"));
}
function ref(id, proto, p = [0, 0, 0]) {
  let t = `instances {\n  id: "${id}"\n  prototype: "${proto}"\n`;
  t += v3("position", p).replace(/^/gm, "  ").replace(/^  $/gm, "");
  t += "}\n";
  out.push(t.replace(/\n\n/g, "\n"));
}

const GROUND_MASKS = ["prop", ...PUPPET_GROUPS];
// arena being built: walkable floor rectangles and solid footprints (for checks)
let A = null;

// visual block, scaled; optional static collider in a separate unscaled GO
function block(color, center, size, { solid = false, material = "lit", ry = 0 } = {}) {
  const id = `blk${++blockN}`;
  inst(id, model("block_" + color, material, { textures: material !== "building" }), { p: center, s: size, r: yawQuat(ry) });
  if (solid) {
    inst(id + "_co", collider({ group: "ground", masks: GROUND_MASKS, half: size.map((v) => v / 2) }), { p: center });
    if (A) A.solids.push({ x0: center[0] - size[0] / 2, x1: center[0] + size[0] / 2, z0: center[2] - size[2] / 2, z1: center[2] + size[2] / 2, top: center[1] + size[1] / 2 });
  }
}
function prop(id, mesh, p, { half = null, ry = 0, material = "toon", at = [0, 0, 0] } = {}) {
  let data = model(mesh, material);
  if (half) {
    data += collider({ group: "ground", masks: GROUND_MASKS, half, at });
    // footprint for the spawn checks; quarter turns swap x and z
    const [hx, hz] = Math.abs(Math.sin(ry)) > 0.5 ? [half[2], half[0]] : [half[0], half[2]];
    if (A) A.solids.push({ x0: p[0] - hx, x1: p[0] + hx, z0: p[2] - hz, z1: p[2] + hz, top: p[1] + at[1] + half[1] });
  }
  inst(id, data, { p, r: yawQuat(ry) });
}

// a floor slab: top at y = 0, walkable, 1 m thick collider
let slabN = 0;
function slab(x0, x1, z0, z1, color = "tar") {
  const cx = (x0 + x1) / 2, cz = (z0 + z1) / 2, w = x1 - x0, d = z1 - z0;
  inst(`floor${++slabN}_co`, collider({ group: "ground", masks: GROUND_MASKS, half: [w / 2, 0.5, d / 2], friction: 0.9 }), { p: [cx, -0.5, cz] });
  block(color, [cx, -0.15, cz], [w, 0.3, d]);
  A.walk.push([x0, x1, z0, z1]);
}
// a plank or bridge lying on top: 0.1 m step, walkable
function plank(x0, x1, z0, z1, color = "wood") {
  block(color, [(x0 + x1) / 2, 0.04, (z0 + z1) / 2], [x1 - x0, 0.12, z1 - z0], { solid: true });
  A.solids.pop(); // walkable, not an obstacle
  A.walk.push([x0, x1, z0, z1]);
}
// the building under a slab, for looks only (collision ends at the slab)
function column(x0, x1, z0, z1) {
  block("concrete", [(x0 + x1) / 2, -40.3, (z0 + z1) / 2], [x1 - x0, 80, z1 - z0], { material: "building" });
}
// low wall you can step over, with hazard stripes on top
function parapet(x0, x1, z0, z1) {
  const P = PARAPET;
  block("concrete_l", [(x0 + x1) / 2, P.h / 2, (z0 + z1) / 2], [x1 - x0, P.h, z1 - z0], { solid: true });
  A.solids.pop(); // you can walk over it: not an obstacle for spawns
  stripes(x0, x1, z0, z1, P.h + 0.01, 0.02);
}
// yellow-black stripes along the long side of a strip
function stripes(x0, x1, z0, z1, y = 0.006, h = 0.012) {
  const alongX = x1 - x0 >= z1 - z0;
  const len = alongX ? x1 - x0 : z1 - z0;
  const n = Math.max(1, Math.round(len));
  const seg = len / n;
  for (let i = 0; i < n; i++) {
    const c = i % 2 ? "yellow" : "dark";
    if (alongX) block(c, [x0 + seg * (i + 0.5), y, (z0 + z1) / 2], [seg, h, z1 - z0 + 0.02]);
    else block(c, [(x0 + x1) / 2, y, z0 + seg * (i + 0.5)], [x1 - x0 + 0.02, h, seg]);
  }
}
function lamps(points) {
  for (const [x, z] of points) prop(`lamp_${x}_${z}`.replace(/\./g, "_").replace(/-/g, "m"), "lamp_post", [x, 0, z]);
}
function crates(list) {
  A.crates = list;
  list.forEach(([x, z], i) => {
    inst(`crate${i + 1}`, model("crate", "toon") + collider({
      type: "DYNAMIC", mass: 3, friction: 0.7, group: "prop", masks: ["ground", "prop", ...PUPPET_GROUPS], half: [0.3, 0.3, 0.3], ld: 0.15, ad: 0.3,
    }), { p: [x, 0.31, z], r: yawQuat(i * 0.7) });
  });
}

// ---------------------------------------------------------------- arenas
// Every arena: id (also the i18n key arena_<id>), four spawns, two duel spawns,
// crates, walkable rectangles (from slab/plank) and waypoints for the bots.
const ARENAS = [
  {
    // the original: one big roof with a parapet all round
    id: "roof",
    spawns: [[-4.2, -2.4], [4.2, -2.4], [-4.2, 2.6], [4.2, 2.6]],
    duel: [[-3.2, 0.4], [3.2, 0.4]],
    nav: [],
    build() {
      const HX = 9, HZ = 7, P = PARAPET;
      slab(-HX, HX, -HZ, HZ);
      // lighter walkway tiles that break up the big dark slab
      for (let x = -7; x <= 7; x += 3.5) block("tar_l", [x, 0.005, 0], [2.6, 0.02, HZ * 2 - 2.2]);
      parapet(-HX, HX, -HZ, -HZ + P.t);
      parapet(-HX, HX, HZ - P.t, HZ);
      parapet(-HX, -HX + P.t, -HZ + P.t, HZ - P.t);
      parapet(HX - P.t, HX, -HZ + P.t, HZ - P.t);
      column(-HX - 0.3, HX + 0.3, -HZ - 0.3, HZ + 0.3);
      prop("ac1", "ac_unit", [-5.6, 0.45, -4.3], { half: [0.6, 0.45, 0.5] });
      prop("ac2", "ac_unit", [6.1, 0.45, 4.0], { half: [0.6, 0.45, 0.5], ry: Math.PI / 2 });
      prop("vent1", "vent", [-7.4, 0, 1.0], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
      prop("vent2", "vent", [1.8, 0, 5.6], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
      prop("vent3", "vent", [7.6, 0, -5.4], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
      block("metal_d", [3.4, 0.12, -4.6], [2.6, 0.24, 1.8], { solid: true });
      block("glass", [3.4, 0.3, -4.6], [2.3, 0.14, 1.5]);
      lamps([[-8.4, -6.4], [8.4, -6.4], [-8.4, 6.4], [8.4, 6.4]]);
      crates([[-1.6, 4.6], [0.2, -5.2], [6.8, -1.0], [-7.0, -2.6], [-2.0, -0.4]]);
    },
  },
  {
    // building site: an open shaft in the middle with one plank across it,
    // parapet only at the back, a crane over it all
    id: "site",
    spawns: [[-5, -3.4], [5, -3.4], [-5, 3.6], [5, 3.6]],
    duel: [[-4, 0.8], [4, 0.8]],
    // around the shaft, and both ends of the plank
    nav: [[-2.8, -2.5], [2.8, -2.5], [-2.8, 2.5], [2.8, 2.5], [-2.9, 0], [2.9, 0]],
    build() {
      const HX = 9, HZ = 7, SX = 1.8, SZ = 1.5, P = PARAPET;
      slab(-HX, -SX, -HZ, HZ, "concrete");
      slab(SX, HX, -HZ, HZ, "concrete");
      slab(-SX, SX, -HZ, -SZ, "concrete");
      slab(-SX, SX, SZ, HZ, "concrete");
      // fresh screed patches
      block("concrete_l", [-5.4, 0.004, -1.2], [3.6, 0.01, 4.4]);
      block("concrete_l", [5.6, 0.004, 2.0], [3.2, 0.01, 3.6]);
      plank(-2.3, 2.3, -0.45, 0.45);
      // hazard tape round the shaft
      stripes(-SX - 0.25, SX + 0.25, -SZ - 0.25, -SZ);
      stripes(-SX - 0.25, SX + 0.25, SZ, SZ + 0.25);
      stripes(-SX - 0.25, -SX, -SZ, SZ);
      stripes(SX, SX + 0.25, -SZ, SZ);
      // open edges: tape instead of a wall
      stripes(-HX, HX, HZ - 0.25, HZ);
      stripes(-HX, -HX + 0.25, -HZ + P.t, HZ - 0.25);
      stripes(HX - 0.25, HX, -HZ + P.t, HZ - 0.25);
      parapet(-HX, HX, -HZ, -HZ + P.t);
      // the building, hollow where the shaft goes down, and a dark floor deep in it
      column(-HX - 0.3, -SX, -HZ - 0.3, HZ + 0.3);
      column(SX, HX + 0.3, -HZ - 0.3, HZ + 0.3);
      column(-SX, SX, -HZ - 0.3, -SZ);
      column(-SX, SX, SZ, HZ + 0.3);
      block("dark", [0, -9, 0], [SX * 2, 0.4, SZ * 2]);
      // tower crane at the back: mast (solid), jib, counter-weight, hook
      block("yellow", [7.6, 3.6, -6.0], [0.5, 7.2, 0.5], { solid: true });
      block("yellow", [2.6, 7.4, -6.0], [13, 0.35, 0.45]);
      block("concrete", [9.8, 7.1, -6.0], [1.2, 0.9, 0.9]);
      block("dark", [-1.5, 5.7, -6.0], [0.05, 3.2, 0.05]);
      block("metal_d", [-1.5, 4.0, -6.0], [0.35, 0.3, 0.35]);
      // brick pallets and girder stacks: obstacles to climb
      block("wood", [-7.1, 0.06, 5.3], [1.3, 0.12, 1.0]);
      block("brick", [-7.1, 0.4, 5.3], [1.2, 0.56, 0.9], { solid: true });
      block("wood", [7.0, 0.06, 5.4], [1.3, 0.12, 1.0]);
      block("brick", [7.0, 0.4, 5.4], [1.2, 0.56, 0.9], { solid: true });
      block("metal_d", [-6.4, 0.13, -5.0], [2.8, 0.26, 0.4], { solid: true });
      block("metal_d", [-6.4, 0.13, -4.4], [2.8, 0.26, 0.4], { solid: true });
      block("orange", [4.0, 0.25, -5.6], [0.5, 0.5, 0.5], { solid: true });
      block("white", [4.0, 0.52, -5.6], [0.52, 0.06, 0.52]);
      lamps([[-8.4, -6.4], [8.4, -6.4]]);
      crates([[-4.2, -1.2], [4.6, -1.6], [-3.0, 5.2], [3.4, 5.6], [0.0, -4.6]]);
    },
  },
  {
    // two houses with a gap between them and two planks across
    id: "twin",
    spawns: [[-5.8, -3], [5.8, -3], [-5.8, 3], [5.8, 3]],
    duel: [[-3.6, 0], [3.6, 0]],
    nav: [[-2.4, -3.2], [2.4, -3.2], [-2.4, 3.2], [2.4, 3.2]],
    build() {
      const X0 = 1.1, X1 = 9.5, HZ = 6, P = PARAPET;
      slab(-X1, -X0, -HZ, HZ, "tar");
      slab(X0, X1, -HZ, HZ, "concrete");
      for (let x = -8; x <= -2; x += 3) block("tar_l", [x, 0.005, 0], [2.0, 0.02, HZ * 2 - 2]);
      plank(-1.7, 1.7, -3.85, -2.55);
      plank(-1.7, 1.7, 2.55, 3.85);
      for (const s of [-1, 1]) {
        const a = s * X0, b = s * X1;
        const lo = Math.min(a, b), hi = Math.max(a, b);
        parapet(lo, hi, -HZ, -HZ + P.t);
        parapet(lo, hi, HZ - P.t, HZ);
        if (s < 0) parapet(-X1, -X1 + P.t, -HZ + P.t, HZ - P.t);
        else parapet(X1 - P.t, X1, -HZ + P.t, HZ - P.t);
        // tape along the gap
        if (s < 0) stripes(-X0 - 0.25, -X0, -HZ + P.t, HZ - P.t);
        else stripes(X0, X0 + 0.25, -HZ + P.t, HZ - P.t);
      }
      column(-X1 - 0.3, -X0, -HZ - 0.3, HZ + 0.3);
      column(X0, X1 + 0.3, -HZ - 0.3, HZ + 0.3);
      // a cable hanging over the gap
      block("dark", [0, 2.4, -0.8], [2.6, 0.04, 0.04]);
      prop("ac1", "ac_unit", [-7.6, 0.45, -4.3], { half: [0.6, 0.45, 0.5] });
      prop("ac2", "ac_unit", [7.6, 0.45, 4.4], { half: [0.6, 0.45, 0.5], ry: Math.PI / 2 });
      prop("vent1", "vent", [-3.6, 0, 4.6], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
      prop("vent2", "vent", [3.8, 0, -4.6], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
      block("metal_d", [6.2, 0.12, -0.2], [2.4, 0.24, 1.6], { solid: true });
      block("glass", [6.2, 0.3, -0.2], [2.1, 0.14, 1.3]);
      lamps([[-9.0, -5.5], [-9.0, 5.5], [9.0, -5.5], [9.0, 5.5]]);
      crates([[-4.5, -1.2], [-7.2, 3.6], [3.4, -1.8], [7.2, 2.6]]);
    },
  },
  {
    // helipad: small, no wall, nothing to hide behind
    id: "pad",
    spawns: [[-2.6, -2.0], [2.6, -2.0], [-2.6, 2.2], [2.6, 2.2]],
    duel: [[-2.2, 0.2], [2.2, 0.2]],
    nav: [],
    build() {
      const HX = 4.6, HZ = 4.2;
      slab(-HX, HX, -HZ, HZ, "tar");
      // landing circle and the H
      const R = 2.1, N = 20;
      for (let i = 0; i < N; i++) {
        const a = (i / N) * Math.PI * 2;
        block("white", [Math.cos(a) * R, 0.006, Math.sin(a) * R], [0.24, 0.012, 0.72], { ry: -a });
      }
      block("yellow", [-0.7, 0.008, 0], [0.34, 0.012, 2.0]);
      block("yellow", [0.7, 0.008, 0], [0.34, 0.012, 2.0]);
      block("yellow", [0, 0.008, 0], [1.1, 0.012, 0.34]);
      // edge stripes and lights
      stripes(-HX, HX, -HZ, -HZ + 0.25);
      stripes(-HX, HX, HZ - 0.25, HZ);
      stripes(-HX, -HX + 0.25, -HZ + 0.25, HZ - 0.25);
      stripes(HX - 0.25, HX, -HZ + 0.25, HZ - 0.25);
      for (let x = -HX + 0.6; x <= HX - 0.5; x += 1.7) {
        block("orange", [x, 0.05, -HZ + 0.12], [0.14, 0.1, 0.14]);
        block("orange", [x, 0.05, HZ - 0.12], [0.14, 0.1, 0.14]);
      }
      column(-HX - 0.2, HX + 0.2, -HZ - 0.2, HZ + 0.2);
      // radio mast and a windsock at the back corners
      block("metal", [4.0, 2.0, -3.6], [0.2, 4.0, 0.2], { solid: true });
      block("red", [4.0, 4.1, -3.6], [0.24, 0.24, 0.24]);
      block("metal", [-4.0, 1.4, -3.6], [0.12, 2.8, 0.12], { solid: true });
      block("orange", [-3.55, 2.6, -3.6], [0.8, 0.28, 0.28]);
      block("white", [-3.05, 2.6, -3.6], [0.3, 0.22, 0.22]);
      crates([[0, -3.1], [-3.3, 0.6], [3.3, -0.4]]);
    },
  },
];

// ---------------------------------------------------------------- arena checks
function inside(r, x, z, m) {
  return x >= r[0] + m && x <= r[1] - m && z >= r[2] + m && z <= r[3] - m;
}
function onFloor(a, x, z, m) {
  return a.walk.some((r) => inside(r, x, z, m));
}
function check(a) {
  const err = (msg) => { throw new Error(`arena ${a.id}: ${msg}`); };
  const clearOf = (x, z, pad) => a.solids.every((s) => x < s.x0 - pad || x > s.x1 + pad || z < s.z0 - pad || z > s.z1 + pad);
  for (const [x, z] of [...a.spawns, ...a.duel]) {
    if (!onFloor(a, x, z, 1.2)) err(`spawn ${x},${z} too close to a drop`);
    if (!clearOf(x, z, 0.6)) err(`spawn ${x},${z} inside an obstacle`);
    for (const [cx, cz] of a.crates) if (Math.hypot(cx - x, cz - z) < 0.9) err(`crate ${cx},${cz} on spawn ${x},${z}`);
  }
  for (const [x, z] of a.crates) {
    if (!onFloor(a, x, z, 0.4)) err(`crate ${x},${z} off the floor`);
    if (!clearOf(x, z, 0.35)) err(`crate ${x},${z} inside an obstacle`);
  }
  for (const [x, z] of a.nav) if (!onFloor(a, x, z, 0.3)) err(`waypoint ${x},${z} off the floor`);
  for (const r of a.walk) if (Math.abs(r[0]) > 10 || Math.abs(r[1]) > 10 || Math.abs(r[2]) > 8 || Math.abs(r[3]) > 8) err("floor outside x +-10, z +-8");
}

for (const a of ARENAS) {
  begin();
  A = a;
  a.walk = [];
  a.solids = [];
  slabN = 0;
  a.build();
  check(a);
  const text = save(path.join(ROOT, "main", "arenas", a.id + ".collection"), a.id);
  console.log(`arena ${a.id.padEnd(5)} ${String(out.length).padStart(3)} objects, ${a.crates.length} crates, ${(text.length / 1024).toFixed(1)} KB`);
}
A = null;

// ---------------------------------------------------------------- main collection
begin();
// skyline (shared by every arena)
const rnd = rng(20261209);
const placed = [];
let bN = 0;
for (let tries = 0; tries < 600 && bN < 46; tries++) {
  const ang = rnd() * Math.PI * 2;
  const dist = 17 + rnd() * 55;
  const x = Math.cos(ang) * dist, z = Math.sin(ang) * dist;
  const w = 6 + rnd() * 9, d = 6 + rnd() * 9;
  if (placed.some((b) => Math.abs(b.x - x) < (b.w + w) / 2 + 2 && Math.abs(b.z - z) < (b.d + d) / 2 + 2)) continue;
  // keep the near ring low so it never hides the arena
  const near = dist < 28;
  const top = near ? -3 - rnd() * 9 : -8 + rnd() * 30;
  placed.push({ x, z, w, d, top });
  bN++;
  block("concrete", [x, top - 40, z], [w, 80, d], { material: "building" });
}
// a water tank on each of the two closest neighbours sells the scale
const near = placed.filter((b) => b.top < 0).sort((a, b) => Math.hypot(a.x, a.z) - Math.hypot(b.x, b.z));
if (near[0]) prop("tank", "water_tank", [near[0].x, near[0].top, near[0].z], { material: "lit" });
if (near[1]) prop("tank2", "water_tank", [near[1].x + 1.5, near[1].top, near[1].z - 1], { material: "lit" });
// street far below: catches fallen puppets out of sight
inst("street_co", collider({ group: "ground", masks: GROUND_MASKS, half: [150, 1, 150] }), { p: [0, -46, 0] });
block("dark", [0, -45.5, 0], [300, 1, 300]);

// ---------------------------------------------------------------- puppets
// Part layout relative to the puppet's feet; colliders are the source for the
// meshes in tools/gen_assets.js. Puppets start parked on the street; every
// round game.script puts them on the arena's spawns.
const PARTS = [
  { name: "torso", mesh: "torso", pos: [0, 1.7, 0], half: [0.35, 0.5, 0.2], mass: 8, friction: 0.7 },
  { name: "head", mesh: "head", pos: [0, 2.41, 0], half: [0.21, 0.21, 0.21], mass: 2, friction: 0.6 },
  { name: "arm_l", mesh: "arm", pos: [-0.43, 1.8, 0], half: [0.08, 0.4, 0.08], mass: 2.5, friction: 0.6 },
  { name: "arm_r", mesh: "arm", pos: [0.43, 1.8, 0], half: [0.08, 0.4, 0.08], mass: 2.5, friction: 0.6 },
  { name: "thigh_l", mesh: "thigh", pos: [-0.18, 0.9, 0], half: [0.1, 0.3, 0.1], mass: 1.2, friction: 0.7 },
  { name: "thigh_r", mesh: "thigh", pos: [0.18, 0.9, 0], half: [0.1, 0.3, 0.1], mass: 1.2, friction: 0.7 },
  { name: "shin_l", mesh: "shin", pos: [-0.18, 0.3, 0], half: [0.09, 0.3, 0.09], mass: 0.9, friction: 0.9 },
  { name: "shin_r", mesh: "shin", pos: [0.18, 0.3, 0], half: [0.09, 0.3, 0.09], mass: 0.9, friction: 0.9 },
];
PUPPET_GROUPS.forEach((g, i) => {
  const sx = 60 + i * 3, sz = 60, sy = -44.9;
  for (const part of PARTS) {
    const [lx, ly, lz] = part.pos;
    inst(`${g}_${part.name}`, model(part.mesh, "toon") + collider({
      type: "DYNAMIC", mass: part.mass, friction: part.friction, group: g,
      masks: ["ground", "prop", ...PUPPET_GROUPS.filter((o) => o !== g)], half: part.half,
    }), { p: [sx + lx, sy + ly, sz + lz] });
  }
});

// arrows over the human players (positioned by game.script)
for (const i of [1, 2]) inst(`marker${i}`, model("marker", "toon"), { p: [0, -60, 0] });

// ---------------------------------------------------------------- systems
const factory = (id, proto) => `embedded_components {\n  id: "${id}"\n  type: "factory"\n  data: ${q(`prototype: "${proto}"\n`)}\n}\n`;
const cfactory = (id, proto) => `embedded_components {\n  id: "${id}"\n  type: "collectionfactory"\n  data: ${q(`prototype: "${proto}"\nload_dynamically: false\n`)}\n}\n`;
inst("game", script("/main/game.script") +
  factory("puff", "/main/fx_puff.go") + factory("spark", "/main/fx_spark.go") +
  ARENAS.map((a) => cfactory("arena_" + a.id, `/main/arenas/${a.id}.collection`)).join(""));
inst("camera", script("/main/camera.script") +
  `embedded_components {\n  id: "camera"\n  type: "camera"\n  data: ${q("aspect_ratio: 1.7777778\nfov: 0.9\nnear_z: 0.1\nfar_z: 400.0\nauto_aspect_ratio: 1\northographic_zoom: 1.0\n")}\n}\n`,
  { p: [0, 9, 14], r: [-0.2588, 0, 0, 0.9659], children: ["sky"] });
inst("sky", model("sky_quad", "sky", { textures: false }), { p: [0, 0, -1] });
ref("audio", "/main/audio.go");

const collection = save(path.join(ROOT, "main", "main.collection"), "main");
const mainObjects = out.length;

// fx prototypes: plain lit models, pooled by game.script
fs.writeFileSync(path.join(ROOT, "main", "fx_puff.go"), model("puff", "lit"));
fs.writeFileSync(path.join(ROOT, "main", "fx_spark.go"), model("spark", "lit"));

// ---------------------------------------------------------------- game/arena.lua
// arena numbers for Lua, so gameplay and level never disagree
const pts = (list) => list.map(([x, z]) => `{ x = ${x}, z = ${z} }`).join(", ");
const lua = `-- Generated by tools/gen_level.js. Do not edit.\n` +
  `-- list: every arena; walk = floor rectangles { x0, x1, z0, z1 } at y = 0,\n` +
  `-- nav = waypoints for the bots (see game/nav.lua).\nreturn {\n` +
  `\tlist = {\n` +
  ARENAS.map((a) => {
    const xs = a.walk.flatMap((r) => [Math.abs(r[0]), Math.abs(r[1])]);
    const zs = a.walk.flatMap((r) => [Math.abs(r[2]), Math.abs(r[3])]);
    return `\t\t{\n\t\t\tid = "${a.id}",\n\t\t\tcrates = ${a.crates.length},\n` +
      `\t\t\tbounds = { hx = ${Math.max(...xs)}, hz = ${Math.max(...zs)} },\n` +
      `\t\t\tspawns = { ${pts(a.spawns)} },\n` +
      `\t\t\tduel = { ${pts(a.duel)} },\n` +
      `\t\t\twalk = {\n${a.walk.map((r) => `\t\t\t\t{ ${r.join(", ")} },`).join("\n")}\n\t\t\t},\n` +
      `\t\t\tnav = { ${a.nav.map(([x, z]) => `{ ${x}, ${z} }`).join(", ")} },\n\t\t},\n`;
  }).join("") +
  `\t},\n` +
  `\tparts = {\n${PARTS.map((p) => `\t\t{ name = "${p.name}", x = ${p.pos[0]}, y = ${p.pos[1]}, z = ${p.pos[2]}, hx = ${p.half[0]}, hy = ${p.half[1]}, hz = ${p.half[2]} },`).join("\n")}\n\t},\n}\n`;
fs.writeFileSync(path.join(ROOT, "game", "arena.lua"), lua);

console.log(`main.collection: ${mainObjects} objects, ${bN} skyline buildings, ${(collection.length / 1024).toFixed(1)} KB; ${ARENAS.length} arenas`);
