#if !APPSTORE
import Foundation
import os

/// Registers BrowBro's native messaging host with the Chromium browsers, so the
/// "BrowBro App Links" extension (`extension/`) can hand over links from
/// installed web app windows. The browsers never send links out of those windows.
/// Off by default: Settings → Web app links turns it on.
enum LinkHostInstaller {
    static let hostName = "cloud.tiagomoraes.browbro"
    static let helperName = "browbro-link-host"
    private static let logger = Logger(subsystem: "cloud.tiagomoraes.browbro", category: "link-host")

    /// IDs of the extension that may call the host.
    /// The unpacked build gets its ID from the `key` in `extension/manifest.json`.
    static let extensionIDs = ["bgppbdpkeegpijkmddkaoekjmpppgdbj"]

    /// Per-user browser data folders, below ~/Library/Application Support.
    /// Brave 157 reads Chrome's folder, so Brave also gets "Google/Chrome" (see `install`).
    static let browserFolders = [
        "Google/Chrome", "Google/Chrome Beta", "Google/Chrome Dev", "Google/Chrome Canary",
        "Chromium",
        "BraveSoftware/Brave-Browser", "BraveSoftware/Brave-Browser-Beta", "BraveSoftware/Brave-Browser-Nightly",
        "Microsoft Edge", "Microsoft Edge Beta", "Microsoft Edge Dev", "Microsoft Edge Canary",
        "Vivaldi",
    ]

    /// Writes the host manifest for each installed browser when Settings allows
    /// it, and otherwise removes the manifests that BrowBro wrote. It runs at
    /// every launch, so the manifest follows the app when it moves.
    static func sync(enabled: Bool = Preferences.webAppLinks) {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/\(helperName)")
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              FileManager.default.isExecutableFile(atPath: helper.path) || !enabled
        else { return }
        sync(enabled: enabled, helper: helper, support: support)
    }

    static func sync(enabled: Bool, helper: URL, support: URL) {
        let fm = FileManager.default
        guard let manifest = try? JSONSerialization.data(withJSONObject: [
            "name": hostName,
            "description": "BrowBro link handler",
            "path": helper.path,
            "type": "stdio",
            "allowed_origins": extensionIDs.map { "chrome-extension://\($0)/" },
        ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return }
        for folder in browserFolders {
            let browser = support.appendingPathComponent(folder, isDirectory: true)
            let file = browser.appendingPathComponent("NativeMessagingHosts/\(hostName).json")
            guard enabled else {
                guard writtenByBrowBro(file) else { continue }
                do {
                    try fm.removeItem(at: file)
                    logger.log("removed \(file.path, privacy: .public)")
                } catch {
                    logger.error("cannot remove \(file.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
                continue
            }
            let brave = folder == "Google/Chrome" && fm.fileExists(atPath: support.appendingPathComponent("BraveSoftware").path)
            guard brave || fm.fileExists(atPath: browser.path) else { continue }
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try manifest.write(to: file, options: .atomic)
                logger.log("wrote \(file.path, privacy: .public)")
            } catch {
                logger.error("cannot write \(file.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// A manifest with our host name whose helper is inside an app, as `sync` writes it.
    /// A manifest that points somewhere else belongs to someone else: it stays.
    static func writtenByBrowBro(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["name"] as? String == hostName,
              let path = json["path"] as? String
        else { return false }
        return path.hasSuffix(".app/Contents/MacOS/\(helperName)")
    }
}
#endif
