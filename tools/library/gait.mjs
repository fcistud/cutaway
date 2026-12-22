// Works out how fast a creature really walks and when its feet land:  node gait.mjs model.glb …  → JSON
// For every walk and run clip it poses the skeleton 60 times a second and follows the lowest joints. While a foot is
// on the ground it slides backwards under the body at exactly the speed the body should move forwards, so moving the
// model at that speed keeps its feet planted. Speeds are per metre of height (per metre of length for fish).
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';

const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const mul = (a, b) => { const o = new Array(16).fill(0); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) o[c * 4 + r] += a[k * 4 + r] * b[c * 4 + k]; return o; };
const trs = (t, q, s) => { const [x, y, z, w] = q; return [
  (1 - 2 * (y * y + z * z)) * s[0], 2 * (x * y + z * w) * s[0], 2 * (x * z - y * w) * s[0], 0,
  2 * (x * y - z * w) * s[1], (1 - 2 * (x * x + z * z)) * s[1], 2 * (y * z + x * w) * s[1], 0,
  2 * (x * z + y * w) * s[2], 2 * (y * z - x * w) * s[2], (1 - 2 * (x * x + y * y)) * s[2], 0, t[0], t[1], t[2], 1]; };

function sampler(channel) {
  const s = channel.getSampler(), times = s.getInput().getArray(), out = s.getOutput(), quat = channel.getTargetPath() === 'rotation';
  const step = s.getInterpolation() === 'STEP';
  return (t) => {
    let i = 0; while (i < times.length - 1 && times[i + 1] <= t) i++;
    const a = out.getElement(i, []); if (i >= times.length - 1 || t <= times[0] || step) return a;
    const b = out.getElement(i + 1, []), k = (t - times[i]) / (times[i + 1] - times[i]);
    const flip = quat && a.reduce((n, v, j) => n + v * b[j], 0) < 0 ? -1 : 1;
    const r = a.map((v, j) => v * (1 - k) + flip * b[j] * k);
    if (!quat) return r; const n = Math.hypot(...r); return r.map((v) => v / n);
  };
}

function lengthOf(anim) { return Math.max(...anim.listSamplers().map((s) => { const a = s.getInput().getArray(); return a[a.length - 1]; })); }

function follow(doc, anim, fps = 60) {
  const joints = doc.getRoot().listSkins().flatMap((s) => s.listJoints());
  const tracks = new Map();
  for (const c of anim.listChannels()) { const n = c.getTargetNode(); if (!tracks.has(n)) tracks.set(n, {}); tracks.get(n)[c.getTargetPath()] = sampler(c); }
  const T = lengthOf(anim), N = Math.max(8, Math.round(T * fps)), paths = joints.map(() => []);
  for (let i = 0; i < N; i++) {
    const t = (i / N) * T, world = new Map();
    const at = (n) => {
      if (world.has(n)) return world.get(n);
      const k = tracks.get(n) || {};
      const m = trs(k.translation ? k.translation(t) : n.getTranslation(), k.rotation ? k.rotation(t) : n.getRotation(), k.scale ? k.scale(t) : n.getScale());
      const p = n.getParentNode(), w = p ? mul(at(p), m) : m; world.set(n, w); return w;
    };
    joints.forEach((j, q) => { const w = at(j); paths[q].push([w[12], w[13], w[14]]); });
  }
  return { T, N, joints, paths };
}

export function gait(doc, anim) {
  const { T, N, joints, paths } = follow(doc, anim);
  const lows = paths.map((p) => Math.min(...p.map((v) => v[1]))), ground = Math.min(...lows);
  const top = Math.max(...paths.map((p) => Math.max(...p.map((v) => v[1])))), tall = top - ground;
  const range = (p, k) => Math.max(...p.map((v) => v[k])) - Math.min(...p.map((v) => v[k]));
  // feet: joints that come near the ground, swing backwards and forwards, and lift
  const feet = paths.map((p, i) => ({ p, i, low: lows[i] - ground, swing: range(p, 2), lift: range(p, 1) }))
    .filter((f) => f.low < tall * 0.14 && f.swing > tall * 0.08 && f.lift > tall * 0.015);
  const named = feet.filter((f) => /foot|toe|^FF|hoof/i.test(joints[f.i].getName()));
  if (!named.length) return { T };
  feet.length = 0; feet.push(...named);
  const dt = T / N, speeds = [], lands = [];
  for (const f of feet) {
    const lo = Math.min(...f.p.map((v) => v[1])), stance = f.p.map((v) => v[1] < lo + f.lift * 0.22);
    for (let i = 0; i < N; i++) {
      const j = (i + 1) % N; if (stance[i] && stance[j]) speeds.push(-(f.p[j][2] - f.p[i][2]) / dt);
      if (!stance[i] && stance[j]) lands.push(j * dt);
    }
  }
  speeds.sort((a, b) => a - b);
  lands.sort((a, b) => a - b);
  const hits = []; for (const l of lands) if (!hits.length || l - hits[hits.length - 1] > T * 0.09) hits.push(l);
  if (hits.length > 1 && hits[0] + T - hits[hits.length - 1] < T * 0.09) hits.pop();
  const mid = speeds[Math.floor(speeds.length / 2)] || 0;
  return { T, pace: mid, tall, hits, feet: feet.map((f) => joints[f.i].getName()) };
}

export { io, lengthOf };

if (process.argv[1].endsWith('gait.mjs')) {
  const out = {};
  for (const f of process.argv.slice(2)) {
    const doc = await io.read(f), r = {};
    for (const a of doc.getRoot().listAnimations()) { const n = a.getName(); r[n] = n === 'walk' || n === 'run' ? gait(doc, a) : { T: lengthOf(a) }; }
    out[f.split('/').pop().replace('.glb', '')] = r;
  }
  console.log(JSON.stringify(out));
}
