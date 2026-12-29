// Self-check for LaunchTarget.menuName(among:). Run: scripts/check-menu-names.sh
import Foundation

var failures = 0
func check(_ name: String, _ got: String, _ expect: String) {
    print(got == expect ? "ok  " : "FAIL", name, got == expect ? "" : "(got \(got), expected \(expect))")
    if got != expect { failures += 1 }
}

func target(_ id: String, _ name: String, _ bundleID: String, _ kind: LaunchTarget.Kind) -> LaunchTarget {
    LaunchTarget(id: id, name: name, subtitle: nil, appURL: URL(fileURLWithPath: "/Applications/Browser.app"),
                 bundleID: bundleID, kind: kind, colorARGB: nil)
}

let chromeID = ChromiumBrowser.chrome.bundleID, braveID = ChromiumBrowser.brave.bundleID
let chrome = target("app:com.google.Chrome", "Google Chrome", chromeID, .browser)
let chromeWork = target("chrome:Default", "Work", chromeID, .chromeProfile(directory: "Default"))
let chromeHome = target("chrome:Profile 1", "Home", chromeID, .chromeProfile(directory: "Profile 1"))
let braveWork = target("brave:Default", "Work", braveID, .chromeProfile(directory: "Default"))
let ardiaWork = target("ardia:x", "Work", "com.ardia.browser", .ardiaProfile(id: "x"))

// The same profile name in three browsers: each names its browser, Chrome's stays bare.
let mixed = [chrome, chromeWork, chromeHome, braveWork, ardiaWork]
check("browser", chrome.menuName(among: mixed), "Google Chrome")
check("Chrome profile", chromeWork.menuName(among: mixed), "Work")
check("other Chrome profile", chromeHome.menuName(among: mixed), "Home")
check("Brave profile", braveWork.menuName(among: mixed), "Work (Brave)")
check("Ardia profile", ardiaWork.menuName(among: mixed), "Work (Ardia)")

// Two profiles of one browser with one name: the profile folder tells them apart.
let chromeWork2 = target("chrome:Profile 2", "Work", chromeID, .chromeProfile(directory: "Profile 2"))
let braveWork2 = target("brave:Profile 1", "Work", braveID, .chromeProfile(directory: "Profile 1"))
let twins = mixed + [chromeWork2, braveWork2]
check("Chrome twin 1", chromeWork.menuName(among: twins), "Work (Default)")
check("Chrome twin 2", chromeWork2.menuName(among: twins), "Work (Profile 2)")
check("Brave twin", braveWork2.menuName(among: twins), "Work (Brave) (Profile 1)")
check("no twin", chromeHome.menuName(among: twins), "Home")
check("every name is unique", String(Set(twins.map { $0.menuName(among: twins) }).count), String(twins.count))

exit(failures == 0 ? 0 : 1)
