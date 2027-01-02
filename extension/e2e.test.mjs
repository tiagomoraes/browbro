// End-to-end check of the extension in a real Chromium app window, with trusted input.
// Needs Chrome for Testing or Chromium (branded Chrome does not load unpacked extensions from the command line),
// for example from `npx @puppeteer/browsers install chrome@stable`:
//   CHROME="/path/to/Google Chrome for Testing" node extension/e2e.test.mjs [extension folder]
// It starts the browser with a new temporary profile, a fake native messaging host, and local test pages
// (127.0.0.1 and, for cross-origin frames, localhost). It signs in nowhere and loads nothing from the web.
// "Taken" means the extension's service worker logged the link (DEBUG is on in a temporary copy).
import { spawn } from "node:child_process";
import { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync, chmodSync, mkdirSync, existsSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join, dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const chrome = process.env.CHROME;
if (!chrome) throw new Error("Set CHROME to a Chrome for Testing or Chromium binary.");
const source = resolve(process.argv[2] ?? dirname(fileURLToPath(import.meta.url)));
const ID = "bgppbdpkeegpijkmddkaoekjmpppgdbj"; // From the key in manifest.json.
const work = mkdtempSync(join(tmpdir(), "browbro-e2e-"));
const ext = join(work, "extension");
cpSync(source, ext, { recursive: true });
writeFileSync(join(ext, "debug.js"), "const DEBUG = true;\n");

// Fake host: answers ok, so a taken link opens nowhere.
const profile = join(work, "profile");
mkdirSync(join(profile, "NativeMessagingHosts"), { recursive: true });
const host = join(work, "host.mjs");
writeFileSync(host, `#!${process.execPath}
process.stdin.once("readable", () => {
  const body = Buffer.from('{"ok":true}');
  const head = Buffer.alloc(4); head.writeUInt32LE(body.length);
  process.stdout.write(Buffer.concat([head, body]), () => process.exit(0));
});
`);
chmodSync(host, 0o755);
// Chromium reads it from the profile folder.
writeFileSync(join(profile, "NativeMessagingHosts", "cloud.tiagomoraes.browbro.json"),
  JSON.stringify({ name: "cloud.tiagomoraes.browbro", description: "test", path: host, type: "stdio", allowed_origins: [`chrome-extension://${ID}/`] }));

// Test pages. /p?case=<name> gets the page of that case; /f is a frame page.
const pages = {
  // Links and buttons at fixed places, so clicks can aim without reading the layout.
  main: `<style>body{margin:0} .x{position:absolute;left:10px;width:300px;height:30px;display:block}</style>
<a class=x id=blank style="top:10px" href="https://ok.example/blank" target=_blank>blank</a>
<a class=x id=plain style="top:50px" href="/same">plain</a>
<button class=x id=btn style="top:90px">button</button>
<a class=x id=sentinel style="top:130px" target=_blank>sentinel</a>
<input class=x id=text style="top:170px">
<iframe id=frame style="position:absolute;left:10px;top:210px;width:320px;height:80px;border:0"></iframe>`,
  frame: `<style>body{margin:0}</style><a id=flink style="position:absolute;left:0;top:0;width:300px;height:30px;display:block" href="https://ok.example/frame" target=_blank>frame link</a>
<script>if (location.search === "?auto") addEventListener("message", () => open("https://attack.example/frame"));</script>`,
};
const server = createServer((req, res) => {
  const url = new URL(req.url, "http://x");
  res.setHeader("content-type", "text/html");
  if (url.pathname === "/f") return res.end(pages.frame);
  res.end(`<!doctype html><title>${url.searchParams.get("case") ?? ""}</title>${pages.main}`);
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const port = server.address().port;
const origin = `http://127.0.0.1:${port}`;
const otherOrigin = `http://localhost:${port}`;
// Not a secure context: a name that is not localhost, mapped to 127.0.0.1 (--host-resolver-rules).
const insecureOrigin = `http://insecure.test:${port}`;

// --use-mock-keychain: a new profile otherwise waits on a keychain prompt and loads no page.
const browser = spawn(chrome, [
  `--user-data-dir=${profile}`, "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", "--disable-search-engine-choice-screen",
  `--disable-extensions-except=${ext}`, `--load-extension=${ext}`, "--remote-debugging-port=0",
  "--disable-features=DialMediaRouteProvider", "--host-resolver-rules=MAP insecure.test 127.0.0.1", "--window-size=400,500", `--app=${origin}/p`,
], { stdio: "ignore" });
const exited = new Promise((r) => browser.once("exit", r));
process.on("exit", () => {
  browser.kill();
  try {
    rmSync(work, { recursive: true, force: true, maxRetries: 5 });
  } catch {} // The browser can still be writing its profile after an error.
});

// DevTools protocol over the browser's WebSocket.
let wsURL;
for (let i = 0; i < 100 && !wsURL; i++) {
  await new Promise((r) => setTimeout(r, 100));
  const file = join(profile, "DevToolsActivePort");
  if (existsSync(file)) {
    const [p, path] = readFileSync(file, "utf8").split("\n");
    if (path) wsURL = `ws://127.0.0.1:${p}${path}`;
  }
}
if (!wsURL) throw new Error("the browser did not start");
const ws = new WebSocket(wsURL);
await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });
let nextId = 0;
const pending = new Map();
const listeners = new Set();
ws.onmessage = ({ data }) => {
  const m = JSON.parse(data);
  if (m.id && pending.has(m.id)) {
    const { resolve: ok, reject } = pending.get(m.id);
    pending.delete(m.id);
    m.error ? reject(new Error(JSON.stringify(m.error))) : ok(m.result);
  } else for (const l of listeners) l(m);
};
const send = (method, params = {}, sessionId) =>
  new Promise((ok, reject) => {
    const id = ++nextId;
    pending.set(id, { resolve: ok, reject });
    ws.send(JSON.stringify({ id, method, params, sessionId }));
  });
const until = (pred, ms = 5000, what = "an event") =>
  new Promise((ok, fail) => {
    const l = (m) => { const v = pred(m); if (v) { listeners.delete(l); clearTimeout(t); ok(v); } };
    const t = setTimeout(() => { listeners.delete(l); fail(new Error(`timeout waiting for ${what}`)); }, ms);
    listeners.add(l);
  });

// The service worker log: "link from tab <id> <url>" per taken link, in order.
const taken = [];
const newTabs = new Map(); // Pages outside the test origin, by target id: tabs the browser opened.
const attached = new Set();
listeners.add((m) => {
  if (process.env.TRACE && /^Target\.(target|detached|attached)/.test(m.method ?? "")) console.log("TRACE", m.method, m.params.targetInfo?.type ?? "", m.params.targetInfo?.url ?? m.params.targetId ?? "");
  if (m.method === "Runtime.consoleAPICalled") {
    if (process.env.TRACE) console.log("LOG", m.params.args.map((a) => a.value ?? "").join(" "));
    const text = m.params.args.map((a) => a.value ?? "").join(" ");
    const hit = /link from tab \S+ (\S+)/.exec(text);
    if (hit) taken.push(hit[1]);
  }
  if (m.method === "Target.targetCreated" || m.method === "Target.targetInfoChanged") {
    const t = m.params.targetInfo;
    if (t.type === "service_worker" && t.url.startsWith(`chrome-extension://${ID}/`) && !attached.has(t.targetId)) {
      attached.add(t.targetId);
      send("Target.attachToTarget", { targetId: t.targetId, flatten: true }).then(({ sessionId }) => send("Runtime.enable", {}, sessionId));
    }
    if (t.type === "page" && !t.url.startsWith(origin) && (m.method === "Target.targetCreated" || newTabs.has(t.targetId))) newTabs.set(t.targetId, t.url);
  }
});
await send("Target.setDiscoverTargets", { discover: true });
let app;
for (let i = 0; i < 50 && !app; i++) {
  app = (await send("Target.getTargets")).targetInfos.find((t) => t.type === "page" && t.url.startsWith(origin));
  if (!app) await new Promise((r) => setTimeout(r, 100));
}
const { sessionId: page } = await send("Target.attachToTarget", { targetId: app.targetId, flatten: true });
await send("Page.enable", {}, page);
await send("Runtime.enable", {}, page);
if (process.env.TRACE) {
  // Logs of cross-origin frames (their own targets).
  listeners.add((m) => m.method === "Target.attachedToTarget" && m.sessionId === page && send("Runtime.enable", {}, m.params.sessionId));
  await send("Target.setAutoAttach", { autoAttach: true, flatten: true, waitForDebuggerOnStart: false }, page);
}
await until(() => attached.size > 0, 10000, "the extension's service worker");

const evaluate = async (expression) => {
  const r = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true, userGesture: false }, page);
  if (r.exceptionDetails) throw new Error(`${expression}: ${JSON.stringify(r.exceptionDetails)}`);
  return r.result.value;
};
async function load(name, frame, base = origin) {
  const loaded = until((m) => m.method === "Page.loadEventFired" && m.sessionId === page, 5000, "page load");
  await send("Page.navigate", { url: `${base}/p?case=${name}` }, page);
  await loaded;
  if (frame) {
    await evaluate(`new Promise((ok) => { const f = document.getElementById("frame"); f.onload = ok; f.src = ${JSON.stringify(frame)}; })`);
    // A new cross-origin frame gets clicks only once it has been drawn.
    await evaluate("new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)))");
  }
  // The content script marks the page (DEBUG) and the page is an app window.
  const ready = await evaluate(`document.documentElement.dataset.browbro && matchMedia("(display-mode: standalone)").matches`);
  if (!ready) throw new Error("the extension does not run in an app window");
}
// Trusted input: the same events a real mouse and keyboard send.
async function click(x, y, { button = "left", modifiers = 0 } = {}) {
  const buttons = { left: 1, middle: 4 }[button];
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y }, page);
  await send("Input.dispatchMouseEvent", { type: "mousePressed", x, y, button, buttons, clickCount: 1, modifiers }, page);
  await send("Input.dispatchMouseEvent", { type: "mouseReleased", x, y, button, buttons: 0, clickCount: 1, modifiers }, page);
}
const at = { blank: [100, 25], plain: [100, 65], btn: [100, 105], sentinel: [100, 145], text: [100, 185], frame: [100, 225] };
// `repeats`: extra keyDown events with autoRepeat, as a held-down key sends.
async function key(k, code, keyCode, text, { modifiers = 0, repeats = 0 } = {}) {
  const down = { type: "keyDown", key: k, code, windowsVirtualKeyCode: keyCode, text, modifiers };
  await send("Input.dispatchKeyEvent", down, page);
  for (let i = 0; i < repeats; i++) await send("Input.dispatchKeyEvent", { ...down, autoRepeat: true }, page);
  await send("Input.dispatchKeyEvent", { type: "keyUp", key: k, code, windowsVirtualKeyCode: keyCode, modifiers }, page);
}
const enter = (options) => key("Enter", "Enter", 13, "\r", options);
// Focuses the element with this id and presses Enter on it.
const enterOn = async (id, options) => {
  await evaluate(`document.getElementById(${JSON.stringify(id)}).focus()`);
  await enter(options);
};
// The page handles Enter on an element itself, with no click: `body` runs in the handler of `type`.
const onEnter = (id, type, body) => evaluate(`document.getElementById(${JSON.stringify(id)}).addEventListener("keydown", (e) => e.key === "Enter" && e.preventDefault());
  document.getElementById(${JSON.stringify(id)}).addEventListener(${JSON.stringify(type)}, (e) => { if (e.key !== "Enter") return; e.preventDefault(); const a = e.currentTarget; ${body} })`);
