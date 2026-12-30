import AppKit

/// "What song is this?": music in the room, for example from a phone, named by the Shazam recognition that is part of macOS.
/// It is reached through a small shortcut, because Apple gives apps their own access only with a paid developer account.
enum Song {
    /// "Edith song" was its name before she became Dora; a Mac that has that one keeps using it.
    static let shortcut = "Dora song", before = "Edith song", tool = "mcp__mac__what_song", longest = 26.0
    /// The shortcut as a file, signed by Apple, for a Mac that does not have it yet.
    static let file = Bundle.main.resourceURL!.appendingPathComponent("song/Dora song.shortcut")
    private static let en = #"\b(what|which)(\W*(s|is))?( the)?( name of)?( this| that| the)? (song|music|tune|track)( name)?(\W*(s|is))?( this| that| it| playing)\b|\bwhat(\W*s| is) (this|that) (song|music|tune|track)\b|\b(name of|recogni[sz]e|identify|shazam) (this|that|the) (song|music|tune|track)\b|\bwho(\W*s| is) (singing|the singer)\b|\bwho sings (this|that|it)\b"#
    private static let ne = #"(कुन|के) (गीत|गाना|सङ्गीत|संगीत|song|music) (हो|बज)|(गीत|गाना|song|सङ)\S* (नाम )?(कुन|के) (हो|बज)|(गीत|गाना|song)\S* नाम|\b(kun|ke) (git|geet|gana|gaana|song|music) (ho|baj)|\b(git|geet|gana|gaana|song)(ko)? (naam |nam )?(kun|ke) (ho|baj)"#
    /// Where the question ends. With music in the room the singer's words come straight after it and would never let the sentence end.
    static func question(_ t: String) -> String? {
        for p in [en, ne] { let n = t as NSString; if let m = Pattern.get(p)?.firstMatch(in: t, range: NSRange(location: 0, length: n.length)) {
            // to the end of the last word
            var e = m.range.upperBound; while e < n.length, let u = UnicodeScalar(n.character(at: e)), u.properties.isAlphabetic || u.properties.generalCategory == .nonspacingMark || u.properties.generalCategory == .spacingMark { e += 1 }
            return n.substring(to: e) } }
        return nil
    }
    static func asks(_ wish: String) -> Bool { question(wish) != nil || Policy.match(wish, #"\b(shazam|song|songs|music|tune|track|singer|singing|sings)\b|गीत|गाना|संगीत|सङ्गीत|गायक|गायिका|\b(git|geet|gana|gaana)\b"#) }
    struct Answer: Equatable { var title = "", artist = "" }
    static func read(_ t: String) -> Answer? {
        var a = Answer(); for l in t.split(separator: "\n") { if l.hasPrefix("title:") { a.title = l.dropFirst(6).trimmingCharacters(in: .whitespaces) } else if l.hasPrefix("artist:") { a.artist = l.dropFirst(7).trimmingCharacters(in: .whitespaces) } }
        return a.title.isEmpty ? nil : a
    }
    static func told(_ a: Answer) -> String { "FOUND\ntitle: \(a.title)\nartist: \(a.artist)" }
}

extension Hands {
    /// Starting a shortcut that is not there would hang without a word, so this is looked up first (0.2 seconds).
    private func shortcut() -> String? {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["list"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }; DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if p.isRunning { p.terminate() } }
        let all = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init); return [Song.shortcut, Song.before].first(where: all.contains)
    }
    func whatSong() throws -> String {
        guard let name = shortcut() else { NSWorkspace.shared.open(Song.file); throw Fail(m: "This Mac does not have the small shortcut “\(Song.shortcut)” yet. It has just been opened in the Shortcuts app. Tell the user to click Add Shortcut there once, and then to ask again. Do not click it for them.") }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("edith-song-\(UUID().uuidString).txt"), p = Process(), err = Pipe(), t0 = Date(); defer { try? FileManager.default.removeItem(at: out) }
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["run", name, "--output-path", out.path, "--output-type", "public.plain-text"]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = err
        do { try p.run() } catch { throw Fail(m: "The song recognition could not be started: \(error.localizedDescription)") }
        while p.isRunning {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            if woken(since: t0) { p.terminate(); return "Stopped listening. " + Hands.spoke }
            if Date().timeIntervalSince(t0) > 5, let b = Box.open() { p.terminate(); throw Fail(m: "macOS is showing a box only the user may answer: “\(b.text.prefix(200))”. The app has told them. Use wait_for with that text and gone true, then call what_song again.") }
            if Date().timeIntervalSince(t0) > Song.longest { p.terminate(); return "NOT FOUND: no answer in \(Int(Song.longest)) seconds. Tell the user honestly; they can ask again." }
        }
        let said = String(decoding: err.fileHandleForReading.availableData, as: UTF8.self)
        if let a = Song.read((try? String(contentsOf: out, encoding: .utf8)) ?? "") { return Song.told(a) }
        if p.terminationStatus != 0 {
            throw Fail(m: "The song recognition stopped with an error: \(said.prefix(200)). Try once more; if it fails again, tell the user it did not work this time. Do not name a cause this error does not state.")
        }
        return "NOT FOUND: no song was recognised. Tell the user honestly and never guess a title. The music may be too quiet, too far away, or somebody was talking over it."
    }
}

/// What she shows while she listens to music: her ears first, then another expression every few seconds, and one of two endings.
final class SongShow {
    private let pet: Pet, active: () -> Bool; private var timer: Timer?, left: [String] = [], since = Date(), changed = Date(), ending: Date?, goneAt: Date?
    init(_ p: Pet, active: @escaping () -> Bool) { pet = p; self.active = active }
    static let looks = ["bop", "sway", "dance", "hum", "think"]
    private(set) var on = false
    func start() {
        on = true; since = Date(); changed = since; ending = nil; goneAt = nil; left = SongShow.looks.shuffled(); let m = pet.model
        m.text = ""; m.wave = false; m.hearing = false; m.song = true; pet.mood("idle"); show("ears"); pet.show(); timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.look() }
    }
    private func show(_ n: String?) { pet.js("window.music&&music.show(\(n.map { "'\($0)'" } ?? "null"))") }
    private func look() {
        if let e = ending { if Date().timeIntervalSince(e) > 5 { end() }; return }
        if active() { goneAt = nil } else if goneAt == nil { goneAt = Date() } else if Date().timeIntervalSince(goneAt!) > 0.8 { end(); return } // stopped, or taken back
        if Date().timeIntervalSince(changed) > (left.count == SongShow.looks.count ? 1.9 : 2.8) { if left.isEmpty { left = SongShow.looks.shuffled() }; changed = Date(); show(left.removeFirst()) }
    }
    /// The answer is shown at once; saying it takes her a moment longer.
    func result(_ a: Song.Answer?, nepali: Bool) {
        guard on else { return }; ending = Date(); show(a == nil ? "missed" : "found")
        pet.model.song = false; pet.model.text = a.map { "♪ " + $0.title + ($0.artist.isEmpty ? "" : "\n" + $0.artist) } ?? (nepali ? "यो गीत चिनिनँ।" : "I couldn't catch that one."); pet.show()
    }
    /// She begins to speak: her own face takes over, after the happy jump.
    func speaking() { guard on, let e = ending else { return }; ending = min(e, Date().addingTimeInterval(-5 + max(0.2, 1.8 - Date().timeIntervalSince(e)))) }
    func end() { guard on else { return }; on = false; timer?.invalidate(); pet.model.song = false; show(nil); pet.fit() }
}
