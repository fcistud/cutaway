// The website's AR pages: opens a creature in the phone's own AR viewer (AR Quick Look on iPhone, Scene Viewer on
// Android). Nothing here tracks or stores anything.
import { appStoreLink, campaignFor } from "./config.js";

const ua = navigator.userAgent;
const iPhone = /iPhone|iPad|iPod/.test(ua) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
const android = /Android/.test(ua);
export const phone = iPhone || android;

/** Whether this iPhone browser can open AR Quick Look. Apps' own browsers (Instagram, TikTok…) mostly can't. */
function quickLook() {
  if (!iPhone) return false;
  if (window.webkit && window.webkit.messageHandlers) return /CriOS\/|EdgiOS\/|FxiOS\/|GSA\/|DuckDuckGo\//.test(ua);
  const a = document.createElement("a");
  return Boolean(a.relList && a.relList.supports && a.relList.supports("ar"));
}

/** Some old or locked-down browsers can't draw in 3D. */
function draws3D() {
  try {
    const c = document.createElement("canvas");
    return Boolean(c.getContext("webgl2") || c.getContext("webgl"));
  } catch { return false; }
}

/** Points "See the app" at the App Store once the app is there. */
export function links() {
  const app = appStoreLink(campaignFor("webar"));
  if (app) document.querySelectorAll("[data-get]").forEach((a) => { a.href = app; a.textContent = "Get it on the App Store"; });
  return app;
}

/** A creature's page. */
export function start(it) {
  const $ = (id) => document.getElementById(id);
  const app = links();
  const file = (name) => new URL(it.files + name, location.href).href;

  function open(real) {
    const name = it.id + (real ? "-real" : "");
    if (quickLook()) {
      const more = ["canonicalWebPageURL=" + encodeURIComponent(it.page)];
      if (real) more.push("allowsContentScaling=0");
      if (app) more.push("callToAction=" + encodeURIComponent("Get the app"), "checkoutTitle=" + encodeURIComponent(it.name), "checkoutSubtitle=" + encodeURIComponent("Make a video of it with Cutaway, free"));
      const a = document.createElement("a");
      a.rel = "ar";
      a.href = file(name + ".usdz") + "#" + more.join("&");
      a.append(document.createElement("img"));            // Safari only opens AR for a link round a picture
      a.style.display = "none";
      a.addEventListener("message", (e) => { if (e.data === "_apple_ar_quicklook_button_tapped") location.href = app; });
      document.body.append(a);
      a.click();
    } else if (android) {
      const q = new URLSearchParams({ file: file(name + ".glb"), mode: "ar_preferred", title: it.name, link: it.page, resizable: String(!real) });
      if (it.sound) q.set("sound", file(it.id + ".mp3"));
      const back = new URL(location.href);
      back.hash = "no-ar";
      location.href = `intent://arvr.google.com/scene-viewer/1.2?${q}#Intent;scheme=https;package=com.google.android.googlequicksearchbox;action=android.intent.action.VIEW;S.browser_fallback_url=${encodeURIComponent(back.href)};end;`;
    } else {
      $("inapp").hidden = false;
      $("inapp").scrollIntoView({ block: "nearest" });
    }
  }

  if (phone) {
    $("go").addEventListener("click", () => open(false));
    $("real")?.addEventListener("click", () => open(true));
    if (iPhone && !quickLook()) $("inapp").hidden = false;
    if (android) $("browser").textContent = "Chrome";
  } else {
    // a computer has no room to look at: turn it round here, or open it on a phone
    $("desk").hidden = false;
    for (const id of ["go", "real", "tip"]) $(id)?.remove();
  }

  const missing = () => {
    if (location.hash !== "#no-ar") return;
    $("tip").textContent = "This phone can't put it in your room, but you can turn it round here.";
  };
  addEventListener("hashchange", missing);
  if (phone) missing();

  $("copy").addEventListener("click", async () => {
    try { await navigator.clipboard.writeText(it.page); $("copy").textContent = "Copied"; } catch { prompt("Copy this link:", it.page); }
  });

  if (navigator.share && phone) {
    $("share").hidden = false;
    $("share").addEventListener("click", () => navigator.share({ title: `${it.name} in your room`, url: it.page + "?from=shared" }).catch(() => {}));
  }

  // tap it, or the button, and it does its trick with its sound
  let view = $("view");
  if (!draws3D()) {
    // its picture will do
    const still = new Image();
    still.src = view.getAttribute("poster");
    still.alt = it.name;
    still.className = "still";
    view.replaceWith(still);
    view = still;
  }
  let sound, quiet;
  function perform() {
    if (it.speaks == null) return;
    const at = Math.max(0, it.speaks - 0.05);
    view.currentTime = at;
    view.play?.();
    if (!it.sound) return;
    sound ??= new Audio(file(it.id + ".mp3"));
    sound.currentTime = at;
    sound.play().catch(() => {});
    clearTimeout(quiet);
    quiet = setTimeout(() => sound.pause(), Math.max(400, (it.seconds - at) * 1000 - 60));
  }
  $("hear")?.addEventListener("click", perform);
  let down;
  view.addEventListener("pointerdown", (e) => { down = [e.clientX, e.clientY]; });
  view.addEventListener("pointerup", (e) => { if (down && Math.hypot(e.clientX - down[0], e.clientY - down[1]) < 8) perform(); });
}
