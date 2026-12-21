// Cutaway on the web: read a room from a share link, draw its floor plan (SVG) and its 3D cutaway (three.js).
// Same format and geometry rules as the iPhone app and the Blender export; see tools/cutaway_ref.py.
import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { RoundedBoxGeometry } from "three/addons/geometries/RoundedBoxGeometry.js";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { clone as cloneSkinned } from "three/addons/utils/SkeletonUtils.js";

export const KINDS = ["storage", "fridge", "stove", "bed", "sink", "washer", "toilet", "bathtub", "oven",
  "dishwasher", "table", "sofa", "chair", "fireplace", "tv", "stairs", "box", "rug"];
export const TITLES = { storage: "Storage", fridge: "Fridge", stove: "Stove", bed: "Bed", sink: "Sink",
  washer: "Washer", toilet: "Toilet", bathtub: "Bath", oven: "Oven", dishwasher: "Dishwasher", table: "Table",
  sofa: "Sofa", chair: "Chair", fireplace: "Fireplace", tv: "TV", stairs: "Stairs", box: "Box", rug: "Rug" };
const EVIDENCE = ["measured", "estimated", "guessed"];
const OPENINGS = ["door", "window", "opening"];
export const WALL_T = 0.10;

const COLOURS = { wall: 0xEEEAE2, floor: 0xD9C4A2, door: 0xA07654, glass: 0xBEDCEB, storage: 0xC4AC8C,
  fridge: 0xE2E6E8, stove: 0x5A5C60, bed: 0x96AAC8, sink: 0xD6DCE0, washer: 0xE2E6E8, toilet: 0xF0F0EE,
  bathtub: 0xF0F0EE, oven: 0x5A5C60, dishwasher: 0xC8CCD0, table: 0xB0845C, sofa: 0x788CA0, chair: 0xAA785A,
  fireplace: 0x966E64, tv: 0x2C2C30, stairs: 0xB4A082, box: 0xB4B4BA, rug: 0xB07860, planned: 0xFFC72C };

// ---------------------------------------------------------------- links
export async function decodeLink(hash) {
  const s = (hash || "").replace(/^#/, "");
  if (!s.startsWith("1.")) throw new Error("This link doesn't contain a room.");
  const b64 = s.slice(2).replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4));
  const bytes = Uint8Array.from(bin, (c) => c.charCodeAt(0));
  if (typeof DecompressionStream === "undefined") throw new Error("Update your browser to open this room.");
  let text;
  try { text = await inflate(bytes, "deflate-raw"); } catch { text = await inflate(bytes, "deflate"); }
  return fromCompact(JSON.parse(text));
}

async function inflate(bytes, format) {
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream(format));
  return await new Response(stream).text();
}

export function fromCompact(c) {
  const m = (v) => v / 100;
  const f = c.f || [];
  const floor = [];
  for (let i = 0; i + 1 < f.length; i += 2) floor.push({ x: m(f[i]), y: m(f[i + 1]) });
  return {
    name: c.n || "Shared room",
    height: m(c.h ?? 250),
    floor,
    walls: (c.w || []).map((w) => ({ a: { x: m(w[0]), y: m(w[1]) }, b: { x: m(w[2]), y: m(w[3]) }, height: m(w[4]), evidence: EVIDENCE[w[5]] || "estimated" })),
    openings: (c.o || []).map((o) => ({ kind: OPENINGS[o[0]] || "opening", wall: o[1], offset: m(o[2]), width: m(o[3]), bottom: m(o[4]), height: m(o[5]), evidence: EVIDENCE[o[6]] || "estimated" })),
    items: (c.i || []).map((r) => {
      const kind = KINDS[r[0]] || "box";
      return { kind, x: m(r[1]), y: m(r[2]), bottom: m(r[3]), width: m(r[4]), depth: m(r[5]), height: m(r[6]),
        angle: (r[7] * Math.PI) / 180, evidence: EVIDENCE[r[8]] || "estimated", planned: !!r[9], label: r[10] || TITLES[kind],
        model: typeof r[11] === "string" ? r[11] : null };
    }),
  };
}

/** The compact form inside a link, centimetres as whole numbers. Mirrors to_compact in tools/cutaway_ref.py. */
export function toCompact(room) {
  const cm = (v) => Math.round(v * 100);
  const ev = (e) => Math.max(0, EVIDENCE.indexOf(e));
  const c = {
    h: cm(room.height),
    f: room.floor.flatMap((p) => [cm(p.x), cm(p.y)]),
    w: room.walls.map((w) => [cm(w.a.x), cm(w.a.y), cm(w.b.x), cm(w.b.y), cm(w.height), ev(w.evidence)]),
    o: room.openings.map((o) => [Math.max(0, OPENINGS.indexOf(o.kind)), o.wall, cm(o.offset), cm(o.width), cm(o.bottom), cm(o.height), ev(o.evidence)]),
    i: [],
  };
  if (room.name) c.n = room.name;
  for (const it of room.items) {
    const kind = Math.max(0, KINDS.indexOf(it.kind));
    const row = [kind, cm(it.x), cm(it.y), cm(it.bottom), cm(it.width), cm(it.depth), cm(it.height),
      ((Math.round((it.angle * 180) / Math.PI) % 360) + 360) % 360, ev(it.evidence), it.planned ? 1 : 0];
    if (it.planned || it.label !== TITLES[it.kind] || it.model) row.push(it.label);
    if (it.model) row.push(it.model);
    c.i.push(row);
  }
  return c;
}

