// Makes one library model small and ready for the app:  node pack.mjs jobs.json
// jobs.json: [{ "in": "...glb", "out": "...glb", "clips": { "stand": "Idle", ... }, "without": ["Pistol"], "trims": { "walk": 1.17 } }]
//   npm i @gltf-transform/core @gltf-transform/extensions @gltf-transform/functions draco3dgltf sharp
// Unpacks Draco meshes (SceneKit can't read them), keeps only the animations the app plays, under the app's own names,
// drops keyframes that change nothing, shrinks textures to 512 px, and gives every bone a unique name without dots.
import { readFileSync } from 'node:fs';
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { dedup, prune, resample, textureCompress } from '@gltf-transform/functions';
import draco3d from 'draco3dgltf';
import sharp from 'sharp';

const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ 'draco3d.decoder': await draco3d.createDecoderModule() });

/** A few models have corners tied to no bone (not-a-number weights): give each the weights of its nearest good neighbour. */
function mendWeights(mesh) {
  for (const p of mesh.listPrimitives()) {
    const w = p.getAttribute('WEIGHTS_0'), j = p.getAttribute('JOINTS_0'), v = p.getAttribute('POSITION');
    if (!w || !j) continue;
    const bad = [], good = [];
    for (let i = 0; i < w.getCount(); i++) { const e = w.getElement(i, []); (e.every(Number.isFinite) && e[0] + e[1] + e[2] + e[3] > 0.01 ? good : bad).push(i); }
    for (const i of bad) {
      const a = v.getElement(i, []); let best = good[0], d = Infinity;
      for (const g of good) { const b = v.getElement(g, []), q = (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2; if (q < d) { d = q; best = g; } }
      w.setElement(i, w.getElement(best, [])); j.setElement(i, j.getElement(best, []));
    }
    if (bad.length) console.log(' ', mesh.getName(), 'mended', bad.length, 'corners');
  }
}

/** Keeps the first `seconds` of a clip. */
function trimClip(anim, seconds) {
  for (const s of new Set(anim.listSamplers())) {
    const t = s.getInput().getArray(), o = s.getOutput(), n = Math.max(1, t.findIndex((x) => x > seconds + 1e-3) === -1 ? t.length : t.findIndex((x) => x > seconds + 1e-3));
    if (n === t.length) continue;
    const size = o.getElementSize();
    s.setInput(s.getInput().clone().setArray(t.slice(0, n))); s.setOutput(o.clone().setArray(o.getArray().slice(0, n * size)));
  }
}

const short = (n) => (n || '').split('|').pop().replace(/\.\d+$/, '');

for (const job of JSON.parse(readFileSync(process.argv[2], 'utf8'))) {
  const doc = await io.read(job.in);
  const root = doc.getRoot();
  for (const ext of root.listExtensionsUsed()) if (/draco|meshopt|quantization/.test(ext.extensionName)) ext.dispose();
  for (const n of root.listNodes()) if ((job.without || []).includes(n.getName())) { n.setMesh(null); n.dispose(); }
  root.listMeshes().forEach(mendWeights);
  if (job.brighten) for (const m of root.listMaterials()) { const c = m.getBaseColorFactor(); m.setBaseColorFactor([...c.slice(0, 3).map((v) => Math.min(1, v * job.brighten)), c[3]]); }
  const all = root.listAnimations();
  const wanted = job.clips || {};
  const found = {};
  for (const [action, name] of Object.entries(wanted)) {
    const a = all.find((x) => x.getName() === name) || all.find((x) => short(x.getName()) === short(name));
    if (a) found[action] = a;
  }
  // one source clip can serve two actions (a fish swims whether it's standing or going): copy it
  const used = new Set();
  for (const [action, a] of Object.entries(found)) {
    let clip = a;
    if (used.has(a)) {
      clip = doc.createAnimation(action);
      for (const ch of a.listChannels()) {
        clip.addSampler(ch.getSampler());
        clip.addChannel(doc.createAnimationChannel().setTargetNode(ch.getTargetNode()).setTargetPath(ch.getTargetPath()).setSampler(ch.getSampler()));
      }
    }
    used.add(clip);
    clip.setName(action);
  }
  for (const a of all) if (!used.has(a)) { for (const c of a.listChannels()) c.dispose(); for (const s of a.listSamplers()) if (!s.listParents().some((p) => used.has(p))) s.dispose(); a.dispose(); }
  for (const [action, seconds] of Object.entries(job.trims || {})) if (found[action]) trimClip(root.listAnimations().find((a) => a.getName() === action), seconds);
  const taken = new Set();
  root.listNodes().forEach((n, i) => {
    let base = (n.getName() || `node${i}`).replace(/[.\/\[\]]/g, '_'), name = base, k = 1;
    while (taken.has(name)) name = `${base}_${k++}`;
    taken.add(name); n.setName(name);
  });
  await doc.transform(resample(), dedup(), prune(), textureCompress({ encoder: sharp, targetFormat: job.png ? 'png' : 'jpeg', resize: [job.texture || 512, job.texture || 512], quality: 88 }));
  await io.write(job.out, doc);
  const missing = Object.keys(wanted).filter((k) => !found[k]);
  console.log(job.out.split('/').pop(), Object.keys(found).join(','), missing.length ? 'MISSING ' + missing.map((m) => wanted[m]) : '');
}
