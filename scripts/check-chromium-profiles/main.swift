// Self-check for Sources/ChromeProfiles.swift. Run: scripts/check-chromium-profiles.sh
import Foundation

var failures = 0
func check<T: Equatable>(_ name: String, _ got: T, _ expect: T) {
    print(got == expect ? "ok  " : "FAIL", name, got == expect ? "" : "(got \(got), expected \(expect))")
    if got != expect { failures += 1 }
}

let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support").path
check("Brave bundle id", ChromiumBrowser.brave.bundleID, "com.brave.Browser")
check("Brave Local State", ChromiumBrowser.brave.localStateURL.path,
      support + "/BraveSoftware/Brave-Browser/Local State")
check("Chrome Local State", ChromiumBrowser.chrome.localStateURL.path,
      support + "/Google/Chrome/Local State")
check("Brave is a Chromium browser", ChromiumBrowser.all.contains(.brave), true)

// The info_cache shape of a real Brave Local State: no email on a local profile.
let localState: [String: Any] = ["profile": ["info_cache": [
    "Default": ["name": "Personal", "user_name": "", "default_avatar_fill_color": -1776411],
    "Profile 2": ["name": "Work", "user_name": "me@example.com", "profile_highlight_color": -16777216],
]]]
let file = FileManager.default.temporaryDirectory.appendingPathComponent("check-chromium-profiles-local-state.json")
try! JSONSerialization.data(withJSONObject: localState).write(to: file)
let profiles = ChromeProfiles.load(from: file)
check("profiles in order", profiles.map(\.directory), ["Default", "Profile 2"])
check("empty email is nil", profiles.first?.email, nil)
check("color falls back to the avatar fill", profiles.first?.colorARGB, -1776411)
check("Brave subtitle, no email", profiles.first.flatMap { ChromiumBrowser.brave.subtitle(for: $0) }, "Brave")
check("Brave subtitle, email", profiles.last.flatMap { ChromiumBrowser.brave.subtitle(for: $0) }, "Brave · me@example.com")
check("Chrome subtitle is the email", profiles.last.flatMap { ChromiumBrowser.chrome.subtitle(for: $0) }, "me@example.com")
check("missing file gives no profiles", ChromeProfiles.load(from: file.appendingPathExtension("missing")).count, 0)

exit(failures == 0 ? 0 : 1)
