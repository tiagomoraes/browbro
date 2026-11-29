// Self-check for LaunchTarget.menuName(among:). Run: scripts/check-menu-names.sh
import Foundation

var failures = 0
func check(_ name: String, _ got: String, _ expect: String) {
    print(got == expect ? "ok  " : "FAIL", name, got == expect ? "" : "(got \(got), expected \(expect))")
    if got != expect { failures += 1 }
}

func target(_ id: String, _ name: String, _ app: String, _ kind: LaunchTarget.Kind) -> LaunchTarget {
    LaunchTarget(id: id, name: name, subtitle: nil, appURL: URL(fileURLWithPath: "/Applications/\(app).app"),
                 bundleID: "", kind: kind, colorARGB: nil)
}

let chrome = target("com.google.Chrome", "Google Chrome", "Google Chrome", .browser)
let chromeWork = target("chrome:Default", "Work", "Google Chrome", .chromeProfile(directory: "Default"))
let chromeHome = target("chrome:Profile 1", "Home", "Google Chrome", .chromeProfile(directory: "Profile 1"))
let braveWork = target("brave:Default", "Work", "Brave Browser", .chromeProfile(directory: "Default"))

// Chrome only: every name is unique, so no name changes.
let chromeOnly = [chrome, chromeWork, chromeHome]
check("unique profile keeps its name", chromeWork.menuName(among: chromeOnly), "Work")
check("browser keeps its name", chrome.menuName(among: chromeOnly), "Google Chrome")

// Chrome and Brave both have "Work".
let both = chromeOnly + [braveWork]
check("Chrome Work names its browser", chromeWork.menuName(among: both), "Work (Google Chrome)")
check("Brave Work names its browser", braveWork.menuName(among: both), "Work (Brave Browser)")
check("other profile keeps its name", chromeHome.menuName(among: both), "Home")

// Two Chrome profiles named "Work": the profile folder tells them apart.
let chromeWork2 = target("chrome:Profile 2", "Work", "Google Chrome", .chromeProfile(directory: "Profile 2"))
let twins = both + [chromeWork2]
check("Chrome Work twin 1", chromeWork.menuName(among: twins), "Work (Google Chrome, Default)")
check("Chrome Work twin 2", chromeWork2.menuName(among: twins), "Work (Google Chrome, Profile 2)")
check("Brave Work with Chrome twins", braveWork.menuName(among: twins), "Work (Brave Browser)")

exit(failures == 0 ? 0 : 1)
