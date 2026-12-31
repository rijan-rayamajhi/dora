import CryptoKit
import AppKit
import AVFoundation
import ServiceManagement
import Speech
import SwiftUI

/// Records what the microphone hears while a voice is being learned. Nothing is written to disk.
final class Recorder {
    private var engine = AVAudioEngine(), got: [AVAudioPCMBuffer] = [], on = false
    private let lock = NSLock()
    private(set) var level: Float = 0
    func start() -> Bool {
        stop(); if fromFile { return true }; engine = AVAudioEngine(); let n = engine.inputNode, f = n.outputFormat(forBus: 0); guard f.sampleRate > 0, f.channelCount > 0 else { return false }
        n.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in
            self?.feed(b)
        }
        on = true; engine.prepare(); do { try engine.start(); return true } catch { stop(); return false }
    }
    func feed(_ b: AVAudioPCMBuffer) {
        guard let c = b.copy() as? AVAudioPCMBuffer, let d = c.floatChannelData?[0] else { return }
        var e: Float = 0; for i in 0..<Int(c.frameLength) { e += d[i] * d[i] }
        lock.withLock { got.append(c); level = level * 0.5 + sqrt(e / Float(max(1, c.frameLength))) * 0.5 }
    }
    /// Tests put recordings in here instead of the microphone.
    var fromFile = false
    func stop() { if on { engine.inputNode.removeTap(onBus: 0); engine.stop(); on = false }; lock.withLock { got = [] } }
    var sound: [Float] { Owner.flat(lock.withLock { got }) }
    func clear() { lock.withLock { got = [] } }
}

