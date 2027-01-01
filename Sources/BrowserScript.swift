#if !APPSTORE
import Foundation
import CoreGraphics
import CoreServices
import os

private let launchLog = Logger(subsystem: "cloud.tiagomoraes.browbro", category: "launch")

/// Opens a link in a chosen browser window through Apple Events (Automation).
/// BrowBro asks for Automation only when the user turns on "Open the link on a
/// currently visible Space" or "Only on the current display".
/// Events are built as descriptors rather than AppleScript source, as in
/// `ArdiaScripting` (ADR-0002): the link is always data, and the events may be
/// sent from any thread. Every call blocks on the browser's reply: stay off the main thread.
/// Direct build only: the Mac App Store sandbox does not script other apps.
struct BrowserScript {
    enum Family { case chromium, safari }

    /// Browsers with a window scripting dictionary. Firefox has none.
    static func family(of bundleID: String) -> Family? {
        switch bundleID {
        case "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary",
             "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi":
            .chromium
        case "com.apple.Safari":
            .safari
        default:
            nil
        }
    }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!

    /// True when BrowBro may send Apple Events to the running browser. With
    /// `ask`, macOS shows the consent prompt if the user has not answered yet.
    /// Blocks while the prompt is open: call it off the main thread.
    static func mayControl(_ bundleID: String, ask: Bool) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask) == noErr
    }

    /// A browser window as its scripting dictionary shows it.
    struct Window: Equatable {
        /// Chromium window ids are text, Safari's are numbers.
        let id: String
        /// Top-left global coordinates, as the window list.
        let bounds: CGRect
        /// False for an incognito (private) window.
        let normal: Bool
    }

    /// The window to open the link in: the one window with bounds `match`, if it
    /// is a normal window. Two windows with the same bounds (for example on two
    /// Spaces) cannot be told apart: then none, and a new window opens.
    static func pick(_ windows: [Window], match: CGRect?) -> String? {
        let same = windows.filter { $0.bounds == match }
        return same.count == 1 && same[0].normal ? same[0].id : nil
    }

    let family: Family
    private let target: NSAppleEventDescriptor
    /// Sends an event and returns the reply. The self-check replaces it.
    var sendEvent: (NSAppleEventDescriptor) throws -> NSAppleEventDescriptor = {
        try $0.sendEvent(options: [.waitForReply, .neverInteract], timeout: 10)
    }

    init(processIdentifier: pid_t, family: Family) {
        self.family = family
        target = NSAppleEventDescriptor(processIdentifier: processIdentifier)
    }

    /// Opens `url` in the window that `pick` chooses for `match`, or else in a
    /// new window that fills `display`. Rects use top-left global coordinates.
    /// Throws only when the link is not delivered: the caller then opens it another way.
    func open(_ url: URL, match: CGRect?, display: CGRect) throws {
        let link = NSAppleEventDescriptor(string: url.absoluteString)
        let chromium = family == .chromium
        if let id = Self.pick(try windows(), match: match), let window = try confirmed(id, match: match) {
            let tabs = Self.object(chromium ? "CrTb" : "bTab", form: "indx", Self.every, from: window)
            // The tab is made with the link in it: the link is delivered, also with no reference back.
            var tab: NSAppleEventDescriptor?
            guard try delivered({ tab = try make(chromium ? "CrTb" : "bTab", at: tabs, with: [chromium ? "URL " : "pURL": link]) })
            else { return }
            if !chromium {
                afterDelivery("select the tab") {
                    guard let tab else { throw Self.noReference }
                    try set(Self.property("cTab", of: window), to: tab)
                }
            }
            afterDelivery("raise the window") { try set(Self.property("pidx", of: window), to: NSAppleEventDescriptor(int32: 1)) }
        } else if chromium {
            guard let window = try make("cwin", at: nil, with: [:]) else { throw Self.noReference }
            do {
                guard try delivered({ try set(Self.property("URL ", of: Self.property("acTa", of: window)), to: link) })
                else { return }
            } catch {
                // The caller opens the link: close the empty window.
                _ = try? send("core", "clos", ["----": window])
                throw error
            }
            afterDelivery("place the window") { try set(Self.property("pbnd", of: window), to: Self.list(display)) }
        } else {
            guard try delivered({ _ = try make("docu", at: nil, with: ["pURL": link]) }) else { return }
            afterDelivery("place the window") {
                try set(Self.property("pbnd", of: Self.object("cwin", form: "indx", NSAppleEventDescriptor(int32: 1))),
                        to: Self.list(display))
            }
        }
        afterDelivery("activate") { try send("misc", "actv", [:]) }
    }

    /// Sends the event that carries the link. False when it timed out: the browser
    /// can still run it, so it counts as delivered and the caller does not open the
    /// link a second time (a browser that never runs it loses the link). Any other
    /// error means not delivered: it throws, and the caller opens the link.
    private func delivered(_ send: () throws -> Void) throws -> Bool {
        do {
            try send()
            return true
        } catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == Int(errAETimeout) {
            launchLog.error("script: the link event timed out; counted as delivered, no more steps")
            return false
        }
    }

    /// The window with `id`, if its own bounds are `match` and it is a normal
    /// window. The list in `windows()` comes from separate events: a window that
    /// comes to the front between them can get another window's bounds and mode.
    private func confirmed(_ id: String, match: CGRect?) throws -> NSAppleEventDescriptor? {
        let chromium = family == .chromium
        let key = chromium ? NSAppleEventDescriptor(string: id) : NSAppleEventDescriptor(int32: Int32(id) ?? 0)
        let window = Self.object("cwin", form: "ID  ", key)
        guard let bounds = try getOne(Self.property("pbnd", of: window)).flatMap(Self.rect), bounds == match else { return nil }
        if chromium, try getOne(Self.property("mode", of: window))?.stringValue != "normal" { return nil }
        return window
    }

    /// Runs a step after the link is delivered. It logs an error and does not
    /// throw: the caller would open the link a second time.
    private func afterDelivery(_ step: String, _ run: () throws -> Void) {
        do {
            try run()
        } catch {
            launchLog.error("script: link delivered, could not \(step, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private static let noReference = NSError(domain: NSOSStatusErrorDomain, code: Int(errAEEventFailed),
                                             userInfo: [NSLocalizedDescriptionKey: "no reference to the new element"])

    /// Every window, front to back. Safari windows have no mode: they count as normal.
    func windows() throws -> [Window] {
        let every = Self.object("cwin", form: "indx", Self.every)
        let ids = try get(Self.property("ID  ", of: every)).map { $0.stringValue ?? "" }
        let bounds = try get(Self.property("pbnd", of: every)).map(Self.rect)
        let modes = family == .chromium ? try get(Self.property("mode", of: every)).map(\.stringValue) : nil
        guard bounds.count == ids.count, modes.map({ $0.count == ids.count }) ?? true else { return [] }
        return ids.indices.compactMap { i in
            bounds[i].map { Window(id: ids[i], bounds: $0, normal: modes?[i] == nil || modes?[i] == "normal") }
        }
    }

    // MARK: Apple Events

    private func get(_ object: NSAppleEventDescriptor) throws -> [NSAppleEventDescriptor] {
        let reply = try send("core", "getd", ["----": object])
        guard let list = reply.paramDescriptor(forKeyword: Self.code("----")), list.numberOfItems > 0 else { return [] }
        return (1...list.numberOfItems).compactMap { list.atIndex($0) }
    }

    private func getOne(_ object: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor? {
        try send("core", "getd", ["----": object]).paramDescriptor(forKeyword: Self.code("----"))
    }

    private func set(_ object: NSAppleEventDescriptor, to value: NSAppleEventDescriptor) throws {
        try send("core", "setd", ["----": object, "data": value])
    }

    /// Makes an element; `at` is the element list it goes to the end of.
    /// Nil when the browser made it but sent no reference to it.
    private func make(_ type: String, at elements: NSAppleEventDescriptor?,
                      with properties: [String: NSAppleEventDescriptor]) throws -> NSAppleEventDescriptor? {
        var parameters: [String: NSAppleEventDescriptor?] = [
            "kocl": NSAppleEventDescriptor(typeCode: Self.code(type)), "prdt": Self.record(properties)]
        if let elements {
            parameters["insh"] = .some(Self.record([
                "kobj": elements, "kpos": NSAppleEventDescriptor(enumCode: Self.code("end ")),
            ]).coerce(toDescriptorType: typeInsertionLoc))
        }
        return try send("core", "crel", parameters).paramDescriptor(forKeyword: Self.code("----"))
    }

    @discardableResult
    private func send(_ eventClass: String, _ eventID: String,
                      _ parameters: [String: NSAppleEventDescriptor?]) throws -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: Self.code(eventClass), eventID: Self.code(eventID), targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        for (key, value) in parameters {
            guard let value else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(errAECoercionFail)) }
            event.setParam(value, forKeyword: Self.code(key))
        }
        let reply = try sendEvent(event)
        if let status = reply.paramDescriptor(forKeyword: Self.code("errn"))?.int32Value, status != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: reply.paramDescriptor(forKeyword: Self.code("errs"))?.stringValue ?? ""])
        }
        return reply
    }

    /// `every <element>`
    private static let every: NSAppleEventDescriptor = {
        var all = code("all ")
        return NSAppleEventDescriptor(descriptorType: typeAbsoluteOrdinal, bytes: &all, length: 4)!
    }()

    /// `<type> <form> <key> of <container>`, for example `window id 7`.
    private static func object(_ type: String, form: String, _ key: NSAppleEventDescriptor,
                               from container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        record([
            "want": NSAppleEventDescriptor(typeCode: code(type)),
            "form": NSAppleEventDescriptor(enumCode: code(form)),
            "seld": key,
            "from": container,
        ]).coerce(toDescriptorType: typeObjectSpecifier) ?? .null()
    }

    private static func property(_ name: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        object("prop", form: "prop", NSAppleEventDescriptor(typeCode: code(name)), from: container)
    }

    private static func record(_ fields: [String: NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        for (key, value) in fields { record.setDescriptor(value, forKeyword: code(key)) }
        return record
    }

    /// AppleScript bounds: {left, top, right, bottom}.
    static func list(_ rect: CGRect) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for value in [rect.minX, rect.minY, rect.maxX, rect.maxY] {
            list.insert(NSAppleEventDescriptor(int32: Int32(value)), at: 0)
        }
        return list
    }

    /// Bounds from a reply: a QuickDraw rectangle (top, left, bottom, right) or a
    /// {left, top, right, bottom} list.
    static func rect(_ bounds: NSAppleEventDescriptor) -> CGRect? {
        if bounds.descriptorType == typeQDRectangle, bounds.data.count == 8 {
            let v = bounds.data.withUnsafeBytes { raw in (0..<4).map { CGFloat(raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) } }
            return CGRect(x: v[1], y: v[0], width: v[3] - v[1], height: v[2] - v[0])
        }
        guard bounds.descriptorType == typeAEList, bounds.numberOfItems == 4 else { return nil }
        let v = (1...4).map { CGFloat(bounds.atIndex($0)?.int32Value ?? 0) }
        return CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1])
    }

    private static func code(_ characters: String) -> FourCharCode {
        characters.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
#endif
