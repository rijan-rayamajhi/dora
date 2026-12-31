import Foundation

/// Names the owner uses that get misheard, one per line in `words.md`: "Orca = orka, orchist (the app where Claude Code runs)".
/// Claude reads them to repair what was heard. Apple's best recogniser ignores such a list, its dictation one uses it (`Listener.names`).
enum Words {
    static let file = Store.dir.appendingPathComponent("words.md")
    /// Read again only when the file has changed.
    private static var seen: (at: Date, names: [String])?
    static var names: [String] {
        let at = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date ?? .distantPast
        if let s = seen, s.at == at { return s.names }
        let n = parse(Store.read(file)); seen = (at, n); return n
    }
    static func parse(_ t: String) -> [String] {
        var out: [String] = []
        for l in t.split(separator: "\n") { guard let e = l.firstIndex(of: "=") else { continue }; let n = l[..<e].trimmingCharacters(in: CharacterSet(charactersIn: " -*")); if (2...40).contains(n.count), !out.contains(n) { out.append(n) } }
        return Array(out.suffix(100))
    }
    /// The recogniser that knows the names caught one that none of the others has.
    static func missed(_ t: String, in others: [String], names: [String] = Words.names) -> Bool {
        func flat(_ x: String) -> String { " " + Manners.words(x).joined(separator: " ") + " " }
        let mine = flat(t), rest = others.map(flat); return names.contains { let n = flat($0); return n.count > 4 && mine.contains(n) && !rest.contains { $0.contains(n) } }
    }
}