// A real click on a _blank link that the extension takes. Once it is in the log, anything
// the case itself made the extension take is in the log before it.
let sentinels = 0;
async function settle() {
  const url = `https://sentinel.example/${++sentinels}`;
  await evaluate(`document.getElementById("sentinel").href = ${JSON.stringify(url)}`);
  await click(...at.sentinel);
  await until(() => taken.includes(url), 5000, `the sentinel ${url}`);
  return taken.splice(0, taken.indexOf(url) + 1).slice(0, -1);
}
const waitTaken = (url) => until(() => taken.includes(url), 5000, `${url} taken`).catch(() => {});
// `url` can be a prefix (blob: URLs end in a random id).
const waitTab = (url) => until(() => [...newTabs.values()].some((u) => u.startsWith(url)), 5000, `a browser tab for ${url}`).then(() => true, () => false);

// The text of the browser tab whose URL starts with `url`.
async function tabText(url) {
  const targetId = [...newTabs].find(([, u]) => u.startsWith(url))?.[0];
  if (!targetId) throw new Error(`no browser tab for ${url}`);
  const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
  const r = await send("Runtime.evaluate", { expression: "document.body?.innerText ?? ''", returnByValue: true }, sessionId);
  return r.result.value;
}

const results = [];
async function test(name, run, expect, { frame, browserOpens, base } = {}) {
  if (process.env.ONLY && !name.includes(process.env.ONLY)) return;
  taken.length = 0;
  newTabs.clear();
  let got;
  let opened;
  try {
    await load(name, frame, base);
    await run();
    if (expect[0]) await waitTaken(expect[0]);
    got = await settle();
    if (browserOpens) opened = await waitTab(browserOpens);
  } catch (err) {
    got = [`error: ${err.message}`];
  }
  const ok = JSON.stringify(got) === JSON.stringify(expect) && (!browserOpens || opened);
  results.push(ok);
  console.log(ok ? "ok  " : "FAIL", name, ok ? "" : `(taken ${JSON.stringify(got)}, expected ${JSON.stringify(expect)}${browserOpens ? `, browser tab: ${opened}` : ""})`);
  for (const targetId of newTabs.keys()) await send("Target.closeTarget", { targetId }).catch(() => {});
}
const js = (s) => () => evaluate(s);
const onButton = (body) => evaluate(`document.getElementById("btn").addEventListener("click", (e) => { ${body} })`);
const frameSrc = (o) => `${o}/f`;

