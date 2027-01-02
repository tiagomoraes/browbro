// Self-check for Sources/SpaceWindows.swift, Sources/BrowserScript.swift and the visible-Space setting. Run: scripts/check-space-windows.sh
import AppKit

func window(_ id: CGWindowID, pid: pid_t, layer: Int = 0, x: CGFloat = 0,
            size: CGSize = CGSize(width: 1200, height: 800)) -> [String: Any] {
    [kCGWindowNumber as String: NSNumber(value: id),
     kCGWindowOwnerPID as String: NSNumber(value: pid),
     kCGWindowLayer as String: NSNumber(value: layer),
     kCGWindowBounds as String: CGRect(origin: CGPoint(x: x, y: 0), size: size).dictionaryRepresentation]
}

var failures = 0
func check(_ name: String, _ all: [[String: Any]], onScreen: [[String: Any]],
           pids: Set<pid_t> = [10], display: CGRect? = nil, prefer: CGRect? = nil, profiles: Int = 1,
           expect: SpaceWindows.Plan) {
    let got = SpaceWindows.plan(all: all, onScreen: onScreen, pids: pids, display: display, prefer: prefer,
                                profiles: profiles)
    print(got == expect ? "ok  " : "FAIL", name, got == expect ? "" : "(got \(got))")
    if got != expect { failures += 1 }
}
func rect(_ w: [String: Any]) -> CGRect { SpaceWindows.bounds(w)! }

// Display A spans x 0..<1920, display B x 1920..<3840.
let displayA = CGRect(x: 0, y: 0, width: 1920, height: 1080)
let here = window(1, pid: 10), away = window(2, pid: 10)
let onB = window(7, pid: 10, x: 2000)

check("no browser window, any display", [window(9, pid: 99)], onScreen: [], expect: .asIs)
check("no browser window, this display", [window(9, pid: 99)], onScreen: [], display: displayA, expect: .newWindow)
check("front window visible", [here, away], onScreen: [here], expect: .asIs)
check("front window hidden, one visible", [away, here], onScreen: [here], expect: .raise(rect(here)))
check("only hidden windows", [away], onScreen: [], expect: .newWindow)
let strip = window(3, pid: 10, size: CGSize(width: 1920, height: 30))
check("helper strip in front is skipped", [strip, away], onScreen: [strip], expect: .newWindow)
let pip = window(4, pid: 10, layer: 3)
check("picture-in-picture in front is skipped", [pip, away], onScreen: [pip], expect: .newWindow)
check("other app's window in front is skipped", [window(5, pid: 99), here], onScreen: [here], expect: .asIs)
let second = window(6, pid: 11)
check("second instance's front window counts", [second, here], onScreen: [here],
      pids: [10, 11], expect: .raise(rect(here)))
check("visible on display B, any display", [onB, away], onScreen: [onB], expect: .asIs)
check("visible on display B only, this display", [onB, away], onScreen: [onB], display: displayA, expect: .newWindow)
check("visible on both, front on B, this display", [onB, here], onScreen: [onB, here], display: displayA,
      expect: .raise(rect(here)))
check("front visible on this display", [here, onB], onScreen: [here, onB], display: displayA, expect: .asIs)

// Any display, but prefer a window on the active display (A).
check("prefer A: front on B, one on A", [onB, here], onScreen: [onB, here], prefer: displayA,
      expect: .raiseOrAsIs(rect(here)))
check("prefer A: front on B, none on A", [onB, away], onScreen: [onB], prefer: displayA, expect: .asIs)
// The browser may open links in another window (another profile, a web app): name the one on A.
check("prefer A: front on A", [here, onB], onScreen: [here, onB], prefer: displayA,
      expect: .raiseOrAsIs(rect(here)))
check("prefer A: front on A, twin bounds on a hidden Space", [here, away], onScreen: [here], prefer: displayA,
      expect: .asIs)
check("prefer A, this display: front on A", [here, onB], onScreen: [here, onB], display: displayA,
      prefer: displayA, expect: .raiseOrAsIs(rect(here)))
