import AVFoundation
import Speech

/// What was heard. English and Nepali are recognised side by side, on this Mac.
struct Heard {
    var en = "", ne = "", enSure = 0.0, neSure = 0.0
    /// Said straight after "Hey Dora", or with her name in it.
    var first = false, named = false
    /// Whose voice it was.
    var voice = Owner.Verdict()
    /// Words the recogniser itself was least sure about.
    var enDoubt: [String] = [], neDoubt: [String] = []
    var doubt: [String] { nepali ? neDoubt : enDoubt }
    /// `ne` was written by Dora's own ear for mixed speech: Nepali in Devanagari, English words in Latin letters.
    var mixed = false
    /// Began right after the sentence before it was taken as finished, so it probably belongs to it.
    var soon = false
    /// The same words from a recogniser that knows the names in `words.md`; and, if it caught a name the others missed, what it heard.
    var withNames = "", known = ""
    /// When they began to say it.
    var from: Date?
    /// Nepali when a good part of the words is. Without her own ear, Apple's Nepali wins whenever the English one is unsure.
    var nepali: Bool { mixed && !ne.isEmpty ? en.isEmpty || Heard.share(ne) >= 0.25 : !ne.isEmpty && (en.isEmpty || (enSure < 0.8 && neSure > enSure - 0.1) || (enSure < 0.95 && Double(ne.split(separator: " ").count) > 1.6 * Double(en.split(separator: " ").count))) }
    static func share(_ t: String) -> Double { let w = t.split(separator: " "); return w.isEmpty ? 0 : Double(w.filter { Voice.isNepali(String($0)) }.count) / Double(w.count) }
    var text: String { nepali ? ne : en }
    var other: String { nepali ? en : ne }
}

/// One stretch of speech turned into text.
final class Listener {
    static private(set) var format: AVAudioFormat?, nepaliReady = false
    private let en: SpeechTranscriber, ne: SpeechTranscriber?, names: DictationTranscriber?, analyzer: SpeechAnalyzer, feedIn: AsyncStream<AnalyzerInput>.Continuation
    private var converter: AVAudioConverter?, got = Heard(), left = 0, open: Set<Bool> = [], ending: ((Heard) -> Void)?
    var onText: (Heard) -> Void = { _ in }

