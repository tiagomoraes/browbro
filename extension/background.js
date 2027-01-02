// Passes a caught link to BrowBro's native messaging host.
// The host checks the URL again: it accepts only http and https.
const HOST = "cloud.tiagomoraes.browbro";
importScripts("debug.js"); // DEBUG
const log = DEBUG ? (...a) => console.log("[browbro]", ...a) : () => {};
let handedOff = 0;

chrome.runtime.onMessage.addListener((msg, sender, reply) => {
  if (msg.hello) {
    // Diagnostics: a page loaded with the content script (unpacked installs only).
    if (!sender.tab) return reply({});
    chrome.windows.get(sender.tab.windowId, (w) => {
      log("content script in a", w?.type, "window, tab", sender.tab.id, msg.hello, "app window:", msg.app);
      reply({ windowType: w?.type });
    });
    return true;
  }
  if (typeof msg.url !== "string") return; // Not a link (for example a content script of another version).
  log("link from tab", sender.tab?.id, msg.url);
  chrome.runtime.sendNativeMessage(HOST, { url: msg.url }, (r) => {
    const error = chrome.runtime.lastError?.message;
    const ok = !error && r?.ok === true;
    log("host reply:", ok ? "ok" : "failed", error ?? "");
    // The toolbar badge counts hand-offs; "!" means the last one failed.
    if (DEBUG) {
      chrome.action.setBadgeBackgroundColor({ color: ok ? "#2b6cb0" : "#c53030" });
      chrome.action.setBadgeText({ text: ok ? String(++handedOff) : "!" });
    }
    // No user gesture is needed here, so a late failure still opens the tab.
    if (!ok && msg.newTab) chrome.tabs.create({ url: msg.url });
    reply({ ok });
  });
  return true;
});
