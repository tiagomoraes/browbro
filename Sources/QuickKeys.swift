import Foundation

/// The single key that opens each picker row directly: the user's own choice, or
/// the row's position (1–9). Pure rules, no UserDefaults; the picker and Settings
/// both ask here, so the key Settings shows is the key that works.
enum QuickKeys {
    /// The key for each target, given the rows shown, top to bottom. Only shown
    /// rows count: a key assigned to a hidden or missing target doesn't block the
    /// position that would use it.
    static func keys(for ids: [String], custom: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        var taken = Set<String>()
        for id in ids {
            guard let key = custom[id].flatMap(normalized), taken.insert(key).inserted else { continue }
            result[id] = key
        }
        for (index, id) in ids.prefix(9).enumerated() where result[id] == nil {
            let position = String(index + 1)
            if !taken.contains(position) { result[id] = position }
        }
        return result
    }

    /// `custom` with `key` moved to `id`, or with `id` back on its position when
    /// `key` is nil. A key belongs to one target at a time.
    static func assigning(_ key: String?, to id: String, in custom: [String: String]) -> [String: String] {
        guard let key = key.flatMap(normalized) else { return custom.filter { $0.key != id } }
        var result = custom.filter { normalized($0.value) != key }
        result[id] = key
        return result
    }

    /// The assignable key a key press stands for, or nil. The number row counts as
    /// digits on every layout (AZERTY types "&é\"" there), as it does in the picker.
    static func key(forKeyCode keyCode: UInt16, characters: String?) -> String? {
        digit(forKeyCode: keyCode).map(String.init) ?? characters.flatMap(normalized)
    }

    /// One letter, digit or punctuation mark, lowercased. Rejects Space, Return,
    /// arrows and the like, which the picker uses itself.
    static func normalized(_ key: String) -> String? {
        let key = key.lowercased()
        let allowed = CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols)
        return key.count == 1 && key.unicodeScalars.allSatisfy(allowed.contains) ? key : nil
    }

    /// Digit 1–9 for a virtual key code, whatever the layout or modifiers: the
    /// number row (kVK_ANSI_1…9) and the keypad (kVK_ANSI_Keypad1…9).
    static func digit(forKeyCode keyCode: UInt16) -> Int? {
        switch keyCode {
        case 18, 83: 1
        case 19, 84: 2
        case 20, 85: 3
        case 21, 86: 4
        case 23, 87: 5
        case 22, 88: 6
        case 26, 89: 7
        case 28, 91: 8
        case 25, 92: 9
        default: nil
        }
    }
}