    private static func make(_ id: String) -> SpeechTranscriber { SpeechTranscriber(locale: Locale(identifier: id), transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.transcriptionConfidence]) }
    static private(set) var namesReady = false
    private static func dictation() -> DictationTranscriber { DictationTranscriber(locale: Locale(identifier: "en_US"), contentHints: [], transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: []) }
    private static func prepareNames() async {
        do { if let r = try await AssetInventory.assetInstallationRequest(supporting: [dictation()]) { try await r.downloadAndInstall() }; await MainActor.run { namesReady = true } }
        catch { Store.log("error", "names: \(error.localizedDescription)") }
    }
    /// Fetches Apple's language files once; returns false if speech cannot work here.
    static func prepare() async -> Bool {
        let e = make("en_US")
        do { if let r = try await AssetInventory.assetInstallationRequest(supporting: [e]) { try await r.downloadAndInstall() } } catch { Store.log("error", "English speech: \(error.localizedDescription)"); return false }
        let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [e]); await MainActor.run { format = f }
        Task { await prepareNames() }
        if Store.bool("nepali", true) { Task { await prepareNepali() } }
        return f != nil
    }
    static func prepareNepali() async {
        do { if let r = try await AssetInventory.assetInstallationRequest(supporting: [make("ne_IN")]) { try await r.downloadAndInstall() }; await MainActor.run { nepaliReady = true } }
        catch { Store.log("error", "Nepali speech: \(error.localizedDescription)") }
    }

    init() {
        let e = Listener.make("en_US"), n = Listener.nepaliReady && Store.bool("nepali", true) ? Listener.make("ne_IN") : nil
        var mods: [any SpeechModule] = [e]; if let n { mods.append(n) }
        // The better recogniser takes no names; the dictation one does, so it listens along for those only.
        let known = Listener.namesReady ? Words.names : [], d = known.isEmpty ? nil : Listener.dictation(); if let d { mods.append(d) }
        en = e; ne = n; names = d
        analyzer = SpeechAnalyzer(modules: mods, options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let (s, c) = AsyncStream<AnalyzerInput>.makeStream(); feedIn = c
        follow(en, nepali: false); if let ne { follow(ne, nepali: true) }
        if let d { Task { [weak self] in var fixed = ""; do { for try await r in d.results { let s = String(r.text.characters), now = fixed + s; if r.isFinal { fixed = now + " " }; await MainActor.run { [weak self] in self?.got.withNames = now } } } catch {} } }
        let a = analyzer; Task { if !known.isEmpty { let c = AnalysisContext(); c.contextualStrings[.general] = known; try? await a.setContext(c) }; do { try await a.start(inputSequence: s) } catch { Store.log("error", "listening: \(error.localizedDescription)") } }
    }
    /// A final version without any word in it does not wipe out the words that were already there.
    static func kept(_ final: String, guess: String) -> String { !final.contains { $0.isLetter || $0.isNumber } && Manners.words(guess).count > 1 ? guess : final }
    private func follow(_ t: SpeechTranscriber, nepali: Bool) {
        left += 1
        Task { [weak self] in
            var fixed = "", sure: [Double] = [], weak: [String] = [], guess = ""
            do { for try await r in t.results {
                var s = String(r.text.characters); if r.isFinal { s = Listener.kept(s, guess: guess); guess = "" } else { guess = s }
                let c = r.text.runs.compactMap { $0.transcriptionConfidence }, now = fixed + s, all = sure + c
                let shaky = weak + r.text.runs.compactMap { x in let w = String(r.text[x.range].characters).trimmingCharacters(in: CharacterSet(charactersIn: " .,?!")); return (x.transcriptionConfidence ?? 1) < 0.5 && w.count > 2 ? w : nil }
                if r.isFinal { fixed = now; sure = all; weak = shaky }
                let mean = all.isEmpty ? 0 : all.reduce(0, +) / Double(all.count), words = now.replacingOccurrences(of: #"[.,\-…]{2,}"#, with: ". ", options: .regularExpression).replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
                await MainActor.run { [weak self] in guard let l = self else { return }; if nepali { l.got.ne = words; l.got.neSure = mean; l.got.neDoubt = shaky } else { l.got.en = words; l.got.enSure = mean; l.got.enDoubt = shaky }
                    if r.isFinal { l.open.remove(nepali) } else { l.open.insert(nepali) }
                    if l.ending == nil { l.onText(l.got) } }
            } } catch {}
            await MainActor.run { [weak self] in guard let l = self else { return }; l.left -= 1; if l.left == 0 { l.done() } }
        }
    }
    /// Called on the audio thread.
    func feed(_ b: AVAudioPCMBuffer) {
        guard let f = Listener.format else { return }
        if b.format == f { feedIn.yield(AnalyzerInput(buffer: b)); return }
        if converter == nil || converter!.inputFormat != b.format { converter = AVAudioConverter(from: b.format, to: f) }
        guard let converter, let o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * f.sampleRate / b.format.sampleRate) + 32) else { return }
        var used = false
        converter.convert(to: o, error: nil) { _, st in if used { st.pointee = .noDataNow; return nil }; used = true; st.pointee = .haveData; return b }
        if o.frameLength > 0 { feedIn.yield(AnalyzerInput(buffer: o)) }
    }
    // Never `finalize` in a pause while they may go on: Apple's recogniser then replaces the next words with "....".
    /// Every word heard so far is final, so there is nothing left to wait for.
    var certain: Bool { open.isEmpty && !got.text.isEmpty }
    func finish(within s: Double = 2, _ then: @escaping (Heard) -> Void) {
        if certain { let g = got; cancel(); then(g); return }
        ending = then; feedIn.finish(); let a = analyzer; Task { try? await a.finalizeAndFinishThroughEndOfInput() }
        if left == 0 { done() } else { DispatchQueue.main.asyncAfter(deadline: .now() + s) { self.done() } }
    }
    func cancel() { ending = nil; onText = { _ in }; feedIn.finish(); let a = analyzer; Task { await a.cancelAndFinishNow() } }
    private func done() { guard let e = ending else { return }; ending = { _ in }; onText = { _ in }; e(got) }
}