// The review's three cases: page script, no click. None may reach BrowBro.
await test("no click: a hand-made browbro:open event",
  js(`document.dispatchEvent(new CustomEvent("browbro:open", { cancelable: true, detail: JSON.stringify(["https://attack.example/event", "", ""]) }))`), []);
await test("no click: window.open(url)", js(`void open("https://attack.example/open")`), []);
await test("no click: a.click() on a _blank link",
  js(`const a = document.createElement("a"); a.href = "https://attack.example/aclick"; a.target = "_blank"; document.body.append(a); a.click()`), []);
await test("no click: typing in a field, then window.open(url)", async () => {
  await evaluate(`document.getElementById("text").focus()`);
  await key("a", "KeyA", 65, "a");
  if (!(await evaluate("navigator.userActivation.isActive"))) throw new Error("typing gave no activation");
  await evaluate(`void open("https://attack.example/typing")`);
}, []);
await test("no click: the page sets the gesture in its own world", js(`window.browbroGesture = { at: Date.now(), used: false }; void open("https://attack.example/forged")`), []);

// Real clicks.
await test("real click on a _blank link", () => click(...at.blank), ["https://ok.example/blank"]);
await test("Enter on a focused _blank link", async () => {
  await evaluate(`document.getElementById("blank").focus()`);
  await key("Enter", "Enter", 13, "\r");
}, ["https://ok.example/blank"]);
// A page that handles Enter on a link itself (no click event), as Gmail may do.
await test("Enter: the page's keydown handler calls window.open(url)", async () => {
  await onEnter("blank", "keydown", `open(a.href, "_blank")`);
  await enterOn("blank");
}, ["https://ok.example/blank"]);
await test("Enter: the page's keydown handler fills a held blank tab", async () => {
  await onEnter("blank", "keydown", `const w = open("", "_blank"); w.location.href = "https://ok.example/key-held"`);
  await enterOn("blank");
}, ["https://ok.example/key-held"]);
await test("Enter: the page's keydown handler calls a.click()", async () => {
  await onEnter("blank", "keydown", `a.click()`);
  await enterOn("blank");
}, ["https://ok.example/blank"]);
await test("Enter: the page's keyup handler calls window.open(url)", async () => {
  await onEnter("blank", "keyup", `open(a.href, "_blank")`);
  await enterOn("blank");
}, ["https://ok.example/blank"]);
await test("Enter: the page's keypress handler calls window.open(url)", async () => {
  await evaluate(`document.getElementById("blank").addEventListener("keypress", (e) => { if (e.key === "Enter") { e.preventDefault(); open(e.currentTarget.href, "_blank"); } })`);
  await enterOn("blank");
}, ["https://ok.example/blank"]);
// A script click on a link that is not in the document: no listener sees its click event.
const detached = (url) => `const d = document.createElement("a"); d.href = ${JSON.stringify(url)}; d.target = "_blank"; d.rel = "noreferrer"; d.click();`;
await test("detached link: the click handler calls click() on it", async () => {
  await onButton(detached("https://ok.example/detached"));
  await click(...at.btn);
}, ["https://ok.example/detached"]);
await test("detached link: the page's Enter keydown handler calls click() on it", async () => {
  await onEnter("blank", "keydown", detached("https://ok.example/detached-key"));
  await enterOn("blank");
}, ["https://ok.example/detached-key"]);
await test("detached link: one click gives one link", async () => {
  await onButton(`open("https://ok.example/first", "_blank"); ${detached("https://attack.example/detached-second")}`);
  await click(...at.btn);
}, ["https://ok.example/first"], { browserOpens: "https://attack.example/detached-second" });
await test("no click: click() on a detached link", js(detached("https://attack.example/detached")), []);
// The exact sequences from an event log of the real Gmail: it cancels the trusted event, then, in the
// same press (3-5 ms later), dispatches its own untrusted click (detail 0) on the link.
const gmailClick = `const a = e.currentTarget; e.preventDefault();
    setTimeout(() => a.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, view: window, detail: 0 })), 4);`;
