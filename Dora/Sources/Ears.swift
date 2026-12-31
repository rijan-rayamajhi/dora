import AVFoundation
import Speech

/// Hears "Hey Dora", then keeps the conversation open until it is over. All recognition happens on this Mac.
final class Ears {
    enum Mode { case off, wake, talk, hold }
    var onWake: () -> Void = {}, onPartial: (String) -> Void = { _ in }, onCommand: (Heard) -> Void = { _ in }, onProblem: (String) -> Void = { _ in }, onClosed: () -> Void = {}
    /// The Mac is locked: the microphone stays off, whatever else is wanted.
    var shut = false { didSet { if shut != oldValue { if shut { cancel() }; refresh() } } }
    var wakeWanted = false { didSet { if wakeWanted != oldValue { refresh() } } }
    /// While Dora talks, the microphone is ignored so it never answers itself.
    var muted = false { didSet { if muted != oldValue { lock.withLock { ring = [] }; refresh() } } }
    /// Seconds of silence before the conversation closes; nil keeps it open while a task is running.
    var patience: Double? = Ears.linger { didSet { armIdle() } }
    /// How long she goes on listening after she has answered, and after talk that was not for her.
    static let linger = 30.0, brief = 15.0
    private(set) var mode = Mode.off, open = false
    /// True while Dora speaks with echo cancelling on: she keeps listening, but only real cutting-in counts.
    var talking = false { didSet { if talking != oldValue { if talking { overHer = true }; if talking, words.isEmpty, !voiceNow { before = nil }; cutIn = false; hint(false); nodded = nil; talking ? idle?.invalidate() : armIdle() } } }
    var saying: () -> String = { "" }, onHint: (Bool) -> Void = { _ in }, onCutIn: () -> Void = {}, onLost: () -> Void = {}, onCalled: () -> Void = {}, onDuoEnd: () -> Void = {}
    /// The echo-cancelling engine; Dora's voice must play through it so it knows what to remove.
    private(set) var duplex = false
    private(set) var duo = AVAudioEngine()
    private var duoWatch: NSObjectProtocol?, duoBroken = false, cutIn = false, hinting = false, noisySince: Date?, nodded: (text: String, at: Date)?
    /// Someone is in the middle of a sentence right now.
    /// Called by name, or the key is held, and the request has not come yet; or words are coming in.
    var attending: Bool { held || open && (woke || Hush.isTalk(words)) }
    /// A voice is coming in at this moment, whether or not it has become words yet.
    /// In silence the recogniser sometimes writes "I'" or "I'. I'"; nobody said that.
    static func guess(_ t: String) -> Bool { t.allSatisfy { !$0.isLetter && !$0.isNumber || $0 == "I" || $0 == "i" } }
    private var finishing = false
    var goingOn: Bool { finishing || voiceNow || !words.isEmpty && goesOn }
    var voiceNow: Bool { let n = Date(), (a, b) = lock.withLock { (loudAt, loudFrom) }; return n.timeIntervalSince(a) < 0.6 && a.timeIntervalSince(max(b, endedAt)) > 0.12 }
    var hearing: Bool { !words.isEmpty && Date().timeIntervalSince(lock.withLock { loudAt }) < 0.7 }
    /// Words have come in that are not delivered yet.
    var midSentence: Bool { !words.isEmpty }
    /// Whose voice is in the sentence being heard right now.
    func whoNow() -> Owner.Verdict { Owner.shared.check(lock.withLock { clip }, last: 2)(0.3) }
    /// A "yes" said while her question was still ending is an answer.
    func lateNod() -> String? { if let n = nodded, Date().timeIntervalSince(n.at) < 1.5 { return n.text }; return nil }
    private(set) var lag = 0.0 // seconds from the last sound to the finished words
    var fromFile = false // self-tests feed sound in by hand

    private var engine = AVAudioEngine()
    private let lock = NSLock()
    private var listener: Listener?, ring: [AVAudioPCMBuffer] = [], clip: [AVAudioPCMBuffer] = [], clipLength = 0.0, loudAt = Date.distantPast, loudFrom = Date.distantPast, floor: Float = 0.004
    private var run = 0, held = false, released = true, words = "", quiet: Timer?, idle: Timer?, cycle: Timer?, failures = 0, ready = false

