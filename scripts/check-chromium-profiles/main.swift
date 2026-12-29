// Self-check for Sources/ChromeProfiles.swift. Run: scripts/check-chromium-profiles.sh
import Foundation

var failures = 0
func check<T: Equatable>(_ name: String, _ got: T, _ expect: T) {
    print(got == expect ? "ok  " : "FAIL", name, got == expect ? "" : "(got \(got), expected \(expect))")
    if got != expect { failures += 1 }
}

let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
let support = "/Users/someone/Library/Application Support/"

// Ids are saved in people's settings; a changed key orphans order, hidden rows and defaults.
check("keys", ChromiumBrowser.all.map(\.key), ["chrome", "brave", "brave-origin", "edge", "vivaldi"])
check("keys are unique", Set(ChromiumBrowser.all.map(\.key)).count, ChromiumBrowser.all.count)
check("bundle ids are unique", Set(ChromiumBrowser.all.map(\.bundleID)).count, ChromiumBrowser.all.count)
check("data folders", ChromiumBrowser.all.map { $0.dataFolder(home: home).path }, [
    support + "Google/Chrome", support + "BraveSoftware/Brave-Browser",
    support + "BraveSoftware/Brave-Origin", support + "Microsoft Edge", support + "Vivaldi",
])

// What the open panel may return: the folder or its parent, never a sibling channel.
func picked(_ path: String, _ browser: ChromiumBrowser) -> String? {
    browser.resolveDataFolder(from: URL(fileURLWithPath: support + path, isDirectory: true), home: home)
        .map { String($0.path.dropFirst(support.count)) }
}
check("the folder itself", picked("BraveSoftware/Brave-Browser", .brave), "BraveSoftware/Brave-Browser")
check("its parent", picked("BraveSoftware", .brave), "BraveSoftware/Brave-Browser")
check("Application Support for Edge", picked("", .edge), "Microsoft Edge")
check("Brave Beta is refused", picked("BraveSoftware/Brave-Browser-Beta", .brave), nil)
check("Brave Origin is refused for Brave", picked("BraveSoftware/Brave-Origin", .brave), nil)
check("Chrome Beta is refused", picked("Google/Chrome Beta", .chrome), nil)
check("Edge Dev is refused", picked("Microsoft Edge Dev", .edge), nil)

// The info_cache shape of a real Brave Local State: no email on a local profile.
let localState: [String: Any] = ["profile": ["info_cache": [
    "Profile 10": ["name": "Ten"],
    "Default": ["name": "Personal", "user_name": "", "default_avatar_fill_color": -1776411],
    "Profile 2": ["name": "Work", "user_name": "me@example.com", "profile_highlight_color": -16777216],
]]]
let file = FileManager.default.temporaryDirectory.appendingPathComponent("check-chromium-profiles-local-state.json")
try! JSONSerialization.data(withJSONObject: localState).write(to: file)
let profiles = ChromeProfiles.load(from: file)
check("profiles in order", profiles.map(\.directory), ["Default", "Profile 2", "Profile 10"])
check("empty email is nil", profiles.first?.email, nil)
check("color falls back to the avatar fill", profiles.first?.colorARGB, -1776411)
if profiles.count == 3 {
    check("Brave subtitle, no email", ChromiumBrowser.brave.subtitle(for: profiles[0]), "Brave")
    check("Brave subtitle, email", ChromiumBrowser.brave.subtitle(for: profiles[1]), "Brave · me@example.com")
    check("Chrome subtitle is the email", ChromiumBrowser.chrome.subtitle(for: profiles[1]), "me@example.com")
}
check("missing file gives no profiles", ChromeProfiles.load(from: file.appendingPathExtension("missing")).count, 0)

exit(failures == 0 ? 0 : 1)