await test("Gmail log: Enter keydown cancelled, then the page's own click on the link", async () => {
  await evaluate(`document.getElementById("blank").addEventListener("keydown", (e) => { if (e.key !== "Enter") return; window.gotEnter = true; ${gmailClick} })`);
  await enterOn("blank");
  if (!(await evaluate("window.gotEnter === true"))) throw new Error("the Enter key did not reach the link");
}, ["https://ok.example/blank"]);
await test("Gmail log: mouse click cancelled, then the page's own click on the link", async () => {
  await evaluate(`document.getElementById("blank").addEventListener("click", (e) => { if (e.isTrusted) { ${gmailClick} } })`);
  await click(...at.blank);
}, ["https://ok.example/blank"]);
// A taken window.open(url) gives the page an open window that goes nowhere; noopener and noreferrer give null.
await test("window.open(url) taken: a page that checks for null does not navigate the app", async () => {
  await evaluate("window.here = true");
  await onButton(`const w = open("https://ok.example/handle", "_blank"); if (!w) location.href = "/p?case=navigated"`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 300))");
  if (!(await evaluate("window.here === true"))) throw new Error("the app page navigated");
}, ["https://ok.example/handle"]);
await test("window.open(url) taken: open(url).focus() does not throw", async () => {
  await onButton(`try { open("https://ok.example/focus").focus(); window.result = "ok"; } catch (err) { window.result = String(err); }`);
  await click(...at.btn);
  const result = await evaluate("window.result");
  if (result !== "ok") throw new Error(result);
}, ["https://ok.example/focus"]);
await test("window.open(url) taken: the window goes nowhere, one link for the click", async () => {
  await onButton(`const w = open("https://ok.example/first-handle"); w.location.href = "https://attack.example/second"; w.location = "https://attack.example/third"; w.close();`);
  await click(...at.btn);
}, ["https://ok.example/first-handle"]);
await test("window.open(url, _blank, noopener) taken: null, as without the extension", async () => {
  await onButton(`window.result = open("https://ok.example/noopener", "_blank", "noopener")`);
  await click(...at.btn);
  if ((await evaluate("window.result")) !== null) throw new Error("not null");
}, ["https://ok.example/noopener"]);
// crypto.randomUUID exists only in a secure context.
await test("held blank tab on a page that is not a secure context", async () => {
  if (await evaluate("isSecureContext")) throw new Error("the page is a secure context");
  await onButton(`const w = open("", "_blank"); setTimeout(() => { w.location.href = "https://ok.example/insecure"; }, 100)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 300))");
}, ["https://ok.example/insecure"], { base: insecureOrigin });
// A detached link's own click handlers run once, and can cancel it or change it.
await test("detached link: its handler cancels the click, nothing opens", async () => {
  await onButton(`const d = document.createElement("a"); d.href = "https://attack.example/cancelled"; d.target = "_blank";
    d.addEventListener("click", (e) => e.preventDefault()); d.click();`);
  await click(...at.btn);
}, []);
await test("detached link: a handler on its detached parent cancels the click, nothing opens", async () => {
  await onButton(`const p = document.createElement("div"), d = document.createElement("a"); d.href = "https://attack.example/parent-cancelled"; d.target = "_blank";
    p.append(d); p.addEventListener("click", (e) => e.preventDefault()); d.click();`);
  await click(...at.btn);
}, []);
await test("detached link: its handler runs once and changes the href, the final href is taken", async () => {
  await onButton(`window.runs = 0; const d = document.createElement("a"); d.href = "https://attack.example/before"; d.target = "_blank";
    d.addEventListener("click", () => { window.runs++; d.href = "https://ok.example/final"; }); d.click();`);
  await click(...at.btn);
  const runs = await evaluate("window.runs");
  if (runs !== 1) throw new Error(`the handler ran ${runs} times`);
}, ["https://ok.example/final"]);
// Enter counts once per press, only on a link, only as a real key.
await test("Enter: the page opens a link and the browser clicks it too, one link", async () => {
  await evaluate(`document.getElementById("blank").addEventListener("keydown", (e) => e.key === "Enter" && open("https://ok.example/key-first", "_blank"))`);
  await enterOn("blank");
}, ["https://ok.example/key-first"], { browserOpens: "https://ok.example/blank" });
await test("Enter: held down (key repeat), one link for the press", async () => {
  await evaluate(`let n = 0; document.getElementById("blank").addEventListener("keydown", (e) => { if (e.key !== "Enter") return; e.preventDefault(); open("https://ok.example/repeat-" + ++n, "_blank"); })`);
  await enterOn("blank", { repeats: 3 });
}, ["https://ok.example/repeat-1"]);
await test("Enter on a link, then Space on a button: the button's click counts", async () => {
  await onButton(`open("https://ok.example/space-button", "_blank")`);
  await enterOn("blank");
  await waitTaken("https://ok.example/blank");
  await evaluate("new Promise((r) => setTimeout(r, 100))");
  await evaluate(`document.getElementById("btn").focus()`);
  await key(" ", "Space", 32, " ");
}, ["https://ok.example/blank", "https://ok.example/space-button"]);
await test("Enter: Cmd-Enter on a link counts", async () => {
  await onEnter("blank", "keydown", `open(a.href, "_blank")`);
  await enterOn("blank", { modifiers: 4 });
}, ["https://ok.example/blank"]);
await test("Enter: Alt-Enter on a link does not count", async () => {
  await onEnter("blank", "keydown", `open("https://attack.example/alt-enter", "_blank")`);
  await enterOn("blank", { modifiers: 1 });
}, []);
// Each editor: the page's keydown handler on the document opens a link on Enter.
const enterIn = (html, focus) => async () => {
  await evaluate(`document.body.insertAdjacentHTML("beforeend", ${JSON.stringify(html)});
    document.addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); open("https://attack.example/editor", "_blank"); } });
    const el = document.querySelector(${JSON.stringify(focus)}); el.focus();
    const r = document.createRange(); r.selectNodeContents(el); r.collapse(false); getSelection().removeAllRanges(); getSelection().addRange(r);`);
  await enter();
};
await test("Enter in a text field: nothing", enterIn(`<input id=ed>`, "#ed"), []);
await test("Enter in a textarea: nothing", enterIn(`<textarea id=ed></textarea>`, "#ed"), []);
await test("Enter in a contenteditable that contains a link: nothing", enterIn(`<div id=ed contenteditable>x <a id=in href="https://ok.example/in">in</a></div>`, "#ed"), []);
await test("Enter on a link inside a contenteditable: nothing", enterIn(`<div contenteditable><a id=in href="https://ok.example/in" tabindex=0>in</a></div>`, "#in"), []);
await test("Enter in a text field inside a link: nothing", enterIn(`<a href="https://ok.example/wrap"><input id=ed></a>`, "#ed"), []);
await test("Enter on a button: nothing", async () => {
  await onEnter("btn", "keydown", `open("https://attack.example/button", "_blank")`);
  await enterOn("btn");
}, []);
await test("Enter on a focusable element that is not a link: nothing", enterIn(`<div id=ed tabindex=0>div</div>`, "#ed"), []);
await test("Enter on an anchor with no href: nothing", async () => {
  await evaluate(`document.getElementById("sentinel").tabIndex = 0`);
  await onEnter("sentinel", "keydown", `open("https://attack.example/no-href", "_blank")`);
  await enterOn("sentinel");
  await evaluate(`document.getElementById("sentinel").replaceWith(document.getElementById("sentinel").cloneNode())`); // Drops the handler.
}, []);
await test("Space on a link: nothing", async () => {
  await evaluate(`document.getElementById("blank").addEventListener("keydown", (e) => { e.preventDefault(); open("https://attack.example/space", "_blank"); })`);
  await evaluate(`document.getElementById("blank").focus()`);
  await key(" ", "Space", 32, " ");
}, []);
await test("Enter during IME composition (key code 229) on a link: nothing", async () => {
  await onEnter("blank", "keydown", `open("https://attack.example/ime", "_blank")`);
  await evaluate(`document.getElementById("blank").focus()`);
  await key("Enter", "Enter", 229, "\r");
}, []);
await test("no click: a forged Enter keydown on a link, after typing", async () => {
  await evaluate(`document.getElementById("text").focus()`);
  await key("a", "KeyA", 65, "a");
  await evaluate(`const a = document.getElementById("blank"); a.focus();
    a.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", code: "Enter", keyCode: 13, bubbles: true, cancelable: true }));
    void open("https://attack.example/forged-enter", "_blank")`);
}, []);
await test("middle click on a link", () => click(...at.plain, { button: "middle" }), [`${origin}/same`]);
await test("Cmd-click on a link", () => click(...at.plain, { modifiers: 4 }), [`${origin}/same`]);
await test("two links from one click: BrowBro takes the first, the browser opens the second", async () => {
  await onButton(`open("https://ok.example/first"); open("https://ok.example/second")`);
  await click(...at.btn);
}, ["https://ok.example/first"], { browserOpens: "https://ok.example/second" });
await test("one click, then a second window.open later: not taken", async () => {
  await onButton(`open("https://ok.example/first"); setTimeout(() => open("https://attack.example/later"), 50)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 200))");
}, ["https://ok.example/first"]);
// Anchors with no URL do not navigate: nothing to catch.
await test("real click on a _blank anchor with no href: not taken", async () => {
  await evaluate(`document.getElementById("blank").removeAttribute("href")`);
  await click(...at.blank);
}, []);
await test("real click on an SVG _blank link with an empty href: not taken", async () => {
  await evaluate(`document.body.insertAdjacentHTML("beforeend", '<svg style="position:absolute;left:10px;top:50px;width:300px;height:30px"><a target="_blank" href=""><rect width="300" height="30"/></a></svg>')`);
  await click(...at.plain);
}, []);
const emptyHref = "real click on a _blank anchor with an empty href: the current page";
await test(emptyHref, async () => {
  await evaluate(`document.getElementById("blank").setAttribute("href", "")`);
  await click(...at.blank);
}, [new URL(`${origin}/p?case=${emptyHref}`).href]);

