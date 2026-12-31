import AppKit

/// What was asked for on the command line. The installed app has no test commands, so other programs cannot use them.
#if TESTS
let testArgs = CommandLine.arguments
#else
let testArgs: [String] = []
#endif

/// Patterns are prepared once and kept; preparing them again for every word heard is slow.
enum Pattern {
    private static let lock = NSLock()
    private static var made: [String: NSRegularExpression] = [:]
    static func get(_ p: String) -> NSRegularExpression? {
        lock.lock(); defer { lock.unlock() }
        if let r = made[p] { return r }
        guard let r = try? NSRegularExpression(pattern: p, options: .caseInsensitive) else { return nil }
        if made.count > 600 { made = [:] }; made[p] = r; return r
    }
    static func match(_ p: String, _ t: String) -> Bool { get(p)?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
}

enum Mac {
    /// The screen is locked, or another account is using the Mac. Then she neither listens, speaks nor acts.
    static var locked: Bool {
        guard let s = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return s["CGSSessionScreenIsLocked"] as? Bool == true || s[kCGSessionOnConsoleKey as String] as? Bool == false
    }
    /// True when Dora's own app is among the programs that started this one.
    static var startedByDora: Bool {
        func path(_ p: pid_t) -> String { var b = [CChar](repeating: 0, count: 4096); return proc_pidpath(p, &b, 4096) > 0 ? String(cString: b) : "" }
        let me = path(getpid()); var p = getppid()
        for _ in 0..<6 {
            if p <= 1 { return false }; if !me.isEmpty, path(p) == me { return true }
            var i = proc_bsdinfo(); guard proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return false }; p = pid_t(i.pbi_ppid)
        }
        return false
    }
}

/// Her name before Dora. Only used so that a Mac with that version keeps her memory, voices and settings.
enum Before {
    static let name = "Edith", app = "local.edith.app", song = "Edith song"
    /// Copies what the new folder does not have yet; the old folder stays as it is. True when nothing failed.
    static func copy(_ old: URL, to new: URL) -> Bool {
        let f = FileManager.default; var fine = true
        for n in (try? f.contentsOfDirectory(atPath: old.path)) ?? [] {
            let to = new.appendingPathComponent(n); rmdir(to.path) // removes only an empty folder
            if !f.fileExists(atPath: to.path) { do { try f.copyItem(at: old.appendingPathComponent(n), to: to) } catch { fine = false } }
        }
        return fine
    }
    static func moveIn() {
        let old = Store.dir.deletingLastPathComponent().appendingPathComponent(name)
        guard !Store.d.bool(forKey: "movedIn"), FileManager.default.fileExists(atPath: old.path), copy(old, to: Store.dir) else { return }
        for (k, v) in Store.d.persistentDomain(forName: app) ?? [:] where Store.d.object(forKey: k) == nil { Store.d.set(v, forKey: k) }
        Store.d.set(true, forKey: "movedIn")
    }
}

/// Settings, files and the private activity log.
enum Store {
    static let d = UserDefaults.standard
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static let dir: URL = {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dora")
        for x in ["", "workspace", "log"] {
            try? FileManager.default.createDirectory(at: u.appendingPathComponent(x), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        return u
    }()
    static var workspace: URL { dir.appendingPathComponent("workspace") }
    static var memory: URL { dir.appendingPathComponent("memory.md") }
    static var routines: URL { dir.appendingPathComponent("routines.md") }

    static func read(_ u: URL) -> String { (try? String(contentsOf: u, encoding: .utf8)) ?? "" }
    static func append(_ line: String, to u: URL) {
        let data = Data((line + "\n").utf8)
        if !FileManager.default.fileExists(atPath: u.path) {
            FileManager.default.createFile(atPath: u.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let h = try? FileHandle(forWritingTo: u) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd(); try? h.write(contentsOf: data)
    }
    /// Tests must not appear in the owner's log.
    private static let testing = testArgs.contains { ["--do", "--job", "--watch", "--check-talk", "--tones", "--instead", "--ask", "--ask-two", "--when", "--understand", "--rehearse", "--hand", "--echo", "--say", "--listen", "--snapshot", "--wake-bench", "--voices", "--setup-snapshot", "--settings-snapshot", "--draft", "--teach", "--as-new", "--as-idle", "--guest", "--long", "--scroll", "--speed", "--type"].contains($0) }
    /// Talk in the room that was not for her leaves only its length in the log. Tests see the words.
    static func hidden(_ t: String) -> String { if testing { return String(t.suffix(60)) }; let n = t.split(whereSeparator: \.isWhitespace).count; return "(\(n) word\(n == 1 ? "" : "s"))" }
    private static let logLock = NSRecursiveLock()
    private static var waiting: [String] = []
    /// What was said waits here until it is clear that it was meant for her.
    static func logLater(_ t: String) { logLock.withLock { waiting.append(t) } }
    static func notForHer() { logLock.withLock { let w = waiting; waiting = []; for t in w { log("you", "\(hidden(t.components(separatedBy: " (")[0])), not for her") } } }
    /// Logs are kept for two weeks. Only files named like a day are touched.
    static func tidyLogs(in dir: URL = Store.dir.appendingPathComponent("log"), now: Date = Date()) {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.isLenient = false
        for u in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where u.pathExtension == "txt" {
            if let d = f.date(from: u.deletingPathExtension().lastPathComponent), now.timeIntervalSince(d) > 15 * 86_400 { try? FileManager.default.removeItem(at: u) }
        }
    }
    static func log(_ kind: String, _ text: String) {
        if testing { if testArgs.contains(where: ["--as-idle", "--listen"].contains) { print(kind, text) }; return }
        logLock.lock(); defer { logLock.unlock() }
        if !waiting.isEmpty, ["does", "asks", "check", "STOP", "joined", "error", "dora"].contains(kind) { let w = waiting; waiting = []; for t in w { log("you", t) } }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let now = f.string(from: Date())
        append("\(now.suffix(8))  \(kind.padding(toLength: 8, withPad: " ", startingAt: 0))  \(text.replacingOccurrences(of: "\n", with: " ⏎ ").prefix(600))",
               to: dir.appendingPathComponent("log/\(now.prefix(10)).txt"))
    }
    static func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
}
