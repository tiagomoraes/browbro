import AppKit
import os

// Native messaging host for the "BrowBro App Links" browser extension.
// The browser starts it per message: stdin and stdout carry one message each,
// a 4-byte length in native byte order, then UTF-8 JSON.
// Request: {"url": "https://…"}. Reply: {"ok": true|false}.
// It opens http and https URLs with the BrowBro.app that contains it, so the
// link goes through BrowBro's normal link handling.

// Log lines: `log show --last 10m --info --predicate 'subsystem == "cloud.tiagomoraes.browbro"'`.
let logger = Logger(subsystem: "cloud.tiagomoraes.browbro", category: "link-host")

func reply(_ ok: Bool, _ why: String) -> Never {
    logger.log("\(ok ? "opened" : "refused", privacy: .public): \(why, privacy: .public)")
    let body = Data(#"{"ok":\#(ok)}"#.utf8)
    var length = UInt32(body.count)
    FileHandle.standardOutput.write(Data(bytes: &length, count: 4) + body)
    exit(ok ? 0 : 1)
}

logger.log("started by \(CommandLine.arguments.dropFirst().first ?? "(no caller)", privacy: .public)")
let header = FileHandle.standardInput.readData(ofLength: 4)
guard header.count == 4 else { reply(false, "no message") }
let length = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
guard length <= 64 * 1024 else { reply(false, "message too long") }
let body = FileHandle.standardInput.readData(ofLength: Int(length))
guard
    body.count == Int(length),
    let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
    let string = message["url"] as? String,
    let url = URL(string: string),
    let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
else { reply(false, "not an http(s) URL message") }

// This file is BrowBro.app/Contents/MacOS/browbro-link-host.
let app = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
guard app.pathExtension == "app" else { reply(false, "not inside an app: \(app.path)") }

NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
    reply(error == nil, "\(url.host ?? "?") with \(app.path)\(error.map { ": \($0.localizedDescription)" } ?? "")")
}
dispatchMain()
