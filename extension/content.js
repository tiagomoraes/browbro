// Runs in every page. Acts only when the page is in an installed app window.
const appWindow = matchMedia(
  "(display-mode: standalone), (display-mode: minimal-ui), (display-mode: window-controls-overlay)"
);
// Diagnostics: DEBUG in debug.js.
const manifest = chrome.runtime.getManifest();
const debug = DEBUG;
const log = debug ? (...a) => console.log("[browbro]", ...a) : () => {};
const version = manifest.version_name ?? manifest.version;
log("content script", version, "loaded", window === window.top ? "top frame" : "subframe", location.origin + location.pathname, "app window:", appWindow.matches);
if (debug && window === window.top) {
  // Shows in any console context: document.documentElement.dataset.browbro
  document.documentElement?.setAttribute("data-browbro", version);
  chrome.runtime.sendMessage({ hello: location.origin + location.pathname, app: appWindow.matches }, (r) => {
    log("window type:", chrome.runtime.lastError?.message ?? r?.windowType);
  });
}
// The page can send browbro:open, call window.open or a.click() at any time, but it cannot make a
// trusted click or key press, or user activation. So a link is taken only during a real click
// (or Enter on a link), once (takeGesture).
// A click in a same-origin child frame also counts for its ancestors: their handlers can open its links.
// The key is a property of this isolated world: page scripts cannot see or set it.
const GESTURE = "browbroGesture";
function setGesture(gesture) {
  for (let w = window; ; w = w.parent) {
    try {
      w[GESTURE] = gesture;
    } catch {
      break; // A cross-origin ancestor.
    }
    if (w === w.parent) break;
  }
}
function onTrustedClick(e) {
  if (!e.isTrusted || e.button > 1) return;
  // The click that the browser makes for Enter on a link (detail 0) belongs to that key press.
  if (e.detail === 0 && window[GESTURE]?.pressing) return;
  setGesture({ at: Date.now(), used: false });
}
// No URL, no navigation: <a> with no href attribute, or an SVG link with an empty href.
const isLink = (n) => (n instanceof SVGAElement ? !!n.href.baseVal : n instanceof HTMLAnchorElement && n.hasAttribute("href"));
// Enter on a focused link is a click: the page can handle the key itself and open the link with no click event.
// Not a repeat, not during IME composition, not with Alt (Alt-click downloads), not in an editor.
function onTrustedEnter(e) {
  const t = e.composedPath()[0];
  if (!e.isTrusted || e.key !== "Enter" || e.repeat || e.isComposing || e.keyCode === 229 || e.altKey) return;
  if (!isLink(t) || t.isContentEditable) return;
  const gesture = { at: Date.now(), used: false, pressing: true };
  setGesture(gesture);
  setTimeout(() => (gesture.pressing = false)); // The browser's click comes during the keydown.
}
// Capture phase on window: before the page's own handlers.
addEventListener("click", onTrustedClick, true);
addEventListener("auxclick", onTrustedClick, true);
addEventListener("keydown", onTrustedEnter, true);
const take = () => takeGesture(window[GESTURE], navigator.userActivation.isActive, Date.now());

// `from` has the rel and referrerPolicy of the original link.
function handOff(link, from) {
  // The browser's own behaviour: a detached link keeps rel and referrer policy, and window listeners never see its click.
  const fallBack = () => {
    const a = document.createElement("a");
    a.href = link.url;
    a.rel = from.rel;
    a.referrerPolicy = from.referrerPolicy;
    a.target = link.newTab ? "_blank" : "_self";
    a.click();
  };
  try {
    // On a host failure the background opens a new-tab link itself (see background.js).
    log("hand-off", link.url, link.newTab ? "(new tab)" : "(same page)");
    chrome.runtime.sendMessage(link, (r) => {
      log("hand-off result:", r?.ok ? "BrowBro took it" : "not taken, the browser opens it", chrome.runtime.lastError?.message ?? "");
      if (chrome.runtime.lastError || !r || (!r.ok && !link.newTab)) fallBack();
    });
  } catch (err) {
    log("hand-off failed", err);
    fallBack(); // The extension was reloaded or removed.
  }
}