// Held blank tabs: the hold uses the click; the held tab's first navigation goes to BrowBro, however late.
await test("held blank tab: the page sends it to a URL 6 s after the click", async () => {
  await onButton(`const w = open("", "_blank"); setTimeout(() => { w.location.href = "https://ok.example/late"; }, 6000)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 6300))");
}, ["https://ok.example/late"]);
await test("held blank tab: a second navigation of the same tab is not taken", async () => {
  await onButton(`const w = open("", "_blank"); w.location.href = "https://ok.example/first-nav"; w.location.href = "https://attack.example/second-nav"`);
  await click(...at.btn);
}, ["https://ok.example/first-nav"]);
await test("held blank tab: one click gives one link, the hold uses it up", async () => {
  await onButton(`open("", "_blank"); open("https://attack.example/other")`);
  await click(...at.btn);
}, [], { browserOpens: "https://attack.example/other" });
await test("held blank tab: a plain written page first, then the URL", async () => {
  await onButton(`const w = open("", "_blank"); w.document.write("<p>Loading...</p>"); w.document.close();
    setTimeout(() => { w.location.href = "https://ok.example/after-loading"; }, 100)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 300))");
}, ["https://ok.example/after-loading"]);
// The browser allows the real tab only during the click's activation (about 5 s): a held tab must open
// before that ends, or content that BrowBro does not take (a blob URL, a written page) is lost.
await test("held blank tab: a blob URL 6 s after the click opens in the browser", async () => {
  await onButton(`const w = open("", "_blank"); setTimeout(() => { w.location.href = URL.createObjectURL(new Blob(["<p>report</p>"], { type: "text/html" })); }, 6000)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 6300))");
}, [], { browserOpens: `blob:${origin}/` });
await test("held blank tab: a written page 6 s after the click opens in the browser", async () => {
  await onButton(`const w = open("", "_blank"); setTimeout(() => { w.document.write("<p>late report</p>"); w.document.close(); }, 6000)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 6300))");
  const text = await tabText("about:blank");
  if (!text.includes("late report")) throw new Error(`the tab has ${JSON.stringify(text)}`);
}, [], { browserOpens: "about:blank" });
await test("held blank tab: a meta refresh written 6 s after the click still goes to BrowBro", async () => {
  await onButton(`const w = open("", "_blank"); setTimeout(() => { w.document.write('<meta http-equiv="refresh" content="0; url=https://ok.example/late-refresh">'); w.document.close(); }, 6000)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 6300))");
}, ["https://ok.example/late-refresh"]);
await test("held blank tab: the page writes, then reads its own element before close()", async () => {
  await onButton(`const w = open("", "_blank"); w.document.write("<p id=mine>report</p>");
    window.found = !!w.document.getElementById("mine"); w.document.close();`);
  await click(...at.btn);
  if (!(await evaluate("window.found"))) throw new Error("the written element is not there");
}, [], { browserOpens: "about:blank" });
await test("held blank tab: closed by the page, a later URL is not taken", async () => {
  await onButton(`const w = open("", "_blank"); w.document.write("<p>Loading...</p>"); w.document.close();
    setTimeout(() => { w.close(); w.location.href = "https://attack.example/after-close"; }, 100)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 300))");
}, []);
await test("held blank tab: the user closes the real tab, a later URL is not taken", async () => {
  await onButton(`const w = open("", "_blank"); w.document.write("<p>Loading...</p>"); w.document.close();
    setTimeout(() => { w.location.href = "https://attack.example/after-user-close"; }, 1500)`);
  await click(...at.btn);
  if (!(await waitTab("about:blank"))) throw new Error("no real tab");
  for (const [targetId, u] of newTabs) if (u === "about:blank") await send("Target.closeTarget", { targetId });
  await evaluate("new Promise((r) => setTimeout(r, 1700))");
}, []);
// The page can read a held tab's pass (it sees every event on the document). It still gets one link per click.
const stealPass = (after) => `document.addEventListener("browbro:hold", (e) => { const { pass } = JSON.parse(e.detail);
    setTimeout(() => { ${after}
      for (const u of ["https://attack.example/stolen-1", "https://attack.example/stolen-2"])
        document.dispatchEvent(new CustomEvent("browbro:open", { cancelable: true, detail: JSON.stringify([u, "", "", null, pass]) })); }, 100); });`;
