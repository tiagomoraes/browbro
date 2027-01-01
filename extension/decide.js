// Decides which links leave an app window for BrowBro.
// Returns "same" (open instead of this page), "new" (open instead of a new tab), or null (do not catch).

function parseWeb(href, base) {
  try {
    const url = new URL(href, base);
    return url.protocol === "http:" || url.protocol === "https:" ? url : null;
  } catch {
    return null;
  }
}

// A link click. `e` has the MouseEvent fields; `a` has href, target, download.
function decideClick(e, a, base, isTop) {
  const url = parseWeb(a.href, base);
  if (!url || a.download != null || e.altKey || e.button > 1) return null;
  if (e.button === 1 || e.metaKey || e.ctrlKey || e.shiftKey) return { url: url.href, newTab: true };
  const target = (a.target || "").toLowerCase();
  if (target === "_blank") return { url: url.href, newTab: true };
  // A same-page navigation leaves the app only from the top frame and only to another site.
  if (isTop && (target === "" || target === "_self" || target === "_top") && url.origin !== new URL(base).origin) {
    return { url: url.href, newTab: false };
  }
  return null;
}

// A link may leave for BrowBro only during a real click, and only one link per click.
// `gesture` is { at, used } from the last trusted click, or undefined. `active` is navigator.userActivation.isActive.
// Typing keeps the activation alive, so the click itself must also be recent: 5 s, as long as Chrome's activation lasts.
function takeGesture(gesture, active, now) {
  if (!gesture || gesture.used || !active || now - gesture.at > 5000) return false;
  gesture.used = true;
  return true;
}

// A window.open call asks for a new tab: no named target, no window features (those ask for a popup window).
function opensNewTab(target, features) {
  if (target && target.toLowerCase() !== "_blank") return false;
  const tokens = (features || "").toLowerCase().split(/[\s,]+/).filter(Boolean);
  return tokens.every((t) => /^(noopener|noreferrer)(=.*)?$/.test(t));
}

function decideOpen(href, target, features, base) {
  const url = href && parseWeb(href, base); // An empty URL opens about:blank.
  return url && opensNewTab(target, features) ? { url: url.href, newTab: true } : null;
}

// A blank new tab that the page fills in later, as Closure's goog.window.open does for noreferrer links (Gmail).
function opensBlankTab(href, target, features) {
  return (!href || href === "about:blank") && opensNewTab(target, features);
}

// The URL of the first <meta http-equiv="refresh"> in written HTML, or null.
function metaRefreshURL(html) {
  const meta = /<meta\b[^>]*\bhttp-equiv\s*=\s*["']?refresh\b[^>]*>/i.exec(html);
  const content = meta && /\bcontent\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i.exec(meta[0]);
  const value = content ? decodeEntities(content[1] ?? content[2] ?? content[3]) : "";
  const m = /^\s*\d*(?:\.\d*)?\s*[;,]\s*url\s*=\s*(?:'([^']*)'|"([^"]*)"|([\s\S]+))/i.exec(value);
  const url = m && (m[1] ?? m[2] ?? m[3]).trim();
  return url || null;
}

function decodeEntities(text) {
  const named = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'" };
  return text.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (all, e) =>
    e[0] !== "#" ? named[e.toLowerCase()] ?? all : String.fromCodePoint(parseInt(e.slice(e[1] === "x" || e[1] === "X" ? 2 : 1), e[1] === "x" || e[1] === "X" ? 16 : 10))
  );
}

if (typeof module !== "undefined") module.exports = { takeGesture, decideClick, decideOpen, opensBlankTab, metaRefreshURL };
