import AVFoundation
import Accelerate
import SoundAnalysis

/// What can be measured about how a voice sounds. It is not a judgement: Claude reads these numbers and says what she likes, and why.
struct VoiceFacts {
    var name = "", seconds = 0.0, spoken = 0.0, pitch = 0.0, swing = 0.0, pace = 0.0, pauses = 0, pause = 0.0, clear = 0.0, bright = 0.0, lively = 0.0, steady = 0.0, sounds: [String] = [], print: [Float] = [], heard = ""
    /// Everything is measured at the same loudness, or the louder voice would always seem better.
    static func level(_ x: [Float]) -> [Float] { let s = Owner.speech(x).sound, r = s.isEmpty ? 0 : vDSP.rootMeanSquare(s); return r > 1e-5 ? vDSP.multiply(min(40, 0.08 / r), x) : x }

    static func measure(_ name: String, _ raw: [Float], words: String = "") -> VoiceFacts {
        var f = VoiceFacts(); let x = level(raw), n = 400, hop = 160; f.name = name; f.seconds = Double(x.count) / 16000; f.heard = words
        let r: [Float] = stride(from: 0, to: max(0, x.count - 1024), by: hop).map { vDSP.rootMeanSquare(Array(x[$0..<$0 + n])) }; guard r.count > 30 else { return f }
        let line = Float(0.012); let on = r.map { $0 > line }
        // Pauses are quiet stretches of more than a fifth of a second between words.
        if let a = on.firstIndex(of: true), let z = on.lastIndex(of: true) {
            var quiet = 0; for i in a...z { if on[i] { if quiet > 20 { f.pauses += 1; f.pause += Double(quiet) / 100 }; quiet = 0 } else { quiet += 1 } }
            f.spoken = Double(z - a + 1) / 100 - f.pause; if f.pauses > 0 { f.pause /= Double(f.pauses) }
        }
        let p = pitches(x, on: on, hop: hop); let voiced = p.filter { $0 > 0 }.sorted()
        if voiced.count > 20 {
            let mid = voiced[voiced.count / 2]; f.pitch = Double(mid)
            let semis = voiced.map { 12 * log2($0 / mid) }.sorted(); f.swing = Double(semis[semis.count * 9 / 10] - semis[semis.count / 10])
            // Small shakes from one hundredth of a second to the next; a calm voice has few.
            var d: [Float] = []; for i in 1..<p.count where p[i] > 0 && p[i - 1] > 0 { let s = abs(12 * log2(p[i] / p[i - 1])); if s < 3 { d.append(s) } }; f.steady = Double(d.reduce(0, +) / Float(max(1, d.count)))
        }
        let db = zip(r, on).filter(\.1).map { 20 * log10(max($0.0, 1e-5)) }.sorted(); if db.count > 10 { f.lively = Double(db[db.count * 9 / 10] - db[db.count / 10]) }
        f.clear = Owner.speech(raw).clear; f.bright = brightness(x, on: on, hop: hop)
        // Counted in the words when there are any; from the sound alone it is only a rough guess.
        let n0 = syllables(in: words); f.pace = f.spoken > 0.5 ? Double(n0 > 3 ? n0 : syllables(r)) / f.spoken : 0
        f.sounds = kinds(x); f.print = Owner.shared.print(raw) ?? []; return f
    }
    /// How high the voice is, a hundred times a second (YIN); 0 where there is no tone.
    static func pitches(_ x: [Float], on: [Bool], hop: Int) -> [Float] {
        let w = 640, low = 40, high = 246 // 65 to 400 Hz
        var out = on.indices.map { i -> Float in
            let a = i * hop; guard on[i], a + w + high < x.count else { return 0 }
            var d = [Float](repeating: 0, count: high + 1)
            x.withUnsafeBufferPointer { p in for t in 1...high { var s: Float = 0; vDSP_distancesq(p.baseAddress! + a, 1, p.baseAddress! + a + t, 1, &s, vDSP_Length(w)); d[t] = s } }
            var sum: Float = 0; for t in 1...high { sum += d[t]; d[t] = sum > 0 ? d[t] * Float(t) / sum : 1 }
            var t = low; while t < high, d[t] > 0.15 { t += 1 }; guard t < high else { return 0 }
            while t + 1 < high, d[t + 1] < d[t] { t += 1 }
            let l = d[t - 1], c = d[t], r = d[t + 1], b = l + r - 2 * c; return 16000 / (Float(t) + (b > 0 ? (l - r) / (2 * b) : 0))
        }
        // A single jump by an octave is a mistake of the measuring, not of the voice.
        for i in 2..<max(2, out.count - 2) where out[i] > 0 { let s = out[i - 2...i + 2].filter { $0 > 0 }.sorted(); if s.count > 2 { let m = s[s.count / 2]; if abs(12 * log2(out[i] / m)) > 5 { out[i] = 0 } } }
        return out
    }
    static func syllables(in t: String) -> Int {
        t.lowercased().split { $0.isWhitespace }.reduce(0) { n, w in
            if Voice.isNepali(String(w)) { let u = Array(w.unicodeScalars.map(\.value)); return n + max(1, u.indices.filter { i in ((0x0905...0x0914).contains(u[i]) || (0x0915...0x0939).contains(u[i])) && !(i + 1 < u.count && u[i + 1] == 0x094D) && !(i > 0 && i == u.count - 1 && u[i] >= 0x0915) }.count) } // "घर" is one syllable
            if w.contains(where: \.isNumber) { return n + 3 }
            let c = Array(w.filter(\.isLetter)); var k = 0; for i in c.indices where "aeiouy".contains(c[i]) && (i == 0 || !"aeiouy".contains(c[i - 1])) { k += 1 }
            if k > 1, c.last == "e", c.count > 2, c[c.count - 2] != "l" { k -= 1 }; return n + max(c.isEmpty ? 0 : 1, k)
        }
    }
    /// Peaks in the loudness, about one for each syllable.
    static func syllables(_ r: [Float]) -> Int {
        guard r.count > 12 else { return 0 }; let s = r.indices.map { i in r[max(0, i - 3)...min(r.count - 1, i + 3)].reduce(0, +) / 7 }
        var n = 0, dip = Float(0), last = -20
        for i in 1..<s.count - 1 { dip = min(dip, s[i]); if s[i] > 0.02, s[i] >= s[i - 1], s[i] > s[i + 1], s[i] > dip * 1.25, i - last > 9 { n += 1; last = i; dip = s[i] } }
        return n
    }
    /// The middle of the tones, in Hz: low is dark and soft, high is bright and sharp.
    private static func brightness(_ x: [Float], on: [Bool], hop: Int) -> Double {
        guard let fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self) else { return 0 }
        let win = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 1024, isHalfWindow: false); var up = 0.0, down = 0.0
        for i in stride(from: 0, to: on.count, by: 4) where on[i] && i * hop + 1024 < x.count {
            let w = vDSP.multiply(Array(x[i * hop..<i * hop + 1024]), win); var re = [Float](repeating: 0, count: 512), im = re, pw = re
            re.withUnsafeMutableBufferPointer { rp in im.withUnsafeMutableBufferPointer { ip in var s = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!); w.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, 512) }; fft.forward(input: s, output: &s); vDSP.squareMagnitudes(s, result: &pw) } }
            for k in 4..<512 { let m = Double(sqrt(pw[k])); up += m * Double(k) * 15.625; down += m }
        }
        return down > 0 ? up / down : 0
    }
    /// Laughter, music and the like, as macOS recognises them.
    static func kinds(_ x: [Float]) -> [String] {
        final class Got: NSObject, SNResultsObserving { var best: [String: Double] = [:]; func request(_ r: SNRequest, didProduce s: SNResult) { for c in (s as? SNClassificationResult)?.classifications.prefix(6) ?? [] { best[c.identifier] = max(best[c.identifier] ?? 0, c.confidence) } } }
        guard let f = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1), let r = try? SNClassifySoundRequest(classifierIdentifier: .version1), let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(x.count)), !x.isEmpty else { return [] }
        r.windowDuration = CMTime(seconds: 1, preferredTimescale: 600); r.overlapFactor = 0.5 // a laugh is short
        b.frameLength = AVAudioFrameCount(x.count); x.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
        let a = SNAudioStreamAnalyzer(format: f), g = Got(); guard (try? a.add(r, withObserver: g)) != nil else { return [] }; a.analyze(b, atAudioFramePosition: 0); a.completeAnalysis()
        // Only sounds that say something about a voice or a video; the rest is guessed too often.
        let known: Set = ["laughter", "giggling", "chuckle_chortle", "belly_laugh", "baby_laughter", "crying_sobbing", "singing", "choir_singing", "rapping", "shout", "screaming", "music", "applause", "cheering", "crowd", "humming"]
        #if TESTS
        if testArgs.contains("--kinds") { Swift.print(g.best.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) \(String(format: "%.2f", $0.value))" }) }
        #endif
        return g.best.filter { $0.value > 0.6 && known.contains($0.key) }.sorted { $0.value > $1.value }.prefix(4).map { $0.key.replacingOccurrences(of: "_", with: " ") }
    }
    static func feel(_ v: Double, _ low: Double, _ high: Double, _ words: (String, String, String)) -> String { v < low ? words.0 : v > high ? words.2 : words.1 }
    var line: String {
        guard spoken > 0.5 else { return "\(name): no clear voice in it" }
        func n(_ v: Double) -> String { String(format: "%.1f", v) }
        return "\(name): \(n(spoken)) s of speech; pitch \(Int(pitch)) Hz (\(VoiceFacts.feel(pitch, 150, 230, ("low", "middle", "high")))); melody \(n(swing)) semitones (\(VoiceFacts.feel(swing, 5, 9, ("flat", "natural", "very lively")))); pace \(n(pace)) syllables a second (\(VoiceFacts.feel(pace, 3.8, 5.4, ("slow", "normal", "fast")))); \(pauses) pauses\(pauses > 0 ? " of \(n(pause)) s" : ""); loud and soft \(n(lively)) dB; tone \(Int(bright)) Hz (\(VoiceFacts.feel(bright, 1500, 2300, ("dark, soft", "balanced", "bright, sharp")))); shake \(String(format: "%.2f", steady)); \(Int(clear)) dB above the background\(sounds.isEmpty ? "" : "; also heard: \(sounds.joined(separator: ", "))")\(heard.isEmpty ? "" : "; words: “\(heard.prefix(160))”")"
    }
    /// How far apart two voices are in what can be measured; below 1 nobody should claim a clear difference.
    static func apart(_ a: VoiceFacts, _ b: VoiceFacts) -> Double {
        guard a.pitch > 0, b.pitch > 0 else { return 9 }
        return abs(12 * log2(a.pitch / b.pitch)) / 2.5 * 0.6 + abs(a.swing - b.swing) / 2.5 + abs(a.pace - b.pace) / 0.6 * 0.6 + abs(a.bright - b.bright) / 350 * 0.6 + abs(a.lively - b.lively) / 5 * 0.4
    }
    static func compared(_ all: [VoiceFacts]) -> String {
        var t = all.map(\.line)
        for i in all.indices { for j in all.indices where j > i {
            let d = apart(all[i], all[j]), same = all[i].print.isEmpty || all[j].print.isEmpty ? nil : Owner.dot(all[i].print, all[j].print)
            if all.count < 5 || d < 1 || (same ?? 0) > 0.6 { t.append("\(all[i].name) and \(all[j].name): \(d < 1 ? "too close to call" : d < 2 ? "a small difference" : "clearly different")\(same.map { $0 > 0.5 ? ", probably the same person" : $0 < 0.25 ? ", different people" : "" } ?? "")") }
        } }
        return t.joined(separator: "\n")
    }
}
