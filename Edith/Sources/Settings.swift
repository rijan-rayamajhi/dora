import AppKit
import AVFoundation
import ServiceManagement
import Speech
import SwiftUI

/// Everything that is chosen once and then left alone. What is needed every day is in the menu.
final class SettingsModel: ObservableObject {
    struct Now: Equatable {
        var wake = Store.bool("wake", false), login = SMAppService.mainApp.status == .enabled, hush = Hush.wanted, model = Brain.model
        var speak = Store.bool("speak", true), sound = Voice.chosen, nepali = Store.bool("nepali", true), ready = VoiceFetch.all
        var coat = Store.d.string(forKey: "coat") ?? "midnight", size = 0, busy = false
        var knows = Owner.shared.knows, mode = Owner.shared.mode
        var mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, speech = SFSpeechRecognizer.authorizationStatus() == .authorized
        var access = AXIsProcessTrusted(), screen = CGPreflightScreenCaptureAccess()
    }
    @Published private(set) var now = Now()
    weak var app: App?
    /// The window always shows what is really set, also when it was changed in the menu or by voice.
    func refresh() { var n = Now(); if let a = app { n.size = Int(a.pet.win.frame.height); n.busy = a.brain.busy }; if n != now { now = n } }
    func set(_ v: Any, _ key: String) { Store.d.set(v, forKey: key); refresh() }
    func bind<T>(_ k: KeyPath<Now, T>, _ change: @escaping (T) -> Void) -> Binding<T> { Binding(get: { self.now[keyPath: k] }, set: { change($0); self.refresh() }) }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    enum Pane: String, CaseIterable { case general, voice, you, permissions
        var title: String { ["General", "Voice", "You", "Permissions"][Pane.allCases.firstIndex(of: self)!] }
        var icon: String { ["gearshape", "waveform", "person.crop.circle", "hand.raised"][Pane.allCases.firstIndex(of: self)!] }
    }
    let model = SettingsModel(), win: NSWindow
    private let tabs = NSTabViewController()
    private var timer: Timer?
    init(app: App?) {
        tabs.tabStyle = .toolbar; model.app = app
        for p in Pane.allCases {
            let h = NSHostingController(rootView: SettingsPane(m: model, pane: p)); h.sizingOptions = .preferredContentSize; h.title = p.title
            let i = NSTabViewItem(viewController: h); i.label = p.title; i.image = NSImage(systemSymbolName: p.icon, accessibilityDescription: p.title); tabs.addTabViewItem(i)
        }
        win = NSWindow(contentViewController: tabs); super.init()
        win.styleMask = [.titled, .closable]; win.toolbarStyle = .preference; win.isReleasedWhenClosed = false; win.appearance = NSAppearance(named: .darkAqua); win.delegate = self
    }
    func open(_ pane: Pane? = nil, visible: Bool = true) {
        model.refresh(); let last = Store.d.string(forKey: "pane").flatMap(Pane.init) ?? .general
        if pane != nil || !win.isVisible { tabs.selectedTabViewItemIndex = Pane.allCases.firstIndex(of: pane ?? last)! }
        timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.model.refresh() }
        guard visible else { return }
        if !win.isVisible { win.center() }; win.toFront()
    }
    func windowWillClose(_ n: Notification) { timer?.invalidate(); timer = nil; Store.d.set(Pane.allCases[tabs.selectedTabViewItemIndex].rawValue, forKey: "pane") }
}

