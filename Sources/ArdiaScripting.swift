#if !APPSTORE
import AppKit

/// Drives a running Ardia through its AppleScript dictionary (`Ardia.sdef`).
///
/// Events are built as descriptors rather than AppleScript source, so a link's
/// text is always data and never parsed as script. Every call blocks — on the
/// reply, and on macOS's consent dialog the first time — so stay off the main thread.
struct ArdiaScripting {
    enum Failure: Error, Equatable {
        case notAuthorized
        case profileMissing
        case failed(code: Int, message: String?)
    }

    private let target: NSAppleEventDescriptor

    init(processIdentifier: pid_t) {
        target = NSAppleEventDescriptor(processIdentifier: processIdentifier)
    }

    /// Whether BrowBro may control Ardia, asking the user if they haven't said yet.
    func authorize() throws {
        let status = AEDeterminePermissionToAutomateTarget(
            target.aeDesc, typeWildCard, typeWildCard, true)
        if status == errAEEventNotPermitted { throw Failure.notAuthorized }
        guard status == noErr else { throw Failure.failed(code: Int(status), message: nil) }
    }

    /// Wait until Ardia answers scripts and lists the profile. A launching Ardia
    /// reports no profiles until its session is restored.
    func waitForProfile(_ id: String, timeout: TimeInterval) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let reply = try? send("core", "doex", ["----": profile(id)])
            if reply?.paramDescriptor(forKeyword: code("----"))?.booleanValue == true { return }
            guard Date() < deadline else { throw Failure.profileMissing }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    /// Open the URL as a tab of the profile: in the front window when it can show
    /// the profile, else (no window, or a private one in front) in a new window.
    func open(_ url: URL, inProfile id: String) throws {
        let link = NSAppleEventDescriptor(string: url.absoluteString)
        do {
            try send("DiaT", "abFc", ["----": profile(id)])                  // focus
        } catch Failure.failed {
            try make("cwin", with: ["URL ": link, "acPr": profile(id)])      // active profile
            return
        }
        try make("DiaT", with: ["URL ": link])
    }

    private func make(_ type: String, with properties: [String: NSAppleEventDescriptor]) throws {
        try send("core", "crel", [
            "kocl": NSAppleEventDescriptor(typeCode: code(type)),
            "prdt": record(properties),
        ])
    }

    /// `profile id "<id>"`
    private func profile(_ id: String) -> NSAppleEventDescriptor {
        record([
            "want": NSAppleEventDescriptor(typeCode: code("DiaP")),
            "form": NSAppleEventDescriptor(enumCode: code("ID  ")),
            "seld": NSAppleEventDescriptor(string: id),
            "from": .null(),
        ]).coerce(toDescriptorType: typeObjectSpecifier) ?? .null()
    }

    private func record(_ fields: [String: NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        for (key, value) in fields { record.setDescriptor(value, forKeyword: code(key)) }
        return record
    }

    @discardableResult
    private func send(_ eventClass: String, _ eventID: String,
                      _ parameters: [String: NSAppleEventDescriptor]) throws -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: code(eventClass), eventID: code(eventID), targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        for (key, value) in parameters { event.setParam(value, forKeyword: code(key)) }

        let reply: NSAppleEventDescriptor
        do {
            // Ardia gives up on its own side after 20s; outlast that.
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 25)
        } catch {
            let status = (error as NSError).code
            throw status == Int(errAEEventNotPermitted)
                ? Failure.notAuthorized : Failure.failed(code: status, message: nil)
        }
        if let status = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, status != 0 {
            throw Failure.failed(code: Int(status),
                                 message: reply.paramDescriptor(forKeyword: code("errs"))?.stringValue)
        }
        return reply
    }

    private func code(_ characters: String) -> FourCharCode {
        characters.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
#endif