    static let wakeRE = #"\b(hey|hi|hay|okay|ok|a)[,.]? (dora|dorah|dorra|doora|dura|dara|dore|dor)\b[,.!?]?"#
    static func match(_ p: String, _ t: String) -> Bool { Pattern.match(p, t) }
    /// The words after "Hey Dora", or nil if it was not said.
    static func afterWake(_ t: String) -> String? { after(wakeRE, t) }
    /// The same phrase as the Nepali recogniser writes it.
    static let wakeNE = #"^\W*(hey|he|hay|hai|hi|ey|ए|हे|हेय)[,.]? ?(dora|doora|dorra|dura|dara|डोरा|दोरा|डोर|दोर|डुरा|डोरे)[a-z\x{0900}-\x{097F}]{0,2}[,.!?]?(?=\s|$)"#
    private static func after(_ p: String, _ t: String) -> String? {
        guard let re = Pattern.get(p), let m = re.matches(in: t, range: NSRange(t.startIndex..., in: t)).last, let r = Range(m.range, in: t) else { return nil }
        return String(t[r.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
    }
    static func stripped(_ h0: Heard) -> Heard {
        var h = h0; for (p, r) in [(#"^\W*(hey|hi|okay|ok)[,.]? (dora|dorah|dura|dara|dore|daughter|doris|dorris|zora)[?.,!]+\s*"#, ""), (#"^\W*dora[?.,!]*(\s+|$)"#, "")] { h.en = h.en.replacingOccurrences(of: p, with: r, options: [.regularExpression, .caseInsensitive]); h.ne = h.ne.replacingOccurrences(of: p, with: r, options: [.regularExpression, .caseInsensitive]) }
        var x = h; x.en = after(wakeRE, h.en) ?? h.en; x.ne = after(wakeNE, h.ne) ?? h.ne; if x.en.isEmpty && !h.en.isEmpty { x.ne = "" }; return x }
    /// After a pause one recogniser sometimes drops the last word or two that the other still has; then the fuller version is used.
    static func mended(_ h0: Heard) -> Heard {
        var h = h0
        for k in [\Heard.en, \Heard.ne] { h[keyPath: k] = h[keyPath: k].replacingOccurrences(of: #"(\p{L})[?.,]+(?=\p{Lu})"#, with: "$1 ", options: .regularExpression).replacingOccurrences(of: #"\?\.+$"#, with: "?", options: .regularExpression) }
        // In a long silence one recogniser may invent "I don't know. I don't know. I don't know."; the other doesn't have it.
        for (k, o) in [(\Heard.en, \Heard.ne), (\Heard.ne, \Heard.en)] where !h[keyPath: o].isEmpty {
            let t = h[keyPath: k]; guard let r = t.range(of: #"([^.?!।]{3,40}[.?!।])(\s+\1){2,}"#, options: .regularExpression) else { continue }
            let once = Manners.words(String(t[r])).prefix(3).joined(separator: " "); if !Manners.words(h[keyPath: o]).joined(separator: " ").contains(once) { h[keyPath: k] = t.replacingCharacters(in: r, with: "").trimmingCharacters(in: .whitespaces) }
        }
        let a = Manners.words(h.text), b = Manners.words(h.other)
        guard b.count > a.count, b.count <= a.count + 4, a.count > 2, Ears.unfinished(h.text), !Ears.unfinished(h.other), a.first == b.first else { return h }
        if h.nepali { h.ne = h.en } else { h.en = h.ne }; return h
    }
    /// Cut off according to the chosen version, or the other one lost a small word such as "of".
    static func open(_ h: Heard) -> Bool {
        if unfinished(h.text) || match(#"\w+\W+(um|uh|uhm|umm)\W*$"#, h.en) { return true }
        let w = Manners.words(h.other), a = Manners.words(h.text)
        return ["of", "the", "to", "and", "with", "from", "my"].contains(w.last ?? "") && !(h.other.hasSuffix("?") && !unfinished(h.other)) && (w.count == 1 || w.dropLast().last == a.last)
    }
    /// A sentence that stops on a joining word is not finished yet.
    static func unfinished(_ t: String) -> Bool {
        let last = t.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).last.map(String.init) ?? ""
        // The recogniser puts a question mark on "What is the capital of?" too; "What is it made of?" is a whole question.
        if t.hasSuffix("?") {
            if match(#"[+×÷=]\W*$"#, t) { return true }
            let w = Manners.words(t); guard w.count > 2 else { return false }
            return ["the", "a", "an", "my", "your", "and", "or", "every", "plus", "minus", "times"].contains(last) || (last == "of" && !["made", "afraid", "think", "thinking", "proud", "tired", "scared", "sick", "sort", "kind", "full", "part", "heard", "hear", "care", "out"].contains(w[w.count - 2]))
        }
        if match(#"^\W*((ok|okay|so|now|and|alright|dora|um|uh|also)\W+)*(let'?s do one thing|(just )?do one thing|one (more )?thing|i have (a|one) (question|request|task)( for you)?|listen|first of all|(no\W+)*what i('?m| am)? (saying|mean|trying to say|asking|want to say)( is)?|what i want (you to do )?is)\W*$"#, t.replacingOccurrences(of: "’", with: "'")) { return true }
        let w = Manners.words(t), before = w.dropLast().last ?? "", asks = w.contains { ["what", "where", "who", "how", "when", "why", "which", "whatever"].contains($0) }
        if t.hasSuffix(",") || t.hasSuffix("-") || match(#"[+×÷=]\W*$"#, t) { return true }
        // "What seven plus five is", "where are you looking at", "let's do that" are whole; "my name is", "tell him that" are not.
        if ["is", "are", "was", "were", "be"].contains(last) { return !asks && w.count > 2 && !["it", "this", "that", "he", "she", "there", "they", "you", "we", "i", "to"].contains(before) }
        if last == "that" { return ["so", "say", "him", "her", "them", "think", "know", "mean", "is"].contains(before) }
        if match(#"\b(what|which|who|where|when|how)('?s| is| are| was| would be)? (the|your|my) (best|most|\w{2,}est|price|difference)\W*$"#, t.replacingOccurrences(of: "’", with: "'")) { return true }
        if asks, ["to", "for", "with", "from", "of", "into"].contains(last) { return last == "of" && ["capital", "name", "price", "size", "population", "number", "color", "colour"].contains(before) }
        return ["plus", "minus", "times", "and", "or", "then", "to", "the", "a", "an", "my", "of", "for", "with", "from", "called", "um", "uh", "so", "but", "ani", "ra", "tyaspachhi", "tara", "ki", "mero", "euta", "र", "अनि", "तर", "मेरो", "every", "each", "i", "i'm", "we", "because", "if", "when", "which", "whose", "into", "onto", "will", "would", "should", "want", "wanted", "let's", "than", "between", "your", "our", "its", "it's", "there's", "kinaki", "bhane", "jun", "lai", "sanga", "किनकि", "भने", "सँग"].contains(last)
    }

    func permitted(_ then: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { s in
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                Task {
                    let good = s == .authorized && ok, able = good ? await Listener.prepare() : false
                    await MainActor.run {
                        if !good { self.onProblem("I need Microphone and Speech Recognition. Turn on Dora in System Settings, Privacy & Security.") }
                        else if !able { self.onProblem("On-device speech isn't ready. Turn on Dictation in System Settings, Keyboard, then try again.") }
                        self.ready = good && able; then(self.ready)
                    }
                }
            }
        }
    }

    // MARK: push to talk
    func hold() {
        released = false
        let go = { if !self.released { self.held = true; self.listen(.hold) } }
        ready ? go() : permitted { if $0 { go() } }
    }
    func release() { released = true; if held { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if self.held { self.deliver() } } } }
    /// Ends the conversation and goes back to waiting for "Hey Dora".
    func cancel() { released = true; held = false; open = false; refresh() }
    /// Forgets the words heard so far and listens afresh.
    func restart() { if open, !held { refresh() } }
    /// After Dora has spoken: drop scraps picked up meanwhile, unless somebody is talking at this moment.
    func freshEars() { if words.isEmpty, Date().timeIntervalSince(lock.withLock { loudAt }) > 0.5 { restart() } }
    /// Opens the microphone without "Hey Dora", for example when Dora asked a question.
    func converse() { guard ready, !open, !held else { return }; open = true; refresh() }

    // MARK: sound in
    /// Called on the audio thread with every piece of microphone sound.
    func accept(_ b: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        soundAt = Date(); listener?.feed(b); var loud = Float(1)
        if let d = b.floatChannelData?[0], b.frameLength > 0 {
            var s: Float = 0; for i in stride(from: 0, to: Int(b.frameLength), by: 4) { s += d[i] * d[i] }
            if s > 0 { realAt = soundAt } // a working microphone is never perfectly silent
            let r = sqrt(s / Float(b.frameLength / 4 + 1)); loud = r; floor = r < floor ? floor * 0.8 + r * 0.2 : floor * 0.9998 + r * 0.0002
            let least = min(0.02, max(0.006, floor * 3)); tones?.feed(b, quiet: least)
            if r > least { let n = Date(); if n.timeIntervalSince(loudAt) > 0.6 { loudFrom = n }; loudAt = n }
            level = level * 0.6 + r * 0.4; if talkingNow { peak = max(peak, level) }; if level > 0.02 { if noisySince == nil { noisySince = Date() } else if talkingNow, !hinting, Date().timeIntervalSince(noisySince!) > 0.18 { DispatchQueue.main.async { self.hint(true) } } } else { noisySince = nil }
        }
        if let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) {
            c.frameLength = b.frameLength; let bytes = Int(b.frameLength) * Int(b.format.streamDescription.pointee.mBytesPerFrame)
            for (x, y) in zip(UnsafeMutableAudioBufferListPointer(c.mutableAudioBufferList), UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: b.audioBufferList))) { memcpy(x.mData, y.mData, min(bytes, Int(y.mDataByteSize))) }
            if listener != nil { clip.append(c); clipLength += Double(c.frameLength) / c.format.sampleRate; while clipLength > 28, let f = clip.first { clipLength -= Double(f.frameLength) / f.format.sampleRate; clip.removeFirst() } }
            if let w = wake { offer(b, to: w, loud) }
            if ring.isEmpty { ringLength = 0 }; ring.append(c); ringLength += Double(c.frameLength) / c.format.sampleRate
            while ringLength > 4, let f = ring.first { ringLength -= Double(f.frameLength) / f.format.sampleRate; ring.removeFirst() }
        }
    }
    private var ringLength = 0.0, awake = 0.0
    /// While waiting for her name, the recogniser only works when there is something to hear: from just before a sound until well after it.
    private func offer(_ b: AVAudioPCMBuffer, to w: Wake, _ loud: Float) {
        let long = Double(b.frameLength) / b.format.sampleRate
        if loud > max(0.0012, floor * 1.6) {
            if awake <= 0 { var n = 0.0, from = ring.endIndex; while from > 0, n < 0.8 { from -= 1; n += Double(ring[from].frameLength) / ring[from].format.sampleRate }; ring[from...].forEach(w.feed) }
            awake = 3.5 // it answers in steps of a second or more, so real room sound has to follow the last word
        }
        guard awake > 0 else { return }
        w.feed(b); fed += long; awake -= long; if awake <= 0 { w.settle() }
    }
    /// Seconds of sound the recogniser was given, for the tests.
    private(set) var fed = 0.0
    /// At the first sound of someone else, Dora lowers her voice; if it wasn't speech she carries on as before.
    private func hint(_ on: Bool) {
        guard on != hinting, !on || (talking && !cutIn) else { return }
        hinting = on; onHint(on); trace?("lowered voice: \(on)"); if on { let mine = hintID + 1; hintID = mine; DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if self.hintID == mine, !self.cutIn { self.hint(false) } } }
    }
    private var weighing = false
    var trace: ((String) -> Void)?, tones: Tones?
    private(set) var peak: Float = 0
    private var hintID = 0, level: Float = 0
    private var talkingNow: Bool { talking }
    /// Switches to the echo-cancelling microphone for the rest of the conversation. The two microphones
    /// cannot run together, so this happens in the pause after a request, while she is thinking.
    func goDuplex(tries: Int = 0) {
        guard open, !duplex, !duoStarting, !duoBroken else { return }
        if fromFile { duplex = true; return }
        // Changing microphones loses a moment of sound, so it waits for a pause.
        if tries < 20, Date().timeIntervalSince(lock.withLock { loudAt }) < 0.35 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.goDuplex(tries: tries + 1) }; return }
        duoStarting = true; let t0 = Date(), b = Bridge { [weak self] c in guard let s = self else { return }; if s.duplex { s.keepRaw(c) } else if s.bridging { s.accept(c) } }
        bridge = b; bridging = b != nil; dropEngine()
        duoQueue.async { [weak self] in
            guard let s = self else { return }
            let ok = s.startDuo()
            DispatchQueue.main.async { if ok { s.trace?(String(format: "echo cancelling started in %.1fs", Date().timeIntervalSince(t0))); s.swapIn() } else { s.duoFailed() } }
        }
    }
    private var bridge: Bridge?, bridging = false, raw: [AVAudioPCMBuffer] = [], rawLength = 0.0, rawAt = Date.distantPast, overHer = false
    private func endBridge() { bridging = false; bridge?.stop(); bridge = nil; lock.withLock { raw = []; rawLength = 0 } }
    /// The microphone as it is, beside the echo-cancelled one. Called on the bridge's own thread.
    private func keepRaw(_ b: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard listener != nil else { return }; rawAt = Date()
        raw.append(b); rawLength += Double(b.frameLength) / b.format.sampleRate; while rawLength > 28, let f = raw.first { rawLength -= Double(f.frameLength) / f.format.sampleRate; raw.removeFirst() }
    }
    /// The sentence so far for her own ear and her sense for its end. Untouched sound where there is some; but not when she was speaking herself, because her voice is in it.
    private func sentence() -> [AVAudioPCMBuffer] {
        lock.withLock { !overHer && duplex && rawLength > clipLength - 0.5 && rawLength > 0.5 && Date().timeIntervalSince(rawAt) < 0.3 ? raw : clip }
    }
    private let duoQueue = DispatchQueue(label: "duo")
    private(set) var duoStarting = false
    /// Back to the ordinary microphone, where she can't listen while talking.
    private func duoFailed() { duoStarting = false; duoBroken = true; endBridge(); if mode != .off { _ = startEngine() } }
    /// A new engine each time: one made earlier can keep an old speaker rate, and the echo canceller refuses to start (-10875)
    /// unless both sides run at the microphone's rate. Starting is not enough either: sound must really arrive.
    private func startDuo() -> Bool {
        var problem = ""
        for channels in [2, 1, 2] as [AVAudioChannelCount] {
            let e = AVAudioEngine(), n = e.inputNode
            do {
                try n.setVoiceProcessingEnabled(true); n.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
                let f = n.outputFormat(forBus: 0); guard f.sampleRate > 0, f.channelCount > 0, let one = AVAudioFormat(standardFormatWithSampleRate: f.sampleRate, channels: 1), let out = AVAudioFormat(standardFormatWithSampleRate: f.sampleRate, channels: channels) else { problem = "no microphone"; continue }
                e.connect(e.mainMixerNode, to: e.outputNode, format: out)
                let arrived = DispatchSemaphore(value: 0); var first = true
                n.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in
                    if first { first = false; arrived.signal() }
                    guard let s = self, s.duplex else { return }
                    guard b.format.channelCount > 1, let c = AVAudioPCMBuffer(pcmFormat: one, frameCapacity: b.frameLength), let from = b.floatChannelData else { s.accept(b); return }
                    c.frameLength = b.frameLength; memcpy(c.floatChannelData![0], from[0], Int(b.frameLength) * 4); s.accept(c)
                }
                e.prepare(); try e.start()
                if arrived.wait(timeout: .now() + 1) == .success { DispatchQueue.main.sync { duo = e }; return true }
                problem = "no sound"
            } catch { problem = "\((error as NSError).code)" }
            n.removeTap(onBus: 0); e.stop()
        }
        Store.log("error", "echo cancelling: \(problem)"); return false
    }
    private func swapIn() {
        duoStarting = false; guard open else { stopDuo(); refresh(); return }
        duplex = true; bridging = false
        if trace == nil { Store.log("speed", "echo cancelling on, \(bridge == nil ? "without" : "with") the bridge") }
        duoWatch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: duo, queue: .main) { [weak self] _ in
            guard let s = self, s.duplex, !s.duo.isRunning else { return } // headphones plugged in or out
            Store.log("speed", "sound device changed"); s.onLost(); s.stopDuo(); s.refresh()
        }
    }
    private func stopDuo(_ then: (() -> Void)? = nil) {
        duplex = false; endBridge(); if let w = duoWatch { NotificationCenter.default.removeObserver(w); duoWatch = nil }
        onDuoEnd(); let e = duo; duo = AVAudioEngine() // nothing may keep the old one alive
        duoQueue.async { if e.isRunning { e.inputNode.removeTap(onBus: 0); e.stop(); try? e.inputNode.setVoiceProcessingEnabled(false) }; if let then { DispatchQueue.main.async(execute: then) } }
    }
    private func startEngine() -> Bool {
        if fromFile { return true }
        if duplex || duoStarting { return true }
        if engine.isRunning { return true }
        // Always a new engine: one used before the echo canceller ran starts happily but never delivers sound again.
        dropEngine(); engine = AVAudioEngine(); let e = engine
        engineWatch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            guard let s = self, s.engine === e, !s.duplex, !s.duoStarting, !s.stopping else { return }
            s.stopEngine(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { s.refresh() }
        }
        let n = e.inputNode; size(n, 2048); let f = n.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { onProblem("I can't find a microphone."); return false }
        n.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in self?.accept(b) }; tapped = true
        e.prepare(); do { try e.start(); lock.withLock { soundAt = Date(); realAt = max(realAt, Date().addingTimeInterval(-10)) }; return true } catch { onProblem("The microphone could not start."); return false }
    }
    private var engineWatch: NSObjectProtocol?, tapped = false
    /// Bigger pieces of sound wake the Mac less often. The echo canceller wants the usual size back.
    private func size(_ n: AVAudioInputNode, _ frames: UInt32) { guard let u = n.audioUnit else { return }; var x = frames; AudioUnitSetProperty(u, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &x, 4) }
    private func dropEngine() {
        if let w = engineWatch { NotificationCenter.default.removeObserver(w); engineWatch = nil }
        if tapped { engine.inputNode.removeTap(onBus: 0); size(engine.inputNode, 512); tapped = false }; if engine.isRunning { engine.stop() }
    }
    private func stopEngine() { if duplex { stopDuo() }; dropEngine(); lock.withLock { ring = [] } }

