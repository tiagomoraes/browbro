import AppKit
import Foundation
import ServiceManagement

/// A keyboard modifier the user can hold to summon the picker. Backed by its
/// raw string so it persists cleanly in UserDefaults / `@AppStorage`.
///
/// ⌃ (Control) is deliberately absent: ⌃-click is a secondary click on macOS,
/// so the source app shows a context menu and the link never reaches BrowBro.
/// Versions up to 0.1.7 offered it; a saved `"control"` no longer decodes, and
/// both readers (`Preferences.triggerModifier` and Settings' `@AppStorage`)
/// fall back to the default, ⌥.
enum TriggerModifier: String, CaseIterable {
    case command, option, shift

    /// What an unknown or retired saved value (e.g. `"control"`) reads as.
    static let fallback: TriggerModifier = .option

    var flag: NSEvent.ModifierFlags {
        switch self {
        case .command: .command
        case .option: .option
        case .shift: .shift
        }
    }

    /// The glyph shown on the Settings segmented control.
    var symbol: String {
        switch self {
        case .command: "\u{2318}"   // ⌘
        case .option: "\u{2325}"    // ⌥
        case .shift: "\u{21E7}"     // ⇧
        }
    }

    var name: String {
        switch self {
        case .command: "Command"
        case .option: "Option"
        case .shift: "Shift"
        }
    }

    /// Whether this modifier is physically held *right now*. Read the instant a
    /// link arrives (moments after the click), so a still-held key is detected —
    /// this is a snapshot of hardware state and needs no special permission.
    var isHeld: Bool {
        NSEvent.modifierFlags.contains(flag)
    }
}

/// v1 preferences, backed by UserDefaults (Decision: UserDefaults for prefs).
enum Preferences {
    static let rememberLastKey = "rememberLastTarget"
    static let skipSingleKey = "skipPickerForSingleTarget"
    static let onboardingKey = "hasCompletedOnboarding"
    static let lastUsedTargetKey = "lastUsedTargetID"
    static let targetOrderKey = "targetOrder"
    static let hiddenTargetsKey = "hiddenTargets"
    static let requireModifierKey = "requireModifierForPicker"
    static let triggerModifierKey = "triggerModifier"
    static let defaultTargetKey = "defaultTargetID"
    static let privateWindowsEnabledKey = "privateWindowsEnabled"
    static let privateEnabledTargetsKey = "privateEnabledTargets"
    static let targetQuickKeysKey = "targetQuickKeys"
    static let openInCurrentSpaceKey = "openInCurrentSpace"
    static let currentDisplayOnlyKey = "currentDisplayOnly"

    /// Pre-highlight whatever you picked last time.
    static var rememberLast: Bool {
        get { UserDefaults.standard.bool(forKey: rememberLastKey) }
        set { UserDefaults.standard.set(newValue, forKey: rememberLastKey) }
    }

    /// If only one browser is shown, just open it.
    static var skipSingle: Bool {
        get { UserDefaults.standard.bool(forKey: skipSingleKey) }
        set { UserDefaults.standard.set(newValue, forKey: skipSingleKey) }
    }

    static var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: onboardingKey) }
        set { UserDefaults.standard.set(newValue, forKey: onboardingKey) }
    }

    static var lastUsedTargetID: String? {
        get { UserDefaults.standard.string(forKey: lastUsedTargetKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastUsedTargetKey) }
    }

    /// When on, a plain click opens `defaultTargetID` directly; the picker only
    /// appears while `triggerModifier` is held. Off (default) = always pick.
    static var requireModifierForPicker: Bool {
        get { UserDefaults.standard.bool(forKey: requireModifierKey) }
        set { UserDefaults.standard.set(newValue, forKey: requireModifierKey) }
    }

    /// The key held to summon the picker in modifier mode.
    static var triggerModifier: TriggerModifier {
        get { TriggerModifier(rawValue: UserDefaults.standard.string(forKey: triggerModifierKey) ?? "") ?? .fallback }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: triggerModifierKey) }
    }

    /// The target a plain click opens in modifier mode. Nil until chosen; the
    /// picker falls back to the top of the catalog.
    static var defaultTargetID: String? {
        get { UserDefaults.standard.string(forKey: defaultTargetKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultTargetKey) }
    }

    /// Master switch for the Private Windows feature. Off (default) = no
    /// Private Window variants exist anywhere; per-target opt-ins are kept so
    /// switching back on restores them.
    static var privateWindowsEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: privateWindowsEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: privateWindowsEnabledKey) }
    }

    /// Base-target ids the user opted into a Private Window variant for.
    static var privateEnabledTargets: [String] {
        get { UserDefaults.standard.stringArray(forKey: privateEnabledTargetsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: privateEnabledTargetsKey) }
    }

    /// The user's own direct-pick key per target id. `QuickKeys` applies them.
    static var targetQuickKeys: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: targetQuickKeysKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: targetQuickKeysKey) }
    }

    /// Open the link in a window on a visible Space, so macOS does not switch
    /// Spaces. Off by default; a saved choice stays.
    static var openInCurrentSpace: Bool {
        UserDefaults.standard.bool(forKey: openInCurrentSpaceKey)
    }

    /// Limit `openInCurrentSpace` to the display of the frontmost window.
    /// Asks for Automation when turned on. Off by default.
    static var currentDisplayOnly: Bool {
        UserDefaults.standard.bool(forKey: currentDisplayOnlyKey)
    }
}

/// Keep BrowBro ready so the picker is instant (login item via SMAppService).
@MainActor
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