/// Downloads Dora's speaking voice the first time, from one fixed version.
final class VoiceFetch: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var part = 0.0
    @Published var running = false
    @Published var problem = ""
    static let dir = VoiceBox.models.appendingPathComponent("hub/mlx-audio/mlx-community_OmniVoice-bf16"), version = "8fb0b754cad788aaefec690cd55c207e8a628f85"
    /// Size and SHA-256 of every file of this version, as published. Anything else is thrown away.
    static let sums: [(name: String, size: Int, sum: String)] = [
        ("config.json", 2238, "e2e13755cca29061b09d0c0c4b945e1a65179de8ec522de18e86794425f86c9f"),
        ("tokenizer.json", 11423986, "408f669b7e2b045fdf54201d815bd364e6667dbd845115da81239c40bc6dcfd1"),
        ("tokenizer_config.json", 533, "49f78845596a82bf15c83673794bdf9f76f812b11f60ab6a2239d9be65b00676"),
        ("chat_template.jinja", 4168, "a55ee1b1660128b7098723e0abcd92caa0788061051c62d51cbe87d9cf1974d8"),
        ("audio_tokenizer/config.json", 2531, "eefb20806f7104e77c9a5277c9df0f9bb8826b08eb1d4e8ab2b9829b6ef9fac1"),
        ("audio_tokenizer/preprocessor_config.json", 206, "ae61eea88558608ee2fa86d2aec9fce8d99a5ff75d09cb7651ccce21ae1d9084"),
        ("audio_tokenizer/model.safetensors", 402864930, "8ef745bfbabeb3bd9ebbdc69e7b6a05e43e191d0208dabfcf7adc42ca89c6580"),
        ("model.safetensors", 1225192351, "5768f3f1d11ee8b3ec31fe906e5d6f5934fdc397e3e5b818de85b70b0e1a2e7e"),
        // Her ear for Nepali mixed with English.
        ("ear/config.json", 275631, "93799876085b3ecb9b20f0e2de53d759f3b17d7472b9d4895e568469c8c6d0e8"),
        ("ear/model.safetensors", 897644230, "72f40413c9585eead412b7f3b675b64f94d3b86c4b40b88e21357c7fcc265846")]
    static func place(_ f: String) -> URL { f.hasPrefix("ear/") ? VoiceBox.models.appendingPathComponent(f) : dir.appendingPathComponent(f) }
    static func link(_ f: String) -> URL {
        f.hasPrefix("ear/") ? URL(string: "https://huggingface.co/officialuser/sravaani-nepali-english-codemix-asr-MLX/resolve/eb11dc96170d9bc122bc5f45785dc13dac0e3edf/\(f.dropFirst(4))")! : URL(string: "https://huggingface.co/mlx-community/OmniVoice-bf16/resolve/\(version)/\(f)")!
    }
    static var all: Bool { VoiceBox.ready && Scribe.here }
    static let files = sums.map(\.name)
    static func whole(_ name: String, at u: URL) -> Bool {
        guard let want = sums.first(where: { $0.name == name }), (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) == want.size, let h = try? FileHandle(forReadingFrom: u) else { return false }
        defer { try? h.close() }; var sum = SHA256()
        while let d = autoreleasepool(invoking: { try? h.read(upToCount: 8 << 20) }), !d.isEmpty { sum.update(data: d) }
        return sum.finalize().map { String(format: "%02x", $0) }.joined() == want.sum
    }
    private var left: [String] = [], total = Double(sums.reduce(0) { $0 + $1.size }), before = 0.0
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
    func start() {
        guard !running, !VoiceFetch.all else { return }
        let free = (try? Store.dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 9_000_000_000
        guard free > 4_000_000_000 else { problem = "This needs about 4 GB of free space."; return }
        for d in [VoiceFetch.dir.appendingPathComponent("audio_tokenizer"), Scribe.dir] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        before = 0; problem = ""; running = true
        // Files from an earlier try are used only when they are whole.
        DispatchQueue.global(qos: .userInitiated).async { let need = VoiceFetch.files.filter { !VoiceFetch.whole($0, at: VoiceFetch.place($0)) }
            DispatchQueue.main.async { self.left = need; self.before = Double(VoiceFetch.sums.filter { !need.contains($0.name) }.reduce(0) { $0 + $1.size }); self.next() } }
    }
    private func next() {
        guard let f = left.first else { finish(); return }
        session.downloadTask(with: VoiceFetch.link(f)).resume()
    }
    /// The voice engine looks for this list to know that everything is there.
    private func finish() {
        let list = VoiceFetch.files.filter { !$0.hasPrefix("ear/") }.map { f -> [String: Any] in ["rfilename": f, "size": (try? FileManager.default.attributesOfItem(atPath: VoiceFetch.dir.appendingPathComponent(f).path)[.size] as? Int) ?? 0] }
        try? Data(Brain.json(["revision": VoiceFetch.version, "files": list]).utf8).write(to: VoiceFetch.dir.appendingPathComponent(".mlx-audio-snapshot.json")); part = 1; running = false
    }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData b: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite e: Int64) { part = min(0.99, (before + Double(w)) / total) }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo u: URL) {
        guard let f = left.first else { return }
        guard (t.response as? HTTPURLResponse)?.statusCode == 200 else { stop("The download didn't work. Try again later."); return }
        let to = VoiceFetch.place(f); try? FileManager.default.removeItem(at: to)
        do { try FileManager.default.moveItem(at: u, to: to) } catch { stop("I couldn't save the voice."); return }
        DispatchQueue.global(qos: .userInitiated).async { let ok = VoiceFetch.whole(f, at: to)
            DispatchQueue.main.async {
                guard self.running, self.left.first == f else { return }
                guard ok else { try? FileManager.default.removeItem(at: to); Store.log("error", "voice file \(f) is damaged or not the right one"); self.stop("A part of the voice arrived damaged, so I threw it away. Try again."); return }
                self.before += Double(VoiceFetch.sums.first { $0.name == f }?.size ?? 0); self.left.removeFirst(); self.next()
            } }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) { if e != nil { stop("The internet connection broke off. Try again.") } }
    private func stop(_ t: String) { problem = t; running = false; left = [] }
}

final class SetupModel: ObservableObject {
    enum Page: Int, CaseIterable { case hello, claude, permissions, sound, voice, about, ready }
    @Published var page = Page.hello
    /// Opened from the menu for one thing only.
    @Published var single = false
    @Published var claude = Claude.checking
    enum Claude: Equatable { case checking, missing, signedOut, ready(String) }
    @Published var mic = false
    @Published var speech = false
    @Published var access = false
    @Published var screen = false
    @Published var nepali = Store.bool("nepali", true)
    @Published var sound = Voice.chosen
    @Published var wake = Store.bool("wake", false)
    @Published var login = SMAppService.mainApp.status == .enabled
    // learning the voice
    enum Teaching: Equatable { case idle, listening, done(good: Bool), failed(String) }
    @Published var teaching = Teaching.idle
    @Published var line = 0
    @Published var level: Float = 0
    @Published var hint = ""
    @Published var mode = Owner.shared.mode
    @Published var profile: [String: String] = [:]
    @Published var drafting = false
    @Published var warning = ""
    let fetch = VoiceFetch(), recorder = Recorder()
    weak var app: App?
    private var teach = Owner.Teach(), clock: Timer?, heardAt = Date.distantPast, begunAt = Date(), misses = 0, busy = false

