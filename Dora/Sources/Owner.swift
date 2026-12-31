import AVFoundation
import CoreML

/// Tells the owner's voice from other voices, entirely on this Mac. Only numbers that describe the voice are kept, never recordings.
/// It is a filter, not a lock: a good recording or a very similar voice can fool it.
final class Owner {
    static let shared = Owner()
    enum Who: String { case me, other, unsure }
    struct Verdict {
        var who = Who.unsure, score: Float = 0, seconds = 0.0, clear = 0.0, print: [Float] = []
        /// The button was held: whoever does that sits at the Mac.
        var trusted = false
        /// There was enough clean speech to judge, so "unsure" means a doubtful voice and not a short word.
        var enough: Bool { seconds >= 1.5 && clear >= 10 }
        /// Surely somebody else. Used when she is called by name: a short call from across the room scores low for the owner too, and ignoring them is worse than answering a stranger once.
        var stranger: Bool { who == .other && score < 0.15 && seconds >= 1.5 && clear >= 20 }
        var line: String { String(format: "%@ %.2f, %.1fs of speech, %.0f dB above the noise", who.rawValue, score, seconds, min(clear, 99)) }
    }
    private struct Saved: Codable { var enrolled: [[Float]], learned: [[Float]] = [], since = Date(), least: Float = 0.4 }

    static var file: URL { testArgs.firstIndex(of: "--owner").map { URL(fileURLWithPath: testArgs[$0 + 1]) } ?? Store.dir.appendingPathComponent("owner-voice.json") }
    private let queue = DispatchQueue(label: "owner", qos: .userInitiated), lock = NSLock()
    private var saved: Saved?, middle: [Float] = [], recent: [Float] = [], models: (fbank: MLModel, embed: MLModel)?, broken = false

    private init() { if let d = try? Data(contentsOf: Owner.file), let s = try? JSONDecoder().decode(Saved.self, from: d), !s.enrolled.isEmpty { saved = s; centre() } }
    var knows: Bool { lock.withLock { saved != nil } }

    // MARK: following only the owner
    enum Mode: String { case off, trial, on }
    /// Trial: she only notes who she thinks is speaking and ignores nobody.
    var mode: Mode {
        get { if testArgs.contains("--owner") { return .on }; return knows ? Mode(rawValue: Store.d.string(forKey: "ownerOnly") ?? "") ?? .off : .off }
        set { Store.d.set(newValue.rawValue, forKey: "ownerOnly"); if newValue == .trial { Store.d.set(Date(), forKey: "ownerTrial"); Store.d.set([0, 0], forKey: "ownerTally") } }
    }
    var strict: Bool { knows && mode == .on }
    func tally(_ w: Who) { guard mode == .trial else { return }; var t = Store.d.array(forKey: "ownerTally") as? [Int] ?? [0, 0]; t[0] += 1; if w == .me { t[1] += 1 }; Store.d.set(t, forKey: "ownerTally") }
    /// After a day: true if she recognised the owner well enough to start, false if the voice should be learned again, nil while it is too early.
    var trialOver: Bool? {
        guard mode == .trial, let since = Store.d.object(forKey: "ownerTrial") as? Date, Date().timeIntervalSince(since) > 86400, let t = Store.d.array(forKey: "ownerTally") as? [Int], t[0] >= 15 else { return nil }
        return Double(t[1]) / Double(t[0]) >= 0.6
    }