/** A share link's payload ("1.…") for a room, so a room changed in the browser can be sent on. */
export async function encodeLink(room) {
  if (typeof CompressionStream === "undefined") throw new Error("Update your browser to share this room.");
  const bytes = new TextEncoder().encode(JSON.stringify(toCompact(room)));
  const stream = new Blob([bytes]).stream().pipeThrough(new CompressionStream("deflate-raw"));
  const packed = new Uint8Array(await new Response(stream).arrayBuffer());
  let bin = "";
  for (let i = 0; i < packed.length; i += 0x8000) bin += String.fromCharCode(...packed.subarray(i, i + 0x8000));
  return "1." + btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// ---------------------------------------------------------------- units
export function defaultUnits() {
  const l = (navigator.language || "en").toLowerCase();
  return /^en-(us|lr|mm)$/.test(l) ? "imperial" : "metric";
}

export function fmtLength(m, units) {
  if (units === "imperial") {
    const inches = Math.round(m / 0.0254), ft = Math.floor(inches / 12), inch = inches % 12;
    return ft === 0 ? `${inch}″` : inch === 0 ? `${ft}′` : `${ft}′ ${inch}″`;
  }
  return m < 1 ? `${Math.round(m * 100)} cm` : `${m.toFixed(2)} m`;
}

export function fmtArea(m2, units) {
  return units === "imperial" ? `${Math.round(m2 * 10.7639)} sq ft` : `${m2.toFixed(1)} m²`;
}

export function fmtDims(w, d, h, units) {
  const k = units === "imperial" ? 1 / 0.0254 : 100;
  return `${[w, d, h].map((v) => Math.round(v * k)).join(" × ")} ${units === "imperial" ? "in" : "cm"}`;
}

// ---------------------------------------------------------------- geometry
const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);

export function polygonArea(p) {
  let s = 0;
  for (let i = 0; i < p.length; i++) { const a = p[i], b = p[(i + 1) % p.length]; s += a.x * b.y - b.x * a.y; }
  return Math.abs(s) / 2;
}

export function perimeter(p) {
  let s = 0;
  for (let i = 0; i < p.length; i++) s += dist(p[i], p[(i + 1) % p.length]);
  return s;
}

function inside(poly, x, y) {
  let hit = false;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const a = poly[i], b = poly[j];
    if ((a.y > y) !== (b.y > y) && x < ((b.x - a.x) * (y - a.y)) / (b.y - a.y) + a.x) hit = !hit;
  }
  return hit;
}

function centreOf(room) {
  const pts = room.floor.length ? room.floor : room.walls.flatMap((w) => [w.a, w.b]);
  if (!pts.length) return { x: 0, y: 0 };
  return { x: pts.reduce((s, p) => s + p.x, 0) / pts.length, y: pts.reduce((s, p) => s + p.y, 0) / pts.length };
}

/** Direction along the wall and the normal pointing out of the room. */
export function frameOf(wall, room, centre = centreOf(room)) {
  const L = dist(wall.a, wall.b) || 1;
  const d = { x: (wall.b.x - wall.a.x) / L, y: (wall.b.y - wall.a.y) / L };
  let n = { x: -d.y, y: d.x };
  const mx = (wall.a.x + wall.b.x) / 2, my = (wall.a.y + wall.b.y) / 2;
  if (room.floor.length >= 3) { if (inside(room.floor, mx + n.x * 0.05, my + n.y * 0.05)) n = { x: -n.x, y: -n.y }; }
  else if ((mx - centre.x) * n.x + (my - centre.y) * n.y < 0) n = { x: -n.x, y: -n.y };
  return { d, n, L };
}

/** Solid pieces of a wall around its openings: [u0, u1, z0, z1] in metres along and up the wall. */
export function wallPieces(wall, openings) {
  const L = dist(wall.a, wall.b), H = wall.height;
  const cuts = openings.map((o) => [Math.max(0, o.offset - o.width / 2), Math.min(L, o.offset + o.width / 2), Math.max(0, o.bottom), Math.min(H, o.bottom + o.height)])
    .filter((c) => c[1] - c[0] >= 0.01).sort((a, b) => a[0] - b[0]);
  const out = [];
  let u = 0;
  for (let [u0, u1, lo, hi] of cuts) {
    if (u0 > u + 1e-3) out.push([u, u0, 0, H]);
    u0 = Math.max(u0, u);
    if (u1 > u0) { if (lo > 1e-3) out.push([u0, u1, 0, lo]); if (hi < H - 1e-3) out.push([u0, u1, hi, H]); }
    u = Math.max(u, u1);
  }
  if (u < L - 1e-3) out.push([u, L, 0, H]);
  return out;
}

/** Posts that fill the outside corner where two walls meet. */
export function cornerPosts(room) {
  const centre = centreOf(room), ends = [], out = [];
  room.walls.forEach((w, i) => { const { n } = frameOf(w, room, centre); ends.push([w.a, n, w.height, i], [w.b, n, w.height, i]); });
  for (let j = 0; j < ends.length; j++) for (let k = j + 1; k < ends.length; k++) {
    const [p1, n1, h1, i1] = ends[j], [p2, n2, h2, i2] = ends[k];
    if (i1 === i2 || dist(p1, p2) > 0.15 || Math.abs(n1.x * n2.y - n1.y * n2.x) < 0.3) continue;
    out.push({ c: { x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2 }, n1, n2, h: Math.min(h1, h2), wall: i1 });
  }
  return out;
}

export function roomStats(room) {
  const area = room.floor.length >= 3 ? polygonArea(room.floor) : 0;
  let wallArea = 0;
  room.walls.forEach((w, i) => {
    wallArea += dist(w.a, w.b) * w.height;
    room.openings.filter((o) => o.wall === i).forEach((o) => (wallArea -= o.width * o.height));
  });
  const count = (k) => room.openings.filter((o) => o.kind === k).length;
  const ev = { measured: 0, estimated: 0, guessed: 0 };
  [...room.walls, ...room.items.filter((i) => !i.planned)].forEach((x) => (ev[x.evidence] = (ev[x.evidence] || 0) + 1));
  return { area, perimeter: room.floor.length >= 3 ? perimeter(room.floor) : 0, height: room.height, wallArea,
    walls: room.walls.length, doors: count("door"), windows: count("window"), items: room.items.length, evidence: ev };
}

