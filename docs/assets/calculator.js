// The paint and flooring calculator on calculator.html. Same sums as the app's Calculators.swift:
// paint over the walls less doors and windows, rounded up to the half litre; flooring with extra for cutting;
// skirting round the room less the doorways, plus 10%; wallpaper with 15% for matching the pattern.
import { appStoreLink, campaignFor } from "./config.js";

const M = { ft: 0.3048, inch: 0.0254, sqft: 0.09290304, gal: 3.785411784 };

/** Everything in metres, square metres and litres. */
export function estimate({ length, width, height, doors, windows, doorW = 0.8, doorH = 2.0, windowW = 1.2, windowH = 1.2,
  coats = 2, coverage = 10, ceiling = false, waste = 10, pack = 2, board = 2.4, rollW = 0.53, rollL = 10.05 }) {
  const floor = length * width;
  const perimeter = 2 * (length + width);
  const openings = doors * doorW * doorH + windows * windowW * windowH;
  const walls = Math.max(0, perimeter * height - openings);
  const painted = walls + (ceiling ? floor : 0);
  const litres = coverage > 0 ? Math.ceil(((painted * coats) / coverage) * 2) / 2 : 0;
  const flooring = floor * (1 + waste / 100);
  const packs = pack > 0 ? Math.ceil(flooring / pack - 1e-9) : 0;
  const skirting = Math.max(0, perimeter - doors * doorW);
  const boards = board > 0 ? Math.ceil((skirting * 1.1) / board - 1e-9) : 0;
  const rolls = rollW * rollL > 0 ? Math.ceil((walls * 1.15) / (rollW * rollL) - 1e-9) : 0;
  return { floor, perimeter, walls, painted, litres, flooring, packs, skirting, boards, rolls };
}

function bind() {
  const form = document.getElementById("calc");
  if (!form) return;
  const $ = (id) => document.getElementById(id);
  const num = (id) => { const v = parseFloat(String($(id).value).replace(",", ".")); return Number.isFinite(v) && v >= 0 ? v : 0; };
  const store = { get: (k) => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch {} } };

  const imperialDefault = /^en-(us|lr|mm)$/i.test(navigator.language || "");
  let units = store.get("cutaway.units") || (imperialDefault ? "imperial" : "metric");

  // field id: [metric default, imperial default, metric unit, imperial unit, factor from imperial to metric]
  const fields = {
    length: [4.2, 14, "m", "ft", M.ft], width: [3.4, 11, "m", "ft", M.ft], height: [2.4, 8, "m", "ft", M.ft],
    coverage: [10, 400, "m² per litre", "sq ft per gallon", M.sqft / M.gal],
    pack: [2.0, 20, "m² per pack", "sq ft per box", M.sqft], board: [2.4, 8, "m", "ft", M.ft],
    rollW: [53, 20.5, "cm", "in", M.inch], rollL: [10.05, 33, "m", "ft", M.ft],
  };
  const metricScale = { rollW: 0.01 };            // roll width is typed in centimetres

  function applyUnits() {
    form.dataset.units = units;
    for (const [id, f] of Object.entries(fields)) {
      $(id).value = units === "imperial" ? f[1] : f[0];
      $(id + "-unit").textContent = units === "imperial" ? f[3] : f[2];
    }
    document.querySelectorAll("[data-units-btn]").forEach((b) => b.setAttribute("aria-pressed", b.dataset.unitsBtn === units));
    document.querySelectorAll("[data-metric]").forEach((el) => (el.textContent = units === "imperial" ? el.dataset.imperial : el.dataset.metric));
    update();
  }

  function metres(id) {
    const v = num(id), f = fields[id];
    return units === "imperial" ? v * f[4] : v * (metricScale[id] || 1);
  }

  function update() {
    const r = estimate({
      length: metres("length"), width: metres("width"), height: metres("height"),
      doors: Math.round(num("doors")), windows: Math.round(num("windows")),
      coats: Math.max(1, Math.round(num("coats"))), coverage: metres("coverage"), ceiling: $("ceiling").checked,
      waste: num("waste"), pack: metres("pack"), board: metres("board"), rollW: metres("rollW"), rollL: metres("rollL"),
    });
    const imp = units === "imperial";
    const area = (m2) => imp ? `${Math.round(m2 / M.sqft)} sq ft` : `${m2.toFixed(1)} m²`;
    const len = (m) => imp ? `${Math.round(m / M.ft)} ft` : `${m.toFixed(1)} m`;
    $("r-floor").textContent = area(r.floor);
    $("r-walls").textContent = area(r.walls);
    $("r-paint").textContent = imp ? `${(Math.ceil((r.litres / M.gal) * 4) / 4).toFixed(2)} gal` : `${r.litres.toFixed(1)} litres`;
    $("r-paint-note").textContent = `${Math.max(1, Math.round(num("coats")))} coats over ${area(r.painted)}`;
    $("r-floorbuy").textContent = `${r.packs} ${imp ? "boxes" : "packs"}`;
    $("r-floor-note").textContent = `${area(r.flooring)} with ${Math.round(num("waste"))}% for cutting`;
    $("r-skirt").textContent = `${r.boards} boards`;
    $("r-skirt-note").textContent = `${len(r.skirting)} around the room, less doorways`;
    $("r-paper").textContent = `${r.rolls} rolls`;
  }

  form.addEventListener("input", update);
  form.addEventListener("submit", (e) => e.preventDefault());
  document.querySelectorAll("[data-units-btn]").forEach((b) => b.addEventListener("click", () => {
    units = b.dataset.unitsBtn;
    store.set("cutaway.units", units);
    applyUnits();
  }));
  const app = appStoreLink(campaignFor("calculator"));
  document.querySelectorAll("[data-get]").forEach((a) => {
    if (app) { a.href = app; return; }
    a.textContent = "Try the example flat";              // nothing to download before launch
    a.href = "r/index.html";
    a.parentElement.querySelector(".btn.quiet")?.remove();
  });
  applyUnits();
}

if (typeof document !== "undefined") bind();