    // MARK: judging
    func warm() { queue.async { self.load() } }
    private func load() {
        guard models == nil, !broken else { return }
        let c = MLModelConfiguration(), u = VoiceBox.folder.appendingPathComponent("owner"); c.computeUnits = .all
        do { models = (try MLModel(contentsOf: u.appendingPathComponent("FBank.mlmodelc"), configuration: c), try MLModel(contentsOf: u.appendingPathComponent("Embedding.mlmodelc"), configuration: c)); _ = embed([Float](repeating: 0.01, count: 16000)) }
        catch { broken = true; Store.log("error", "voice matching: \(error.localizedDescription)") }
    }
    /// Judges in the background; `wait` gives the answer, or "unsure" if it takes too long.
    func check(_ sound: [AVAudioPCMBuffer], last: Double? = nil, calling: Bool = false) -> (Double) -> Verdict {
        guard knows, !sound.isEmpty else { return { _ in Verdict() } }
        let done = DispatchSemaphore(value: 0); var v = Verdict()
        queue.async { let x = Owner.flat(sound); v = self.judge(last.map { Array(x.suffix(Int($0 * 16000))) } ?? x, calling: calling); done.signal() }
        return { t in done.wait(timeout: .now() + t) == .success ? v : Verdict() }
    }
    func judge(_ x: [Float], calling: Bool = false) -> Verdict {
        let s = Owner.speech(x); var v = Verdict(); v.seconds = Double(s.sound.count) / 16000; v.clear = s.clear
        guard v.seconds >= 0.3, let e = embed(Array(s.sound.suffix(128000))) else { return v }
        lock.lock(); defer { lock.unlock() }
        guard let saved else { return v }
        let own = Owner.dot(e, middle); v.print = e; v.score = max(own, recent.isEmpty ? -1 : Owner.dot(e, recent))
        // Strangers hardly ever score high, whatever the room; noise and distance pull the owner down. So a low score
        // only means "somebody else" when there was enough clear speech.
        let need = v.enough ? saved.least : 0.38
        if v.score >= need { v.who = .me } else if v.score < 0.24, v.seconds >= 1.2, v.clear >= 10 { v.who = .other } else if v.score < 0.1, v.seconds >= 0.6, v.clear >= 15 { v.who = .other } // short, but nothing like the owner
        // Careful learning, as with "Hey Siri": only from speech that matches the taught voice very well, and never replacing it.
        if v.who == .me, !calling, v.seconds >= 1.5, own >= max(0.55, saved.least + 0.08) { learn(e) }
        return v
    }
    private func learn(_ e: [Float]) {
        guard var s = saved else { return }
        s.learned.append(e); if s.learned.count > 30 { s.learned.removeFirst() }; saved = s; centre(); store()
    }
    /// She got it wrong and the owner said so.
    func thatWasMe(_ v: Verdict) { guard !v.print.isEmpty else { return }; lock.withLock { for _ in 0..<3 { learn(v.print) } } }

    // MARK: learning a voice
    struct Teach { var prints: [[Float]] = []
        enum Problem { case short, quiet, noisy, different, broken }
    }
    /// Adds one sentence read aloud, or says what was wrong with it.
    func teach(_ t: inout Teach, _ x: [Float]) -> Teach.Problem? {
        let s = queue.sync { () -> (sound: [Float], clear: Double) in load(); return Owner.speech(x) }
        let loud = sqrt(s.sound.reduce(0) { $0 + $1 * $1 } / Float(max(1, s.sound.count)))
        if s.sound.count < 24000 { return .short }; if loud < 0.004 { return .quiet }; if s.clear < 8 { return .noisy }
        guard let e = queue.sync(execute: { embed(Array(s.sound.prefix(128000))) }) else { return .broken }
        if !t.prints.isEmpty, Owner.dot(e, Owner.mean(t.prints)) < 0.35 { return .different }
        t.prints.append(e); return nil
    }
    /// How alike the taught sentences are; above 0.5 is good.
    static func agreement(_ t: Teach) -> Float {
        guard t.prints.count > 2 else { return 0 }
        return t.prints.indices.map { i in dot(t.prints[i], mean(t.prints.enumerated().filter { $0.offset != i }.map(\.element))) }.sorted()[t.prints.count / 4]
    }
    func keep(_ t: Teach) { lock.withLock { saved = Saved(enrolled: t.prints, least: min(0.5, max(0.4, Owner.agreement(t) * 0.62))); centre(); store() } }
    func forget() { lock.withLock { saved = nil; middle = []; recent = []; try? FileManager.default.removeItem(at: Owner.file) }; Store.d.removeObject(forKey: "ownerOnly") }

    private func centre() { middle = Owner.mean(saved?.enrolled ?? []); let l = saved?.learned ?? []; recent = l.count < 5 ? [] : Owner.mean(l) }
    private func store() {
        guard let saved, let d = try? JSONEncoder().encode(saved) else { return }
        try? d.write(to: Owner.file, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Owner.file.path)
    }