let hereBack = window(8, pid: 10, x: 100)
check("prefer A: two on A, frontmost wins", [onB, here, hereBack], onScreen: [onB, here, hereBack],
      prefer: displayA, expect: .raiseOrAsIs(rect(here)))
check("prefer A: front hidden, B before A", [away, onB, here], onScreen: [onB, here], prefer: displayA,
      expect: .raise(rect(here)))
check("prefer A: Chrome App shim (own PID) on A is skipped", [onB, window(9, pid: 30)],
      onScreen: [onB, window(9, pid: 30)], prefer: displayA, expect: .asIs)
check("prefer A, this display: as before", [onB, here], onScreen: [onB, here], display: displayA,
      prefer: displayA, expect: .raise(rect(here)))

// Two profiles, one process: a window's profile is unknown, so open as usual (the review's two cases).
// The link goes to profile A. B's windows belong to the same pid.
let profileB = window(11, pid: 10, x: 100), profileAHidden = window(12, pid: 10, x: 200)
check("one profile: A hidden, B in front (as before)", [profileB, profileAHidden], onScreen: [profileB],
      prefer: displayA, expect: .raiseOrAsIs(rect(profileB)))
check("two profiles: A hidden, B in front", [profileB, profileAHidden], onScreen: [profileB],
      prefer: displayA, profiles: 2, expect: .asIs)
let profileAVisible = window(13, pid: 10, x: 300), profileBHidden = window(14, pid: 10, x: 400)
check("one profile: A visible, B last used on a hidden Space (as before)", [profileBHidden, profileAVisible],
      onScreen: [profileAVisible], prefer: displayA, expect: .raise(rect(profileAVisible)))
check("two profiles: A visible, B last used on a hidden Space", [profileBHidden, profileAVisible],
      onScreen: [profileAVisible], prefer: displayA, profiles: 2, expect: .asIs)
check("two profiles, this display", [profileBHidden], onScreen: [], display: displayA, profiles: 2, expect: .asIs)
check("profiles unreadable", [profileBHidden, profileAVisible], onScreen: [profileAVisible], prefer: displayA,
      profiles: 0, expect: .asIs)

// The bounds the script matches.
func expectMatch(_ name: String, _ plan: SpaceWindows.Plan, _ want: CGRect?) {
    print(plan.match == want ? "ok  " : "FAIL", name)
    if plan.match != want { failures += 1 }
}
expectMatch("match of raise", .raise(rect(here)), rect(here))
expectMatch("match of raiseOrAsIs", .raiseOrAsIs(rect(onB)), rect(onB))
expectMatch("no match for asIs", .asIs, nil)
expectMatch("no match for newWindow", .newWindow, nil)

func expectTrue(_ name: String, _ ok: Bool) {
    print(ok ? "ok  " : "FAIL", name)
    if !ok { failures += 1 }
}

// The window the script uses.
func expectPick(_ name: String, _ windows: [BrowserScript.Window], _ match: CGRect?, _ want: String?) {
    let got = BrowserScript.pick(windows, match: match)
    print(got == want ? "ok  " : "FAIL", name, got == want ? "" : "(got \(got ?? "nil"))")
    if got != want { failures += 1 }
}
let a = CGRect(x: 0, y: 0, width: 1200, height: 800), b = CGRect(x: 100, y: 0, width: 1200, height: 800)
let normalA = BrowserScript.Window(id: "1", bounds: a, normal: true)
let incognitoB = BrowserScript.Window(id: "2", bounds: b, normal: false)
expectPick("the normal window with the bounds", [incognitoB, normalA], a, "1")
expectPick("an incognito window is never used", [incognitoB, normalA], b, nil)
expectPick("incognito twin of a normal window: none", [normalA, BrowserScript.Window(id: "3", bounds: a, normal: false)], a, nil)
expectPick("normal twin on another Space: none", [normalA, BrowserScript.Window(id: "4", bounds: a, normal: true)], a, nil)
expectPick("no bounds to match: none", [normalA], nil, nil)

