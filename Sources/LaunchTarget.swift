import Foundation

/// A single pickable destination: a browser app, a specific Chrome or Ardia
/// profile, or a Private Window variant of one.
struct LaunchTarget: Identifiable, Hashable {
    enum Kind: Hashable {
        case browser
        case chromeProfile(directory: String)
        case ardiaProfile(id: String)
    }

    let id: String
    let name: String
    let subtitle: String?     // email for Chrome profiles, "Ardia" for Ardia's, nil for plain browsers
    let appURL: URL           // browser app bundle to launch
    let bundleID: String
    let kind: Kind
    let colorARGB: Int?       // profile color, else nil
    var privateFlag: String? = nil  // launch argument for a Private Window variant, else nil

    var isPrivate: Bool { privateFlag != nil }

    var isProfile: Bool { kind != .browser }

    /// For menus that show the name alone: the same profile name often exists in
    /// both Chrome and Ardia.
    var menuName: String {
        if case .ardiaProfile = kind { return "\(name) (Ardia)" }
        return name
    }
}