    // MARK: what to listen for
    private func detach() {
        run += 1; quiet?.invalidate(); idle?.invalidate(); cycle?.invalidate(); words = ""
        let (l, w) = lock.withLock { let x = (listener, wake); wake = nil; listener = nil; return x }; l?.cancel(); w?.cancel()
    }
    private func refresh() {
        guard !held else { return }
        detach(); mode = shut ? .off : open ? .talk : wakeWanted ? .wake : .off
        if !open, duplex { // the two microphones cannot overlap, so wait until this one has really stopped
            stopping = true; stopDuo { self.stopping = false; self.refresh() }; return
        }
        if stopping { return }
        if mode == .off { stopEngine() } else if !muted { open ? listen(.talk) : beginWake() }
    }
    private func beginWake() {
        guard startEngine() else { mode = .off; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if self.wakeWanted, !self.shut, self.mode == .off { self.refresh() } }; return }
        let mine = run, w = Wake(nepali: Listener.nepaliReady && Store.bool("nepali", true))
        w.onWake = { [weak self] t in guard let s = self, s.run == mine else { return }
            let judge = Owner.shared.check(s.lock.withLock { s.ring }, last: 2, calling: true)
            DispatchQueue.global(qos: .userInteractive).async { let v = judge(0.3); DispatchQueue.main.async { [weak self] in
            guard let s = self, s.run == mine else { return }
            if Owner.shared.strict, v.stranger { s.note("called by another voice, ignored: \(v.line)"); s.lock.withLock { s.ring = [] }; s.refresh(); return }
            s.note("woke: \(s.trace == nil ? t.split(separator: " ").suffix(2).joined(separator: " ") : String(t.suffix(60)))"); s.failures = 0; s.open = true; s.woke = true; s.patience = Ears.brief; s.onWake(); s.listen(.talk, early: true) } } }
        w.onFail = { [weak self] e in guard let s = self, s.run == mine else { return }; s.failures += 1; s.note("wake listening stopped: \(e)"); DispatchQueue.main.asyncAfter(deadline: .now() + min(5, 0.2 * Double(s.failures))) { if s.run == mine { s.refresh() } } }
        w.trace = trace; lock.withLock { wake = w; awake = 0 }; heartbeat(); if !fromFile { Scribe.shared.stay = wakeWanted; Scribe.shared.warm() }
        cycle = Timer.scheduledTimer(withTimeInterval: 600, repeats: false) { [weak self] _ in self?.renew() }
    }
    /// A fresh start now and then, but never while somebody is talking.
    private func renew() {
        if Date().timeIntervalSince(lock.withLock { loudAt }) > 3 { refresh() } else { cycle = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.renew() } }
    }
    private func note(_ t: String) { if let trace { trace(t) } else { Store.log("wake", t) } }
    /// Notices when the microphone has gone silent on its own, for example after sleep or a new headset, and starts it again.
    private func heartbeat() {
        guard pulse == nil, !fromFile else { return }; lock.withLock { soundAt = Date(); realAt = Date() }
        pulse = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            if let s = self, s.mode != .off, !s.duoStarting, !s.stopping { s.deafness(s.lock.withLock { (s.soundAt, s.realAt) }) }
            guard let s = self, s.mode != .off, !s.duoStarting, !s.stopping, Date().timeIntervalSince(s.lock.withLock { s.soundAt }) > 4 else { return }
            s.restarts += 1; s.note("no sound from the microphone, starting it again"); s.lock.withLock { s.soundAt = Date() }; s.stopEngine(); s.refresh()
        }
    }
    /// Says once that she can't hear, and once that she can again, instead of only trying in silence.
    private func deafness(_ last: (sound: Date, real: Date), now: Date = Date()) {
        switch Ears.deaf(told: told, restarts: restarts, silent: now.timeIntervalSince(last.sound), flat: now.timeIntervalSince(last.real)) {
        case .some(let t): told = !t.isEmpty; if told { note("told the user: \(t)"); onProblem(t) } else { restarts = 0; note("sound is back"); onProblem("I can hear you again.") }
        case nil: if now.timeIntervalSince(last.sound) < 1, !told { restarts = 0 }
        }
    }
    /// What to say; empty when sound is back, nil when there is nothing new.
    static func deaf(told: Bool, restarts: Int, silent: Double, flat: Double) -> String? {
        if told { return silent < 1 && flat < 1 ? "" : nil }
        if restarts >= 2, silent > 3 { return "I can't hear anything: your microphone gives no sound. Check it in System Settings, Sound, Input, or type to me." }
        if silent < 1, flat > 20 { return "Your microphone only gives silence, so I can't hear you. It may be muted, or the lid is closed. You can still type to me." }
        return nil
    }
    private var told = false, restarts = 0, realAt = Date()
    private var wake: Wake?, woke = false, pulse: Timer?, soundAt = Date(), stopping = false
    /// Starts a new sentence. `early` replays the last seconds, so words said right after "Hey Dora" are not lost.
    private func listen(_ m: Mode, early: Bool = false) {
        detach(); guard startEngine() else { held = false; open = false; mode = .off; return }
        mode = m; let mine = run, l = Listener(); begunAt = nil; looked = nil; seen = nil; Scribe.shared.poke()
        l.onText = { [weak self] h in if let s = self, s.run == mine { s.heard(Ears.mended(Ears.stripped(h)).text) } }
        overHer = talking; lock.withLock { raw = []; rawLength = 0; clip = early ? ring : []; clipLength = clip.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate }; if early { ring.forEach(l.feed) }; listener = l }
        armIdle()
    }
    private func heard(_ t: String) {
        guard !t.isEmpty, t != words, !Ears.guess(t) else { return }
        if talking, !cutIn {
            trace?("mic heard while she talks: “\(t)” -> \(Manners.judge(t, saying: saying()))")
            switch Manners.judge(t, saying: saying()) {
            case .nothing: return
            case .nod: nodded = (t, Date()); hint(false); return
            case .cutIn:
                // Her voice goes down at once, but she stops only for somebody she listens to. The check takes a tenth of a second.
                if Owner.shared.strict, !Manners.hasUrgent(t, saying: saying()) { hint(true); guard !weighing else { return }; weighing = true; let mine = run, judge = Owner.shared.check(lock.withLock { clip }, last: 3)
                    DispatchQueue.global(qos: .userInteractive).async { let v = judge(0.3); DispatchQueue.main.async { [weak self] in
                        guard let s = self else { return }; s.weighing = false; guard s.run == mine, s.talking, !s.cutIn else { return }
                        if v.who == .other { s.trace?("not stopping for another voice: \(v.line)"); return }
                        s.cutIn = true; s.hinting = false; s.onCutIn(); s.heard(t)
                    } }; return }
                cutIn = true; hinting = false; onCutIn()
            }
        }
        if words.isEmpty { let (a, b) = lock.withLock { (loudAt, loudFrom) }; begunAt = Ears.began(at: a, from: b, after: endedAt) }; words = t; idle?.invalidate(); onPartial(t); songAt = Song.question(t) == nil ? nil : songAt ?? Date(); if mode == .talk { wait(0.8) }
    }
    /// Done talking = enough silence since the last sound and no new words; steady background noise cannot hold it open for long.
    private func wait(_ silence: Double, since: Date = Date()) {
        quiet?.invalidate(); let left = min(max(lock.withLock { loudAt }.addingTimeInterval(silence).timeIntervalSinceNow, since.addingTimeInterval(0.3).timeIntervalSinceNow), since.addingTimeInterval(7).timeIntervalSinceNow)
        // "What song is this?" with the song still playing: there will be no silence to wait for.
        if mode == .talk, !held, let s = songAt, Date().timeIntervalSince(s) > 0.7 { deliver(); return }
        // In the first moment of silence she asks herself if the sentence is over. If it clearly is, she answers at once.
        let last = lock.withLock { loudAt }, still = Date().timeIntervalSince(last)
        if Scribe.sense, mode == .talk, still > 0.15, Date().timeIntervalSince(lookedAt) > 0.25, looked == nil || looked!.at != last || (looked!.times == 1 && still > 0.35) || (looked!.times == 2 && still > 0.7) { lookedAt = Date(); look(last) }
        // Not sure: she starts on the answer after half a second, without a word. If they go on, it is dropped and the whole sentence is used.
        if silence < 1, still > 0.5, let s = seen, s.at == last, s.turn >= 0.2 { deliver(); return }
        // It sounds as if more is coming: she gives them time instead of cutting the sentence in two.
        if silence < 1, mode == .talk, !held, still < Ears.hold(seen.flatMap { $0.at == last ? $0.turn : nil }, words), Date().timeIntervalSince(since) < 7 { quiet = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { [weak self] _ in self?.wait(silence, since: since) }; return }
        if left <= 0.01 { deliver(); return }
        quiet = Timer.scheduledTimer(withTimeInterval: min(left, 0.05), repeats: false) { [weak self] _ in self?.wait(silence, since: since) }
    }
    /// The least silence before a sentence is taken as finished. In the first moments the small model often takes a finished sentence for an open one;
    /// after 0.7 seconds that is rare (1 in 16 on recordings), so she looks once more then, and if it still sounds open she waits.
    static func hold(_ turn: Double?, _ words: String) -> Double {
        guard let turn, turn >= 0, turn < 0.2, Manners.answer(words) == nil else { return 0 }
        return words.hasSuffix("?") && !unfinished(words) ? 1.3 : 2
    }
    private var looked: (at: Date, times: Int)?, seen: (at: Date, text: String?, turn: Double)?, begunAt: Date?, lookedAt = Date.distantPast, endedAt = Date.distantPast
    /// How sure she must be that they have finished. On recordings this finds 97 of 100 finished sentences and ends 1 in 11 too early, which joining the pieces puts right.
    static let over = 0.5
    private func look(_ last: Date) {
        looked = (last, looked?.at == last ? looked!.times + 1 : 1); let mine = run, earlier = goesOn ? before!.sound : [], sound = earlier + sentence(), other = earlier + lock.withLock { clip }
        DispatchQueue.global(qos: .userInteractive).async { let x = Owner.flat(sound), y = Scribe.trimmed(x).count > 3200 ? [] : Owner.flat(other); DispatchQueue.main.async { Scribe.shared.write(x, or: y) { [weak self] t, turn in
            guard let s = self, s.run == mine, s.mode == .talk, s.lock.withLock({ s.loudAt }) == last else { return } // they went on talking
            s.seen = (last, t, turn); if s.trace == nil { Store.log("turn", String(format: "finished? %.2f after %.2fs of quiet", turn, Date().timeIntervalSince(last)) + (turn < 0 ? String(format: ", loudest %.4f, other microphone %.4f, %.1fs", x.reduce(0) { max($0, abs($1)) }, y.reduce(0) { max($0, abs($1)) }, Double(x.count) / 16000) : "")) }; s.trace?(String(format: "finished? %.2f after %.2fs of quiet: ", turn, Date().timeIntervalSince(last)) + (t ?? ""))
            if Ears.isOver(turn, s.words, t) { s.deliver() }
        } } }
    }
    /// When the voice came in that these words belong to; nil if there was no new sound since the last sentence, only a guess in the silence.
    static func began(at: Date, from: Date, after end: Date) -> Date? { at <= end ? nil : max(from, end) }
    /// She has already answered the sentence before. What comes now is new, and is not glued to it.
    var answered: () -> Bool = { false }
    /// The sentence delivered last, in case the one now being said is only its second half.
    private var before: (sound: [AVAudioPCMBuffer], en: String, first: Bool, sure: Bool)?
    private var firstAt: Date?, songAt: Date?
    private var goesOn: Bool { guard let b = before, let s = begunAt, !answered() else { return false }; return s.timeIntervalSince(endedAt) < (b.sure ? 1.5 : 3) && b.sound.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate } < 20 }
    static func isOver(_ turn: Double, _ words: String, _ mix: String?) -> Bool {
        let short = Manners.answer(words) != nil || App.stops.contains(words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .,!?।")))
        return short || turn >= over && !unfinished(words) && !(mix.map(unfinished) ?? false)
    }
    /// Without "Hey Dora" at the start, however her own ear spelled it ("hey daughter", "हे दोरा").
    static func uncalled(_ t: String) -> String {
        for p in [#"^\W*((hey|heay|hay|hei|he|hi|heed|head|ok|okay|है|हे|हेय|हेइ|ए|एइ|हाई|हाइ)\W+(dora|dorah|dorra|doora|dura|dara|dore|dor|zora|nora|daughter|doris|door a)(?![\p{L}\p{M}'])|dora(?![\p{L}\p{M}']))\W*"#,
                  #"^\W*((hey|heay|hay|hei|he|hi|है|हे|हेय|हेइ|ए|एइ|हाई|हाइ)\s+)[डदढ][ोौुूॉ]?र[ाेोआ]?(?![\p{L}\p{M}])\W*"#] {
            let n = t as NSString; if let m = Pattern.get(p)?.firstMatch(in: t, range: NSRange(location: 0, length: n.length)) { return n.substring(from: m.range.upperBound) } // Swift's own search trips over Nepali vowel signs
        }
        return t
    }
    private func deliver() {
        quiet?.invalidate(); guard let l = lock.withLock({ let l = listener; listener = nil; return l }) else { return }
        let byHand = held, mine = sentence(), sound = (goesOn && !held ? before!.sound : []) + mine, other = lock.withLock { clip }, whose = Owner.shared.check(lock.withLock { clip })
        let quietAt = lock.withLock { loudAt }, ready = seen.flatMap { $0.at == quietAt && !byHand ? $0 : nil }, soon = goesOn, half = before, from = soon ? firstAt ?? begunAt : begunAt; firstAt = from
        before = byHand ? nil : ((soon ? half!.sound : []) + mine, "", woke || soon && half!.first, (seen?.turn ?? 0) >= Ears.over); seen = nil; looked = nil; songAt = nil; endedAt = Date(); let stamp = endedAt; finishing = soon
        held = false; l.onText = { _ in }; refresh() // the next sentence is already being listened to
        let ended: (Heard, String?) -> Void = { [weak self] x, mix in var h = x; if h.text.count < 4, max(h.enSure, h.neSure) < 0.35 { h = Heard() } // a cough, not a word
            else if let t = mix.map({ self?.woke == true || soon && half!.first ? Ears.uncalled($0) : $0 })?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty || !(mix ?? "").isEmpty { if t.isEmpty { h = Heard() }; h.ne = t; h.neSure = 0.9; h.neDoubt = []; h.mixed = true }
            guard let s = self else { return }; if s.endedAt == stamp { s.finishing = false }; if Ears.guess(h.text) { h = Heard() }; s.lag = Date().timeIntervalSince(quietAt)
            let first = s.woke || soon && half!.first; s.woke = false; var clean = Ears.mended(Ears.stripped(h))
            if soon, let e = half?.en, !e.isEmpty { clean.en = clean.en.isEmpty ? e : e.trimmingCharacters(in: CharacterSet(charactersIn: " .,?!")) + " " + clean.en; if !h.mixed, !clean.ne.isEmpty { clean.ne = clean.en } }
            if s.endedAt == stamp { s.before?.en = clean.en }
            let v = whose(0.4); if Owner.shared.strict, v.who == .other, s.endedAt == stamp { s.before = nil } // never one person's words joined to another's
            for k in [\Heard.en, \Heard.ne] { if let q = Song.question(clean[keyPath: k]) { clean[keyPath: k] = q } } // without the words of the song
            if Explore.called(h.en) || Explore.called(h.ne) || first && (Explore.asked(clean.en, first: true) || Explore.asked(clean.ne, first: true)) { clean.en = "Dora the Explorer"; clean.ne = clean.en; clean.enSure = 1; clean.enDoubt = [] } // said to her by name, so the name stays
            if s.trace != nil { s.trace?("with names: \(h.withNames)") }; clean.known = Words.missed(h.withNames, in: [h.en, h.ne]) ? h.withNames : ""; clean.first = first; clean.soon = soon; clean.from = from; if first, clean.text.isEmpty, s.open { s.woke = true } // only her name so far; what comes next is still said to her
             clean.named = Manners.named(h.en) || Manners.named(h.ne); clean.voice = v; clean.voice.trusted = byHand
            if first { for k in [\Heard.en, \Heard.ne] { clean[keyPath: k] = clean[keyPath: k].replacingOccurrences(of: #"^\W*(hey (daughter|doris|door))[.?!]+\s*"#, with: "", options: [.regularExpression, .caseInsensitive]) } }
            if clean.text.isEmpty, !h.text.isEmpty, !first { s.onCalled() } else { s.onCommand(clean) } }
        // Two ears work at the same time: Apple's English, and Dora's own for Nepali mixed with English.
        var first: Heard?, mix: String?, written = false
        func both() { guard written, let x = first else { return }; first = nil; ended(x, mix) }
        if let r = ready, r.text != nil || !Scribe.ready { mix = r.text; written = true }
        else if Scribe.ready { DispatchQueue.global(qos: .userInteractive).async { let x = Owner.flat(sound), y = Scribe.trimmed(x).count > 3200 ? [] : Owner.flat(other); DispatchQueue.main.async { Scribe.shared.write(x, or: y) { t, _ in mix = t; written = true; both() } } } } else { written = true }
        // Apple's final words are only worth a short wait when the sentence is English.
        l.finish(within: ready == nil || (ready!.text ?? "").isEmpty ? 2 : Heard.share(ready!.text!) >= 0.25 ? 0.05 : 0.35) { first = $0; both() }
    }
    private func armIdle(_ again: Double? = nil, _ extra: Double = 0) {
        idle?.invalidate(); guard open, !muted, !talking, !held, words.isEmpty, let p = again ?? patience else { return }
        idle = Timer.scheduledTimer(withTimeInterval: p, repeats: false) { [weak self] _ in 
            guard let s = self else { return }
            if extra < 8, Date().timeIntervalSince(s.lock.withLock { s.loudAt }) < 1.5 { s.armIdle(1, extra + 1); return } // someone has just started talking
            s.open = false; s.refresh(); s.onClosed()
        }
    }
}