/// Dora's own ear for Nepali and English mixed, which Apple's recognisers turn into nonsense. It runs on this Mac, in its own process.
/// Apple's live words still decide when somebody speaks and when a sentence is over; then this writes down what was said.
final class Scribe {
    static let shared = Scribe(), dir = VoiceBox.models.appendingPathComponent("ear")
    static var here: Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent("model.safetensors").path) }
    static var ready: Bool { here && Store.bool("nepali", true) && FileManager.default.isExecutableFile(atPath: VoiceBox.folder.appendingPathComponent("EdithVoice").path) }
    /// While she waits for her name it stays loaded, so the first sentence is understood at once.
    var stay = false
    /// A small model (Smart Turn) that hears from the voice itself whether somebody has finished or is only thinking.
    static let turnDir = VoiceBox.folder.appendingPathComponent("turn")
    static let sense = FileManager.default.fileExists(atPath: turnDir.appendingPathComponent("model.safetensors").path) && FileManager.default.isExecutableFile(atPath: VoiceBox.folder.appendingPathComponent("EdithVoice").path)
    private var proc: Process?, input: FileHandle?, epoch = 0, idle: Timer?, last = 0, awake = false, withEar = false, usedAt = Date.distantPast, waiting: [Int: (String?, Double) -> Void] = [:]
    private let sending = DispatchQueue(label: "scribe")
    /// Loaded while a conversation goes on, and put away after some quiet minutes.
    @discardableResult func warm() -> Bool {
        let ear = Scribe.ready; guard ear || Scribe.sense else { return false }; if proc?.isRunning == true, ear != withEar { close() }
        idle?.invalidate(); idle = Timer.scheduledTimer(withTimeInterval: 1200, repeats: false) { [weak self] _ in if self?.stay == false { self?.close() } }
        if proc?.isRunning == true { return true }
        awake = false; epoch += 1; let mine = epoch, p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = VoiceBox.folder.appendingPathComponent("EdithVoice"); withEar = ear; p.arguments = ["hear", ear ? Scribe.dir.path : "-"] + (Scribe.sense ? [Scribe.turnDir.path] : []); p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        p.environment = ["HOME": Store.home, "TMPDIR": NSTemporaryDirectory()]
        do { try p.run() } catch { Store.log("error", "own ear: \(error.localizedDescription)"); return false }
        proc = p; input = i.fileHandleForWriting; signal(SIGPIPE, SIG_IGN); let h = o.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            var b = Data()
            while true {
                let d = h.availableData; if d.isEmpty { break }; b.append(d)
                while let n = b.firstIndex(of: 10) {
                    let j = (try? JSONSerialization.jsonObject(with: b[b.startIndex..<n])) as? [String: Any]; b = Data(b[(n + 1)...])
                    DispatchQueue.main.async { if let s = self, s.epoch == mine, let id = j?["id"] as? Int { s.awake = true; s.waiting.removeValue(forKey: id)?(s.withEar ? j?["text"] as? String : nil, j?["turn"] as? Double ?? -1) } }
                }
            }
            DispatchQueue.main.async { if let s = self, s.epoch == mine { s.proc = nil; s.fail() } }
        }
        return true
    }
    private func fail() { let w = waiting; waiting = [:]; for f in w.values { f(nil, -1) } }
    /// The first sentence after a rest would take over a second, so it wakes up while they are still talking.
    func poke() { guard warm(), Date().timeIntervalSince(usedAt) > 20 else { return }; send([Float](repeating: 0, count: 16000)) { _, _ in } }
    /// Always answers, with nil when it takes too long or cannot work. The number says how sure it is that the speaker has finished; -1 is unknown.
    /// `other` is the same sentence from the other microphone, used when there is too little voice in the first.
    func write(_ x: [Float], or other: [Float] = [], _ then: @escaping (String?, Double) -> Void) {
        let s = Scribe.voice(x, or: other); guard s.count > 3200, warm() else { then(nil, -1); return }; send(s, then)
    }
    static func voice(_ x: [Float], or other: [Float]) -> [Float] { let s = trimmed(x); return louder(s.count > 3200 ? s : trimmed(other)) }
    /// The untouched microphone is much quieter than the echo-cancelled one, which macOS turns up by itself.
    static func louder(_ x: [Float]) -> [Float] {
        let top = x.reduce(0) { max($0, abs($1)) }; guard top > 0, top < 0.1 else { return x }; let k = min(50, 0.3 / top); return x.map { $0 * k }
    }
    private func send(_ s: [Float], _ then: @escaping (String?, Double) -> Void) {
        guard let to = input else { then(nil, -1); return }; usedAt = Date()
        last += 1; let id = last; waiting[id] = then
        sending.async { var d = Data("\(id) \(s.count)\n".utf8); s.withUnsafeBytes { d.append(contentsOf: $0) }; try? to.write(contentsOf: d) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (awake ? 2 : 5)) { [weak self] in if let f = self?.waiting.removeValue(forKey: id) { Store.log("error", "own ear took too long"); f(nil, -1) } }
    }
    /// Without the silence before and after, so it is quick and has nothing to make words from.
    static func trimmed(_ x: [Float]) -> [Float] {
        let n = 1600; guard x.count > n else { return x }
        let e = stride(from: 0, to: x.count - n + 1, by: n).map { i -> Float in var s: Float = 0; for v in x[i..<(i + n)] { s += v * v }; return sqrt(s / Float(n)) }
        // Measured against the room, not a fixed number: a quiet microphone is not silence.
        let room = e.sorted()[e.count / 20], line = max(0.0002, (e.max() ?? 0) * 0.06, min(0.002, room * 2.5))
        guard let a = e.firstIndex(where: { $0 > line }), let z = e.lastIndex(where: { $0 > line }) else { return [] }
        return Array(x[max(0, (a - 5) * n)..<min(x.count, (z + 9) * n)]) // the length of the silence tells whether they have finished
    }
    func close() { epoch += 1; idle?.invalidate(); try? input?.close(); proc?.terminate(); proc = nil; input = nil; fail() }
}