// ---------------------------------------------------------------- will it fit? (mirrors FitCheck in the app)
/** Distance from a point to an item's footprint (0 inside it). */
export function boxDistance(p, it) {
  const dx = p.x - it.x, dy = p.y - it.y, c = Math.cos(it.angle), s = Math.sin(it.angle);
  const lx = dx * c + dy * s, ly = -dx * s + dy * c;
  return Math.hypot(Math.max(0, Math.abs(lx) - it.width / 2), Math.max(0, Math.abs(ly) - it.depth / 2));
}

export function itemCorners(it) {
  const c = Math.cos(it.angle), sn = Math.sin(it.angle), hw = it.width / 2, hd = it.depth / 2;
  return [[-hw, -hd], [hw, -hd], [hw, hd], [-hw, hd]].map(([u, v]) => ({ x: it.x + u * c - v * sn, y: it.y + u * sn + v * c }));
}

const cross = (a, b) => a.x * b.y - a.y * b.x;
const sub = (a, b) => ({ x: a.x - b.x, y: a.y - b.y });

function segmentsIntersect(p1, p2, q1, q2) {
  const r = sub(p2, p1), s = sub(q2, q1), den = cross(r, s);
  if (Math.abs(den) < 1e-12) return false;
  const t = cross(sub(q1, p1), s) / den, u = cross(sub(q1, p1), r) / den;
  return t > 1e-6 && t < 1 - 1e-6 && u > 1e-6 && u < 1 - 1e-6;
}

function pointSegmentDistance(p, a, b) {
  const v = sub(b, a), len2 = v.x * v.x + v.y * v.y;
  const t = len2 > 0 ? Math.max(0, Math.min(1, ((p.x - a.x) * v.x + (p.y - a.y) * v.y) / len2)) : 0;
  return Math.hypot(p.x - a.x - v.x * t, p.y - a.y - v.y * t);
}

function segmentDistance(a1, a2, b1, b2) {
  if (segmentsIntersect(a1, a2, b1, b2)) return 0;
  return Math.min(pointSegmentDistance(a1, b1, b2), pointSegmentDistance(a2, b1, b2), pointSegmentDistance(b1, a1, a2), pointSegmentDistance(b2, a1, a2));
}

function boxesOverlap(a, b, margin = 0.005) {
  for (const poly of [a, b]) {
    for (let i = 0; i < poly.length; i++) {
      const e = sub(poly[(i + 1) % poly.length], poly[i]), len = Math.hypot(e.x, e.y) || 1;
      const axis = { x: -e.y / len, y: e.x / len };
      const pa = a.map((p) => p.x * axis.x + p.y * axis.y), pb = b.map((p) => p.x * axis.x + p.y * axis.y);
      if (Math.max(...pa) <= Math.min(...pb) + margin || Math.max(...pb) <= Math.min(...pa) + margin) return false;
    }
  }
  return true;
}

/** Does a planned item fit where it is? { fits, message, clearance } */
export function fitCheck(item, room, units) {
  const box = itemCorners(item);
  const floor = room.floor;
  if (floor.length >= 3) {
    if (box.some((p) => !inside(floor, p.x, p.y))) return { fits: false, message: "It goes through a wall.", clearance: null };
    for (let i = 0; i < floor.length; i++) {
      const a = floor[i], b = floor[(i + 1) % floor.length];
      for (let k = 0; k < 4; k++) if (segmentsIntersect(box[k], box[(k + 1) % 4], a, b)) return { fits: false, message: "It goes through a wall.", clearance: null };
    }
  }
  if (item.height > room.height + 0.005) return { fits: false, message: "It's taller than the ceiling.", clearance: null };
  for (const other of room.items) {
    if (other === item) continue;
    const vertical = item.bottom < other.bottom + other.height && other.bottom < item.bottom + item.height;
    if (vertical && boxesOverlap(box, itemCorners(other))) return { fits: false, message: `It overlaps the ${other.label.toLowerCase()}.`, clearance: null };
  }
  const edges = floor.length >= 3 ? floor.map((a, i) => [a, floor[(i + 1) % floor.length]]) : room.walls.map((w) => [w.a, w.b]);
  for (const other of room.items) {
    if (other === item) continue;
    const c = itemCorners(other);
    c.forEach((p, i) => edges.push([p, c[(i + 1) % 4]]));
  }
  let gap = Infinity;
  for (let k = 0; k < 4; k++) for (const [a, b] of edges) gap = Math.min(gap, segmentDistance(box[k], box[(k + 1) % 4], a, b));
  const spare = Number.isFinite(gap) ? gap : null;
  return { fits: true, message: spare !== null ? `It fits, with ${fmtLength(spare, units)} to spare at the tightest point.` : "It fits.", clearance: spare };
}

/** The open spot furthest from walls and furniture: where a new item goes, and where the area label sits. */
export function roomiestSpot(room) {
  if (room.floor.length < 3) return centreOf(room);
  const xs = room.floor.map((p) => p.x), ys = room.floor.map((p) => p.y);
  const lo = { x: Math.min(...xs), y: Math.min(...ys) }, hi = { x: Math.max(...xs), y: Math.max(...ys) };
  let best = null, bestD = -1;
  for (let i = 1; i < 24; i++) for (let j = 1; j < 24; j++) {
    const p = { x: lo.x + ((hi.x - lo.x) * i) / 24, y: lo.y + ((hi.y - lo.y) * j) / 24 };
    if (!inside(room.floor, p.x, p.y)) continue;
    let dmin = Infinity;
    room.items.forEach((it) => { dmin = Math.min(dmin, boxDistance(p, it)); });
    room.floor.forEach((a, k) => { dmin = Math.min(dmin, pointSegmentDistance(p, a, room.floor[(k + 1) % room.floor.length])); });
    if (dmin > bestD) { bestD = dmin; best = p; }
  }
  return best || centreOf(room);
}

/** Where a new item fits with the most room around it, either way round; the roomiest spot if it fits nowhere.
 *  `room` must not contain the item yet. Mirrors FitCheck.bestSpot in the app. */
