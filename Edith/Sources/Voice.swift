import AVFoundation

/// Runs Dora's own voice engine, which works entirely on this Mac: no account, no key, no internet.
final class VoiceBox {
    static let folder = Bundle.main.resourceURL!.appendingPathComponent("speech"), models = Store.dir.appendingPathComponent("voice-model")
    static var ready: Bool { FileManager.default.isExecutableFile(atPath: folder.appendingPathComponent("EdithVoice").path) && FileManager.default.fileExists(atPath: models.appendingPathComponent("hub/mlx-audio/mlx-community_OmniVoice-bf16/model.safetensors").path) }
    var onSound: (Int, Data) -> Void = { _, _ in }, onGone: () -> Void = {}
    var running: Bool { proc?.isRunning == true }
    private var proc: Process?, input: FileHandle?, epoch = 0, idle: Timer?
    /// Loads the voice so the next reply starts quickly. It is put away after a few quiet minutes to give the memory back.
    @discardableResult func warm() -> Bool {
        idle?.invalidate(); idle = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in self?.close() }
        if proc?.isRunning == true { return true }
        guard VoiceBox.ready else { return false }
        epoch += 1; let mine = epoch, p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = VoiceBox.folder.appendingPathComponent("EdithVoice"); p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        p.environment = ["HOME": Store.home, "HF_HOME": VoiceBox.models.path, "HF_HUB_CACHE": VoiceBox.models.appendingPathComponent("hub").path, "HF_HUB_OFFLINE": "1", "TMPDIR": NSTemporaryDirectory()]
        do { try p.run() } catch { return false }
        proc = p; input = i.fileHandleForWriting; signal(SIGPIPE, SIG_IGN); let h = o.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            var b = Data()
            func more() -> Bool { let d = h.availableData; b.append(d); return !d.isEmpty }
            reading: while true {
                while b.firstIndex(of: 10) == nil { if !more() { break reading } }
                let n = b.firstIndex(of: 10)!, f = String(decoding: b[b.startIndex..<n], as: UTF8.self).split(separator: " ").compactMap { Int($0) }; b = Data(b[(n + 1)...])
                guard f.count == 2, f[1] >= 0, f[1] < 24000 * 120 else { break }
                while b.count < f[1] * 2 { if !more() { break reading } }
                let s = Data(b.prefix(f[1] * 2)); b = Data(b.dropFirst(f[1] * 2))
                DispatchQueue.main.async { if self?.epoch == mine { self?.onSound(f[0], s) } }
            }
            DispatchQueue.main.async { if self?.epoch == mine { self?.proc = nil; self?.onGone() } }
        }
        return true
    }
    func make(_ id: Int, _ text: String, voice: String, steps: Int, feeling: Feeling = .calm) -> Bool {
        guard warm() else { return false }
        return (try? input?.write(contentsOf: Data((Brain.json(["id": id, "voice": feeling == .calm ? voice : voice + "-" + feeling.rawValue, "speed": feeling.speed, "text": text, "steps": steps, "nepali": Voice.isNepali(text)]) + "\n").utf8))) != nil
    }
    func close() { epoch += 1; idle?.invalidate(); try? input?.close(); proc?.terminate(); proc = nil; input = nil }
}