await test("held blank tab: the page uses the pass itself, still one link for the click", async () => {
  await onButton(`${stealPass("")} const w = open("", "_blank"); setTimeout(() => { w.location.href = "https://attack.example/tab"; }, 300)`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 500))");
}, ["https://attack.example/stolen-1"]);
await test("held blank tab: closed, then its pass in a forged event gives nothing", async () => {
  await onButton(`let w; ${stealPass("w.close();")} w = open("", "_blank")`);
  await click(...at.btn);
  await evaluate("new Promise((r) => setTimeout(r, 300))");
}, []);
await test("no click: a page event that claims a held tab", js(`document.dispatchEvent(new CustomEvent("browbro:open", { cancelable: true, detail: JSON.stringify(["https://attack.example/held", "", "", null, "made-up-pass"]) }))`), []);
await test("no click: a blank tab, then a navigation", js(`const w = open("", "_blank"); if (w) w.location.href = "https://attack.example/blank-no-click"`), []);

// What the fix cannot stop: during a real click the page chooses the one link.
await test("limit: the page sends its own browbro:open during a real click", async () => {
  await onButton(`document.dispatchEvent(new CustomEvent("browbro:open", { cancelable: true, detail: JSON.stringify(["https://page.example/choice", "", ""]) }))`);
  await click(...at.btn);
}, ["https://page.example/choice"]);