export function placeItem(room, item) {
  if (room.floor.length < 3) { const c = centreOf(room); return { x: c.x, y: c.y, angle: item.angle }; }
  const xs = room.floor.map((p) => p.x), ys = room.floor.map((p) => p.y);
  const lo = { x: Math.min(...xs), y: Math.min(...ys) }, hi = { x: Math.max(...xs), y: Math.max(...ys) };
  let best = null;
  for (let i = 1; i < 24; i++) for (let j = 1; j < 24; j++) {
    const p = { x: lo.x + ((hi.x - lo.x) * i) / 24, y: lo.y + ((hi.y - lo.y) * j) / 24 };
    if (!inside(room.floor, p.x, p.y)) continue;
    for (const angle of [0, Math.PI / 2]) {
      const r = fitCheck({ ...item, x: p.x, y: p.y, angle }, room, "metric");
      const c = r.clearance ?? 0;
      if (r.fits && (!best || c > best.c)) best = { x: p.x, y: p.y, angle, c };
    }
  }
  if (best) return { x: best.x, y: best.y, angle: best.angle };
  const r = roomiestSpot(room);
  return { x: r.x, y: r.y, angle: item.angle };
}

/** Sizes people check most often (width × depth × height, metres). Same list as the app. */
export const FIT_PRESETS = [
  ["Three-seat sofa", "sofa", 2.10, 0.92, 0.85], ["Two-seat sofa", "sofa", 1.60, 0.90, 0.85], ["Corner sofa", "sofa", 2.60, 1.70, 0.85],
  ["Armchair", "chair", 0.85, 0.85, 0.90], ["Single bed", "bed", 0.95, 2.05, 0.50], ["Double bed", "bed", 1.45, 2.05, 0.50],
  ["Queen bed", "bed", 1.60, 2.10, 0.50], ["King bed", "bed", 1.85, 2.10, 0.50], ["Dining table for 4", "table", 1.20, 0.80, 0.75],
  ["Dining table for 6", "table", 1.80, 0.90, 0.75], ["Desk", "table", 1.20, 0.60, 0.75], ["Wardrobe", "storage", 1.00, 0.60, 2.00],
  ["Bookcase", "storage", 0.80, 0.30, 1.80], ["Chest of drawers", "storage", 0.80, 0.48, 0.90], ["TV stand", "storage", 1.60, 0.40, 0.50],
  ["Fridge freezer", "fridge", 0.60, 0.65, 1.80], ["Washing machine", "washer", 0.60, 0.60, 0.85], ["Upright piano", "box", 1.50, 0.60, 1.25],
].map(([name, kind, w, d, h]) => ({ name, kind, w, d, h }));

// ---------------------------------------------------------------- floor plan
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

/** How a plan of this size maps metres to SVG units: x = ox + metres * s. */
export function planFrame(room, { width = 800, height = 620, pad = width < 520 ? 44 : 58, scaleBar = true } = {}) {
  const pts = [...room.floor, ...room.walls.flatMap((w) => [w.a, w.b])];
  if (!pts.length) return null;
  const minX = Math.min(...pts.map((p) => p.x)) - WALL_T, maxX = Math.max(...pts.map((p) => p.x)) + WALL_T;
  const minY = Math.min(...pts.map((p) => p.y)) - WALL_T, maxY = Math.max(...pts.map((p) => p.y)) + WALL_T;
  const s = Math.min((width - 2 * pad) / (maxX - minX), (height - 2 * pad - (scaleBar ? 24 : 0)) / (maxY - minY));
  const ox = (width - (maxX - minX) * s) / 2 - minX * s, oy = (height - (scaleBar ? 24 : 0) - (maxY - minY) * s) / 2 - minY * s;
  return { s, ox, oy, minX, maxX, minY, maxY, width, height, pad };
}

