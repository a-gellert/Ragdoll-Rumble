// Builds main/main.collection (the rooftop arena, four puppets, camera, hud)
// and the fx prototypes. Code is the source of truth: re-run after edits.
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
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");

// ---------------------------------------------------------------- arena data (shared with game/arena.lua)
const ROOF = { hx: 9, hz: 7 };
const PARAPET = { h: 0.35, t: 0.3 };
const SPAWNS = [
  [-4.2, -2.4], [4.2, -2.4], [-4.2, 2.6], [4.2, 2.6],
];
const PUPPET_GROUPS = ["p1", "p2", "p3", "p4"];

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

const out = [];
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
let blockN = 0;
// visual block, scaled; optional static collider in a separate unscaled GO
function block(color, center, size, { solid = false, material = "lit" } = {}) {
  const id = `blk${++blockN}`;
  inst(id, model("block_" + color, material, { textures: material !== "building" }), { p: center, s: size });
  if (solid) {
    inst(id + "_co", collider({ group: "ground", masks: GROUND_MASKS, half: size.map((v) => v / 2) }), { p: center });
  }
}
function prop(id, mesh, p, { half = null, ry = 0, material = "toon", at = [0, 0, 0] } = {}) {
  let data = model(mesh, material);
  if (half) data += collider({ group: "ground", masks: GROUND_MASKS, half, at });
  inst(id, data, { p, r: yawQuat(ry) });
}

// ---------------------------------------------------------------- the roof
inst("roof_co", collider({ group: "ground", masks: GROUND_MASKS, half: [ROOF.hx, 0.5, ROOF.hz], friction: 0.9 }), { p: [0, -0.5, 0] });
block("tar", [0, -0.15, 0], [ROOF.hx * 2, 0.3, ROOF.hz * 2]);
// lighter walkway tiles that break up the big dark slab
for (let x = -7; x <= 7; x += 3.5) block("tar_l", [x, 0.005, 0], [2.6, 0.02, ROOF.hz * 2 - 2.2]);
// parapet: a low step around the edge; you can walk over it and fall off
const P = PARAPET;
block("concrete_l", [0, P.h / 2, -ROOF.hz + P.t / 2], [ROOF.hx * 2, P.h, P.t], { solid: true });
block("concrete_l", [0, P.h / 2, ROOF.hz - P.t / 2], [ROOF.hx * 2, P.h, P.t], { solid: true });
block("concrete_l", [-ROOF.hx + P.t / 2, P.h / 2, 0], [P.t, P.h, ROOF.hz * 2 - P.t * 2], { solid: true });
block("concrete_l", [ROOF.hx - P.t / 2, P.h / 2, 0], [P.t, P.h, ROOF.hz * 2 - P.t * 2], { solid: true });
// hazard stripes on top of the parapet
for (let i = 0; i < 18; i++) {
  const x = -ROOF.hx + 0.5 + i;
  block(i % 2 ? "yellow" : "dark", [x, P.h + 0.01, -ROOF.hz + P.t / 2], [1, 0.02, P.t + 0.02]);
  block(i % 2 ? "dark" : "yellow", [x, P.h + 0.01, ROOF.hz - P.t / 2], [1, 0.02, P.t + 0.02]);
}
// the building we stand on
block("concrete", [0, -40.3, 0], [ROOF.hx * 2 + 0.6, 80, ROOF.hz * 2 + 0.6], { material: "building" });