// Frames.
await test("cross-origin frame: window.open with no click", async () => {
  await send("Runtime.evaluate", { expression: "1" }, page); // The frame runs its own script below.
  await evaluate(`document.getElementById("frame").contentWindow.postMessage("x", "*")`);
}, [], { frame: `${frameSrc(otherOrigin)}?auto` });
await test("cross-origin frame: a real click on its link", () => click(...at.frame), ["https://ok.example/frame"], { frame: frameSrc(otherOrigin) });
await test("cross-origin frame clicked, then the top page calls window.open", async () => {
  await click(at.frame[0], at.frame[1] + 45); // In the frame, below its link.
  if (!(await evaluate("navigator.userActivation.isActive"))) throw new Error("the frame click gave the top page no activation");
  await evaluate(`void open("https://attack.example/top-after-frame-click")`);
}, [], { frame: frameSrc(otherOrigin) });
await test("same-origin frame: the parent's handler opens the link (message frame)", async () => {
  await evaluate(`document.getElementById("frame").contentDocument.addEventListener("click", (e) => { e.preventDefault(); open("https://www.google.com/url?q=https://ok.example/msg"); })`);
  await click(...at.frame);
}, ["https://www.google.com/url?q=https://ok.example/msg"], { frame: frameSrc(origin) });