export function planSVG(room, units, { width = 800, height = 620, pad = width < 520 ? 44 : 58, labels = true, scaleBar = true, selected = null } = {}) {
  const frame = planFrame(room, { width, height, pad, scaleBar });
  if (!frame) return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}"></svg>`;
  const { s, ox, oy, minX, maxX, minY, maxY } = frame;
  const X = (x) => +(ox + x * s).toFixed(2), Y = (y) => +(oy + y * s).toFixed(2);
  const P = (p) => `${X(p.x)},${Y(p.y)}`;
  const ink = "#23262B", out = [];
  const stats = roomStats(room);
  out.push(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" role="img" aria-label="${esc(`Floor plan of ${room.name}, ${fmtArea(stats.area, units)}`)}" font-family="Barlow Condensed, Barlow, system-ui, sans-serif">`);
  out.push(`<defs><clipPath id="floorclip"><polygon points="${room.floor.map(P).join(" ")}"/></clipPath></defs>`);
  if (room.floor.length >= 3) {
    out.push(`<polygon points="${room.floor.map(P).join(" ")}" fill="#FFFFFF"/>`);
    const grid = [];                                              // 1 m (or 1 ft) squares, for a sense of scale
    const step = units === "imperial" ? 0.3048 : 1;
    for (let x = Math.ceil(minX / step) * step; x < maxX; x += step) grid.push(`M${X(x)} ${Y(minY)}V${Y(maxY)}`);
    for (let y = Math.ceil(minY / step) * step; y < maxY; y += step) grid.push(`M${X(minX)} ${Y(y)}H${X(maxX)}`);
    out.push(`<path d="${grid.join("")}" stroke="#E1E6E4" stroke-width="1" clip-path="url(#floorclip)"/>`);
  }
  // items first, so walls sit on top; their names go on last so nothing covers them
  const names = [];
  const onTop = (it) => it.bottom > 0.2 && room.items.some((o) => o !== it && o.bottom < it.bottom && Math.abs(o.x - it.x) < o.width / 2 && Math.abs(o.y - it.y) < Math.max(o.width, o.depth) / 2);
  room.items.forEach((it) => {
    if (onTop(it)) return;                                       // a plan shows footprints: skip a TV on its stand
    const c = Math.cos(it.angle), sn = Math.sin(it.angle), hw = it.width / 2, hd = it.depth / 2;
    const corners = [[-hw, -hd], [hw, -hd], [hw, hd], [-hw, hd]].map(([u, v]) => ({ x: it.x + u * c - v * sn, y: it.y + u * sn + v * c }));
    const chosen = selected !== null && room.items[selected] === it;
    out.push(`<polygon points="${corners.map(P).join(" ")}" fill="${it.planned ? "#FFC72C" : "#F1F3F2"}" stroke="${ink}" stroke-width="${chosen ? 3 : it.planned ? 1.6 : 1}" ${it.planned ? "" : 'stroke-opacity="0.55"'}/>`);
    const fit = Math.max(it.width, it.depth) * s;
    if (labels && fit > (it.planned ? 24 : 40)) {
      const fs = Math.min(13, Math.max(9, fit / 6.5));
      const along = it.width >= it.depth ? it.angle : it.angle + Math.PI / 2;
      let deg = (along * 180) / Math.PI;
      deg = ((deg % 360) + 540) % 360 - 180;
      if (deg > 90) deg -= 180; if (deg < -90) deg += 180;
      names.push(`<text x="${X(it.x)}" y="${Y(it.y)}" transform="rotate(${deg.toFixed(1)} ${X(it.x)} ${Y(it.y)})" font-size="${fs.toFixed(1)}" font-weight="600" fill="${ink}" fill-opacity="${it.planned ? 1 : 0.75}" text-anchor="middle" dominant-baseline="central" paint-order="stroke" stroke="${it.planned ? "#FFC72C" : "#F1F3F2"}" stroke-width="3">${esc(it.label)}</text>`);
    }
  });
  const centre = centreOf(room);
  const T = Math.max(4, WALL_T * s);
  room.walls.forEach((w, i) => {
    const { d, n, L } = frameOf(w, room, centre);
    const mine = room.openings.filter((o) => o.wall === i);
    const at = (u, t = 0) => ({ x: w.a.x + d.x * u + n.x * t, y: w.a.y + d.y * u + n.y * t });
    const gaps = mine.map((o) => [Math.max(0, o.offset - o.width / 2), Math.min(L, o.offset + o.width / 2)]).sort((a, b) => a[0] - b[0]);
    let u = 0;
    const solid = [];
    gaps.forEach(([u0, u1]) => { if (u0 > u) solid.push([u, u0]); u = Math.max(u, u1); });
    if (u < L) solid.push([u, L]);
    const mid = WALL_T / 2;
    solid.forEach(([u0, u1]) => out.push(`<line x1="${X(at(u0, mid).x)}" y1="${Y(at(u0, mid).y)}" x2="${X(at(u1, mid).x)}" y2="${Y(at(u1, mid).y)}" stroke="${ink}" stroke-width="${T.toFixed(1)}" stroke-linecap="square"/>`));
    mine.forEach((o) => {
      const u0 = Math.max(0, o.offset - o.width / 2), u1 = Math.min(L, o.offset + o.width / 2);
      if (o.kind === "window") {
        [0, mid, WALL_T].forEach((t) => out.push(`<line x1="${X(at(u0, t).x)}" y1="${Y(at(u0, t).y)}" x2="${X(at(u1, t).x)}" y2="${Y(at(u1, t).y)}" stroke="${ink}" stroke-width="1.2"/>`));
        [u0, u1].forEach((uu) => out.push(`<line x1="${X(at(uu, 0).x)}" y1="${Y(at(uu, 0).y)}" x2="${X(at(uu, WALL_T).x)}" y2="${Y(at(uu, WALL_T).y)}" stroke="${ink}" stroke-width="1.2"/>`));
      } else if (o.kind === "door") {
        const hinge = at(u0), r = u1 - u0;
        const leaf = { x: hinge.x - n.x * r, y: hinge.y - n.y * r }, end = at(u1);
        const a1 = Math.atan2(Y(leaf.y) - Y(hinge.y), X(leaf.x) - X(hinge.x)), a2 = Math.atan2(Y(end.y) - Y(hinge.y), X(end.x) - X(hinge.x));
        let delta = a2 - a1; while (delta > Math.PI) delta -= 2 * Math.PI; while (delta <= -Math.PI) delta += 2 * Math.PI;
        out.push(`<line x1="${X(hinge.x)}" y1="${Y(hinge.y)}" x2="${X(leaf.x)}" y2="${Y(leaf.y)}" stroke="${ink}" stroke-width="1.6"/>`);
        out.push(`<path d="M${X(leaf.x)} ${Y(leaf.y)}A${(r * s).toFixed(2)} ${(r * s).toFixed(2)} 0 0 ${delta > 0 ? 1 : 0} ${X(end.x)} ${Y(end.y)}" fill="none" stroke="${ink}" stroke-width="1" stroke-dasharray="3 3" stroke-opacity="0.6"/>`);
      }
    });
    if (labels) {
      const lp = at(L / 2, WALL_T + 15 / s);
      let deg = (Math.atan2(d.y, d.x) * 180) / Math.PI;
      if (deg > 90) deg -= 180; if (deg <= -90) deg += 180;
      out.push(`<text x="${X(lp.x)}" y="${Y(lp.y)}" transform="rotate(${deg.toFixed(1)} ${X(lp.x)} ${Y(lp.y)})" font-size="14" font-weight="600" fill="${ink}" text-anchor="middle" dominant-baseline="central">${fmtLength(L, units)}</text>`);
    }
  });
  cornerPosts(room).forEach(({ c, n1, n2 }) => {
    const q = [[0, 0], [WALL_T, 0], [WALL_T, WALL_T], [0, WALL_T]].map(([a, b]) => ({ x: c.x + n1.x * a + n2.x * b, y: c.y + n1.y * a + n2.y * b }));
    out.push(`<polygon points="${q.map(P).join(" ")}" fill="${ink}"/>`);
  });
  if (labels && room.floor.length >= 3) {
    const half = (fmtArea(stats.area, units).length * 0.5 * 22) / 2 / s;   // the label is wide: check its ends too
    let best = null, bestD = -1;                                     // the roomiest spot for the area label
    for (let i = 1; i < 24; i++) for (let j = 1; j < 24; j++) {
      const x = minX + ((maxX - minX) * i) / 24, y = minY + ((maxY - minY) * j) / 24;
      if (!inside(room.floor, x, y)) continue;
      let dmin = Infinity;
      for (const q of [{ x, y }, { x: x - half, y }, { x: x + half, y }]) {
        if (!inside(room.floor, q.x, q.y)) dmin = Math.min(dmin, 0);
        room.items.forEach((it) => { dmin = Math.min(dmin, boxDistance(q, it)); });
        room.floor.forEach((a, k) => { dmin = Math.min(dmin, pointSegmentDistance(q, a, room.floor[(k + 1) % room.floor.length])); });
      }
      if (dmin > bestD) { bestD = dmin; best = { x, y }; }
    }
    if (best) out.push(`<text x="${X(best.x)}" y="${Y(best.y)}" font-size="22" font-weight="700" fill="${ink}" text-anchor="middle" dominant-baseline="central">${fmtArea(stats.area, units)}</text>`);
  }
  out.push(...names);
  if (scaleBar) {
    const len = units === "imperial" ? 0.9144 : 1, px = len * s, x0 = pad, y0 = height - pad / 2 - 6;
    out.push(`<g stroke="${ink}" stroke-width="1.4"><line x1="${x0}" y1="${y0}" x2="${(x0 + px).toFixed(1)}" y2="${y0}"/><line x1="${x0}" y1="${y0 - 5}" x2="${x0}" y2="${y0 + 5}"/><line x1="${(x0 + px).toFixed(1)}" y1="${y0 - 5}" x2="${(x0 + px).toFixed(1)}" y2="${y0 + 5}"/></g>`);
    out.push(`<text x="${(x0 + px + 8).toFixed(1)}" y="${y0}" font-size="13" font-weight="600" fill="${ink}" dominant-baseline="central">${units === "imperial" ? "3 ft" : "1 m"}</text>`);
  }
  out.push("</svg>");
  return out.join("");
}

