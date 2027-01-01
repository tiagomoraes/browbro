import Foundation

/// A single pickable destination: a browser app, a specific Chromium or
/// Ardia profile, or a Private Window variant of one.
struct LaunchTarget: Identifiable, Hashable {
    enum Kind: Hashable {
        case browser
        case chromeProfile(directory: String)  // any ChromiumBrowser; see bundleID
        case ardiaProfile(id: String)
    }

    let id: String
    let name: String
    let subtitle: String?     // email for Chrome profiles, browser name (and email) for others, nil for plain browsers
    let appURL: URL           // browser app bundle to launch
    let bundleID: String
    let kind: Kind
    let colorARGB: Int?       // profile color, else nil
    var privateFlag: String? = nil  // launch argument for a Private Window variant, else nil

    var isPrivate: Bool { privateFlag != nil }

    var isProfile: Bool { kind != .browser }

    /// For menus that show the name alone: the same profile name often exists in
    /// more than one browser. Chrome's stay bare.
    var menuName: String {
        switch kind {
        case .browser: return name
        case .ardiaProfile: return "\(name) (Ardia)"
        case .chromeProfile:
            guard let browser = ChromiumBrowser.withBundleID(bundleID), browser != .chrome else { return name }
            return "\(name) (\(browser.label))"
        }
    }

    /// `menuName`, plus the profile folder when another target in the menu would
    /// read the same: two Chrome profiles named "Work" become "Work (Profile 2)".
    func menuName(among targets: [LaunchTarget]) -> String {
        guard case .chromeProfile(let directory) = kind,
              targets.contains(where: { $0.id != id && $0.menuName == menuName }) else { return menuName }
        return "\(menuName) (\(directory))"
    }
}