struct SettingsPane: View {
    @ObservedObject var m: SettingsModel
    let pane: SettingsWindow.Pane
    var body: some View {
        Form { content }.formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true).frame(width: 500).tint(Color(red: 0.42, green: 0.40, blue: 0.96))
    }
    @ViewBuilder private var content: some View {
        switch pane {
        case .general:
            Section {
                Toggle("Listen for “Hey Dora”", isOn: m.bind(\.wake) { m.app?.setWake($0) })
                Toggle("Lower videos and music while we talk", isOn: m.bind(\.hush) { m.set($0, "hush") })
                Toggle("Start when I log in", isOn: m.bind(\.login) { on in if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() } })
            }
            Section("Look") {
                Picker("Color", selection: m.bind(\.coat) { m.set($0, "coat"); m.app?.pet.js("edith.load('\($0)')") }) { ForEach(Pet.coats, id: \.0) { Text($0.1).tag($0.0) } }
                Picker("Size", selection: m.bind(\.size) { m.set($0, "size"); m.app?.pet.resize($0) }) { ForEach(Pet.sizes, id: \.1) { Text($0.0).tag($0.1) } }.pickerStyle(.segmented)
            }
            Section {
                Picker("Thinking", selection: m.bind(\.model) { m.set($0, "model"); m.app?.brain.shutdown() }) { Text("Automatic").tag("auto"); Text("Smarter").tag("opus"); Text("Faster").tag("sonnet") }.pickerStyle(.segmented).disabled(m.now.busy)
            } footer: { note("Automatic starts quickly with Claude Sonnet and hands hard tasks to Claude Opus. Smarter always uses Opus, Faster always Sonnet.") }
        case .voice:
            Section("Dora’s voice") {
                Toggle("Speak replies", isOn: m.bind(\.speak) { m.set($0, "speak"); if !$0 { m.app?.voice.stop() } })
                if m.now.ready {
                    Picker("Sound", selection: m.bind(\.sound) { m.set($0, "voice"); m.app?.voice.say(m.now.nepali ? "Hi! This is how I sound. के छ खबर?" : "Hi! This is how I sound.") }) { ForEach(Voice.choices, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented)
                } else { row("Her own voice isn’t downloaded yet", "Download…") { m.app?.setup("sound") } }
            }
            Section("Your voice") {
                Toggle("Understand Nepali too", isOn: m.bind(\.nepali) { m.set($0, "nepali"); if $0 { Task { await Listener.prepareNepali() } } })
                Toggle(isOn: m.bind(\.mode) { Owner.shared.mode = $0 }.on) {
                    Text("Follow only my voice")
                    if !m.now.knows { Text("Dora has to learn your voice first.") } else if m.now.mode == .trial { Text("She is practising for a day, then this turns on by itself.") }
                }.disabled(!m.now.knows)
                row(m.now.knows ? "Dora knows your voice" : "Dora doesn’t know your voice yet", m.now.knows ? "Learn Again…" : "Learn My Voice…") { m.app?.setup("voice") }
            }
        case .you:
            Section {
                row("About you", "Edit…") { m.app?.setup("about") }
                row("What Dora remembers", "Open…") { m.app?.openNotes() }
                row("Activity log", "Open…") { NSWorkspace.shared.open(Store.dir.appendingPathComponent("log")) }
            }
            Section("Start fresh") {
                row("Forget this conversation", "Forget", !m.now.busy) { m.app?.forgetTalk() }
                row("Go through the setup again", "Set Up…") { m.app?.setup("start") }
                row("Set up for a new person", "Start Over…", !m.now.busy) { m.app?.startOver() }
            }
        case .permissions:
            Section {
                allow("Microphone", "To hear you", m.now.mic, "Privacy_Microphone") { AVCaptureDevice.requestAccess(for: .audio) { if !$0 { open("Privacy_Microphone") } } }
                allow("Speech Recognition", "To turn your words into text, on this Mac", m.now.speech, "Privacy_SpeechRecognition") { SFSpeechRecognizer.requestAuthorization { if $0 != .authorized { open("Privacy_SpeechRecognition") } } }
                allow("Accessibility", "To click and type for you", m.now.access, "Privacy_Accessibility") { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
                allow("Screen Recording", "To see the screen when a task needs it", m.now.screen, "Privacy_ScreenCapture") { if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") } }
                HStack { label("Automation", "To work with apps such as Notes. macOS asks once for each app."); Spacer(); Button("Show…") { open("Privacy_Automation") } }
            } footer: { note("macOS keeps these switches in System Settings.") }
        }
    }
    private func note(_ t: String) -> some View { Text(t).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
    private func label(_ t: String, _ s: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(t); Text(s).font(.callout).foregroundStyle(.secondary) } }
    private func row(_ t: String, _ b: String, _ on: Bool = true, _ a: @escaping () -> Void) -> some View { HStack { Text(t); Spacer(); Button(b) { a(); m.refresh() }.disabled(!on).accessibilityLabel("\(t): \(b)") } }
    private func allow(_ t: String, _ why: String, _ ok: Bool, _ pane: String, _ ask: @escaping () -> Void) -> some View {
        HStack { label(t, why); Spacer()
            if ok { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green); Button("Show…") { open(pane) }.accessibilityLabel("Show \(t) in System Settings") } else { Button("Allow…", action: ask).accessibilityLabel("Allow \(t)") } }
    }
    private func open(_ p: String) { DispatchQueue.main.async { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(p)")!) } }
}
extension Binding where Value == Owner.Mode {
    /// Practising counts as not on yet; switching it on ends the practice.
    var on: Binding<Bool> { Binding<Bool>(get: { wrappedValue == .on }, set: { wrappedValue = $0 ? .on : .off }) }
}
extension NSWindow {
    /// macOS may refuse to bring an app without a Dock icon forward when it was asked by voice, so the window itself is put on top.
    func toFront() { NSApp.activate(ignoringOtherApps: true); makeKeyAndOrderFront(nil); orderFrontRegardless() }
}