// ---------------------------------------------------------------- 3D cutaway
function hexahedron(corners) {
  // corners: 8 points, bottom ring then top ring, each ring in order round the box
  const F = [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]];
  const pos = [];
  const v = corners.map((c) => new THREE.Vector3(c[0], c[1], c[2]));
  const centre = v.reduce((a, b) => a.clone().add(b), new THREE.Vector3()).multiplyScalar(1 / 8);
  F.forEach((f) => {
    let [a, b, c, d] = f.map((i) => v[i]);
    const nrm = new THREE.Vector3().subVectors(b, a).cross(new THREE.Vector3().subVectors(c, a));
    const faceMid = a.clone().add(b).add(c).add(d).multiplyScalar(0.25);
    if (nrm.dot(faceMid.sub(centre)) < 0) [a, b, c, d] = [a, d, c, b];   // make every face point outwards
    pos.push(a, b, c, a, c, d);
  });
  const g = new THREE.BufferGeometry().setFromPoints(pos);
  g.computeVertexNormals();
  return g;
}

// ---- the app's free 3D library (docs/models, the same files the app bundles) ----
let library = null;
const glbs = new Map();
const loader = new GLTFLoader();
async function loadLibrary() {
  if (!library) library = fetch(new URL("../models/library.json", import.meta.url)).then((r) => r.json()).then((j) => new Map(j.items.map((i) => [i.id, i]))).catch(() => new Map());
  return library;
}
function loadGLB(id) {
  if (!glbs.has(id)) glbs.set(id, loader.loadAsync(new URL(`../models/${id}.glb`, import.meta.url).href));
  return glbs.get(id);
}
/** A model that suits furniture of this kind and size. Mirrors Library.model(for:) in the app. */
export function modelFor(kind, w, d, h) {
  const lo = Math.min(w, d), hi = Math.max(w, d);
  switch (kind) {
    case "bed": return h > 1.3 ? "bed-bunk" : lo < 1.15 ? "bed-single" : "bed-double";
    case "sofa": return hi > 2.4 && lo > 1.3 ? "sofa-corner" : hi < 1.8 ? "sofa-two" : "sofa-three";
    case "chair": return hi > 0.7 ? "armchair" : h > 1.0 ? "chair-office" : "chair-dining";
    case "table": return h < 0.5 ? "table-side" : Math.abs(w - d) < 0.12 ? "table-round" : (h < 0.8 && lo < 0.75 ? "desk" : "table-dining");
    case "storage": return h > 1.6 ? (lo < 0.4 ? "bookcase" : "wardrobe") : h < 0.62 ? (hi > 1.0 ? "tv-unit" : "bedside") : (hi > 1.2 ? "sideboard" : "drawers");
    case "fridge": return "fridge";
    case "stove": case "oven": return hi > 0.8 ? "range" : "cooker";
    case "sink": return h > 0.7 && hi < 0.65 && lo < 0.5 ? "basin" : "sink-unit";
    case "washer": return "washer";
    case "toilet": return "toilet";
    case "bathtub": return "bath";
    case "dishwasher": return "kitchen-unit";
    case "fireplace": return "fireplace";
    case "rug": return Math.abs(w - d) < 0.05 ? "rug-square" : "rug";
    default: return null;
  }
}
/** Distance along a ray from p to the room's outline. */
function rayToOutline(p, dir, poly) {
  let best = null;
  for (let i = 0; i < poly.length; i++) {
    const a = poly[i], b = poly[(i + 1) % poly.length], e = { x: b.x - a.x, y: b.y - a.y };
    const den = dir.x * e.y - dir.y * e.x;
    if (Math.abs(den) < 1e-12) continue;
    const ap = { x: a.x - p.x, y: a.y - p.y };
    const t = (ap.x * e.y - ap.y * e.x) / den, u = (ap.x * dir.y - ap.y * dir.x) / den;
    if (t > 1e-9 && u >= -1e-9 && u <= 1 + 1e-9) best = best === null ? t : Math.min(best, t);
  }
  return best;
}
/** Puts the library's model in place of an item's box, sized and turned as the app does (RoomScene.itemNode). */
async function dressItem(it, room, holder, box, mixers) {
  const lib = await loadLibrary();
  const id = it.model || modelFor(it.kind, it.width, it.depth, it.height);
  const entry = id && lib.get(id);
  if (!entry) return;
  let gltf;
  try { gltf = await loadGLB(id); } catch { return; }
  const animated = (gltf.animations || []).length > 0;
  const model = animated ? cloneSkinned(gltf.scene) : gltf.scene.clone(true);
  model.traverse((o) => { if (o.isMesh) { o.castShadow = o.receiveShadow = true; } });
  const content = new THREE.Group(); content.add(model);
  model.rotation.y = ((entry.yaw || 0) * Math.PI) / 180;
  let w = it.width, d = it.depth, turn = 0;
  const [lw, ld] = entry.size;
  if (entry.fit === "stretch" && lw > 0 && ld > 0 && (lw > ld) !== (w > d) && Math.abs(w - d) > 0.05) { [w, d] = [d, w]; turn += Math.PI / 2; }
  if (!it.planned && room.floor.length >= 3) {
    const f = turn ? { x: Math.cos(it.angle), y: Math.sin(it.angle) } : { x: -Math.sin(it.angle), y: Math.cos(it.angle) };
    const ahead = rayToOutline({ x: it.x, y: it.y }, f, room.floor), behind = rayToOutline({ x: it.x, y: it.y }, { x: -f.x, y: -f.y }, room.floor);
    if (ahead !== null && behind !== null && ahead + 0.05 < behind) turn += Math.PI;
  }
  const bounds = new THREE.Box3().setFromObject(content), size = bounds.getSize(new THREE.Vector3());
  if (size.x < 1e-6 || size.y < 1e-6 || size.z < 1e-6) return;
  let s;
  if (entry.fit === "stretch") s = new THREE.Vector3(w / size.x, it.height / size.y, d / size.z);
  else { const k = it.height > 0 ? it.height / size.y : d / size.z; s = new THREE.Vector3(k, k, k); }
  const pivot = new THREE.Group(); pivot.add(content);
  pivot.scale.copy(s);
  pivot.position.set(-(bounds.min.x + bounds.max.x) / 2 * s.x, -bounds.min.y * s.y, -(bounds.min.z + bounds.max.z) / 2 * s.z);
  const turned = new THREE.Group(); turned.add(pivot); turned.rotation.y = turn;
  holder.remove(box);
  holder.add(turned);
  if (animated && entry.anims && entry.anims.stand) {
    const clip = gltf.animations.find((a) => a.name === entry.anims.stand);
    if (clip) { const mixer = new THREE.AnimationMixer(model); mixer.clipAction(clip).play(); mixers.push(mixer); }
  }
}

