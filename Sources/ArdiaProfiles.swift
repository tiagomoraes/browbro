import AppKit

/// An Ardia profile (what Arc calls a space) as shown in the picker.
struct ArdiaProfile: Identifiable, Hashable {
    let id: String           // launch key: "default", "p-my7qod235ydh-n", …
    let name: String
    let colorARGB: Int?      // first theme color, for the avatar swatch
}

#if !APPSTORE
/// Reads Ardia's profile list. Ardia runs on Chromium but keeps names, order and
/// colors in its own `session.json`; Chromium's `Local State` only has
/// placeholders ("Person 1"), so `ChromeProfiles` can't be reused here.
///
/// Direct build only: opening a profile needs Apple Events, which the App
/// Sandbox blocks (ADR-0002).
@MainActor
enum ArdiaProfiles {
    static let bundleID = "com.ardia.browser"

    private static var dataFolder: URL {
        ChromiumBrowser.realHome.appendingPathComponent(
            "Library/Application Support/\(bundleID)", isDirectory: true)
    }

    static var appURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func load() -> [ArdiaProfile] {
        guard let data = try? Data(contentsOf: dataFolder.appendingPathComponent("session.json"))
        else { return [] }
        return parse(data)
    }

    /// Profiles in Ardia's sidebar order. The file also holds the user's open
    /// tabs; only the profile fields below are ever looked at.
    nonisolated static func parse(_ data: Data) -> [ArdiaProfile] {
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let profiles = root["profiles"] as? [String: Any]
        else { return [] }

        let ordered = (root["profileOrder"] as? [String] ?? []).filter { profiles[$0] != nil }
        let unordered = Set(profiles.keys).subtracting(ordered).sorted()
        return (ordered + unordered).compactMap { id in
            guard let info = profiles[id] as? [String: Any] else { return nil }
            let name = (info["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return ArdiaProfile(id: id, name: name ?? id, colorARGB: themeColor(info["theme"]))
        }
    }

    /// Ask for access to *just* Ardia's data folder, for when the user turned
    /// down macOS's "access data from other apps" prompt.
    static func requestAccess() {
        let panel = NSOpenPanel()
        panel.message = "Select your Ardia folder (“\(bundleID)”) so BrowBro can read your profile list. This grants access to only this folder — not your whole disk."
        panel.prompt = "Grant Access"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.directoryURL = dataFolder

        NSApp.activate(ignoringOtherApps: true)
        panel.runModal()
    }

    private nonisolated static func themeColor(_ theme: Any?) -> Int? {
        guard
            let stops = (theme as? [String: Any])?["stops"] as? [[String: Any]],
            let color = stops.first?["color"] as? [String: Any],
            let r = color["r"] as? Double, let g = color["g"] as? Double, let b = color["b"] as? Double
        else { return nil }
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return 0xFF << 24 | byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}
#endif
