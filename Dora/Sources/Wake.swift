import AVFoundation
import Speech

/// Waits for "Hey Dora". Uses the long-listening recogniser, which does not stop after silence, and looks at its second guesses too.
final class Wake {
    private let en = SpeechTranscriber(locale: Locale(identifier: "en_US"), transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults, .alternativeTranscriptions], attributeOptions: [])
    private let ne: SpeechTranscriber?, analyzer: SpeechAnalyzer, feedIn: AsyncStream<AnalyzerInput>.Continuation
    private var converter: AVAudioConverter?, over = false, tail = "", tailEnd = 0.0, english = ""
    var onWake: (String) -> Void = { _ in }, onFail: (String) -> Void = { _ in }
    var trace: ((String) -> Void)?

    init(nepali: Bool) {
        ne = nepali ? SpeechTranscriber(locale: Locale(identifier: "ne_IN"), transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: []) : nil
        var mods: [any SpeechModule] = [en]; if let ne { mods.append(ne) }
        analyzer = SpeechAnalyzer(modules: mods, options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let (s, c) = AsyncStream<AnalyzerInput>.makeStream(); feedIn = c
        let a = analyzer; Task { [weak self] in do { try await a.start(inputSequence: s) } catch { await self?.fail(error) } }
        let e = en; Task { [weak self] in
            do { for try await r in e.results { let all = ([r.text] + r.alternatives).map { String($0.characters) }; await self?.english(all, r.isFinal, r.range.start.seconds, r.range.end.seconds) }; await self?.fail(nil) } catch { await self?.fail(error) }
        }
        if let n = ne { Task { [weak self] in do { for try await r in n.results { await self?.nepali(String(r.text.characters)) } } catch {} } }
    }
    @MainActor private func fail(_ e: Error?) { guard !over else { return }; over = true; onFail(e?.localizedDescription ?? "ended") }
    @MainActor private func found(_ t: String) { guard !over else { return }; over = true; onWake(t) }
    @MainActor private func english(_ guesses: [String], _ final: Bool, _ from: Double, _ to: Double) {
        if final { trace?("en: " + guesses.dropFirst().joined(separator: " | ")) }
        if from - tailEnd > 1.2 { tail = "" }
        english = tail + (guesses.first ?? "")
        if let hit = guesses.map({ tail + $0 }).first(where: { Wake.called($0) || final && Wake.explorer($0) }) { found(hit); return }
        if final { tail = String((tail + (guesses.first ?? "")).suffix(60)); tailEnd = to }
    }
    /// The Nepali ear only helps when the English one heard something like a call as well.
    @MainActor private func nepali(_ t: String) {
        trace?("ne: \(t)")
        if Ears.match(Ears.wakeNE, t), !Ears.match(#"^\W*he\b"#, english), english.isEmpty || Ears.match(#"^\W*(hey|hi|hay|ha|a|okay|ok|dora)\b"#, english), english.split(separator: " ").count < 4 { found(t) }
    }
    /// The ways the recogniser writes "Hey Dora". Vague ones ("Hey, daughter.") only count as a complete call, so "Hey, daughter of mine" does not.
    static let vague = #"(^|[.?!]\s+)\W*(hey|hi|hay)[,.]? (daughter|doris|dorris|zora)[.?!]"#
    static func called(_ t: String) -> Bool { Manners.goodbye(t) == nil && !Ears.match(#"\bdora\W+the explorer\b"#, t) && (Ears.afterWake(t) != nil || Ears.match(vague, t) || Ears.match(#"(^|[.?!]\s+)\W*dora[,.?!](?!\s+the\b)"#, t)) }

    /// "Dora the Explorer" needs no "hey", but it must be all that was said.
    static func explorer(_ t: String) -> Bool { Explore.called(t.components(separatedBy: CharacterSet(charactersIn: ".?!")).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "") }

    /// Called on the audio thread.
    func feed(_ b: AVAudioPCMBuffer) {
        guard let f = Listener.format else { return }
        if converter == nil || converter!.inputFormat != b.format { converter = AVAudioConverter(from: b.format, to: f) }
        guard let converter, let o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * f.sampleRate / b.format.sampleRate) + 32) else { return }
        var used = false; converter.convert(to: o, error: nil) { _, st in if used { st.pointee = .noDataNow; return nil }; used = true; st.pointee = .haveData; return b }
        if o.frameLength > 0 { feedIn.yield(AnalyzerInput(buffer: o)) }
    }
    /// It is quiet: make the last guesses final, so nothing is left to work on.
    func settle() { let a = analyzer; Task { try? await a.finalize(through: nil) } }
    func cancel() { over = true; onWake = { _ in }; onFail = { _ in }; feedIn.finish(); let a = analyzer; Task { await a.cancelAndFinishNow() } }
}