export function mount3D(container, room, { autoRotate = true } = {}) {
  let renderer;
  try { renderer = new THREE.WebGLRenderer({ antialias: true }); }
  catch { return null; }
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  renderer.toneMapping = THREE.NeutralToneMapping;
  container.appendChild(renderer.domElement);
  renderer.domElement.setAttribute("aria-label", `3D model of ${room.name}. Drag to turn it.`);
  renderer.domElement.setAttribute("role", "img");

  const scene = new THREE.Scene();
  scene.background = new THREE.Color(0xF3F5F4);
  const centre = centreOf(room);
  const H = room.height || 2.5;
  const mat = (key, extra = {}) => new THREE.MeshStandardMaterial({ color: COLOURS[key] ?? COLOURS.box, roughness: 0.85, metalness: 0, ...extra });

  // floor slab
  if (room.floor.length >= 3) {
    const shape = new THREE.Shape(room.floor.map((p) => new THREE.Vector2(p.x, -p.y)));
    const g = new THREE.ExtrudeGeometry(shape, { depth: 0.05, bevelEnabled: false });
    g.rotateX(-Math.PI / 2);
    const floor = new THREE.Mesh(g, mat("floor", { roughness: 0.7 }));
    floor.position.y = -0.05;
    floor.receiveShadow = true;
    scene.add(floor);
  }
  const grid = new THREE.GridHelper(40, 40, 0xD5DCD9, 0xE3E8E6);
  grid.position.set(centre.x, -0.052, centre.y);
  scene.add(grid);

  // walls: one group per wall so each can fade when it stands between you and the room
  const P3 = (p, z) => [p.x, z, p.y];
  const fading = [];
  const posts = cornerPosts(room);
  room.walls.forEach((w, i) => {
    const { d, n, L } = frameOf(w, room, centre);
    const group = new THREE.Group();
    const wallMat = mat("wall", { transparent: true, opacity: 1 });
    const at = (u, t) => ({ x: w.a.x + d.x * u + n.x * t, y: w.a.y + d.y * u + n.y * t });
    const slab = (u0, u1, z0, z1, t0, t1) => [z0, z1].flatMap((z) => [[u0, t0], [u1, t0], [u1, t1], [u0, t1]].map(([u, t]) => P3(at(u, t), z)));
    const mine = room.openings.filter((o) => o.wall === i);
    const add = (geo, m) => { const mesh = new THREE.Mesh(geo, m); mesh.castShadow = mesh.receiveShadow = true; group.add(mesh); return mesh; };
    wallPieces(w, mine).forEach(([u0, u1, z0, z1]) => add(hexahedron(slab(u0, u1, z0, z1, 0, WALL_T)), wallMat));
    posts.filter((p) => p.wall === i).forEach(({ c, n1, n2, h }) => {
      const corners = [0, h].flatMap((z) => [[0, 0], [WALL_T, 0], [WALL_T, WALL_T], [0, WALL_T]].map(([a, b]) => [c.x + n1.x * a + n2.x * b, z, c.y + n1.y * a + n2.y * b]));
      add(hexahedron(corners), wallMat);
    });
    const extras = [];
    mine.forEach((o) => {
      const u0 = o.offset - o.width / 2, u1 = o.offset + o.width / 2, z0 = o.bottom, z1 = o.bottom + o.height, c = WALL_T / 2;
      if (o.kind === "door") extras.push(add(hexahedron(slab(u0 + 0.01, u1 - 0.01, z0, z1 - 0.01, c - 0.02, c + 0.02)), mat("door", { transparent: true })));
      if (o.kind === "window") extras.push(add(hexahedron(slab(u0, u1, z0, z1, c - 0.006, c + 0.006)), mat("glass", { transparent: true, opacity: 0.45, roughness: 0.1 })));
    });
    scene.add(group);
    const mid = at(L / 2, 0);
    fading.push({ group, mats: [wallMat, ...extras.map((m) => m.material)], base: [1, ...extras.map((m) => m.material.opacity)],
      centre: new THREE.Vector3(mid.x, H / 2, mid.y), normal: new THREE.Vector3(n.x, 0, n.y), level: 1 });
  });

  // furniture and planned items: a box at once, then the library's model in its place when it has loaded
  const mixers = [];
  room.items.forEach((it) => {
    const r = Math.max(0.004, Math.min(0.03, Math.min(it.width, it.depth, it.height) / 5));
    const g = new RoundedBoxGeometry(it.width, it.height, it.depth, 2, r);
    const m = new THREE.Mesh(g, mat(it.planned ? "planned" : it.kind, it.planned ? { roughness: 0.6 } : {}));
    m.position.y = it.height / 2;
    m.castShadow = m.receiveShadow = true;
    const holder = new THREE.Group();
    holder.position.set(it.x, it.bottom, it.y);
    holder.rotation.y = -it.angle;
    holder.add(m);
    scene.add(holder);
    if (!(it.kind === "tv" && !it.model)) dressItem(it, room, holder, m, mixers);
  });
  const clock = new THREE.Clock();

  // light
  scene.add(new THREE.HemisphereLight(0xFFFFFF, 0xD8D2C8, 1.9), new THREE.AmbientLight(0xFFFFFF, 0.35));
  const sun = new THREE.DirectionalLight(0xFFF4E6, 2.2);
  const radius = Math.max(1.5, ...[...room.floor, ...room.walls.flatMap((w) => [w.a, w.b])].map((p) => Math.hypot(p.x - centre.x, p.y - centre.y))) + 0.3;
  sun.position.set(centre.x + radius * 0.8, H * 3 + radius, centre.y - radius * 0.5);
  sun.target.position.set(centre.x, 0, centre.y);
  sun.castShadow = true;
  sun.shadow.mapSize.set(2048, 2048);
  sun.shadow.bias = -0.0005;
  sun.shadow.normalBias = 0.02;
  Object.assign(sun.shadow.camera, { left: -radius * 1.4, right: radius * 1.4, top: radius * 1.4, bottom: -radius * 1.4, near: 0.1, far: H * 6 + radius * 4 });
  scene.add(sun, sun.target);

  // camera and controls
  const camera = new THREE.PerspectiveCamera(32, 1, 0.05, 200);
  const target = new THREE.Vector3(centre.x, H * 0.3, centre.y);
  const controls = new OrbitControls(camera, renderer.domElement);
  controls.target.copy(target);
  controls.enableDamping = true;
  controls.dampingFactor = 0.08;
  controls.maxPolarAngle = 1.38;
  controls.minDistance = radius * 0.7;
  controls.maxDistance = radius * 5;
  const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  controls.autoRotate = autoRotate && !reduce;
  controls.autoRotateSpeed = 0.7;
  controls.addEventListener("start", () => (controls.autoRotate = false));

  function frame() {
    const w = container.clientWidth || 1, h = container.clientHeight || 1;
    camera.aspect = w / h;
    const half = Math.min(camera.fov / 2, (Math.atan(Math.tan((camera.fov * Math.PI) / 360) * camera.aspect) * 180) / Math.PI);
    const distance = (radius / Math.sin((half * Math.PI) / 180)) * (camera.aspect < 1 ? 0.98 : 0.92);
    const el = (56 * Math.PI) / 180, az = (-135 * Math.PI) / 180;
    camera.position.set(target.x + Math.cos(el) * Math.cos(az) * distance, target.y + Math.sin(el) * distance, target.z - Math.cos(el) * Math.sin(az) * distance);
    camera.updateProjectionMatrix();
    controls.update();
  }
  function resize() {
    const w = container.clientWidth || 1, h = container.clientHeight || 1;
    renderer.setSize(w, h, false);
    renderer.domElement.style.width = "100%";
    renderer.domElement.style.height = "100%";
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
  }
  resize();
  frame();

  const tmp = new THREE.Vector3();
  function animate() {
    controls.update();
    const dt = clock.getDelta();
    mixers.forEach((m) => m.update(dt));
    fading.forEach((f) => {                 // the cutaway: walls between you and the room fade away
      const outside = f.normal.dot(tmp.subVectors(camera.position, f.centre)) > 0.05;
      f.level += ((outside ? 0.08 : 1) - f.level) * 0.18;
      f.mats.forEach((m, k) => { m.opacity = f.base[k] * f.level; m.depthWrite = f.level > 0.6; });
      f.group.children.forEach((c) => (c.castShadow = f.level > 0.6));
    });
    renderer.render(scene, camera);
  }
  let running = false;
  const start = () => { if (!running) { running = true; renderer.setAnimationLoop(animate); } };
  const stop = () => { running = false; renderer.setAnimationLoop(null); };
  const io = new IntersectionObserver((es) => es.forEach((e) => (e.isIntersecting ? start() : stop())));
  io.observe(container);
  const ro = new ResizeObserver(resize);
  ro.observe(container);
  start();
  return {
    renderer, scene, camera, controls,
    reset() { frame(); },
    dispose() { stop(); io.disconnect(); ro.disconnect(); controls.dispose(); renderer.dispose(); renderer.domElement.remove(); },
  };
}
