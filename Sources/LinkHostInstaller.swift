#if !APPSTORE
import Foundation
import os

/// Registers BrowBro's native messaging host with the Chromium browsers, so the
/// "BrowBro App Links" extension (`extension/`) can hand over links from
/// installed web app windows. The browsers never send links out of those windows.
enum LinkHostInstaller {
    static let hostName = "cloud.tiagomoraes.browbro"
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

    /// Writes the host manifest for each installed browser. It runs at every
    /// launch, so the manifest follows the app when it moves.
    static func install() {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/browbro-link-host")
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: helper.path),
              let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let manifest = try? JSONSerialization.data(withJSONObject: [
                  "name": hostName,
                  "description": "BrowBro link handler",
                  "path": helper.path,
                  "type": "stdio",
                  "allowed_origins": extensionIDs.map { "chrome-extension://\($0)/" },
              ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return }
        for folder in browserFolders {
            let browser = support.appendingPathComponent(folder, isDirectory: true)
            let brave = folder == "Google/Chrome" && fm.fileExists(atPath: support.appendingPathComponent("BraveSoftware").path)
            guard brave || fm.fileExists(atPath: browser.path) else { continue }
            let hosts = browser.appendingPathComponent("NativeMessagingHosts", isDirectory: true)
            try? fm.createDirectory(at: hosts, withIntermediateDirectories: true)
            let file = hosts.appendingPathComponent("\(hostName).json")
            do {
                try manifest.write(to: file, options: .atomic)
                logger.log("wrote \(file.path, privacy: .public)")
            } catch {
                logger.error("cannot write \(file.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
#endif
