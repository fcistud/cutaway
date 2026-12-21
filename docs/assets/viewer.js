import { decodeLink, encodeLink, mount3D, planSVG, planFrame, roomStats, fmtArea, fmtLength, fmtDims, defaultUnits, frameOf,
  fitCheck, placeItem, FIT_PRESETS } from "./cutaway.js";
import { appStoreLink, campaignFor, APP_SCHEME } from "./config.js";
import { SAMPLE_LINK } from "./sample.js";

const $ = (s) => document.querySelector(s);
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const store = { get: (k) => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch {} } };
const EV_WORD = { measured: "measured", estimated: "estimated", guessed: "guess" };

let units = store.get("cutaway.units") || defaultUnits();
let room = null, view = null, mode = "3d", fromLink = false;
let selected = null;          // index into room.items of the planned item being moved
let drag = null, frame = null, stale3D = false, drawQueued = false;
const getApp = appStoreLink(campaignFor(location.hash.length > 3 ? "sharedroom" : "sampleroom")) || "../index.html#download";

function ev(e) { return `<span class="ev ${e}">${EV_WORD[e] || e}</span>`; }

function renderSheet() {
  const s = roomStats(room);
  $("#titleblock").innerHTML = `
    <div class="name"><div class="k">Room</div><div class="v">${esc(room.name)}</div></div>
    <div><div class="k">Floor area</div><div class="v">${fmtArea(s.area, units)}</div></div>
    <div><div class="k">Ceiling</div><div class="v">${fmtLength(s.height, units)}</div></div>
    <div><div class="k">Around the walls</div><div class="v">${fmtLength(s.perimeter, units)}</div></div>
    <div><div class="k">Wall to paint</div><div class="v">${fmtArea(s.wallArea, units)}</div></div>`;
  const order = room.items.map((it, i) => i).sort((a, b) => (room.items[b].planned - room.items[a].planned) || room.items[a].label.localeCompare(room.items[b].label));
  $("#items").innerHTML = order.length ? order.map((i) => {
    const it = room.items[i];
    if (!it.planned) {
      return `<li><span class="what">${esc(it.label)}</span><span class="dims">${fmtDims(it.width, it.depth, it.height, units)}</span>${ev(it.evidence)}</li>`;
    }
    const fit = fitCheck(it, room, units);
    return `<li class="planned"><span class="what">${esc(it.label)}<span class="plan-tag">planned</span></span>
      <span class="dims">${fmtDims(it.width, it.depth, it.height, units)}. ${esc(fit.message)}</span>
      <button class="mini" data-move="${i}" type="button">Move it</button></li>`;
  }).join("") : `<li><span class="what">No furniture in this scan</span></li>`;
  $("#walls").innerHTML = room.walls.map((w, i) => {
    const { L } = frameOf(w, room);
    const ops = room.openings.filter((o) => o.wall === i).map((o) => `${o.kind} ${fmtLength(o.width, units)}`).join(", ");
    return `<li><span class="what">Wall ${i + 1}</span><span class="dims">${fmtLength(L, units)} long${ops ? `, with ${ops}` : ""}</span>${ev(w.evidence)}</li>`;
  }).join("");
  $("#units").textContent = units === "metric" ? "Show feet" : "Show metres";
  $("#ownunit").textContent = units === "imperial" ? "in" : "cm";
  if (mode === "plan") renderPlan();
  renderPanel();
}

function renderPlan() {
  const box = $("#viewplan");
  const movable = room.items.some((it) => it.planned);
  box.classList.toggle("movable", movable);
  $("#stage").classList.toggle("has-planned", movable);       // on phones the plan leaves room for the card below it
  const cs = getComputedStyle(box);
  const w = Math.max(280, box.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight));
  const h = Math.max(240, box.clientHeight - parseFloat(cs.paddingTop) - parseFloat(cs.paddingBottom));
  frame = planFrame(room, { width: w, height: h });
  box.innerHTML = planSVG(room, units, { width: w, height: h, selected });
}

function queuePlan() {
  if (drawQueued) return;
  drawQueued = true;
  requestAnimationFrame(() => { drawQueued = false; renderPlan(); renderPanel(); });
}

