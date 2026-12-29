import Foundation

/// Up to 0.1.7 the app was `so.aca.browbro`. Updates install the renamed build
/// over it, and macOS treats that as a different app: settings start empty and
/// BrowBro is no longer the default browser. This carries the settings over;
/// onboarding then asks for the default back.
enum LegacySettings {
    private static let bundleID = "so.aca.browbro"

    private static let keys = [
        Preferences.rememberLastKey,
        Preferences.skipSingleKey,
        Preferences.lastUsedTargetKey,
        Preferences.targetOrderKey,
        Preferences.hiddenTargetsKey,
        Preferences.requireModifierKey,
        Preferences.triggerModifierKey,
        Preferences.defaultTargetKey,
        Preferences.privateWindowsEnabledKey,
        Preferences.privateEnabledTargetsKey,
        DefaultBrowser.priorDefaultKey,
        // Sparkle's own keys: someone who turned update checks off keeps them off.
        "SUEnableAutomaticChecks",
        "SUAutomaticallyUpdate",
    ]

    private static var saved: [String: Any]? {
        #if APPSTORE
        // The sandbox can't read another app's settings.
        nil
        #else
        UserDefaults.standard.persistentDomain(forName: bundleID)
        #endif
    }

    /// Whether the renamed app was already set up on this Mac.
    static var wasSetUp: Bool {
        saved?[Preferences.onboardingKey] as? Bool ?? false
    }

    /// Copy what the new identity doesn't have yet. Onboarding completion is
    /// deliberately left out, so the default-browser step still shows; once it's
    /// done this never runs again.
    static func importIfNeeded() {
        guard !Preferences.hasCompletedOnboarding, let saved else { return }
        copy(from: saved, to: .standard)
    }

    static func copy(from saved: [String: Any], to defaults: UserDefaults) {
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = saved[key] { defaults.set(value, forKey: key) }
        }
    }
}
