// Runs in the page's world. Asks content.js (isolated world) about each window.open call.
// content.js cancels the event when it takes the link, or when it wants a blank tab held back.
(() => {
  const open = window.open;
  const ask = (...detail) =>
    !document.dispatchEvent(new CustomEvent("browbro:open", { cancelable: true, detail: JSON.stringify(detail) }));

  // Stands in for a blank new tab. Where the page then sends it goes through ask() again.
  // Anything else the page does with it opens the real tab (once) and goes to that tab.
  function blankTab(target) {
    target = target || "_blank";
    let real = null;
    let html = null;
    let closed = false; // The page closed the stand-in before a real tab existed.
    const materialize = (url = "") => {
      if (!real && !closed) {
        real = open.call(window, url, target);
        if (real && html !== null && !url) real.document.write(html);
        html = null;
      }
      return real;
    };
    const go = (url) => {
      url = String(url);
      if (closed) return;
      const blank = !url || url === "about:blank";
      const taken = !blank && ask(url, target, "", null, true);
      if (taken) real?.close(); // A taken link leaves the real tab empty.
      else if (real) real.location.href = url;
      else materialize(blank ? "" : url);
    };
    const flush = () => {
      if (real) return real.closed || real.document.close();
      if (closed || html === null) return;
      const written = html;
      html = null;
      if (ask("", target, "", written, true)) return;
      html = written;
      materialize()?.document.close();
    };
    const write = (text) => {
      if (real) return real.closed || real.document.write(text);
      if (closed) return;
      if (html === null) setTimeout(flush);
      html = (html || "") + text;
    };
    // Unknown properties go to the real tab; functions are bound to it.
    const forward = (stub, realOf) =>
      new Proxy(stub, {
        get(t, p) {
          if (typeof p === "symbol" || p in t) return t[p];
          const r = realOf(materialize());
          const v = r?.[p];
          return typeof v === "function" ? v.bind(r) : v;
        },
        set(t, p, v) {
          if (p in t) t[p] = v;
          else {
            const r = realOf(materialize());
            if (r) r[p] = v;
          }
          return true;
        },
      });
    const location = { assign: go, replace: go, set href(u) { go(u); }, get href() { return real ? real.location.href : "about:blank"; } };
    const doc = forward(
      { open() { return doc; }, write: (...p) => write(p.join("")), writeln: (...p) => write(p.join("") + "\n"), close: flush },
      (r) => r?.document
    );
    return forward(
      {
        opener: null,
        get closed() { return real ? real.closed : closed; },
        close() {
          if (real) return real.close();
          closed = true;
          html = null;
        },
        focus() { real?.focus(); },
        blur() { real?.blur(); },
        get location() { return location; },
        set location(u) { go(u); },
        document: doc,
      },
      (r) => r
    );
  }

  window.open = function (url, target, features) {
    const args = [String(url ?? ""), String(target ?? ""), String(features ?? "")];
    if (ask(...args)) return !args[0] || args[0] === "about:blank" ? blankTab(args[1]) : null;
    return open.apply(this, arguments);
  };
})();
