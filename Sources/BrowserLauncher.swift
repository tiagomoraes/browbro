import AppKit
import os

private let launchLog = Logger(subsystem: "cloud.tiagomoraes.browbro", category: "launch")

/// Opens URLs in browsers — including a specific Chromium or Ardia profile.
enum BrowserLauncher {

    /// Open a URL in an arbitrary browser app bundle.
    static func open(_ url: URL, withAppAt appURL: URL, completion: ((Error?) -> Void)? = nil) {
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config) { _, error in
            completion?(error)
        }
    }

    /// The browser's app bundle, if installed.
    static func appURL(of browser: ChromiumBrowser) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID)
    }

    /// Open a URL in a browser with launch flags (`--profile-directory`,
    /// `--incognito`, `--private-window`, …).
    ///
    /// Flags are only honored as process arguments — `NSWorkspace.open(urls:…)`
    /// drops them — so this asks Launch Services to start the app with
    /// `OpenConfiguration.arguments`. `arguments` is ignored when opening URLs,
    /// so the URL goes on the argument list too, and a new instance is requested
    /// so a running browser actually receives them: Chromium and Firefox hand
    /// the arguments to their existing process and exit (ADR-0001).
    ///
    /// Direct builds launch this way. A `Process()` child would be the wrong
    /// shape: a cold-started browser would be BrowBro's child, so macOS would
    /// attribute its camera / microphone prompts to BrowBro, and it would inherit
    /// BrowBro's environment. Launch Services makes it a peer. The Mac App Store
    /// sandbox drops the arguments, so that build goes through the user-installed
    /// `LaunchHelper`.
    @MainActor
    static func open(_ url: URL, withAppAt appURL: URL, arguments flags: [String]) {
        #if APPSTORE
        openViaHelper(url, appAt: appURL, flags: flags)
        #else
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
        #endif
    }

    #if APPSTORE
    /// Sandbox-legal launch. The flags travel through `LaunchHelper`; if it isn't
    /// installed yet, this is the moment it matters, so ask now. Declining still
    /// delivers the link — in the browser's ordinary window — rather than dropping it.
    @MainActor
    private static func openViaHelper(_ url: URL, appAt appURL: URL, flags: [String]) {
        let arguments = flags + [url.absoluteString]
        if LaunchHelper.open(appAt: appURL, arguments: arguments) { return }
        if LaunchHelper.install(), LaunchHelper.open(appAt: appURL, arguments: arguments) { return }
        launchLog.info("no launch helper; opening \(appURL.lastPathComponent, privacy: .public) without flags")
        open(url, withAppAt: appURL)
    }
    #endif

    /// Launch a resolved target (browser, profile, or a Private Window variant)
    /// with a URL.
    @MainActor
    static func launch(_ target: LaunchTarget, url: URL) {
        // Last line of defense: the URL is about to become an argv entry.
        // Entry points already filter (AppDelegate, PickerController).
        guard LinkPolicy.isRoutable(url) else {
            launchLog.error("refusing to launch URL with unsupported scheme \(url.scheme ?? "none", privacy: .public)")
            return
        }
        #if !APPSTORE
        if case .ardiaProfile(let id) = target.kind {
            ArdiaLauncher.open(url, inProfile: id, appAt: target.appURL)
            return
        }
        #endif
        var flags: [String] = []
        if case .chromeProfile(let directory) = target.kind {
            flags.append("--profile-directory=\(directory)")
        }
        if let privateFlag = target.privateFlag {
            flags.append(privateFlag)
        }
        guard Preferences.openInCurrentSpace else { return open(url, target: target, flags: flags) }
        let profiles = profileCount(target.bundleID)
        #if APPSTORE
        let displayOnly = false  // No Automation in the sandbox.
        #else
        let displayOnly = Preferences.currentDisplayOnly
        #endif
        let active = SpaceWindows.activeDisplayFrame()
        let plan = SpaceWindows.plan(bundleID: target.bundleID, display: displayOnly ? active : nil, prefer: active, profiles: profiles)
        launchLog.log("\(target.id, privacy: .public): plan \(String(describing: plan), privacy: .public), profiles \(profiles, privacy: .public), display only \(displayOnly, privacy: .public), active display \(active.map { "\($0)" } ?? "none", privacy: .public)")
        if plan == .asIs { return open(url, target: target, flags: flags) }
        #if APPSTORE
        let flagsAllowed = LaunchHelper.isInstalled
        #else
        let flagsAllowed = true
        #endif
        func fallback(_ plan: SpaceWindows.Plan) {
            launchLog.log("\(target.id, privacy: .public): fallback for \(String(describing: plan), privacy: .public), \(flags.isEmpty ? "no flags" : "flags", privacy: .public)")
            if plan.opensNewWindow(linkHasFlags: !flags.isEmpty, flagsAllowed: flagsAllowed) {
                openNewWindow(url, target: target, flags: flags)
            } else {
                open(url, target: target, flags: flags)
            }
        }
        #if !APPSTORE
        // Scripts cannot pick a Chrome profile or a private window: those use flags.
        if flags.isEmpty, let family = BrowserScript.family(of: target.bundleID), let display = active,
           let pid = NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleID).first?.processIdentifier {
            scriptQueue.async {
                // Settings asks for Automation when the user turns the feature on; a link never asks.
                let allowed = BrowserScript.mayControl(target.bundleID, ask: false)
                let now = allowed
                    ? SpaceWindows.plan(bundleID: target.bundleID, display: displayOnly ? display : nil, prefer: display, profiles: profiles)
                    : plan
                var opened = false
                if allowed, now != .asIs {
                    do {
                        try BrowserScript(processIdentifier: pid, family: family).open(url, match: now.match, display: display)
                        opened = true
                    } catch {
                        launchLog.error("\(target.id, privacy: .public): script failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
                launchLog.log("\(target.id, privacy: .public): Automation \(allowed ? "allowed" : "not allowed", privacy: .public), plan now \(String(describing: now), privacy: .public), script \(opened ? "opened the link" : "not used or failed", privacy: .public)")
                if !opened { DispatchQueue.main.async { fallback(now) } }
            }
            return
        }
        #endif
        fallback(plan)
    }

    /// Opens a new window where the browser takes a flag for it, else as usual.
    @MainActor
    private static func openNewWindow(_ url: URL, target: LaunchTarget, flags: [String]) {
        open(url, target: target, flags: flags + [newWindowFlag(for: target)].compactMap { $0 })
    }

    @MainActor
    private static func open(_ url: URL, target: LaunchTarget, flags: [String]) {
        if flags.isEmpty {
            open(url, withAppAt: target.appURL)
        } else {
            open(url, withAppAt: target.appURL, arguments: flags)
        }
    }

    #if !APPSTORE
    /// Apple Events wait for the browser's reply: keep them off the main thread,
    /// one link at a time.
    private static let scriptQueue = DispatchQueue(label: "browbro.browser-script", qos: .userInitiated)
    #endif

    /// All profiles of a Chromium browser share one process, so `SpaceWindows`
    /// cannot tell whose window it sees. The number of profiles BrowBro reads
    /// (0 when it cannot read them, as for Chrome Beta or Opera); 1 for other browsers.
    @MainActor
    private static func profileCount(_ bundleID: String) -> Int {
        if let browser = ChromiumBrowser.withBundleID(bundleID) {
            return ChromeProfiles.load(from: ChromeAccess.localStateURL(browser)).count
        }
        // PrivateWindow lists the Chromium and the Firefox families.
        let flag = PrivateWindow.capability(for: bundleID)?.flag
        return flag == nil || flag == "--private-window" ? 1 : 0
    }

    /// The launch argument that opens a new window. Every Private-Window-capable
    /// browser (the Chromium and Firefox families) takes `--new-window`.
    private static func newWindowFlag(for target: LaunchTarget) -> String? {
        guard PrivateWindow.capability(for: target.bundleID) != nil else { return nil }
        // Firefox's --private-window takes the URL as its value and opens a window.
        // A second flag would open the link in a normal window.
        return target.privateFlag == "--private-window" ? nil : "--new-window"
    }
}
