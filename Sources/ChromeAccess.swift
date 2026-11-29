import AppKit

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
    /// The data folders we currently have access to, by bundle id, for each
    /// bookmark resolved this session. Prefer these over the real-home path.
    private static var scopedFolders: [String: URL] = [:]

    /// Chrome keeps its original key, so an existing grant survives the update.
    private static func bookmarkKey(_ browser: ChromiumBrowser) -> String {
        browser == .chrome ? "chromeSupportFolderBookmark" : "\(browser.bundleID).supportFolderBookmark"
    }

    /// The Chromium browsers that are installed, in `ChromiumBrowser.all` order.
    static var installedBrowsers: [ChromiumBrowser] {
        ChromiumBrowser.all.filter { BrowserLauncher.appURL(of: $0) != nil }
    }

    static func localStateURL(_ browser: ChromiumBrowser) -> URL {
        (scopedFolders[browser.bundleID] ?? browser.dataFolder).appendingPathComponent("Local State")
    }

    /// True only if we can actually read Local State (i.e. access is granted).
    static func canReadLocalState(_ browser: ChromiumBrowser) -> Bool {
        guard BrowserLauncher.appURL(of: browser) != nil else { return false }
        restorePersistedAccess()
        return (try? Data(contentsOf: localStateURL(browser))) != nil
    }

    /// Re-establish sandbox access from previously saved bookmarks. Safe to call
    /// more than once; skips a browser whose scoped folder is already live or that
    /// has no bookmark. Unsandboxed launches still work off the real-home path if
    /// this fails (TCC is independent of bookmarks).
    static func restorePersistedAccess() {
        for browser in ChromiumBrowser.all where scopedFolders[browser.bundleID] == nil {
            guard let data = UserDefaults.standard.data(forKey: bookmarkKey(browser)) else { continue }
            var stale = false
            guard let url = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale),
                url.startAccessingSecurityScopedResource() else { continue }
            scopedFolders[browser.bundleID] = url
            if stale { persist(url, for: browser) }
        }
    }

    /// Ask the user to grant access to *just* the browser's data folder via an open panel.
    /// Returns true if Local State became readable afterwards.
    @discardableResult
    static func requestAccess(_ browser: ChromiumBrowser) -> Bool {
        let folder = browser.dataFolder
        let panel = NSOpenPanel()
        panel.message = "Select your \(browser.label) folder (“\(folder.lastPathComponent)”) so BrowBro can read your profile list. This grants access to only this folder — not your whole disk."
        panel.prompt = "Grant Access"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        // Open at the parent folder so the data folder is right there to pick.
        // The open panel is out-of-process, so it can see the real home even in the sandbox.
        panel.directoryURL = folder.deletingLastPathComponent()

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return false }

        _ = url.startAccessingSecurityScopedResource()
        guard let picked = resolveDataFolder(from: url, for: browser) else { return false }
        persist(picked, for: browser)
        return canReadLocalState(browser)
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

    /// The selected URL is the data folder if it contains `Local State`, or its
    /// child (e.g. `Chrome` in `Google`) if the user picked the parent.
    private static func resolveDataFolder(from url: URL, for browser: ChromiumBrowser) -> URL? {
        let fm = FileManager.default
        if fm.isReadableFile(atPath: url.appendingPathComponent("Local State").path) {
            return url
        }
        let nested = url.appendingPathComponent(browser.dataFolder.lastPathComponent, isDirectory: true)
        if fm.isReadableFile(atPath: nested.appendingPathComponent("Local State").path) {
            return nested
        }
        return nil
    }

    private static func persist(_ folder: URL, for browser: ChromiumBrowser) {
        if let previous = scopedFolders[browser.bundleID], previous != folder {
            previous.stopAccessingSecurityScopedResource()
        }
        scopedFolders[browser.bundleID] = folder
        do {
            let data = try folder.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil)
            UserDefaults.standard.set(data, forKey: bookmarkKey(browser))
        } catch {
            // Unsandboxed: TCC still lets us read the real-home path next launch.
            // Sandboxed: the next launch will ask again. Either way, this session works.
        }
    }
}
