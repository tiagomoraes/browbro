import AppKit
import os

private let accessLog = Logger(subsystem: "cloud.tiagomoraes.browbro", category: "access")

/// Gates access to a Chromium browser's (TCC-protected) data folder and helps the
/// user grant it — scoped to just that folder, never Full Disk Access.
///
/// The Mac App Store build runs in the App Sandbox, so `homeDirectoryForCurrentUser`
/// is the container, not the real home. Access therefore goes through:
///   1. a security-scoped bookmark of the folder the user picked in an open panel
///      (required in the sandbox; survives relaunch), one per browser
///   2. the real home directory reconstructed via `getpwuid`
///      (`ChromiumBrowser.realHome`; enough outside the sandbox once TCC has been granted)
@MainActor
enum ChromeAccess {
    /// Chrome keeps its original key, so an existing grant survives the update.
    private static func bookmarkKey(_ browser: ChromiumBrowser) -> String {
        browser == .chrome ? "chromeSupportFolderBookmark" : "\(browser.bundleID).supportFolderBookmark"
    }

    /// The data folders we currently have access to, by bundle id, for each
    /// bookmark resolved this session. Prefer these over reconstructing the path.
    private static var scopedFolders: [String: URL] = [:]

    /// The one security-scoped URL per browser this process is accessing: the
    /// resolved bookmark, or what the open panel returned (which may be the
    /// parent of the scoped folder). See `hold(_:for:)`.
    private static var accessedURLs: [String: URL] = [:]

    /// How a grant attempt ended, for Settings to explain.
    enum GrantResult: Equatable {
        case granted
        case cancelled
        /// The user picked a folder that isn't the browser's data folder
        /// (e.g. "Chrome Beta"); carries its name for the message.
        case wrongFolder(name: String)
        /// The right folder, but `Local State` still can't be read.
        case unreadable
    }

    /// The Chromium browsers that are installed, in `ChromiumBrowser.all` order.
    static var installedBrowsers: [ChromiumBrowser] {
        ChromiumBrowser.all.filter { BrowserLauncher.appURL(of: $0) != nil }
    }

    static func localStateURL(_ browser: ChromiumBrowser) -> URL {
        (scopedFolders[browser.bundleID] ?? browser.dataFolder()).appendingPathComponent("Local State")
    }

    /// True only if we can actually read Local State (i.e. access is granted).
    static func canReadLocalState(_ browser: ChromiumBrowser) -> Bool {
        guard BrowserLauncher.appURL(of: browser) != nil else { return false }
        restorePersistedAccess(to: browser)
        return (try? Data(contentsOf: localStateURL(browser))) != nil
    }

    /// Re-establish sandbox access to every browser's data folder.
    static func restorePersistedAccess() {
        ChromiumBrowser.all.forEach(restorePersistedAccess(to:))
    }

    /// Re-establish sandbox access from a previously saved bookmark. Safe to call
    /// more than once; no-ops when a scoped folder is already live or no bookmark
    /// exists. Unsandboxed launches still work off the real-home path if this
    /// fails (TCC is independent of bookmarks).
    static func restorePersistedAccess(to browser: ChromiumBrowser) {
        guard scopedFolders[browser.bundleID] == nil else { return }
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey(browser)) else {
            accessLog.debug("no \(browser.label, privacy: .public) folder bookmark to restore")
            return
        }
        var stale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale)
            // Earlier builds accepted any folder holding a Local State; a saved
            // grant of "Chrome Beta" must not keep feeding stable Chrome.
            guard browser.isDataFolder(url) else {
                accessLog.error("dropping \(browser.label, privacy: .public) folder bookmark that isn't its data folder")
                UserDefaults.standard.removeObject(forKey: bookmarkKey(browser))
                return
            }
            // Adopt the folder either way so this runs once per session: a
            // refused scope simply leaves Local State unreadable, and Settings
            // offers the grant again.
            scopedFolders[browser.bundleID] = url
            if url.startAccessingSecurityScopedResource() {
                hold(url, for: browser)
                accessLog.info("restored \(browser.label, privacy: .public) folder access from bookmark")
            } else {
                accessLog.info("\(browser.label, privacy: .public) folder bookmark resolved, but no security scope was granted")
            }
            if stale { saveBookmark(for: url, of: browser) }
        } catch {
            accessLog.error("couldn't resolve \(browser.label, privacy: .public) folder bookmark: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Ask the user to grant access to *just* the browser's data folder via an open panel.
    static func requestAccess(to browser: ChromiumBrowser) -> GrantResult {
        let dataFolder = browser.dataFolder()
        let panel = NSOpenPanel()
        panel.message = "Select your \(browser.label) folder (“\(dataFolder.lastPathComponent)”) so BrowBro can read your profile list. This grants access to only this folder — not your whole disk."
        panel.prompt = "Grant Access"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        // Open at the parent folder so the data folder is right there to pick.
        // The open panel is out-of-process, so it can see the real home even in the sandbox.
        panel.directoryURL = dataFolder.deletingLastPathComponent()

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }

        // The panel's grant is a security scope on exactly what was picked;
        // it must be balanced with a stop whether or not we keep it.
        let started = url.startAccessingSecurityScopedResource()
        guard let folder = browser.resolveDataFolder(from: url) else {
            if started { url.stopAccessingSecurityScopedResource() }
            accessLog.notice("refused \(browser.label, privacy: .public) folder grant: \(url.path, privacy: .private(mask: .hash)) is not its data folder")
            return .wrongFolder(name: url.lastPathComponent)
        }
        if started { hold(url, for: browser) }
        scopedFolders[browser.bundleID] = folder
        saveBookmark(for: folder, of: browser)
        return canReadLocalState(browser) ? .granted : .unreadable
    }

    /// Fallback only: Full Disk Access (broader). Used if scoped access is refused.
    /// Hidden from the Mac App Store binary — review treats FDA as overreach when
    /// an open panel already covers the browser's folder.
    static func openFullDiskAccessSettings() {
        #if APPSTORE
        return
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    /// Keep exactly one security scope open per browser — the newest. Every
    /// successful `startAccessingSecurityScopedResource` needs a matching stop, or
    /// each re-grant leaks a sandbox extension for the life of the process.
    private static func hold(_ url: URL, for browser: ChromiumBrowser) {
        accessedURLs[browser.bundleID]?.stopAccessingSecurityScopedResource()
        accessedURLs[browser.bundleID] = url
    }

    /// Persist the grant, read-only: BrowBro never writes to a browser's folder. (The
    /// sandbox's read-write entitlement is there for the launch helper's save panel.)
    private static func saveBookmark(for folder: URL, of browser: ChromiumBrowser) {
        do {
            let data = try folder.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil,
                relativeTo: nil)
            UserDefaults.standard.set(data, forKey: bookmarkKey(browser))
        } catch {
            // Unsandboxed: TCC still lets us read the real-home path next launch.
            // Sandboxed: the next launch will ask again. Either way, this session works.
            accessLog.error("couldn't save \(browser.label, privacy: .public) folder bookmark: \(error.localizedDescription, privacy: .public)")
        }
    }
}