/// Dora's speaking voice, with the Mac's basic voice as a backup.
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    static let choices = [("calm", "Sweet"), ("soft", "Soft"), ("warm", "Warm"), ("bubbly", "Bubbly")]
    static var chosen: String { let v = Store.d.string(forKey: "voice"); return choices.first { $0.0 == v }?.0 ?? choices[0].0 }
    static let rate = 24000.0
    var onStart: () -> Void = {}, onWord: () -> Void = {}, onEnd: () -> Void = {}
    var volume: Float = 1, record: ((Data) -> Void)?
    private(set) var speaking = false, usedBackup = false
    let box = VoiceBox()

    private let synth = AVSpeechSynthesizer(), mac: AVSpeechSynthesisVoice?
    private let own = AVAudioEngine(), ownPlayer = AVAudioPlayerNode(), sharedPlayer = AVAudioPlayerNode()
    /// Set while the echo-cancelling microphone is on, so her voice goes through the same engine.
    var shared: () -> AVAudioEngine? = { nil }
    private var guest: AVAudioEngine?
    private var player: AVAudioPlayerNode { guest == nil ? ownPlayer : sharedPlayer }
    private var engine: AVAudioEngine { guest ?? own }
    private(set) var ranOut = false // true when she finished on her own
    private var lines: [(text: String, pieces: Int)] = [], pending: [Int: String] = [:]
    private(set) var paused = false
    private let fmt = AVAudioFormat(standardFormatWithSampleRate: Voice.rate, channels: 1)!
    private var turn = 0, next = 1, text = "", items: [(id: Int, sound: Data?)] = [], more = false, queued = 0, played = 0, begun = false, late: Timer?

    override init() {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") && $0.gender == .female && !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.voiceTraits.contains(.isPersonalVoice) }
        mac = all.max { ($0.quality.rawValue, $0.language == "en-US" ? 1 : 0) < ($1.quality.rawValue, $1.language == "en-US" ? 1 : 0) } ?? AVSpeechSynthesisVoice(language: "en-US")
        super.init(); synth.delegate = self; own.attach(ownPlayer); own.connect(ownPlayer, to: own.mainMixerNode, format: fmt)
        box.onSound = { [weak self] id, d in self?.arrived(id, d) }
        box.onGone = { [weak self] in guard let s = self else { return }; s.fetching = [:]; guard s.speaking, !s.items.isEmpty else { return }; s.items = []; Store.log("error", "voice engine stopped"); s.queued == 0 ? s.backup() : s.check() }
    }
    static func clean(_ t: String) -> String {
        t.replacingOccurrences(of: #"https?://\S+"#, with: "the link", options: .regularExpression)
            .replacingOccurrences(of: #"[*_`#>|\[\]<]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: Store.home, with: "home")
            .replacingOccurrences(of: #"(?i)\.(pdf|png|jpg|txt|mp3|mp4|zip|csv)\b"#, with: " $1", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=\w)[-_](?=\w)"#, with: " ", options: .regularExpression)
            .split(separator: " ", omittingEmptySubsequences: false)
            .map { w in ["pdf", "png", "jpg", "csv"].contains(w.lowercased().trimmingCharacters(in: .punctuationCharacters)) ? w.uppercased() : String(w) }.joined(separator: " ")
    }
    static func isNepali(_ t: String) -> Bool { t.unicodeScalars.contains { (0x0900...0x097F).contains($0.value) } }
    /// Sentence by sentence, so speech starts after the first one is ready. Very short ones are joined.
    static func sentences(_ t: String) -> [String] {
        var out: [String] = [], cur = ""; let c = Array(t)
        for (i, ch) in c.enumerated() {
            cur.append(ch); let gap = i + 1 >= c.count || c[i + 1].isWhitespace
            if ("!?।\n".contains(ch) || (ch == "." && gap)) && cur.count >= 24 || cur.count > 220 && ch.isWhitespace { out.append(cur); cur = "" }
        }
        if cur.trimmingCharacters(in: .whitespacesAndNewlines).count < 12, var l = out.popLast() { l += cur; out.append(l) } else { out.append(cur) }
        return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.contains { $0.isLetter || $0.isNumber } }
    }

    // MARK: speaking
    /// Lines used all the time are kept on disk, so they play the instant they are needed.
    static let quick = ["Can I do this?", "यो गरौं?"]
    private static func kept(_ t: String) -> URL { let d = Store.dir.appendingPathComponent("voice"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d.appendingPathComponent("\(chosen)-\(version)-\(quick.firstIndex(of: t) ?? 99).pcm") }
    static let version = 4
    /// How carefully the first sentence is made: fewer steps sound sooner and rougher.
    static var opening: Int {
        #if TESTS
        if let n = ProcessInfo.processInfo.environment["EDITH_STEPS"].flatMap(Int.init) { return n }
        #endif
        return 12
    }
    private var cutShort = false
    private var fetching: [Int: String] = [:]
    func warm() { if box.warm() { prepare() } }
    /// Makes the everyday lines one at a time, and only while there is nothing else to say.
    private func prepare() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let s = self, s.box.running, s.fetching.isEmpty, !s.speaking, !s.more, let q = Voice.quick.first(where: { !FileManager.default.fileExists(atPath: Voice.kept($0).path) }) else { return }
            if s.box.make(s.next, q, voice: Voice.chosen, steps: 24, feeling: q.hasSuffix("!") ? .happy : .calm) { s.fetching[s.next] = q; s.next += 1 }
        }
    }
    func say(_ t: String) { begin(); add(t); finish() }
    /// Starts a reply whose sentences arrive one by one.
    func begin() { stop(); waitedSince = nil; turn += 1; items = []; text = ""; queued = 0; played = 0; begun = false; usedBackup = false; cutShort = false; more = true; lines = []; pending = [:]; fits = [:]; paused = false; feeling = .calm; felt = [:]; changes = []; sounded = false }
    /// The feeling carries on until the next mark; the face follows when that sentence is really being spoken.
    private var feeling = Feeling.calm, felt: [Int: Feeling] = [:], changes: [(at: Int, feeling: Feeling)] = [], sounded = false
    var onFeel: (Feeling) -> Void = { _ in }
    private func feel() { while let c = changes.first, played >= c.at { changes.removeFirst(); onFeel(c.feeling) } }
    /// Has anything of this reply been heard yet?
    var heard: Bool { queued > 0 || usedBackup && begun }
    /// Whether a line still fits the moment. It is asked right before the line would be heard; if not, the line is skipped.
    private var fits: [Int: () -> Bool] = [:]
    func add(_ t: String, fits fit: (() -> Bool)? = nil) {
        guard more, !cutShort else { return }
        if text.count > 3000 { cutShort = true; let end = Voice.isNepali(text) ? "बाँकी स्क्रिनमा छ।" : "The rest is on your screen."; text = String(text.prefix(2900)); cutShort = false; add(end); cutShort = true; return }
        if usedBackup { // the Mac's own voice goes on with what comes later
            let rest = Voice.clean(Feeling.plain(t)); text += rest + " "; guard !Voice.isNepali(rest), rest.contains(where: { $0.isLetter || $0.isNumber }) else { return }
            speaking = true; let u = AVSpeechUtterance(string: rest); u.voice = mac; u.pitchMultiplier = 1.25; u.volume = volume; current = u; started(); synth.speak(u); return
        }
        for part in Feeling.parts(t, from: feeling) {
          feeling = part.feeling; var sound = sounded ? nil : part.sound; let ends = !sounded && part.text.hasSuffix("]"); var words = part.text
          if let i = words.lastIndex(of: "["), words.hasSuffix("]") { if ends { sound = String(words[i...]) }; words = String(words[..<i]) }
          if sound != nil { sounded = true }
          let all = Voice.sentences(Voice.clean(words))
          for (n, p) in all.enumerated() {
            let first = !ends && n == 0, last = ends && n == all.count - 1, spoken = first && sound != nil ? sound! + " " + p : last && sound != nil ? p + " " + sound! : p
            felt[next] = feeling; if let fit { fits[next] = fit }
            text += p + " "; speaking = true; pending[next] = p
            if spoken == p, Voice.quick.contains(p), let d = try? Data(contentsOf: Voice.kept(p)), !d.isEmpty { items.append((next, d)); next += 1; continue }
            // The first sentence is made quickly; later ones are made better while it plays.
            guard box.make(next, spoken, voice: Voice.chosen, steps: items.isEmpty && queued == 0 ? Voice.opening : 24, feeling: feeling) else { items = []; backup(); return }
            items.append((next, nil)); next += 1
          }
        }
        let mine = turn; late?.invalidate()
        if !begun { late = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in guard let s = self, s.turn == mine, s.speaking, !s.begun else { return }; Store.log("error", "voice engine too slow"); s.items = []; s.box.close(); s.backup() } }
        play()
    }
    func finish() { more = false; skip(); check() }
    /// The echo-cancelling engine is going away: let go of it.
    func letGo() { guard let g = guest else { return }; stop(); if sharedPlayer.engine === g { g.detach(sharedPlayer) }; guest = nil }
    // MARK: being interrupted
    func soften(_ on: Bool) { player.volume = on ? 0.3 : 1 }
    func hold() { guard speaking, !paused else { return }; paused = true; usedBackup ? _ = synth.pauseSpeaking(at: .word) : player.pause() }
    func resume() { guard speaking, paused else { return }; paused = false; player.volume = 1; if usedBackup { synth.continueSpeaking() } else { player.play(); check() } }
    /// What has been heard so far and what was still to come.
    var progress: (said: String, left: String) {
        var n = played, said: [String] = [], left: [String] = []
        for l in lines { let w = l.text.split(separator: " ").map(String.init), k = l.pieces == 0 ? w.count : min(w.count, Int((Double(n) / Double(l.pieces) * Double(w.count)).rounded())); said += w.prefix(max(0, k)); left += w.dropFirst(max(0, k)); n = max(0, n - l.pieces) }
        left += items.compactMap { pending[$0.id] }; return (said.joined(separator: " "), left.joined(separator: " "))
    }
    var script: String { text }
    /// Nothing is being said right now, even if the reply is not finished yet.
    var silent: Bool { !speaking || (!usedBackup && items.isEmpty && played >= queued) }
    func stop() { more = false; ranOut = false; guard speaking else { return }; turn += 1; items = []; player.stop(); if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }; done() }
    private func done() { guard speaking else { return }; speaking = false; late?.invalidate(); paused = false; if guest == nil { own.pause() }; prepare(); if begun { begun = false; onFeel(.calm); onEnd() } }
    private func started() { if !begun { begun = true; onStart() } }

    /// Plays sound in tenth-of-a-second pieces, which also moves the mouth in time.
    private func arrived(_ id: Int, _ d: Data) {
        if let q = fetching.removeValue(forKey: id) { if !d.isEmpty { try? d.write(to: Voice.kept(q)); prepare() }; return }
        guard speaking, let i = items.firstIndex(where: { $0.id == id }) else { return } // left over from a reply that was stopped
        items[i].sound = d; play()
    }
    /// True while the microphone is changing over; the first words wait for it, but never for long.
    var micBusy: () -> Bool = { false }
    private var waitedSince: Date?
    private func waiting() -> Bool {
        guard queued == 0, played == 0, micBusy() else { waitedSince = nil; return false }
        let since = waitedSince ?? Date(); if waitedSince == nil { waitedSince = since }
        guard Date().timeIntervalSince(since) < 6 else { return false }
        let mine = turn; DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in if let s = self, s.turn == mine { s.play() } }
        return true
    }
    /// Lines whose moment has passed go, also when their sound is ready.
    private func skip() {
        while let i = items.first, let f = fits[i.id], !f() { items.removeFirst(); if let p = pending.removeValue(forKey: i.id) { skipped?(p); text = text.replacingOccurrences(of: p + " ", with: "") } }
        if items.isEmpty, queued == 0 { late?.invalidate() }
    }
    var skipped: ((String) -> Void)?
    /// A line that may be skipped waits for its turn instead of being lined up in the player.
    private var early: Bool { items.first.map { fits[$0.id] != nil } == true && queued - played > 2 }
    private func play() { skip(); while speaking, !usedBackup, items.first?.sound != nil, !early, !waiting(), let d = items.first?.sound { let id = items.removeFirst().id; if !d.isEmpty { record?(d); lines.append((pending[id] ?? "", (d.count / 2 + Int(Voice.rate) / 10 - 1) / (Int(Voice.rate) / 10))); changes.append((queued, felt[id] ?? .calm)); schedule(d, (felt[id] ?? .calm).loud) } else if items.isEmpty && queued == 0 && !more { backup() }; skip() }; check() }
    private func schedule(_ d: Data, _ loudness: Float = 1) {
        if queued == 0, played == 0 {
            guest = shared(); if let g = guest, sharedPlayer.engine !== g { sharedPlayer.engine?.detach(sharedPlayer); g.attach(sharedPlayer); g.connect(sharedPlayer, to: g.mainMixerNode, format: fmt) }
            player.volume = 1
        }
        if !engine.isRunning { engine.mainMixerNode.outputVolume = volume; do { try engine.start() } catch { items = []; backup(); return } }
        let piece = Int(Voice.rate) / 10; var at = 0
        while at < d.count / 2 {
            let n = min(piece, d.count / 2 - at), b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))!; b.frameLength = AVAudioFrameCount(n); var loud: Float = 0
            d.withUnsafeBytes { p in for i in 0..<n { let v = Float(Int16(littleEndian: p.loadUnaligned(fromByteOffset: (at + i) * 2, as: Int16.self))) / 32768; b.floatChannelData![0][i] = v * loudness; loud += abs(v) } }
            at += n; queued += 1; let mine = turn, mouth = loud / Float(n) > 0.012
            player.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { [weak self] _ in DispatchQueue.main.async { guard let s = self, s.turn == mine else { return }; s.played += 1; s.feel(); if mouth { s.onWord() }; if s.items.first?.sound != nil { s.play() } else { s.check() } } }
        }
        started(); feel(); if !player.isPlaying, !paused { player.play() }
    }
    private func check() { if speaking, !more, !usedBackup, items.isEmpty, played == queued { ranOut = true; player.stop(); done() } }

    private func backup() {
        usedBackup = true; if Voice.isNepali(text) { done(); return } // the Mac has no Nepali voice; the bubble still shows the words
        let u = AVSpeechUtterance(string: text); u.voice = mac; u.pitchMultiplier = 1.25; u.volume = volume; current = u; started(); synth.speak(u)
    }
    private var current: AVSpeechUtterance?
    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance u: AVSpeechUtterance) { DispatchQueue.main.async { if self.current === u { self.onWord() } } }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { DispatchQueue.main.async { if self.current === u { self.ranOut = true; self.done() } } }
}