// How Gmail opens links, rebuilt on a local page (see the PR for what real Gmail does).
const gmailURL = "https://www.google.com/url?q=https://ok.example/article&source=gmail&ust=1&usg=x";
await test("Gmail-style: a _blank anchor to google.com/url", async () => {
  await evaluate(`const a = document.getElementById("blank"); a.href = ${JSON.stringify(gmailURL)}; a.rel = "noreferrer"`);
  await click(...at.blank);
}, [gmailURL]);
await test("Gmail-style: mousedown swaps the href for its data-saferedirecturl", async () => {
  await evaluate(`const a = document.getElementById("blank"); a.dataset.saferedirecturl = ${JSON.stringify(gmailURL)};
    a.addEventListener("mousedown", () => { a.href = a.dataset.saferedirecturl; })`);
  await click(...at.blank);
}, [gmailURL]);
await test("Gmail-style: the click handler opens a blank tab and writes a meta refresh (goog.window.open, noreferrer)", async () => {
  await evaluate(`document.getElementById("blank").addEventListener("click", (e) => {
    e.preventDefault();
    const w = open("", "_blank", "");
    const u = ${JSON.stringify(gmailURL)}.replace(/&/g, "&amp;");
    w.document.write('<meta name="referrer" content="no-referrer"><meta http-equiv="refresh" content="0; url=' + u + '">');
    w.document.close();
  })`);
  await click(...at.blank);
}, [gmailURL]);
await test("Gmail-style: the click handler calls window.open(url, _blank)", async () => {
  await evaluate(`document.getElementById("blank").addEventListener("click", (e) => { e.preventDefault(); open(${JSON.stringify(gmailURL)}, "_blank"); })`);
  await click(...at.blank);
}, [gmailURL]);
await test("Gmail-style: a _blank link in a srcdoc message frame", async () => {
  await evaluate(`new Promise((ok) => { const f = document.getElementById("frame"); f.onload = ok;
    f.srcdoc = '<style>body{margin:0}</style><a style="display:block;width:300px;height:30px" target=_blank href="${gmailURL}">msg</a>'; })`);
  await click(...at.frame);
}, [gmailURL]);

// Meta refresh in a written blank tab: only a real <meta http-equiv="refresh">, with the browser's own decoding.
const writeOnClick = (html) => onButton(`const w = open("", "_blank", ""); w.document.write(${JSON.stringify(html)}); w.document.close();`);
await test("written blank tab: a data-http-equiv look-alike is not a refresh", async () => {
  await writeOnClick(`<meta data-http-equiv="refresh" content="0; url=https://attack.example/data">`);
  await click(...at.btn);
}, []);
await test("written blank tab: a commented-out refresh is not a refresh", async () => {
  await writeOnClick(`<!-- <meta http-equiv="refresh" content="0; url=https://attack.example/comment"> -->`);
  await click(...at.btn);
}, []);
await test("written blank tab: every character reference is decoded", async () => {
  await writeOnClick(`<META HTTP-EQUIV=Refresh CONTENT="0; url=https://ok.example/a&copy;?b=1&amp;c=2&#39;">`);
  await click(...at.btn);
}, ["https://ok.example/a%C2%A9?b=1&c=2%27"]);

browser.kill();
await exited;
const failed = results.filter((r) => !r).length;
console.log(failed ? `e2e: ${failed} of ${results.length} failed` : `e2e: all ${results.length} checks passed`);
process.exit(failed ? 1 : 0);