    /// Two near, in each language, and two from further away, so she knows how the owner sounds across the room.
    var lines: [(text: String, far: Bool)] {
        [("Hey Dora, what do I have on my calendar today?", false), ("Open my latest download and tell me what it says.", false)]
            + (nepali ? [("डोरा, आज मौसम कस्तो छ, अनि भोलि पानी पर्छ कि पर्दैन?", false), ("मलाई एउटा राम्रो गीत बजाइदेऊ न, अलि बिस्तारै।", false)] : [("Please remind me to call home at seven in the evening.", false), ("Find the photos from last summer and show me the best ones.", false)])
            + [("Yes, go ahead. No, not that one, the other one please.", false), ("Hey Dora, stop the music and turn the volume down.", true), ("Close all the windows and tell me when you are finished.", true)]
    }
    func refresh() {
        mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized; speech = SFSpeechRecognizer.authorizationStatus() == .authorized
        access = AXIsProcessTrusted(); screen = CGPreflightScreenCaptureAccess()
    }
    func checkClaude() {
        claude = .checking; guard Brain.claude() != nil else { claude = .missing; return }
        Brain.once(["auth", "status"], limit: 15) { [weak self] t in
            let j = t.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } ?? [:]
            guard j["loggedIn"] as? Bool == true else { self?.claude = .signedOut; return }
            self?.claude = .ready((j["subscriptionType"] as? String).map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "")
        }
    }
    /// Signing in is the person's own job, in Terminal and their browser; Dora never sees it.
    func signIn() {
        guard let exe = Brain.claude() else { return }
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("Sign in to Claude Code.command"), c = Brain.environment()["CLAUDE_CONFIG_DIR"].map { "export CLAUDE_CONFIG_DIR='\($0.replacingOccurrences(of: "'", with: "'\\''"))'\n" } ?? ""
        try? Data("#!/bin/zsh\n\(c)'\(exe)' auth login\n".utf8).write(to: f); try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path); NSWorkspace.shared.open(f)
    }

    // MARK: learning the voice
    func startTeaching() {
        guard teaching != .listening else { return }
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { [weak self] in
            guard let s = self else { return }; s.refresh()
            guard ok else { s.teaching = .failed("I need the microphone for this. Turn on Dora in System Settings, Privacy & Security, Microphone."); return }
            s.app?.quiet(true); s.teach = Owner.Teach(); s.line = 0; s.misses = 0; s.hint = ""
            // The listening microphone needs a moment to let go.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { guard s.recorder.start() else { s.teaching = .failed("I can't find a microphone."); s.app?.quiet(false); return }; s.teaching = .listening; s.fresh(); s.clock = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak s] _ in s?.beat() } }
        } }
    }
    func stopTeaching() { clock?.invalidate(); clock = nil; if teaching == .listening { teaching = .idle }; recorder.stop(); level = 0; app?.quiet(false) }
    private func fresh() { recorder.clear(); begunAt = Date(); heardAt = .distantPast; spoke = 0; busy = false }
    private var spoke = 0.0, floor: Float = 0.004
    /// A sentence is over after a second of silence; then the next one comes by itself.
    private func beat() {
        level = recorder.level; guard !busy else { return }
        floor = min(max(level, 0.0005), floor * 1.01); if level > max(0.006, floor * 3) { heardAt = Date(); spoke += 0.1 }
        let long = Date().timeIntervalSince(begunAt) > 14
        guard long && spoke > 0.5 || spoke > 1.2 && Date().timeIntervalSince(heardAt) > 1 else { if long { hint = "I can't hear you yet. Read the sentence out loud."; fresh() }; return }
        busy = true; let x = recorder.sound; var t = teach
        DispatchQueue.global(qos: .userInitiated).async { let bad = Owner.shared.teach(&t, x); DispatchQueue.main.async { [weak self] in self?.judged(t, bad) } }
    }
    private func judged(_ t: Owner.Teach, _ bad: Owner.Teach.Problem?) {
        guard teaching == .listening else { return }
        if let bad {
            misses += 1
            if misses > 5 || bad == .broken { stopTeaching(); teaching = .failed(bad == .broken ? "Voice matching doesn't work on this Mac right now." : "I couldn't hear you well enough. Try again somewhere quieter, or closer to the Mac."); return }
            hint = [.short: "That was a bit short. Read the whole sentence, please.", .quiet: "A little louder, please.", .noisy: "It's noisy here. Once more, please.", .different: "That sounded like a different voice. Once more, just you."][bad] ?? ""
            fresh(); return
        }
        teach = t; hint = ""; NSSound(named: "Tink")?.play(); line += 1
        if line < lines.count { fresh(); return }
        let good = Owner.agreement(teach) >= 0.5
        Owner.shared.keep(teach); Owner.shared.mode = .trial; mode = .trial; stopTeaching(); teaching = .done(good: good); Store.log("voice", String(format: "learned the owner's voice, agreement %.2f", Owner.agreement(teach)))
    }

    // MARK: about the owner
    func loadProfile() {
        profile = Profile.read(); warning = ""; guard profile.isEmpty, !drafting else { return }
        if Store.read(Store.memory).count > 20 { drafting = true; Brain.draft { [weak self] d in guard let s = self else { return }; s.drafting = false; for (k, v) in d where (s.profile[k] ?? "").isEmpty { s.profile[k] = v } } }
        else { profile["Name"] = NSFullUserName().split(separator: " ").first.map(String.init) ?? "" }
    }
    /// `anyway`: the window is closing, so every other line is saved and the one with a secret keeps what it said before.
    func saveProfile(anyway: Bool = false) -> Bool {
        if anyway { let old = Profile.read(); for t in Profile.topics where Profile.secret(profile[t.key] ?? "") { profile[t.key] = old[t.key] ?? "" } }
        if let k = Profile.topics.first(where: { Profile.secret(profile[$0.key] ?? "") }) { warning = "“\(k.label)” looks like it has a password, code or ID number in it. Please take that out. If you close the window now, only that line is not saved."; return false }
        warning = ""; if profile.mapValues(Profile.tidy).filter({ !$0.value.isEmpty }) == Profile.read() { return true }
        Profile.write(profile); app?.refreshBrain(); return true
    }
    func leave(_ p: Page) -> Bool { if p == .voice, teaching == .listening { stopTeaching() }; return p == .about ? saveProfile() : true }
    func enter(_ p: Page) { switch p { case .claude: checkClaude(); case .about: loadProfile(); case .voice: if teaching != .listening { teaching = .idle; line = 0; hint = "" }; default: break } }
}

