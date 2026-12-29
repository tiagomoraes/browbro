#if !APPSTORE
import AppKit
import os

private let launchLog = Logger(subsystem: "cloud.tiagomoraes.browbro", category: "launch")

/// Opens a link in a specific Ardia profile. Ardia ignores Chromium's
/// `--profile-directory`, so this goes through Apple Events (ADR-0002).
@MainActor
enum ArdiaLauncher {
    static func open(_ url: URL, inProfile id: String, appAt appURL: URL) {
        if let running = NSRunningApplication
            .runningApplications(withBundleIdentifier: ArdiaProfiles.bundleID).first {
            // Open the tab before bringing Ardia forward, so it never flashes
            // the profile it was on.
            deliver(url, profile: id, to: running.processIdentifier, readyWithin: 2, appURL: appURL) {
                activate(appURL)
            }
        } else {
            activate(appURL) { pid in
                deliver(url, profile: id, to: pid, readyWithin: 20, appURL: appURL)
            }
        }
    }

    private static func activate(_ appURL: URL, then: (@MainActor (pid_t) -> Void)? = nil) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { app, error in
            if let error {
                launchLog.error("ardia launch failed: \(error.localizedDescription, privacy: .public)")
            }
            guard let pid = app?.processIdentifier else { return }
            Task { @MainActor in then?(pid) }
        }
    }

    private static func deliver(_ url: URL, profile id: String, to pid: pid_t,
                                readyWithin timeout: TimeInterval, appURL: URL,
                                then: (@MainActor () -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ardia = ArdiaScripting(processIdentifier: pid)
            let result = Result {
                try ardia.authorize()
                try ardia.waitForProfile(id, timeout: timeout)
                try ardia.open(url, inProfile: id)
            }
            Task { @MainActor in
                switch result {
                case .success:
                    launchLog.info("ardia profile launch profile=\(id, privacy: .public)")
                    then?()
                case .failure(let error):
                    launchLog.error("ardia profile launch failed: \(String(describing: error), privacy: .public)")
                    explain(error, url: url, appURL: appURL)
                }
            }
        }
    }

    /// Never fall back to another profile silently — say what happened and let
    /// the user decide where the link goes.
    private static func explain(_ error: Error, url: URL, appURL: URL) {
        let denied = error as? ArdiaScripting.Failure == .notAuthorized
        let alert = NSAlert()
        if denied {
            alert.messageText = "BrowBro isn’t allowed to control Ardia"
            alert.informativeText = "Opening a link in a specific profile needs it. In System Settings → Privacy & Security → Automation, turn on Ardia under BrowBro, then click the link again."
            alert.addButton(withTitle: "Open System Settings")
        } else {
            alert.messageText = "Couldn’t open the link in that Ardia profile"
            switch error as? ArdiaScripting.Failure {
            case .profileMissing: alert.informativeText = "Ardia doesn’t have that profile anymore, or didn’t finish starting."
            case .failed(_, let message?): alert.informativeText = message
            default: alert.informativeText = "Ardia didn’t respond."
            }
        }
        alert.addButton(withTitle: "Open in Ardia Anyway")
        alert.addButton(withTitle: "Cancel")

        NSApp.activate(ignoringOtherApps: true)
        let choice = alert.runModal()
        if denied, choice == .alertFirstButtonReturn {
            if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(settings)
            }
        } else if choice == (denied ? .alertSecondButtonReturn : .alertFirstButtonReturn) {
            BrowserLauncher.open(url, withAppAt: appURL)
        }
    }
}
#endif
