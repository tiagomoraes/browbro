// Self-check for decide.js. Run: node extension/decide.test.js
const assert = require("node:assert/strict");
const { takeGesture, decideClick, decideOpen, opensBlankTab, metaRefreshURL } = require("./decide.js");

const base = "https://mail.example.com/inbox";
const click = (over = {}) => ({ button: 0, altKey: false, metaKey: false, ctrlKey: false, shiftKey: false, ...over });
const a = (href, target = "", download = null) => ({ href, target, download });
const same = (url) => ({ url, newTab: false });
const tab = (url) => ({ url, newTab: true });

// A link needs a real click: one per click, while the activation lasts.
assert.equal(takeGesture(undefined, true, 1000), false, "no click yet");
const gesture = { at: 1000, used: false };
assert.equal(takeGesture(gesture, false, 1000), false, "no user activation");
assert.equal(gesture.used, false, "a refused link does not use the click");
assert.equal(takeGesture(gesture, true, 1200), true, "the first link of a click");
assert.equal(takeGesture(gesture, true, 1300), false, "a second link of the same click");
assert.equal(takeGesture({ at: 1000, used: false }, true, 6001), false, "typing kept the activation, the click is old");

// Plain clicks: only another site from the top frame.
assert.deepEqual(decideClick(click(), a("https://news.example.org/x"), base, true), same("https://news.example.org/x"));
assert.equal(decideClick(click(), a("/settings"), base, true), null);
assert.equal(decideClick(click(), a("https://mail.example.com/other"), base, true), null);
assert.equal(decideClick(click(), a("https://news.example.org/x"), base, false), null, "subframe navigation stays");
assert.equal(decideClick(click(), a("https://news.example.org/x", "frameName"), base, true), null, "named target");
assert.deepEqual(decideClick(click(), a("https://news.example.org/x", "_top"), base, true), same("https://news.example.org/x"));

// Links that open a new tab or window: always, also on the same site and from a subframe.
assert.deepEqual(decideClick(click(), a("/doc", "_blank"), base, true), tab("https://mail.example.com/doc"));
assert.deepEqual(decideClick(click(), a("/doc", "_BLANK"), base, false), tab("https://mail.example.com/doc"));
assert.deepEqual(decideClick(click({ metaKey: true }), a("/doc"), base, true), tab("https://mail.example.com/doc"));
assert.deepEqual(decideClick(click({ ctrlKey: true }), a("/doc"), base, true), tab("https://mail.example.com/doc"));
assert.deepEqual(decideClick(click({ shiftKey: true }), a("/doc"), base, true), tab("https://mail.example.com/doc"));
assert.deepEqual(decideClick(click({ button: 1 }), a("/doc"), base, true), tab("https://mail.example.com/doc"));

// Never: other schemes, downloads, Option-click, right-click.
for (const href of ["mailto:x@example.com", "javascript:void(0)", "blob:https://mail.example.com/1", "about:blank"]) {
  assert.equal(decideClick(click(), a(href, "_blank"), base, true), null, href);
}
assert.equal(decideClick(click(), a("https://news.example.org/f.zip", "_blank", ""), base, true), null);
assert.equal(decideClick(click({ altKey: true }), a("https://news.example.org/x"), base, true), null);
assert.equal(decideClick(click({ button: 2, metaKey: true }), a("https://news.example.org/x"), base, true), null);

// window.open: a new tab, not a popup window, not a named window, not a blank page.
assert.deepEqual(decideOpen("https://news.example.org/x", "", "", base), tab("https://news.example.org/x"));
assert.deepEqual(decideOpen("/doc", "_blank", "noopener,noreferrer", base), tab("https://mail.example.com/doc"));
assert.deepEqual(decideOpen("/doc", "", "noopener=1", base), tab("https://mail.example.com/doc"));
assert.equal(decideOpen("https://accounts.example.net/auth", "_blank", "width=500,height=600", base), null);
assert.equal(decideOpen("https://accounts.example.net/auth", "", "popup", base), null);
assert.equal(decideOpen("https://news.example.org/x", "_self", "", base), null);
assert.equal(decideOpen("https://news.example.org/x", "report", "", base), null);
assert.equal(decideOpen("", "", "", base), null);
assert.equal(decideOpen("about:blank", "_blank", "", base), null);

// A blank new tab that the page fills in later (goog.window.open with noreferrer).
assert.equal(opensBlankTab("", "", ""), true);
assert.equal(opensBlankTab("about:blank", "_blank", "noopener"), true);
assert.equal(opensBlankTab("", "_blank", "width=400,height=400"), false, "blank popup stays");
assert.equal(opensBlankTab("", "report", ""), false, "named window");
assert.equal(opensBlankTab("https://news.example.org/x", "", ""), false);

// The URL it is then sent to with a meta refresh, as goog.dom.safe.documentWrite writes it.
const q = "https://www.google.com/url?q=https://news.example.org/a?b%3D1&source=gmail";
assert.equal(metaRefreshURL('<meta http-equiv="refresh" content="0; url=https://www.google.com/url?q=https://news.example.org/a?b%3D1&amp;source=gmail">'), q);
assert.equal(metaRefreshURL("<META HTTP-EQUIV='Refresh' CONTENT='0;URL=\"https://news.example.org/x\"'>"), "https://news.example.org/x");
assert.equal(metaRefreshURL('<html><head><meta charset="utf-8"><meta http-equiv=refresh content="0; url=https://a.example.org/&#x3D;&#61;"></head></html>'), "https://a.example.org/==");
assert.equal(metaRefreshURL('<meta http-equiv="refresh" content="5">'), null, "reload, no URL");
assert.equal(metaRefreshURL('<meta http-equiv="refresh" content="0; url=https://a.example.org/it&#39;s">'), "https://a.example.org/it's");
assert.equal(metaRefreshURL("<meta http-equiv=\"refresh\" content=\"0; url='https://a.example.org/q'\">"), "https://a.example.org/q");
assert.deepEqual(
  decideOpen(metaRefreshURL('<meta http-equiv="refresh" content="0;url=https://a.example.org/re&#10;port">'), "_blank", "", base),
  tab("https://a.example.org/report"),
  "a line feed in the URL is dropped by URL parsing, not cut off"
);
assert.equal(metaRefreshURL("<p>hello</p>"), null);

console.log("decide.js: all checks passed");
