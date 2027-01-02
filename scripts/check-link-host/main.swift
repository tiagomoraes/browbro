// Self-check for Sources/LinkHostInstaller.swift. Run: scripts/check-link-host.sh
import Foundation

var failures = 0
func check<T: Equatable>(_ name: String, _ got: T, _ expect: T) {
    print(got == expect ? "ok  " : "FAIL", name, got == expect ? "" : "(got \(got), expected \(expect))")
    if got != expect { failures += 1 }
}

let fm = FileManager.default
let support = fm.temporaryDirectory.appendingPathComponent("check-link-host-\(UUID().uuidString)", isDirectory: true)
defer { try? fm.removeItem(at: support) }
let helper = URL(fileURLWithPath: "/Applications/BrowBro.app/Contents/MacOS/browbro-link-host")
func manifest(_ folder: String) -> URL {
    support.appendingPathComponent(folder).appendingPathComponent("NativeMessagingHosts/\(LinkHostInstaller.hostName).json")
}
func exists(_ folder: String) -> Bool { fm.fileExists(atPath: manifest(folder).path) }
for folder in ["Google/Chrome", "Vivaldi", "Microsoft Edge"] {
    try fm.createDirectory(at: support.appendingPathComponent(folder), withIntermediateDirectories: true)
}

UserDefaults.standard.removeObject(forKey: Preferences.webAppLinksKey)
check("off by default", Preferences.webAppLinks, false)

// Off writes nothing.
LinkHostInstaller.sync(enabled: false, helper: helper, support: support)
check("off: no manifest", ["Google/Chrome", "Vivaldi"].map(exists), [false, false])

// On writes one per installed browser, and none for a browser that is not there.
LinkHostInstaller.sync(enabled: true, helper: helper, support: support)
check("on: manifests", ["Google/Chrome", "Vivaldi", "Microsoft Edge", "Chromium"].map(exists), [true, true, true, false])
check("ours", LinkHostInstaller.writtenByBrowBro(manifest("Vivaldi")), true)

// A manifest with our name that someone else wrote (a development host, another app).
let foreign = #"{"name":"\#(LinkHostInstaller.hostName)","path":"/usr/local/bin/my-host","type":"stdio","allowed_origins":[]}"#
try foreign.write(to: manifest("Microsoft Edge"), atomically: true, encoding: .utf8)
check("not ours", LinkHostInstaller.writtenByBrowBro(manifest("Microsoft Edge")), false)

// Off again removes only ours.
LinkHostInstaller.sync(enabled: false, helper: helper, support: support)
check("off: ours removed", ["Google/Chrome", "Vivaldi"].map(exists), [false, false])
check("off: foreign kept", try String(contentsOf: manifest("Microsoft Edge"), encoding: .utf8), foreign)

print(failures == 0 ? "check-link-host: all checks passed" : "check-link-host: \(failures) failed")
exit(failures == 0 ? 0 : 1)