final class Setup: NSObject, NSWindowDelegate {
    let model = SetupModel(), win: NSWindow
    private var timer: Timer?
    init(app: App?) {
        win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(); model.app = app
        win.title = "Set up Dora"; win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden; win.isMovableByWindowBackground = true; win.isReleasedWhenClosed = false; win.appearance = NSAppearance(named: .darkAqua); win.delegate = self
        win.contentView = NSHostingView(rootView: SetupView(m: model) { [weak self] in self?.win.close() }); win.setContentSize(NSSize(width: 560, height: 660))
    }
    func open(_ page: String, visible: Bool = true) {
        let p: SetupModel.Page = ["voice": .voice, "about": .about, "permissions": .permissions, "sound": .sound, "ready": .ready, "claude": .claude][page] ?? .hello
        model.single = ["voice", "about", "permissions"].contains(page); model.refresh(); model.mode = Owner.shared.mode; model.wake = Store.bool("wake", false); if !(p == .voice && model.teaching == .listening) { model.page = p; model.enter(p) }
        timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.model.refresh() }
        guard visible else { return }
        if !win.isVisible { win.center() }; win.toFront()
    }
    /// The first try to close with a secret in the page shows the warning; the second closes and saves the rest.
    func windowShouldClose(_ w: NSWindow) -> Bool { model.page != .about || !model.warning.isEmpty || model.saveProfile() }
    func windowWillClose(_ n: Notification) { timer?.invalidate(); if model.page == .about { _ = model.saveProfile(anyway: true) } else { _ = model.leave(model.page) }; if !model.single { Store.d.set(true, forKey: "met"); Store.d.set(true, forKey: "setupOffered") } }
}