// roof furniture (static: you can climb it, and it blocks)
prop("ac1", "ac_unit", [-5.6, 0.45, -4.3], { half: [0.6, 0.45, 0.5] });
prop("ac2", "ac_unit", [6.1, 0.45, 4.0], { half: [0.6, 0.45, 0.5], ry: Math.PI / 2 });
prop("vent1", "vent", [-7.4, 0, 1.0], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
prop("vent2", "vent", [1.8, 0, 5.6], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
prop("vent3", "vent", [7.6, 0, -5.4], { half: [0.15, 0.55, 0.15], at: [0, 0.55, 0] });
block("metal_d", [3.4, 0.12, -4.6], [2.6, 0.24, 1.8], { solid: true });
block("glass", [3.4, 0.3, -4.6], [2.3, 0.14, 1.5]);
for (const [x, z] of [[-8.4, -6.4], [8.4, -6.4], [-8.4, 6.4], [8.4, 6.4]]) prop(`lamp_${x}_${z}`, "lamp_post", [x, 0, z]);

// throwable crates
const CRATES = [[-1.6, 4.6], [0.2, -5.2], [6.8, -1.0], [-7.0, -2.6], [-2.0, -0.4]];
CRATES.forEach(([x, z], i) => {
  inst(`crate${i + 1}`, model("crate", "toon") + collider({
    type: "DYNAMIC", mass: 3, friction: 0.7, group: "prop", masks: ["ground", "prop", ...PUPPET_GROUPS], half: [0.3, 0.3, 0.3], ld: 0.15, ad: 0.3,
  }), { p: [x, 0.31, z], r: yawQuat(i * 0.7) });
});

// ---------------------------------------------------------------- skyline
const rnd = rng(20261209);
const placed = [];
let bN = 0;
for (let tries = 0; tries < 600 && bN < 46; tries++) {
  const ang = rnd() * Math.PI * 2;
  const dist = 17 + rnd() * 55;
  const x = Math.cos(ang) * dist, z = Math.sin(ang) * dist;
  const w = 6 + rnd() * 9, d = 6 + rnd() * 9;
  if (placed.some((b) => Math.abs(b.x - x) < (b.w + w) / 2 + 2 && Math.abs(b.z - z) < (b.d + d) / 2 + 2)) continue;
  // keep the near ring low so it never hides the roof
  const near = dist < 28;
  const top = near ? -3 - rnd() * 9 : -8 + rnd() * 30;
  placed.push({ x, z, w, d, top });
  bN++;
  block("concrete", [x, top - 40, z], [w, 80, d], { material: "building" });
}
// a water tank and a billboard on the closest neighbours sell the scale
const near = placed.filter((b) => b.top < 0).sort((a, b) => Math.hypot(a.x, a.z) - Math.hypot(b.x, b.z));
if (near[0]) prop("tank", "water_tank", [near[0].x, near[0].top, near[0].z], { material: "lit" });
if (near[1]) prop("tank2", "water_tank", [near[1].x + 1.5, near[1].top, near[1].z - 1], { material: "lit" });
// street far below: catches fallen puppets out of sight
inst("street_co", collider({ group: "ground", masks: GROUND_MASKS, half: [150, 1, 150] }), { p: [0, -46, 0] });
block("dark", [0, -45.5, 0], [300, 1, 300]);

// ---------------------------------------------------------------- puppets
// Part layout relative to the puppet's feet; colliders are the source for the
// meshes in tools/gen_assets.js.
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
  const [sx, sz] = SPAWNS[i];
  const yaw = Math.atan2(sx, sz); // face the centre: forward is -Z rotated by yaw
  const c = Math.cos(yaw), s = Math.sin(yaw);
  for (const part of PARTS) {
    const [lx, ly, lz] = part.pos;
    const p = [sx + lx * c + lz * s, ly, sz - lx * s + lz * c];
    inst(`${g}_${part.name}`, model(part.mesh, "toon") + collider({
      type: "DYNAMIC", mass: part.mass, friction: part.friction, group: g,
      masks: ["ground", "prop", ...PUPPET_GROUPS.filter((o) => o !== g)], half: part.half,
    }), { p, r: yawQuat(yaw) });
  }
});

// arrows over the human players (positioned by game.script)
for (const i of [1, 2]) inst(`marker${i}`, model("marker", "toon"), { p: [0, -60, 0] });

// ---------------------------------------------------------------- systems
inst("game", script("/main/game.script") +
  `embedded_components {\n  id: "puff"\n  type: "factory"\n  data: ${q('prototype: "/main/fx_puff.go"\n')}\n}\n` +
  `embedded_components {\n  id: "spark"\n  type: "factory"\n  data: ${q('prototype: "/main/fx_spark.go"\n')}\n}\n`);
inst("camera", script("/main/camera.script") +
  `embedded_components {\n  id: "camera"\n  type: "camera"\n  data: ${q("aspect_ratio: 1.7777778\nfov: 0.9\nnear_z: 0.1\nfar_z: 400.0\nauto_aspect_ratio: 1\northographic_zoom: 1.0\n")}\n}\n`,
  { p: [0, 9, 14], r: [-0.2588, 0, 0, 0.9659], children: ["sky"] });
inst("sky", model("sky_quad", "sky", { textures: false }), { p: [0, 0, -1] });
ref("audio", "/main/audio.go");

const collection = `name: "main"\nscale_along_z: 0\n` + out.join("");
fs.writeFileSync(path.join(ROOT, "main", "main.collection"), collection);

// fx prototypes: plain lit models, pooled by game.script
fs.writeFileSync(path.join(ROOT, "main", "fx_puff.go"), model("puff", "lit"));
fs.writeFileSync(path.join(ROOT, "main", "fx_spark.go"), model("spark", "lit"));

// arena numbers for Lua, so gameplay and level never disagree
const lua = `-- Generated by tools/gen_level.js. Do not edit.\nreturn {\n` +
  `\troof = { hx = ${ROOF.hx}, hz = ${ROOF.hz} },\n` +
  `\tspawns = {\n${SPAWNS.map(([x, z]) => `\t\t{ x = ${x}, z = ${z} },`).join("\n")}\n\t},\n` +
  `\tcrates = ${CRATES.length},\n` +
  `\tparts = {\n${PARTS.map((p) => `\t\t{ name = "${p.name}", x = ${p.pos[0]}, y = ${p.pos[1]}, z = ${p.pos[2]}, hx = ${p.half[0]}, hy = ${p.half[1]}, hz = ${p.half[2]} },`).join("\n")}\n\t},\n}\n`;
fs.mkdirSync(path.join(ROOT, "game"), { recursive: true });
fs.writeFileSync(path.join(ROOT, "game", "arena.lua"), lua);

console.log(`main.collection: ${out.length} objects, ${bN} skyline buildings, ${(collection.length / 1024).toFixed(1)} KB`);
