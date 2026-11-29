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
  if (!a) return;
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
  log("link click", href, "target:", target || "(none)", "caught:", !!link);
  if (!link) return;
  e.preventDefault();
  handOff(link, { rel: a.getAttribute("rel") || "", referrerPolicy: a.getAttribute("referrerpolicy") || "" });
}

addEventListener("click", onClick);
addEventListener("auxclick", onClick);
// Diagnostics: a click logged here but not as "link click" was stopped or cancelled by the page.
addEventListener("click", (e) => appWindow.matches && log("click seen", e.composedPath()[0]?.closest?.("a")?.href ?? "(not a link)", "page cancelled:", e.defaultPrevented), true);

document.addEventListener("browbro:open", (e) => {
  if (!appWindow.matches) return;
  const [url, target, features, html] = JSON.parse(e.detail);
  log("window.open", url || "(blank)", "target:", target || "(none)", "features:", features || "(none)", html === undefined ? "" : "written HTML");
  if (html === undefined && opensBlankTab(url, target, features)) return e.preventDefault(); // main.js holds the blank tab.
  const href = html === undefined ? url : metaRefreshURL(html);
  const link = decideOpen(href, target, features, document.baseURI);
  if (!link) return;
  e.preventDefault();
  handOff(link, { rel: /noreferrer/i.test(features) ? "noreferrer" : "", referrerPolicy: "" });
});
