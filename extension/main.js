// Runs in the page's world. Asks content.js (isolated world) about each window.open call.
// content.js cancels the event when it takes the link, or when it wants a blank tab held back.
(() => {
  const open = window.open;
  const ask = (...detail) =>
    !document.dispatchEvent(new CustomEvent("browbro:open", { cancelable: true, detail: JSON.stringify(detail) }));

  // Stands in for a blank new tab. Where the page then sends it goes through ask() again.
  // Anything else the page does with it opens the real tab (once) and goes to that tab.
  // `hold` is content.js's answer: `pass` lets this tab's first link go to BrowBro, and `ms` is how
  // long the browser still allows the real tab (the click's user activation). The real tab opens
  // then if no link came; a later link still goes to BrowBro and closes it.
  function blankTab(target, hold) {
    target = target || "_blank";
    let real = null;
    let html = null;
    let closed = false; // The page closed the stand-in before a real tab existed.
    let pass = hold.pass; // Null once used or given back.
    const gone = () => closed || !!real?.closed;
    // A closed tab gives its pass back: nobody can use it later.
    const giveBack = () => {
      if (pass) document.dispatchEvent(new CustomEvent("browbro:release", { detail: pass }));
      pass = null;
    };
    // The page reads what it wrote: held HTML goes into the real tab first.
    const materialize = (url = "") => {
      if (!real && !closed) real = open.call(window, url, target);
      if (real && !real.closed && !url && html !== null) {
        real.document.write(html);
        html = null;
      }
      return real;
    };
    // shortcut: a click handler that blocks the page past the activation (5 s) delays this timer, and the
    // browser then refuses the tab; open the tab another way if a real page does that.
    const timer = setTimeout(() => materialize(), hold.ms);
    // True when BrowBro took the link.
    const handOff = (url, written) => {
      if (!ask(url, target, "", written, pass)) return false;
      pass = null;
      clearTimeout(timer);
      real?.close(); // A taken link leaves the real tab empty.
      return true;
    };
    const go = (url) => {
      url = String(url);
      if (gone()) return giveBack();
      const blank = !url || url === "about:blank";
      if (!blank && handOff(url)) return;
      if (real) real.location.href = url;
      else materialize(blank ? "" : url);
    };
    // Written HTML waits for close() (or the next task) while the pass lasts: a meta refresh in it is a link.
    const flush = () => {
      if (gone()) return giveBack();
      if (html === null) return real?.document.close();
      const written = html;
      html = null;
      if (handOff("", written)) return;
      materialize()?.document.write(written);
      real?.document.close();
    };
    const write = (text) => {
      if (gone()) return;
      if (real && !pass) return real.document.write(text);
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
          clearTimeout(timer);
          giveBack();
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

  // content.js answers a held blank tab with its pass and time limit, during ask().
  let hold = null;
  document.addEventListener("browbro:hold", (e) => {
    try {
      hold = JSON.parse(e.detail);
    } catch {}
  });
  // A script click on a new-tab link that is not in the document: no content.js listener sees its click
  // event. The link's own handlers run first; if none cancels the click, it is asked like window.open,
  // with the final href, target and rel. Other links keep the browser's click.
  const click = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (this.isConnected) return click.call(this);
    const a = this;
    const root = a.getRootNode(); // The top of the detached tree: its listener runs last.
    const last = (e) => {
      if (e.target !== a || e.defaultPrevented) return;
      const url = a.href;
      if (a.hasAttribute("href") && !a.hasAttribute("download") && url !== "about:blank" && a.target.toLowerCase() === "_blank" &&
        ask(url, "_blank", /noreferrer/i.test(a.rel) ? "noreferrer" : "")) e.preventDefault();
    };
    root.addEventListener("click", last);
    try {
      return click.call(a);
    } finally {
      root.removeEventListener("click", last);
    }
  };
  // BrowBro took the URL: the page gets an open window that goes nowhere, so no second link.
  const takenTab = () => ({ closed: false, opener: null, location: {}, focus() {}, blur() {}, close() {}, postMessage() {} });
  window.open = function (url, target, features) {
    const args = [String(url ?? ""), String(target ?? ""), String(features ?? "")];
    hold = null;
    if (ask(...args)) {
      if (!args[0] || args[0] === "about:blank") return blankTab(args[1], { pass: null, ms: 0, ...hold });
      return /noopener|noreferrer/i.test(args[2]) ? null : takenTab(); // The browser also gives null for these.
    }
    return open.apply(this, arguments);
  };
})();
