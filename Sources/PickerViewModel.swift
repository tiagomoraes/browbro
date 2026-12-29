import AppKit
import Observation

/// Best-effort "from {app}" attribution for the picker header — whatever app
/// was frontmost when the link arrived.
struct SourceApp {
    let name: String
    let icon: NSImage?
}

/// State + keyboard behavior for the picker. Mutated by the panel's key
/// handler; observed by the SwiftUI view.
///
/// Keyboard model (DESIGN.md / Picker.jsx, with one-keystroke direct picks):
///   ↑ / ↓   move the highlight (clamped at the ends)
///   badge   open that target immediately: 1–9 by position, or the user's own key
///   A–Z     jump to the first target starting with that letter
///   Enter   open the highlighted target
///   Esc     cancel — the link does not open
@MainActor
@Observable
final class PickerViewModel {
    let url: URL
    let source: SourceApp?
    let targets: [LaunchTarget]
    /// Direct-pick key by target id, fixed while the picker is up.
    let quickKeys: [String: String]
    private(set) var selectedIndex: Int

    var onCommit: ((LaunchTarget) -> Void)?
    var onCancel: (() -> Void)?

    init(url: URL, targets: [LaunchTarget], source: SourceApp? = nil, initialSelection: Int = 0,
         customKeys: [String: String] = Preferences.targetQuickKeys) {
        self.url = url
        self.targets = targets
        self.source = source
        self.quickKeys = QuickKeys.keys(for: targets.map(\.id), custom: customKeys)
        self.selectedIndex = targets.isEmpty ? 0 : min(max(initialSelection, 0), targets.count - 1)
    }

    func select(_ index: Int) {
        guard targets.indices.contains(index) else { return }
        selectedIndex = index
    }

    func moveDown() { select(selectedIndex + 1) }
    func moveUp() { select(selectedIndex - 1) }

    func commitSelected() {
        commit(at: selectedIndex)
    }

    func commit(at index: Int) {
        guard targets.indices.contains(index) else { return }
        onCommit?(targets[index])
    }

    private func index(ofQuickKey key: String) -> Int? {
        targets.firstIndex { quickKeys[$0.id] == key }
    }

    /// Handle a key event forwarded from the panel. Returns true if consumed.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: onCancel?(); return true            // esc
        case 36, 76: commitSelected(); return true   // return / enter
        case 125: moveDown(); return true            // down arrow
        case 126: moveUp(); return true              // up arrow
        default:
            break
        }
        // Digits go by physical key and come before the ⌘ guard: the trigger
        // key (⌘ or ⇧) is often still held when the picker appears, ⇧1 types
        // "!", and AZERTY's unshifted top row types "&é\"'(…", not digits.
        if let digit = QuickKeys.digit(forKeyCode: event.keyCode) {
            if let index = index(ofQuickKey: String(digit)) { commit(at: index) }
            return true
        }
        guard !event.modifierFlags.contains(.command),
              let chars = event.charactersIgnoringModifiers?.lowercased(), chars.count == 1
        else { return false }
        if let index = index(ofQuickKey: chars) {      // the user's own key
            commit(at: index)
            return true
        }
        if chars.first?.isLetter == true {             // first-letter jump
            if let hit = targets.firstIndex(where: { $0.name.lowercased().hasPrefix(chars) }) {
                select(hit)
            }
            return true
        }
        return false
    }
}