/** The card over the plan for the item being moved: its size, whether it fits, and what you can do with it. */
function renderPanel() {
  const panel = $("#fitpanel");
  const it = selected !== null ? room.items[selected] : null;
  if (!it || mode !== "plan") { panel.hidden = true; return; }
  const fit = fitCheck(it, room, units);
  panel.hidden = false;
  $("#fp-name").textContent = it.label;
  $("#fp-dims").textContent = fmtDims(it.width, it.depth, it.height, units);
  $("#fp-msg").textContent = fit.message;
  $("#fp-msg").className = "fitmsg " + (fit.fits ? "yes" : "no");
}

function setMode(m) {
  mode = m;
  $("#tab3d").setAttribute("aria-selected", m === "3d");
  $("#tabplan").setAttribute("aria-selected", m === "plan");
  $("#view3d").hidden = m !== "3d";
  $("#viewplan").hidden = m !== "plan";
  $("#hint").textContent = m === "3d" ? "Drag to turn it. Pinch to zoom."
    : room.items.some((it) => it.planned) ? "Drag the yellow furniture to move it. Tap it to turn it." : "Wall lengths are measured on the inside.";
  if (m === "3d" && stale3D && view) { view.dispose(); view = mount3D($("#view3d"), room); stale3D = false; }
  if (m === "plan") renderPlan();
  renderPanel();
}

// ---------------------------------------------------------------- moving furniture on the plan
function planPoint(e) {
  const svg = $("#viewplan svg");
  if (!svg || !frame) return null;
  const pt = svg.createSVGPoint();
  pt.x = e.clientX; pt.y = e.clientY;
  const u = pt.matrixTransform(svg.getScreenCTM().inverse());
  return { x: (u.x - frame.ox) / frame.s, y: (u.y - frame.oy) / frame.s };
}

function plannedAt(p) {
  for (let i = room.items.length - 1; i >= 0; i--) {
    const it = room.items[i];
    if (!it.planned) continue;
    const dx = p.x - it.x, dy = p.y - it.y, c = Math.cos(-it.angle), s = Math.sin(-it.angle);
    const lx = dx * c - dy * s, ly = dx * s + dy * c;
    if (Math.abs(lx) <= it.width / 2 + 0.08 && Math.abs(ly) <= it.depth / 2 + 0.08) return i;
  }
  return null;
}

function bindPlanDragging() {
  const box = $("#viewplan");
  box.addEventListener("pointerdown", (e) => {
    const p = planPoint(e);
    if (!p) return;
    const i = plannedAt(p);
    selected = i;
    if (i !== null) {
      drag = { i, from: p, x: room.items[i].x, y: room.items[i].y, moved: false };
      box.setPointerCapture(e.pointerId);
      e.preventDefault();
    }
    queuePlan();
  });
  box.addEventListener("pointermove", (e) => {
    if (!drag) return;
    const p = planPoint(e);
    if (!p) return;
    const it = room.items[drag.i];
    it.x = drag.x + p.x - drag.from.x;
    it.y = drag.y + p.y - drag.from.y;
    drag.moved = true;
    queuePlan();
  });
  const end = () => { if (drag?.moved) changed(); drag = null; };
  box.addEventListener("pointerup", end);
  box.addEventListener("pointercancel", end);
}

/** After any change: keep the address up to date (so it can be shared or reloaded) and the lists current. */
function changed() {
  stale3D = true;
  renderSheet();
  encodeLink(room).then((payload) => {
    history.replaceState(null, "", "#" + payload);
    const open = $("#open-app");
    if (!open.hidden) open.href = `${APP_SCHEME}://r#${payload}`;
  }).catch(() => {});
}