// Bubble phase on window: the page's own handlers run first and can cancel the click.
function onClick(e) {
  if (!appWindow.matches || e.defaultPrevented) return;
  const a = e.composedPath().find((n) => n instanceof HTMLAnchorElement || n instanceof SVGAElement);
  if (!a || !isLink(a)) return;
  let href = a.href;
  if (a instanceof SVGAElement) {
    try {
      href = new URL(a.href.baseVal, document.baseURI).href;
    } catch {
      return; // Not a URL: the browser handles the click.
    }
  }
  // An absent target attribute falls back to <base target>; an empty one does not.
  const target = a.hasAttribute("target") ? a.getAttribute("target") : document.querySelector("base[target]")?.target ?? "";
  const link = decideClick(e, { href, target, download: a.getAttribute("download") }, location.href, window === window.top);
  const taken = !!link && take();
  log("link click", href, "target:", target || "(none)", "caught:", taken, link && !taken ? "(no click left)" : "");
  if (!taken) return;
  e.preventDefault();
  handOff(link, { rel: a.getAttribute("rel") || "", referrerPolicy: a.getAttribute("referrerpolicy") || "" });
}

addEventListener("click", onClick);
addEventListener("auxclick", onClick);
// Diagnostics: a click logged here but not as "link click" was stopped or cancelled by the page.
addEventListener("click", (e) => appWindow.matches && log("click seen", e.composedPath()[0]?.closest?.("a")?.href ?? "(not a link)", "page cancelled:", e.defaultPrevented), true);

// The URL of the first real <meta http-equiv="refresh"> in written HTML, or null. The browser's parser
// skips comments and look-alike attributes, and decodes every character reference.
function writtenRefreshURL(html) {
  const meta = new DOMParser().parseFromString(html, "text/html").querySelector('meta[http-equiv="refresh" i]');
  return meta ? refreshURL(meta.getAttribute("content") ?? "") : null;
}

// A blank tab is held only if it takes the click. It gets a pass: its first link goes to BrowBro however late,
// once. Passes exist only in this isolated world and only after a real click: a page event with no click
// has none. The page can read a pass (it sees events on the document), but a pass works once, so one click
// still gives one link. main.js gives back the pass of a closed tab.
// The browser allows the real tab only during the click's activation (5 s from the press): main.js
// opens it a little before that (OPEN_BY after the click) if no link came.
const OPEN_BY = 4000;
const passes = new Set();
document.addEventListener("browbro:release", (e) => passes.delete(String(e.detail)));
document.addEventListener("browbro:open", (e) => {
  if (!appWindow.matches) return;
  const [url, target, features, html, pass] = JSON.parse(e.detail);
  const written = typeof html === "string";
  log("window.open", url || "(blank)", "target:", target || "(none)", "features:", features || "(none)", written ? "written HTML" : "", pass ? "(held tab)" : "");
  if (!written && opensBlankTab(url, target, features)) {
    const clickedAt = window[GESTURE]?.at;
    if (!take()) return log("blank tab not held: no click left");
    // crypto.randomUUID exists only in a secure context.
    const newPass = [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, "0")).join("");
    passes.add(newPass);
    const ms = Math.max(0, clickedAt + OPEN_BY - Date.now());
    document.dispatchEvent(new CustomEvent("browbro:hold", { detail: JSON.stringify({ pass: newPass, ms }) }));
    return e.preventDefault(); // main.js holds the blank tab.
  }
  const href = written ? writtenRefreshURL(html) : url;
  const link = decideOpen(href, target, features, document.baseURI);
  if (!link) return; // No link yet (for example a written page with no refresh): a held tab keeps its pass.
  if (!(typeof pass === "string" && passes.delete(pass)) && !take()) return log("not caught: no click left");
  e.preventDefault();
  handOff(link, { rel: /noreferrer/i.test(features) ? "noreferrer" : "", referrerPolicy: "" });
});
