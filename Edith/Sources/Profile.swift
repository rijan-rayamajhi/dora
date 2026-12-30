import Foundation

/// Who the owner is, in their own words: one line per topic in `profile.md`. It is sent to Claude with every request, like the other notes.
enum Profile {
    #if TESTS
    static let file = ProcessInfo.processInfo.environment["EDITH_PROFILE"].map { URL(fileURLWithPath: $0) } ?? Store.dir.appendingPathComponent("profile.md")
    #else
    static let file = Store.dir.appendingPathComponent("profile.md")
    #endif
    static let topics: [(key: String, label: String, hint: String)] = [
        ("Name", "Name", "What should I call you?"),
        ("Work", "Work and projects", "What you do, and what you're working on"),
        ("People", "Family and team", "Arun is my brother, Sita designs for me"),
        ("Accounts", "Which account is for what", "YouTube: my Premium account. Drive: work account"),
        ("Languages", "Languages", "English and Nepali"),
        ("Likes", "Likes and habits", "Short answers, acoustic songs")]
    static func read() -> [String: String] {
        var d: [String: String] = [:]
        for l in Store.read(file).split(separator: "\n") { if let c = l.firstIndex(of: ":"), let k = topics.first(where: { $0.key == l[..<c] })?.key { d[k] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces) } }
        return d
    }
    static func write(_ d: [String: String]) {
        let t = topics.compactMap { k in tidy(d[k.key] ?? "").isEmpty ? nil : "\(k.key): \(tidy(d[k.key]!))" }.joined(separator: "\n")
        try? Data((t + "\n").utf8).write(to: file, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    static func tidy(_ t: String) -> String { String(t.split(whereSeparator: \.isNewline).joined(separator: "; ").trimmingCharacters(in: .whitespaces).prefix(600)) }
    /// Passwords, codes, card and ID numbers are never written down.
    static func secret(_ t: String) -> Bool {
        Ears.match(#"(password|passcode|passphrase|pass ?word|\bpin\b|\botp\b|\bcvv\b|\bcvc\b|secret key|api key|पासवर्ड|पिन)\W*(code|number|is|for|to|of|:|=|हो)?\b.*[\w@#$!]*\d"#, t) || Ears.match(#"(password|passcode|पासवर्ड)\s*(is|:|=)\s*\S"#, t)
            || Ears.match(#"(\d[ -]?){12,}"#, t) || Ears.match(#"(passport|citizenship|national id|licen[cs]e|bank account|नागरिकता)\b.{0,25}\d[\d/ -]{4,}"#, t)
    }
    /// Removes saved notes; returns what went.
    static func forget(_ what: String) -> [String] {
        let w = what.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " -.\n")); guard w.count > 2 else { return [] }
        let all = Store.read(Store.memory).components(separatedBy: "\n"), out = all.filter { !$0.isEmpty && $0.lowercased().contains(w) }
        guard !out.isEmpty, out.count <= 3 else { return [] }
        try? Data(all.filter { !out.contains($0) }.joined(separator: "\n").utf8).write(to: Store.memory, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Store.memory.path)
        return out
    }
}
