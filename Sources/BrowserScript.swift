#if !APPSTORE
import Foundation
import CoreGraphics
import CoreServices

/// Opens a link in a chosen browser window through Apple Events (Automation).
/// BrowBro asks for Automation when the user turns on "Only on the current display",
/// and at the first link that needs a window choice in a browser.
/// Direct build only: the Mac App Store sandbox does not script other apps.
enum BrowserScript {
    enum Family { case chromium, safari }

    /// Browsers with a window scripting dictionary. Firefox has none.
    static func family(of bundleID: String) -> Family? {
        switch bundleID {
        case "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary",
             "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi":
            .chromium
        case "com.apple.Safari":
            .safari
        default:
            nil
        }
    }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!

    /// True when BrowBro may send Apple Events to the running browser. With
    /// `ask`, macOS shows the consent prompt if the user has not answered yet.
    /// Blocks while the prompt is open: call it off the main thread.
    static func mayControl(_ bundleID: String, ask: Bool) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask) == noErr
    }

    /// Opens `url` in the one window with bounds `match`, or else in a new window
    /// that fills `display`. Rects use top-left global coordinates.
    /// Returns false when the script fails (the caller then opens as usual).
    static func open(_ url: URL, in bundleID: String, match: CGRect?, display: CGRect) -> Bool {
        guard let family = family(of: bundleID) else { return false }
        var error: NSDictionary?
        NSAppleScript(source: source(url: url, bundleID: bundleID, family: family, match: match, display: display))?
            .executeAndReturnError(&error)
        return error == nil
    }

    static func source(url: URL, bundleID: String, family: Family, match: CGRect?, display: CGRect) -> String {
        // The URL comes from any app: escape it for an AppleScript string literal.
        let link = "\"" + url.absoluteString
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        // Two windows with the same bounds (for example on two Spaces) cannot be
        // told apart: then no window matches and a new window opens.
        let matching = match.map { """
              repeat with w in windows
                if bounds of w is \(list($0)) then set end of matches to contents of w
              end repeat
            """ } ?? ""
        let useWindow = family == .chromium
            ? "tell w to make new tab with properties {URL:\(link)}"
            : "tell w to set current tab to (make new tab with properties {URL:\(link)})"
        let newWindow = family == .chromium
            ? "set w to make new window\n    set URL of active tab of w to \(link)"
            : "make new document with properties {URL:\(link)}\n    set w to front window"
        return """
            tell application id "\(bundleID)"
              set matches to {}
            \(matching)
              if (count of matches) is 1 then
                set w to item 1 of matches
                \(useWindow)
                set index of w to 1
              else
                \(newWindow)
                set bounds of w to \(list(display))
              end if
              activate
            end tell
            """
    }

    /// AppleScript bounds: {left, top, right, bottom}.
    private static func list(_ rect: CGRect) -> String {
        "{\(Int(rect.minX)), \(Int(rect.minY)), \(Int(rect.maxX)), \(Int(rect.maxY))}"
    }
}
#endif