struct SetupView: View {
    @ObservedObject var m: SetupModel
    var close: () -> Void
    private let violet = Color(red: 0.42, green: 0.40, blue: 0.96), soft = Color(red: 0.77, green: 0.78, blue: 1)
    var body: some View {
        VStack(spacing: 0) {
            PetFace(mood: m.page == .hello ? "wave" : m.teaching == .listening ? "listen" : m.page == .ready ? "done" : "idle").frame(width: 128, height: 150).padding(.top, 14)
            VStack(spacing: 14) { page }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.horizontal, 40).padding(.top, 6)
            footer.padding(.horizontal, 28).padding(.bottom, 24)
        }
        .frame(width: 560).frame(maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(red: 0.13, green: 0.11, blue: 0.30), Color(red: 0.05, green: 0.05, blue: 0.13)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .foregroundStyle(.white).environment(\.colorScheme, .dark).tint(violet).ignoresSafeArea()
    }
    private func title(_ t: String, _ s: String) -> some View {
        VStack(spacing: 7) { Text(t).font(.system(size: 23, weight: .bold)); Text(s).font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.78)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
    }
    private func card<V: View>(@ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 12, content: v).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.07), in: .rect(cornerRadius: 18)) }
    private func pill(_ t: String, _ strong: Bool = false, _ a: @escaping () -> Void) -> some View { Button(action: a) { Text(t).padding(.horizontal, 18).frame(height: 32) }.buttonStyle(GlassPill(color: strong ? violet.opacity(0.9) : .white.opacity(0.14))) }

    @ViewBuilder private var page: some View {
        switch m.page {
        case .hello:
            title("Hi, I'm Dora!", "I live on your screen and do things on your Mac when you ask, by voice or by typing.")
            card {
                point("mic.fill", "Your voice stays on this Mac", "I turn speech into text right here. No recordings are kept.")
                point("cloud.fill", "Claude does the thinking", "Your words, and what I look at on screen for a task, go to Claude through your own Claude Code plan.")
                point("hand.raised.fill", "I ask before risky things", "Deleting, paying or installing always needs your yes.")
            }
        case .claude:
            title("Claude Code", "This is my brain. It uses your paid Claude plan, so there is no key to buy.")
            card {
                switch m.claude {
                case .checking: HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Checking…") }
                case .ready(let plan): row("checkmark.circle.fill", .green, "Ready", plan.isEmpty ? "Claude Code is signed in." : "Claude Code is signed in, plan: \(plan).")
                case .missing: row("arrow.down.circle.fill", .orange, "Not installed yet", "Install Claude Code from its website, then come back here."); HStack { pill("Open the Website", true) { NSWorkspace.shared.open(URL(string: "https://claude.com/claude-code")!) }; pill("Check Again") { m.checkClaude() } }
                case .signedOut: row("person.crop.circle.badge.exclamationmark", .orange, "Not signed in yet", "Terminal opens and takes you to your browser. I never see your password."); HStack { pill("Sign In", true) { m.signIn() }; pill("Check Again") { m.checkClaude() } }
                }
            }
        case .permissions:
            title("What I'm allowed to do", "macOS asks you about each one. You can skip any of them and turn it on later.")
            card {
                allow("mic.fill", "Microphone", "to hear you", m.mic) { ask(.audio) }
                allow("waveform", "Speech Recognition", "to turn your words into text, on this Mac", m.speech) { SFSpeechRecognizer.requestAuthorization { s in if s != .authorized { pane("Privacy_SpeechRecognition") } } }
                allow("cursorarrow.click.2", "Accessibility", "to click, type and use the mouse for you", m.access) { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
                allow("rectangle.dashed", "Screen Recording", "to see what's on screen when a task needs it", m.screen) { if !CGRequestScreenCaptureAccess() { pane("Privacy_ScreenCapture") } }
            }
            Text("After you allow Screen Recording, macOS may ask to quit and reopen me. That's normal. When I first use an app such as Notes, macOS asks once for that app too.").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        case .sound:
            title("How we talk", "Choose your languages and how I sound.")
            card {
                Toggle(isOn: Binding(get: { m.nepali }, set: { m.nepali = $0; Store.d.set($0, forKey: "nepali"); if $0 { Task { await Listener.prepareNepali() } } })) { line("I also speak Nepali") }.toggleStyle(.switch)
                Divider().opacity(0.4)
                if VoiceFetch.all || m.fetch.part >= 1 {
                    Text("My voice").font(.system(size: 13.5, weight: .medium))
                    HStack(spacing: 8) { ForEach(Voice.choices, id: \.0) { k, t in pill(t, m.sound == k) { m.sound = k; Store.d.set(k, forKey: "voice"); m.app?.voice.say(m.nepali ? "Hi! This is how I sound. के छ खबर?" : "Hi! This is how I sound.") } } }
                } else { Download(f: m.fetch, pill: { AnyView(pill($0, true, $1)) }) }
            }
        case .voice: voice
        case .about:
            title("About you", m.drafting ? "I'm filling this in from what I already know…" : "So I get things right the first time. Everything here is optional.")
            VStack(spacing: 8) {
                ForEach(Profile.topics, id: \.key) { t in
                    HStack(alignment: .top, spacing: 12) {
                        Text(t.label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(soft).frame(width: 112, alignment: .trailing).padding(.top, 7)
                        TextField(t.label, text: Binding(get: { m.profile[t.key] ?? "" }, set: { m.profile[t.key] = $0 }), prompt: Text(t.hint).foregroundStyle(.white.opacity(0.35)), axis: .vertical).lineLimit(1...3)
                            .textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 11).padding(.vertical, 7).background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
                    }
                }
            }.disabled(m.drafting).opacity(m.drafting ? 0.5 : 1)
            Text(m.warning.isEmpty ? "I send these notes to Claude with your requests. Please leave out passwords and ID numbers." : m.warning).font(.system(size: 11.5)).foregroundStyle(m.warning.isEmpty ? .white.opacity(0.6) : .orange).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        case .ready:
            title("All set!", "Here is how to reach me.")
            card {
                point("cursorarrow.click", "Click me", "and type what you need.")
                point("keyboard", "Hold Right Option", "and talk. Control + Option + Escape stops me.")
                Divider().opacity(0.4)
                Toggle(isOn: Binding(get: { m.wake }, set: { m.wake = $0; m.app?.setWake($0) })) { line("Listen for “Hey Dora”") }.toggleStyle(.switch)
                Toggle(isOn: Binding(get: { m.login }, set: { on in do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; m.login = on } catch { m.login = !on } })) { line("Start when I log in") }.toggleStyle(.switch)
            }
            Text(m.wake ? "Try it now: “Hey Dora, what can you do for me?”" : "Try it now: click me and type “What can you do for me?”").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(soft)
        }
    }
    @ViewBuilder private var voice: some View {
        switch m.teaching {
        case .idle:
            title("Let me learn your voice", "Read seven short sentences, so I can tell you from other people. It takes about a minute.")
            card {
                point("person.wave.2.fill", "Just you, please", "Turn off music and TV, and talk the way you normally do.")
                point("lock.fill", "It never leaves this Mac", "I keep numbers that describe your voice, not recordings.")
                point("exclamationmark.shield.fill", "A filter, not a lock", "A recording or a very similar voice could fool me. Typing always works.")
            }
            pill(Owner.shared.knows ? "Learn Again" : "Start", true) { m.startTeaching() }
        case .listening:
            title(m.lines[min(m.line, m.lines.count - 1)].far ? "Now from a few steps away" : "Read this out loud", "Sentence \(min(m.line + 1, m.lines.count)) of \(m.lines.count). The next one comes by itself.")
            Text("“\(m.lines[min(m.line, m.lines.count - 1)].text)”").font(.system(size: 21, weight: .semibold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 110).padding(16).background(.white.opacity(0.07), in: .rect(cornerRadius: 18))
            HStack(spacing: 5) { ForEach(0..<15, id: \.self) { i in Capsule().fill(violet.opacity(0.35 + 0.65 * Double(min(1, m.level * 12)))).frame(width: 5, height: 6 + CGFloat(min(1, m.level * 12)) * 30 * CGFloat(1 - abs(Double(i) - 7) / 9)) } }.frame(height: 38).animation(.easeOut(duration: 0.12), value: m.level).accessibilityHidden(true)
            Text(m.hint.isEmpty ? " " : m.hint).font(.system(size: 13, weight: .medium)).foregroundStyle(.orange)
            pill("Stop") { m.stopTeaching() }
        case .done(let good):
            title(good ? "I know your voice now" : "I think I know your voice", good ? "The sentences matched each other well." : "The sentences differed quite a bit. If I ignore you, teach me again somewhere quieter.")
            card {
                row("eye.fill", soft, m.mode == .on ? "I only follow you" : "Today I practise", m.mode == .on ? "Other voices are ignored from now on." : "For a day I only note who I think is speaking. Then I follow just you.")
                if m.mode != .on { pill("Follow Only Me Now", true) { Owner.shared.mode = .on; m.mode = .on } }
                point("person.2.fill", "Somebody wants to chat?", "Say “Dora, talk to my brother”. We only chat; tasks stay with you. “Dora, that's enough” ends it.")
            }
        case .failed(let t):
            title("That didn't work", t); HStack { pill("Try Again", true) { m.startTeaching() }; pill("Privacy Settings") { pane("Privacy_Microphone") } }
        }
    }
    private var footer: some View {
        HStack {
            if !m.single, m.page != .hello { pill("Back") { go(-1) } }
            Spacer()
            if !m.single { HStack(spacing: 6) { ForEach(SetupModel.Page.allCases, id: \.rawValue) { p in Circle().fill(p == m.page ? violet : .white.opacity(0.22)).frame(width: 7, height: 7) } }.accessibilityLabel("Step \(m.page.rawValue + 1) of \(SetupModel.Page.allCases.count)") }
            Spacer()
            if m.single { pill(m.page == .about ? "Save" : "Close", m.page == .about) { if m.leave(m.page) { close() } } }
            else if m.page == .ready { pill("Finish", true) { close() } }
            else { pill(skips ? "Later" : "Continue", !skips) { go(1) } }
        }
    }
    private var skips: Bool { m.page == .voice && !{ if case .done = m.teaching { return true }; return Owner.shared.knows }() || m.page == .claude && { if case .ready = m.claude { return false }; return true }() }
    private func go(_ d: Int) { guard m.leave(m.page), let p = SetupModel.Page(rawValue: m.page.rawValue + d) else { return }; m.page = p; m.enter(p) }

    private func line(_ t: String) -> some View { HStack { Text(t).font(.system(size: 13.5, weight: .medium)); Spacer() } }
    private func point(_ icon: String, _ t: String, _ s: String) -> some View { row(icon, soft, t, s) }
    private func row(_ icon: String, _ c: Color, _ t: String, _ s: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(c).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 13.5, weight: .semibold)); Text(s).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.72)).fixedSize(horizontal: false, vertical: true) }
        }
    }
    private func allow(_ icon: String, _ t: String, _ why: String, _ ok: Bool, _ a: @escaping () -> Void) -> some View {
        HStack { row(icon, soft, t, why); Spacer(); if ok { Image(systemName: "checkmark.circle.fill").font(.system(size: 19)).foregroundStyle(.green).accessibilityLabel("Allowed") } else { pill("Allow", true, a) } }
    }
    private func ask(_ t: AVMediaType) { AVCaptureDevice.requestAccess(for: t) { ok in if !ok { pane("Privacy_Microphone") } } }
    private func pane(_ p: String) { DispatchQueue.main.async { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(p)")!) } }
}
private struct Download: View {
    @ObservedObject var f: VoiceFetch
    var pill: (String, @escaping () -> Void) -> AnyView
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("My own voice, and my ear for Nepali").font(.system(size: 13.5, weight: .medium))
            Text(f.running ? "Downloading, \(Int(f.part * 100))%. You can go on meanwhile." : "It's a 2.5 GB download, once. Until then I use the Mac's basic voice and understand Nepali badly.").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.72))
            Text("OmniVoice and SraVaani, free for non-commercial use.").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6))
            if f.running { ProgressView(value: f.part) } else { pill("Download") { f.start() } }
            if !f.problem.isEmpty { Text(f.problem).font(.system(size: 12.5)).foregroundStyle(.orange) }
        }
    }
}
