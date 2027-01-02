import AppKit

/// Chooses where a link opens so that macOS does not switch Spaces.
/// It uses only the public window list and reads no window titles, so it needs
/// no Screen Recording permission.
enum SpaceWindows {
    enum Plan: Equatable {
        /// Open as usual: the browser's last-used window is visible (or none is needed).
        case asIs
        /// Bring the visible browser window with these bounds to the front, then open.
        case raise(CGRect)
        /// Like `raise`, for a window on the active display. If that fails, open as
        /// usual: the last-used window is visible.
        case raiseOrAsIs(CGRect)
        /// Open a new window.
        case newWindow

        /// The bounds of the window to raise, if any.
        var match: CGRect? {
            switch self {
            case .raise(let bounds), .raiseOrAsIs(let bounds): bounds
            case .asIs, .newWindow: nil
            }
        }

        /// True when the fallback opens a new window. A new window needs a launch flag. The store
        /// build passes flags only through the launch helper (`flagsAllowed` is false while it is
        /// not installed): a link with no flags of its own then opens as usual, so this feature
        /// never asks to install the helper.
        func opensNewWindow(linkHasFlags: Bool, flagsAllowed: Bool) -> Bool {
            switch self {
            case .raise, .newWindow: linkHasFlags || flagsAllowed
            case .asIs, .raiseOrAsIs: false
            }
        }
    }

    /// The plan for a browser. `display` limits the search to one display's
    /// visible frame (top-left global coordinates); nil means every display.
    /// `prefer` is the active display: its frontmost browser window wins.
    /// `profiles` is how many profiles the browser has (see the other `plan`).
    static func plan(bundleID: String, display: CGRect?, prefer: CGRect?, profiles: Int) -> Plan {
        plan(all: windowList([.optionAll, .excludeDesktopElements]),
             onScreen: windowList([.optionOnScreenOnly, .excludeDesktopElements]),
             pids: pids(of: bundleID), display: display, prefer: prefer, profiles: profiles)
    }

    /// `all` is in the window server's front-to-back order; `onScreen` holds the
    /// windows of the visible Space on each display.
    /// shortcut: assumes the browser's first window in that order is the one it
    /// opens links in; verify with the multi-display test checklist.
    /// All profiles of a Chromium browser share one process, and no public API
    /// tells a window's profile: with `profiles` other than 1, open as usual.
    static func plan(all: [[String: Any]], onScreen: [[String: Any]],
                     pids: Set<pid_t>, display: CGRect?, prefer: CGRect? = nil, profiles: Int = 1) -> Plan {
        guard profiles == 1 else { return .asIs }
        let windows = all.filter { isBrowserWindow($0, pids: pids) }
        let visibleIDs = Set(onScreen.compactMap(id))
        let visible = windows.filter { window in
            guard let wid = id(window), visibleIDs.contains(wid), let rect = bounds(window) else { return false }
            return display.map { contains($0, rect) } ?? true
        }
        if windows.isEmpty { return display == nil ? .asIs : .newWindow }
        let preferred = prefer.flatMap { frame in visible.first { bounds($0).map { contains(frame, $0) } ?? false } }
        guard let best = preferred ?? visible.first, let rect = bounds(best) else { return .newWindow }
        if id(best) == id(windows[0]) {
            // The browser can open the link in another window (another profile, a
            // web app was active), so name this one. A twin with the same bounds on
            // another Space makes the script open a new window: then open as usual.
            let twin = windows.contains { id($0) != id(best) && bounds($0) == rect }
            return preferred == nil || twin ? .asIs : .raiseOrAsIs(rect)
        }
        return id(visible[0]) == id(windows[0]) ? .raiseOrAsIs(rect) : .raise(rect)
    }

    /// True when the center of `rect` is in `frame`.
    private static func contains(_ frame: CGRect, _ rect: CGRect) -> Bool {
        frame.contains(CGPoint(x: rect.midX, y: rect.midY))
    }

    /// Layer 0 drops picture-in-picture and other floating panels. The size floor
    /// drops helper windows (Chrome and Brave keep 30-px-high layer-0 strips).
    static func isBrowserWindow(_ window: [String: Any], pids: Set<pid_t>) -> Bool {
        guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
              window[kCGWindowLayer as String] as? Int == 0,
              let rect = bounds(window)
        else { return false }
        return rect.width >= minEdge && rect.height >= minEdge
    }

    static let minEdge: CGFloat = 100

    /// The visible frame (top-left global coordinates) of the display that holds
    /// the frontmost normal window of another app.
    static func activeDisplayFrame() -> CGRect? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let front = windowList([.optionOnScreenOnly, .excludeDesktopElements]).first(where: {
                  ($0[kCGWindowOwnerPID as String] as? pid_t) != ownPID
                      && $0[kCGWindowLayer as String] as? Int == 0
                      && (bounds($0).map { $0.width >= minEdge && $0.height >= minEdge } ?? false)
              }),
              let rect = bounds(front) else { return nil }
        var displayID = CGDirectDisplayID()
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(CGPoint(x: rect.midX, y: rect.midY), 1, &displayID, &count) == .success,
              count == 1,
              let screen = NSScreen.screens.first(where: {
                  ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
              }),
              let primaryHeight = NSScreen.screens.first?.frame.height
        else { return nil }
        // AppKit frames start bottom-left; the window list starts top-left.
        let frame = screen.visibleFrame
        return CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    static func pids(of bundleID: String) -> Set<pid_t> {
        Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier))
    }

    private static func id(_ window: [String: Any]) -> CGWindowID? {
        window[kCGWindowNumber as String] as? CGWindowID
    }

    static func bounds(_ window: [String: Any]) -> CGRect? {
        (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    private static func windowList(_ options: CGWindowListOption) -> [[String: Any]] {
        CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    }
}
