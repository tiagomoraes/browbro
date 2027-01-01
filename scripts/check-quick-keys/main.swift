// Self-check for Sources/QuickKeys.swift. Run: scripts/check-quick-keys.sh
import Foundation

var failures = 0
func check<T: Equatable>(_ name: String, _ got: T, _ expect: T) {
    print(got == expect ? "ok  " : "FAIL", name, got == expect ? "" : "(got \(got), expected \(expect))")
    if got != expect { failures += 1 }
}

let ids = ["a", "b", "c"]
check("no custom keys: positions", QuickKeys.keys(for: ids, custom: [:]), ["a": "1", "b": "2", "c": "3"])
check("own key replaces the position", QuickKeys.keys(for: ids, custom: ["b": "G"]), ["a": "1", "b": "g", "c": "3"])
check("a taken digit leaves its row without one", QuickKeys.keys(for: ids, custom: ["a": "3"]), ["a": "3", "b": "2"])
check("a hidden target doesn't block a digit", QuickKeys.keys(for: ["b", "c"], custom: ["a": "1"]), ["b": "1", "c": "2"])
check("duplicate in edited settings: first row wins", QuickKeys.keys(for: ids, custom: ["a": "x", "b": "X"]), ["a": "x", "b": "2", "c": "3"])
check("unusable value in edited settings is ignored", QuickKeys.keys(for: ["a"], custom: ["a": "ab"]), ["a": "1"])
let many = (1...12).map(String.init)
check("only nine positions", QuickKeys.keys(for: many, custom: [:]).count, 9)
check("a tenth row can have its own key", QuickKeys.keys(for: many, custom: ["10": "0"])["10"], "0")

check("assign", QuickKeys.assigning("G", to: "a", in: [:]), ["a": "g"])
check("assign moves the key", QuickKeys.assigning("g", to: "b", in: ["a": "g", "c": "h"]), ["b": "g", "c": "h"])
check("clear", QuickKeys.assigning(nil, to: "a", in: ["a": "g", "c": "h"]), ["c": "h"])

check("letter press", QuickKeys.key(forKeyCode: 5, characters: "g"), "g")
check("AZERTY number row records the digit", QuickKeys.key(forKeyCode: 18, characters: "&"), "1")
check("keypad", QuickKeys.key(forKeyCode: 83, characters: "1"), "1")
for (name, chars) in [("space", " "), ("return", "\r"), ("esc", "\u{1b}"), ("tab", "\t"), ("up arrow", "\u{F700}"), ("dead key", "")] {
    check("\(name) is refused", QuickKeys.key(forKeyCode: 200, characters: chars), nil)
}
exit(failures == 0 ? 0 : 1)
