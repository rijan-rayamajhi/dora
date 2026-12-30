import AppKit

/// Knows when the owner is using the mouse or keyboard, so Dora can give way.
/// It only notes when something happened and where a click was, never which key.
final class Human {
    static let shared = Human()
    enum Kind { case move, act }
    private let lock = NSLock()
    private var movedAt = Date.distantPast, actedAt = Date.distantPast, travelled = 0.0, travelFrom = Date.distantPast, clicked: (at: Date, point: CGPoint)?, tap: CFMachPort?
    /// Tests: events carrying this mark count as the owner's.
    static let mark: Int64 = 0xED17
    static let pretend = testArgs.contains("--pretend")
    var trace: ((CGEventType, Int64) -> Void)?
    private(set) var working = false

    func start() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        var kinds: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseDown, .rightMouseDown, .scrollWheel]
        if CGPreflightListenEventAccess() { kinds.append(.keyDown) } // never makes macOS ask for a new permission
        let mask = kinds.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, type, e, me in
            let h = Unmanaged<Human>.fromOpaque(me!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let t = h.tap { CGEvent.tapEnable(tap: t, enable: true) } } else { h.saw(type, e) }
            return Unmanaged.passUnretained(e)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = t; working = true
        let th = Thread { let s = CFMachPortCreateRunLoopSource(nil, t, 0); CFRunLoopAddSource(CFRunLoopGetCurrent(), s, .commonModes); CGEvent.tapEnable(tap: t, enable: true); CFRunLoopRun() }
        th.qualityOfService = .userInteractive; th.start()
    }
    private func saw(_ type: CGEventType, _ e: CGEvent) {
        let pid = e.getIntegerValueField(.eventSourceUnixProcessID); trace?(type, pid)
        // Real devices have no sending program; Dora's own clicks, dictation tools and scripts do.
        guard pid == 0 || (Human.pretend && e.getIntegerValueField(.eventSourceUserData) == Human.mark) else { return }
        let now = Date()
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            // A bump of the table is not taking over.
            let d = hypot(e.getDoubleValueField(.mouseEventDeltaX), e.getDoubleValueField(.mouseEventDeltaY))
            lock.withLock { if now.timeIntervalSince(travelFrom) > 0.6 { travelFrom = now; travelled = 0 }; travelled += d; if travelled >= 25 { movedAt = now } }
        case .leftMouseDown, .rightMouseDown:
            if Human.overEdith(e.location) { return } // her own Yes button or bubble
            lock.withLock { actedAt = now; clicked = (now, e.location) }
        case .keyDown:
            if e.flags.contains(.maskControl) && e.flags.contains(.maskAlternate) { return } // her own shortcuts
            if Human.typingToEdith() { return }
            lock.withLock { actedAt = now }
        default: lock.withLock { actedAt = now }
        }
    }
    private static func windows() -> [[String: Any]] { CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] }
    private static func mine(_ w: [String: Any]) -> Bool { NSRunningApplication(processIdentifier: w[kCGWindowOwnerPID as String] as? Int32 ?? 0)?.bundleIdentifier == Hands.me }
    private static func overEdith(_ p: CGPoint) -> Bool {
        windows().contains { w in guard (w[kCGWindowName as String] as? String) != Pointer.name, let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { return false }; return r.contains(p) && mine(w) }
    }
    /// Her typing bar is open: a taller key window of hers has the keyboard. The app keeps this up to date for the tools.
    private static func typingToEdith() -> Bool { FileManager.default.fileExists(atPath: typingFlag.path) }
    static let typingFlag = Store.dir.appendingPathComponent(".typing")

    var last: Date { lock.withLock { max(movedAt, actedAt) } }
    /// Moving only delays her; a click, a key or scrolling may have changed the screen.
    func acted(since t: Date) -> Bool { lock.withLock { actedAt > t } }
    func click(since t: Date) -> CGPoint? { lock.withLock { clicked.flatMap { $0.at > t ? $0.point : nil } } }
    func busy(_ s: Double = 1.2) -> Bool { Date().timeIntervalSince(last) < s }
    /// Waits until the owner has let go for a moment. False if they are still busy after `limit` seconds.
    func giveWay(limit: Double = 60) -> Bool {
        let end = Date().addingTimeInterval(limit); while busy() { if Date() > end { return false }; Thread.sleep(forTimeInterval: 0.1) }; return true
    }
}