    /// The voice in this sound as numbers, to tell how alike two voices are.
    func print(_ x: [Float]) -> [Float]? { let s = Owner.speech(x).sound; return s.count < 8000 ? nil : queue.sync { embed(Array(s.prefix(160000))) } }

    // MARK: sound to numbers
    static func dot(_ a: [Float], _ b: [Float]) -> Float { var s: Float = 0; for i in 0..<min(a.count, b.count) { s += a[i] * b[i] }; return s }
    static func mean(_ a: [[Float]]) -> [Float] {
        guard var m = a.first else { return [] }
        for v in a.dropFirst() { for i in m.indices { m[i] += v[i] } }; let l = max(1e-6, sqrt(dot(m, m))); return m.map { $0 / l }
    }
    /// 256 numbers for the voice. Short speech is repeated to fill the ten seconds the model wants; silence would spoil the result.
    private func embed(_ x: [Float]) -> [Float]? {
        load(); guard let m = models, !x.isEmpty, let a = try? MLMultiArray(shape: [1, 1, 160000], dataType: .float32), let w = try? MLMultiArray(shape: [1, 589], dataType: .float32) else { return nil }
        let p = a.dataPointer.assumingMemoryBound(to: Float.self), q = w.dataPointer.assumingMemoryBound(to: Float.self)
        for i in 0..<160000 { p[i] = x[i % x.count] }; for i in 0..<589 { q[i] = 1 }
        guard let f = try? m.fbank.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": a])).featureValue(for: "fbank_features")?.multiArrayValue,
              let e = try? m.embed.prediction(from: MLDictionaryFeatureProvider(dictionary: ["fbank_features": f, "weights": w])).featureValue(for: "embedding")?.multiArrayValue else { return nil }
        let v = (0..<256).map { e[$0].floatValue }, l = sqrt(Owner.dot(v, v)); return l > 0 && l.isFinite ? v.map { $0 / l } : nil
    }
    /// Only the parts where somebody speaks, and how far they stand out from the background.
    static func speech(_ x: [Float]) -> (sound: [Float], clear: Double) {
        let n = 320, r = stride(from: 0, to: x.count - n + 1, by: n).map { i in sqrt(x[i..<i + n].reduce(0) { $0 + $1 * $1 } / Float(n)) }
        guard r.count > 10 else { return ([], 0) }
        let s = r.sorted(), top = s[s.count * 95 / 100], floor = max(s[s.count / 10], 1e-5), line = max(0.0025, min(top * 0.35, max(floor * 2.5, top * 0.08)))
        var on = [Bool](repeating: false, count: r.count); for i in r.indices where r[i] > line { for j in max(0, i - 3)...min(r.count - 1, i + 5) { on[j] = true } }
        var out: [Float] = []; for i in on.indices where on[i] { out += x[i * n..<(i + 1) * n] }
        return (out, 20 * log10(Double(top / floor)))
    }
    /// One channel at 16 kHz.
    /// The sound can change format in the middle of a sentence, when another microphone takes over; every part is kept.
    static func flat(_ b: [AVAudioPCMBuffer]) -> [Float] {
        var out: [Float] = [], part: [AVAudioPCMBuffer] = []
        for x in b { if let l = part.last, l.format != x.format { out += one(part); part = [] }; part.append(x) }
        return out + one(part)
    }
    private static func one(_ b: [AVAudioPCMBuffer]) -> [Float] {
        guard let last = b.last, let to = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1) else { return [] }
        let same = b.filter { $0.format == last.format }, n = same.reduce(0) { $0 + Int($1.frameLength) }
        guard n > 0, let c = AVAudioConverter(from: last.format, to: to), let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(n) * 16000 / last.format.sampleRate) + 4096) else { return [] }
        var i = 0; c.convert(to: o, error: nil) { _, st in guard i < same.count else { st.pointee = .endOfStream; return nil }; st.pointee = .haveData; i += 1; return same[i - 1] }
        return Array(UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))
    }
}
