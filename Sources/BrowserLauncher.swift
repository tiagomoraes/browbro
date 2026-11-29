import AppKit
import os

private let launchLog = Logger(subsystem: "cloud.tiagomoraes.browbro", category: "launch")

/// Opens URLs in browsers — including a specific Chrome profile.
enum BrowserLauncher {

    /// Open a URL in an arbitrary browser app bundle.
    static func open(_ url: URL, withAppAt appURL: URL, completion: ((Error?) -> Void)? = nil) {
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config) { _, error in
            completion?(error)
        }
    }

    /// The Google Chrome app bundle, if installed.
    static func chromeAppURL() -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")
    }

    /// Open a URL by invoking the browser with launch flags (`--profile-directory`,
    /// `--incognito`, `--private-window`, …).
    ///
    /// Flags are only honored as process arguments — `NSWorkspace.open(urls:…)`
    /// drops them. These browsers dedupe to their running instance, so this
    /// opens the right window whether or not the browser is already open
    /// (verified live for Chrome and Firefox — ADR-0001).
    ///
    /// Direct (DMG/Homebrew) builds spawn the bundle executable. The Mac App
    /// Store sandbox forbids that, so those builds go through
    /// `NSWorkspace.openApplication` with `OpenConfiguration.arguments` instead.
    @discardableResult
    static func open(_ url: URL, withBinaryOfAppAt appURL: URL, flags: [String]) -> Bool {
        #if APPSTORE
        return openViaWorkspace(url, appAt: appURL, flags: flags)
        #else
        return openViaProcess(url, appAt: appURL, flags: flags)
        #endif
    }

    /// Launch a resolved target (browser, Chrome profile, or a Private Window
    /// variant of either) with a URL.
    static func launch(_ target: LaunchTarget, url: URL) {
        var flags: [String] = []
        if case .chromeProfile(let directory) = target.kind {
            flags.append("--profile-directory=\(directory)")
        }
        if let privateFlag = target.privateFlag {
            flags.append(privateFlag)
        }
        guard Preferences.openInCurrentSpace else { return open(url, target: target, flags: flags) }
        #if APPSTORE
        let displayOnly = false  // No Automation in the sandbox.
        #else
        let displayOnly = Preferences.currentDisplayOnly
        #endif
        let active = SpaceWindows.activeDisplayFrame()
        let plan = SpaceWindows.plan(bundleID: target.bundleID, display: displayOnly ? active : nil, prefer: active)
        launchLog.log("\(target.id, privacy: .public): plan \(String(describing: plan), privacy: .public), display only \(displayOnly, privacy: .public), active display \(active.map { "\($0)" } ?? "none", privacy: .public)")
        if plan == .asIs { return open(url, target: target, flags: flags) }
        func fallback(_ plan: SpaceWindows.Plan) {
            launchLog.log("\(target.id, privacy: .public): fallback for \(String(describing: plan), privacy: .public), \(flags.isEmpty ? "no flags" : "flags", privacy: .public)")
            switch plan {
            case .raise, .newWindow: openNewWindow(url, target: target, flags: flags)
            case .asIs, .raiseOrAsIs: open(url, target: target, flags: flags)
            }
        }
        #if !APPSTORE
        // Scripts cannot pick a Chrome profile or a private window: those use flags.
        if flags.isEmpty, BrowserScript.family(of: target.bundleID) != nil, let display = active {
            scriptQueue.async {
                // macOS asks once per browser; after an answer it does not ask again.
                let allowed = BrowserScript.mayControl(target.bundleID, ask: true)
                // The user can switch Spaces while the prompt is open: plan again.
                let now = allowed
                    ? SpaceWindows.plan(bundleID: target.bundleID, display: displayOnly ? display : nil, prefer: display)
                    : plan
                let opened = allowed && now != .asIs
                    && BrowserScript.open(url, in: target.bundleID, match: now.match, display: display)
                launchLog.log("\(target.id, privacy: .public): Automation \(allowed ? "allowed" : "not allowed", privacy: .public), plan now \(String(describing: now), privacy: .public), script \(opened ? "opened the link" : "not used or failed", privacy: .public)")
                if !opened { fallback(now) }
            }
            return
        }
        #endif
        fallback(plan)
    }

    /// Opens a new window where the browser takes a flag for it, else as usual.
    private static func openNewWindow(_ url: URL, target: LaunchTarget, flags: [String]) {
        open(url, target: target, flags: flags + [newWindowFlag(for: target)].compactMap { $0 })
    }

    private static func open(_ url: URL, target: LaunchTarget, flags: [String]) {
        if flags.isEmpty {
            open(url, withAppAt: target.appURL)
        } else {
            open(url, withBinaryOfAppAt: target.appURL, flags: flags)
        }
    }

    #if APPSTORE
    /// Sandbox-legal launch: Launch Services delivers the flags. `arguments` is
    /// ignored when opening URLs, so the URL goes on the argument list too, and
    /// a new instance is spawned so a running browser actually receives them
    /// (Chromium/Firefox then forward to the existing process and exit).
    private static func openViaWorkspace(_ url: URL, appAt appURL: URL, flags: [String]) -> Bool {
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = flags + [url.absoluteString]
        config.activates = true
        config.createsNewApplicationInstance = true
        launchLog.info("workspace launch \(appURL.lastPathComponent, privacy: .public) flags=\(flags.joined(separator: " "), privacy: .public)")
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, error in
            if let error {
                launchLog.error("workspace launch failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return true
    }
    #else
    /// Direct binary invocation. The binary comes from the bundle's
    /// CFBundleExecutable — Firefox's is `firefox`, Chrome's is `Google Chrome`.
    private static func openViaProcess(_ url: URL, appAt appURL: URL, flags: [String]) -> Bool {
        guard let binary = Bundle(url: appURL)?.executableURL else { return false }
        let process = Process()
        process.executableURL = binary
        process.arguments = flags + [url.absoluteString]
        do {
            try process.run()
            return true
        } catch {
            launchLog.error("process launch failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
    #endif

    #if !APPSTORE
    /// Apple Events wait for the browser and the consent prompt: keep them off
    /// the main thread, one at a time (NSAppleScript is not thread-safe).
    private static let scriptQueue = DispatchQueue(label: "browbro.browser-script", qos: .userInitiated)
    #endif

    /// The launch argument that opens a new window. Every Private-Window-capable
    /// browser (the Chromium and Firefox families) takes `--new-window`.
    private static func newWindowFlag(for target: LaunchTarget) -> String? {
        guard PrivateWindow.capability(for: target.bundleID) != nil else { return nil }
        // Firefox's --private-window takes the URL as its value and opens a window.
        // A second flag would open the link in a normal window.
        return target.privateFlag == "--private-window" ? nil : "--new-window"
    }
}
