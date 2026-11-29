import Foundation

/// A Chrome profile as shown in the picker and passed to `--profile-directory`.
struct ChromeProfile: Identifiable, Hashable {
    let directory: String    // launch key: "Default", "Profile 1", …
    let name: String         // display name: "acaso"
    let email: String?       // user_name, e.g. "tiago.moraes@aca.so"
    let colorARGB: Int?      // profile_highlight_color, for the avatar swatch
    var id: String { directory }
}

/// A Chromium browser that keeps its profiles in `Local State` and opens one
/// with `--profile-directory`.
struct ChromiumBrowser: Hashable {
    let bundleID: String
    let label: String         // short name for the UI: "Chrome"
    let dataPath: String      // data folder, relative to ~/Library/Application Support

    static let chrome = ChromiumBrowser(bundleID: "com.google.Chrome", label: "Chrome",
                                        dataPath: "Google/Chrome")
    static let brave = ChromiumBrowser(bundleID: "com.brave.Browser", label: "Brave",
                                       dataPath: "BraveSoftware/Brave-Browser")
    static let edge = ChromiumBrowser(bundleID: "com.microsoft.edgemac", label: "Edge",
                                      dataPath: "Microsoft Edge")
    static let vivaldi = ChromiumBrowser(bundleID: "com.vivaldi.Vivaldi", label: "Vivaldi",
                                         dataPath: "Vivaldi")
    static let all = [chrome, brave, edge, vivaldi]

    /// The user's real home directory, even when this process is sandboxed.
    /// `FileManager.homeDirectoryForCurrentUser` / `$HOME` point at the container.
    static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// The data folder in the real home. In the sandbox, read it through
    /// `ChromeAccess.localStateURL(_:)`, which uses the granted bookmark.
    var dataFolder: URL {
        Self.realHome
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(dataPath, isDirectory: true)
    }

    var localStateURL: URL { dataFolder.appendingPathComponent("Local State") }

    /// The picker row's second line. Chrome shows the email only; other
    /// browsers name themselves, so equal profile names stay apart.
    func subtitle(for profile: ChromeProfile) -> String? {
        self == .chrome ? profile.email
            : ([label] + [profile.email].compactMap { $0 }).joined(separator: " · ")
    }
}

/// Reads a Chromium browser's `Local State` JSON and returns its profiles.
/// (Same structure verified against the real file; JSONSerialization keeps us
/// resilient to Chrome's large, frequently-changing schema.)
enum ChromeProfiles {
    static func load(from localStateURL: URL) -> [ChromeProfile] {
        guard
            let data = try? Data(contentsOf: localStateURL),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let profile = root["profile"] as? [String: Any],
            let cache = profile["info_cache"] as? [String: Any]
        else { return [] }

        let profiles: [ChromeProfile] = cache.compactMap { dir, raw in
            guard let info = raw as? [String: Any] else { return nil }
            let email = (info["user_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let color = info["profile_highlight_color"] as? Int
                ?? info["default_avatar_fill_color"] as? Int
            return ChromeProfile(
                directory: dir,
                name: (info["name"] as? String) ?? dir,
                email: email,
                colorARGB: color
            )
        }
        return profiles.sorted(by: order)
    }

    /// "Default" first, then "Profile N" numerically, then anything else by name.
    private static func order(_ a: ChromeProfile, _ b: ChromeProfile) -> Bool {
        func rank(_ dir: String) -> (Int, Int) {
            if dir == "Default" { return (0, 0) }
            if dir.hasPrefix("Profile "), let n = Int(dir.dropFirst(8)) { return (1, n) }
            return (2, 0)
        }
        let ra = rank(a.directory), rb = rank(b.directory)
        if ra.0 != rb.0 { return ra.0 < rb.0 }
        if ra.1 != rb.1 { return ra.1 < rb.1 }
        return a.name < b.name
    }
}