// Bounds in Apple Events.
func expectRect(_ name: String, _ got: CGRect?, _ want: CGRect?) {
    print(got == want ? "ok  " : "FAIL", name, got == want ? "" : "(got \(got.map { "\($0)" } ?? "nil"))")
    if got != want { failures += 1 }
}
// Chrome 159 replies with a QuickDraw rectangle: top, left, bottom, right.
var qd: [Int16] = [60, 50, 560, 750]
let qdrt = NSAppleEventDescriptor(descriptorType: typeQDRectangle, bytes: &qd, length: 8)!
expectRect("rectangle reply", BrowserScript.rect(qdrt), CGRect(x: 50, y: 60, width: 700, height: 500))
expectRect("list round trip", BrowserScript.rect(BrowserScript.list(displayA)), displayA)
expectRect("not bounds", BrowserScript.rect(NSAppleEventDescriptor(string: "x")), nil)

// The events that `open` sends to a fake browser with two normal windows: ID 7 with bounds `b`, then
// ID 8 with bounds `a`. `fail` is the step that throws: a timeout with `timeout`, else another error.
// With `noReference`, "make" replies with no object. `own` is what window 8 says for itself, read by its ID.
// A throw makes the caller open the link again, so `open` may throw only before the link is delivered.
func code(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
func name(_ c: FourCharCode) -> String {
    String(bytes: (0..<4).map { UInt8(truncatingIfNeeded: c >> (24 - 8 * $0)) }, encoding: .macOSRoman)!
        .trimmingCharacters(in: .whitespaces)
}
// The ID of the window that `object` is in, if that window is named by its ID.
func windowID(_ object: NSAppleEventDescriptor?) -> String? {
    guard let object, object.descriptorType == typeObjectSpecifier else { return nil }
    if object.forKeyword(code("form"))?.enumCodeValue == code("ID  "), let key = object.forKeyword(code("seld")) {
        return key.descriptorType == typeUnicodeText ? key.stringValue : "\(key.int32Value)"
    }
    return windowID(object.forKeyword(code("from")))
}
func step(_ event: NSAppleEventDescriptor) -> String {
    let direct = event.paramDescriptor(forKeyword: code("----"))
    switch name(event.eventID) {
    case "crel":
        let kind = "make " + name(event.paramDescriptor(forKeyword: code("kocl"))!.typeCodeValue)
        return kind + (windowID(event.paramDescriptor(forKeyword: code("insh"))?.forKeyword(code("kobj"))).map { " in window " + $0 } ?? "")
    case "getd", "setd":
        return name(event.eventID) + " " + name(direct!.forKeyword(code("seld"))!.typeCodeValue)
            + (windowID(direct!.forKeyword(code("from"))).map { " of window " + $0 } ?? "")
    case let id: return id
    }
}
func reply(_ direct: NSAppleEventDescriptor?) -> NSAppleEventDescriptor {
    let reply = NSAppleEventDescriptor(eventClass: code("aevt"), eventID: code("ansr"), targetDescriptor: nil,
                                       returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    if let direct { reply.setParam(direct, forKeyword: code("----")) }
    return reply
}
func listOf(_ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
    let list = NSAppleEventDescriptor.list()
    for item in items { list.insert(item, at: 0) }
    return list
}
func expectSent(_ label: String, _ family: BrowserScript.Family, match: CGRect?, fail: String? = nil,
                timeout: Bool = false, noReference: Bool = false, own: (bounds: CGRect, mode: String) = (a, "normal"),
                throws want: Bool, _ steps: [String]) {
    var script = BrowserScript(processIdentifier: 1, family: family)
    var sent: [String] = []
    script.sendEvent = { event in
        let s = step(event)
        sent.append(s)
        if s == fail { throw NSError(domain: NSOSStatusErrorDomain, code: Int(timeout ? errAETimeout : procNotFound)) }
        // Each window answers for itself, by its ID.
        let byID: [String: (bounds: CGRect, mode: String)] = ["7": (b, "normal"), "8": own]
        switch s {
        case "getd pbnd of window 7", "getd pbnd of window 8": return reply(BrowserScript.list(byID[String(s.suffix(1))]!.bounds))
        case "getd mode of window 7", "getd mode of window 8": return reply(NSAppleEventDescriptor(string: byID[String(s.suffix(1))]!.mode))
        case "getd ID": return reply(listOf(["7", "8"].map { NSAppleEventDescriptor(string: $0) }))
        case "getd pbnd": return reply(listOf([b, a].map(BrowserScript.list)))
        case "getd mode": return reply(listOf(["normal", "normal"].map { NSAppleEventDescriptor(string: $0) }))
        case _ where s.hasPrefix("make") && !noReference: return reply(NSAppleEventDescriptor(string: "new element"))
        default: return reply(nil)
        }
    }
    var threw = false
    do { try script.open(URL(string: "https://example.com/")!, match: match, display: displayA) } catch { threw = true }
    let ok = threw == want && sent == steps
    print(ok ? "ok  " : "FAIL", label, ok ? "" : "(threw \(threw), sent \(sent))")
    if !ok { failures += 1 }
}
let chromeGet = ["getd ID", "getd pbnd", "getd mode"], safariGet = ["getd ID", "getd pbnd"]
let chromeOwn = ["getd pbnd of window 8", "getd mode of window 8"], safariOwn = ["getd pbnd of window 8"]
// The tab goes to window 8, the one confirmed by its ID.
let chromeTab = ["make CrTb in window 8", "setd pidx of window 8", "actv"]
let chromeNew = ["make cwin", "setd URL", "setd pbnd", "actv"]
expectSent("Chromium window: link, raise, activate", .chromium, match: a, throws: false,
           chromeGet + chromeOwn + chromeTab)
expectSent("Chromium window: raise fails after delivery, no throw", .chromium, match: a, fail: "setd pidx of window 8",
           throws: false, chromeGet + chromeOwn + chromeTab)
expectSent("Chromium window: activate fails after delivery, no throw", .chromium, match: a, fail: "actv",
           throws: false, chromeGet + chromeOwn + chromeTab)
expectSent("Chromium window: tab made with no reference, no throw", .chromium, match: a, noReference: true,
           throws: false, chromeGet + chromeOwn + chromeTab)
expectSent("Chromium window: new tab fails, throws", .chromium, match: a, fail: "make CrTb in window 8",
           throws: true, chromeGet + chromeOwn + ["make CrTb in window 8"])
expectSent("window list fails, throws", .chromium, match: a, fail: "getd ID", throws: true, ["getd ID"])
expectSent("Chromium new window: link, place, activate", .chromium, match: nil, throws: false, chromeGet + chromeNew)
expectSent("Chromium new window: place fails after delivery, no throw", .chromium, match: nil, fail: "setd pbnd",
           throws: false, chromeGet + chromeNew)
expectSent("Chromium new window: URL fails, empty window closed, throws", .chromium, match: nil, fail: "setd URL",
           throws: true, chromeGet + ["make cwin", "setd URL", "clos"])
expectSent("Chromium new window with no reference: no link, throws", .chromium, match: nil, noReference: true,
           throws: true, chromeGet + ["make cwin"])
expectSent("Safari window: select tab fails after delivery, no throw", .safari, match: a, fail: "setd cTab of window 8",
           throws: false, safariGet + safariOwn + ["make bTab in window 8", "setd cTab of window 8", "setd pidx of window 8", "actv"])
expectSent("Safari window: tab made with no reference, no throw", .safari, match: a, noReference: true,
           throws: false, safariGet + safariOwn + ["make bTab in window 8", "setd pidx of window 8", "actv"])
expectSent("Safari new document: place fails after delivery, no throw", .safari, match: nil, fail: "setd pbnd",
           throws: false, safariGet + ["make docu", "setd pbnd", "actv"])
expectSent("Safari new document with no reference, no throw", .safari, match: nil, noReference: true,
           throws: false, safariGet + ["make docu", "setd pbnd", "actv"])

// The fallback opens a new window only if it may pass a flag: the store build with no launch
// helper opens a link with no flags as usual, and does not ask for the helper.
expectTrue("store, no helper: a plain link opens as usual", !SpaceWindows.Plan.newWindow.opensNewWindow(linkHasFlags: false, flagsAllowed: false))
expectTrue("store, no helper: raise opens as usual", !SpaceWindows.Plan.raise(a).opensNewWindow(linkHasFlags: false, flagsAllowed: false))
expectTrue("store, no helper: a profile link keeps its new window", SpaceWindows.Plan.newWindow.opensNewWindow(linkHasFlags: true, flagsAllowed: false))
expectTrue("flags allowed: a plain link gets a new window", SpaceWindows.Plan.newWindow.opensNewWindow(linkHasFlags: false, flagsAllowed: true))
expectTrue("as is: no new window", !SpaceWindows.Plan.asIs.opensNewWindow(linkHasFlags: true, flagsAllowed: true))
expectTrue("raise or as is: no new window", !SpaceWindows.Plan.raiseOrAsIs(a).opensNewWindow(linkHasFlags: true, flagsAllowed: true))

// Off by default; a saved choice stays.
let defaults = UserDefaults.standard
defaults.removeObject(forKey: Preferences.openInCurrentSpaceKey)
expectTrue("visible Space is off by default", !Preferences.openInCurrentSpace)
defaults.set(true, forKey: Preferences.openInCurrentSpaceKey)
expectTrue("a saved on stays on", Preferences.openInCurrentSpace)
defaults.removeObject(forKey: Preferences.openInCurrentSpaceKey)

// The list comes from three events: a window that came to the front in between can get another
// window's bounds and mode. The picked window must confirm both by its own ID.
expectSent("list out of step: the picked window is incognito by its ID, new window", .chromium, match: a,
           own: (a, "incognito"), throws: false, chromeGet + chromeOwn + chromeNew)
expectSent("list out of step: the picked window has other bounds by its ID, new window", .chromium, match: a,
           own: (b, "normal"), throws: false, chromeGet + ["getd pbnd of window 8"] + chromeNew)
expectSent("Safari list out of step: other bounds by its ID, new document", .safari, match: a,
           own: (b, "normal"), throws: false, safariGet + safariOwn + ["make docu", "setd pbnd", "actv"])
expectSent("reading the picked window fails, throws", .chromium, match: a, fail: "getd pbnd of window 8",
           throws: true, chromeGet + ["getd pbnd of window 8"])

// A timed-out event still runs in the browser: the event with the link counts as delivered (no throw,
// no more steps). A timeout before the link, or any other error, throws: the caller opens the link.
expectSent("Chromium window: the link event times out, delivered, no throw", .chromium, match: a, fail: "make CrTb in window 8",
           timeout: true, throws: false, chromeGet + chromeOwn + ["make CrTb in window 8"])
expectSent("Chromium new window: the URL event times out, window kept, no throw", .chromium, match: nil,
           fail: "setd URL", timeout: true, throws: false, chromeGet + ["make cwin", "setd URL"])
expectSent("Chromium new window: the window event times out before the link, throws", .chromium, match: nil,
           fail: "make cwin", timeout: true, throws: true, chromeGet + ["make cwin"])
expectSent("Safari window: the link event times out, delivered, no throw", .safari, match: a, fail: "make bTab in window 8",
           timeout: true, throws: false, safariGet + safariOwn + ["make bTab in window 8"])
expectSent("Safari new document: the link event times out, delivered, no throw", .safari, match: nil,
           fail: "make docu", timeout: true, throws: false, safariGet + ["make docu"])
expectSent("window list times out, throws", .chromium, match: a, fail: "getd ID", timeout: true, throws: true,
           ["getd ID"])

// Real window list: print, do not assert (the windows on this Mac vary).
print("live active display frame =", SpaceWindows.activeDisplayFrame().map { "\($0)" } ?? "nil")
for id in ["com.google.Chrome", "com.brave.Browser", "com.apple.Safari", "org.mozilla.firefox"] {
    print("live", id, "plan =", SpaceWindows.plan(bundleID: id, display: nil,
                                                  prefer: SpaceWindows.activeDisplayFrame(), profiles: 1))
}
exit(failures == 0 ? 0 : 1)