function tryItem(label, kind, w, d, h) {
  const item = { kind, label, x: 0, y: 0, bottom: 0, width: w, depth: d, height: h, angle: 0, evidence: "estimated", planned: true };
  Object.assign(item, placeItem(room, item));
  room.items.push(item);
  selected = room.items.length - 1;
  $("#sendback").hidden = false;
  setMode("plan");
  changed();
  $("#stage").scrollIntoView({ behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth", block: "start" });
}

function bindTryForm() {
  const sel = $("#preset");
  sel.innerHTML = `<option value="own">Your own size</option><optgroup label="Common sizes">${FIT_PRESETS.map((p, i) =>
    `<option value="${i}">${esc(p.name)}</option>`).join("")}</optgroup>`;
  sel.value = "0";
  const sync = () => { $("#own").hidden = sel.value !== "own"; };
  sel.addEventListener("change", sync);
  sync();
  $("#tryform").addEventListener("submit", (e) => {
    e.preventDefault();
    if (sel.value !== "own") {
      const p = FIT_PRESETS[+sel.value];
      tryItem(p.name, p.kind, p.w, p.d, p.h);
      return;
    }
    const k = units === "imperial" ? 0.0254 : 0.01;
    const num = (id) => parseFloat(($(id).value || "").replace(",", "."));
    const w = num("#ownw"), d = num("#ownd"), h = num("#ownh");
    const msg = $("#ownmsg");
    if (!(w > 0) || !(d > 0)) { msg.textContent = "Type the width and depth from the shop's listing."; $("#ownw").focus(); return; }
    msg.textContent = "";
    tryItem(($("#ownname").value || "").trim().slice(0, 40) || "My item", "box", w * k, d * k, (h > 0 ? h : units === "imperial" ? 32 : 80) * k);
  });
  $("#fp-turn").onclick = () => { if (selected !== null) { room.items[selected].angle += Math.PI / 2; changed(); } };
  $("#fp-15").onclick = () => { if (selected !== null) { room.items[selected].angle += Math.PI / 12; changed(); } };
  $("#fp-remove").onclick = () => { if (selected !== null) { room.items.splice(selected, 1); selected = null; changed(); setMode(mode); } };
  $("#fp-close").onclick = () => { selected = null; queuePlan(); };
  $("#items").addEventListener("click", (e) => {
    const b = e.target.closest("[data-move]");
    if (!b) return;
    selected = +b.dataset.move;
    setMode("plan");
    $("#stage").scrollIntoView({ block: "start" });
  });
  $("#sharetry").addEventListener("click", async () => {
    const url = location.href;
    const text = `${room.name}, with my furniture in it. Made with Cutaway.`;
    try {
      if (navigator.share) { await navigator.share({ title: room.name, text, url }); return; }
      await navigator.clipboard.writeText(url);
      $("#shared").textContent = "Link copied. Whoever opens it sees your furniture in the room.";
    } catch (err) {
      if (err && err.name === "AbortError") return;
      $("#shared").textContent = "Copy the address from your browser's address bar to send it.";
    }
  });
}

function showError(message) {
  $("#stage").hidden = true;
  $("#sheet").innerHTML = `<div class="error"><h1>No room here</h1>
    <p>${esc(message)} The link may have been cut short when it was copied. Ask the person who sent it to share it again.</p>
    <p><a class="btn" href="${getApp}">Get Cutaway for free</a></p></div>`;
}

async function main() {
  fromLink = location.hash.length > 3;
  try {
    room = await decodeLink(fromLink ? location.hash : SAMPLE_LINK);
  } catch (e) {
    showError(/browser/.test(e.message || "") ? e.message : "This link doesn't contain a whole room.");
    return;
  }
  document.title = `${room.name}, shared with Cutaway`;
  $("#intro").textContent = fromLink ? "Someone measured this room with Cutaway and sent it to you." : "This is the example flat that comes with Cutaway. Try a sofa in it, or turn it around.";
  bindTryForm();
  bindPlanDragging();
  renderSheet();
  view = mount3D($("#view3d"), room);
  if (!view) { $("#tab3d").disabled = true; setMode("plan"); }
  $("#tab3d").onclick = () => setMode("3d");
  $("#tabplan").onclick = () => setMode("plan");
  $("#units").onclick = () => { units = units === "metric" ? "imperial" : "metric"; store.set("cutaway.units", units); renderSheet(); };
  new ResizeObserver(() => mode === "plan" && renderPlan()).observe($("#viewplan"));
  document.querySelectorAll("[data-get]").forEach((a) => (a.href = getApp));
  const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  const open = $("#open-app");
  if (ios && fromLink && APP_SCHEME) { open.hidden = false; open.href = `${APP_SCHEME}://r#${location.hash.slice(1)}`; }
  // Only a link pasted or typed in by hand reloads: our own updates use replaceState, which doesn't fire this.
  window.addEventListener("hashchange", () => location.reload());
}

main();
