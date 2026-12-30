import AVFoundation
import Accelerate
import SwiftUI

/// The tones of the voice coming in right now, for the white bars in her bubble. Nothing of it is kept.
final class Tones: ObservableObject {
    static let bars = 14, bands = bars / 2
    /// Low tones first, in Hz. Speech gets weaker towards the high tones, so those are lifted to be seen as well.
    private static let edges: [Float] = [90, 220, 420, 720, 1200, 2000, 3400, 6500], lift: [Float] = [1.5, 1.2, 1.5, 2.4, 3.4, 4.5, 6]
    /// Somebody makes a sound; at rest nothing is drawn at all.
    @Published private(set) var moving = false
    /// Only worked out while the bars are on the screen.
    var wanted = false { didSet { if !wanted { lock.withLock { frames = [] } } } }
    private let lock = NSLock(), size = 1024, fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
    private lazy var window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
    private var frames: [(at: Date, level: [Float])] = [], strong: Float = 0.03, loudAt = Date.distantPast

    /// Called on the audio thread. `quiet` is the loudness below which it is only the room.
    func feed(_ b: AVAudioPCMBuffer, quiet: Float) {
        guard wanted, let d = b.floatChannelData?[0], b.frameLength > 0 else { return }
        let n = Int(b.frameLength), rate = Float(b.format.sampleRate), now = Date(); var new: [(at: Date, level: [Float])] = [], loud = false
        // Long pieces of sound are cut up, so the bars move evenly.
        for at in stride(from: 0, to: max(1, n - size / 2), by: size) {
            var x = [Float](repeating: 0, count: size); for i in 0..<min(size, n - at) { x[i] = d[at + i] }
            let l = levels(x, rate: rate, quiet: quiet); if l.contains(where: { $0 > 0.05 }) { loud = true }
            new.append((now.addingTimeInterval(Double(at) / Double(rate)), l))
        }
        lock.withLock { frames.removeAll { now.timeIntervalSince($0.at) > 0.5 }; frames += new; if loud { loudAt = now } }
        if loud, !moving { DispatchQueue.main.async { if !self.moving { self.moving = true; self.settle() } } }
    }
    /// Each band from 0 to 1. The scale follows the voice, so a quiet microphone moves the bars as well.
    func levels(_ x: [Float], rate: Float, quiet: Float) -> [Float] {
        let r = vDSP.rootMeanSquare(x); guard r > quiet else { return [Float](repeating: 0, count: Tones.bands) }
        strong = max(r, strong * 0.997, quiet * 2.5)
        let w = vDSP.multiply(x, window); var re = [Float](repeating: 0, count: size / 2), im = re, power = re
        re.withUnsafeMutableBufferPointer { rp in im.withUnsafeMutableBufferPointer { ip in
            var s = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
            w.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(size / 2)) }
            fft.forward(input: s, output: &s); vDSP.squareMagnitudes(s, result: &power)
        } }
        power[0] = 0; let step = rate / Float(size), scale = Float(size) * 0.87 // back to the loudness of the sound itself
        let l = (0..<Tones.bands).map { k -> Float in
            let a = max(1, Int(Tones.edges[k] / step)), z = min(size / 2 - 1, max(a, Int(Tones.edges[k + 1] / step))); guard a <= z else { return 0 }
            let v = sqrt(power[a...z].reduce(0, +)) / scale * Tones.lift[k], low = quiet * 0.45
            return v <= low ? 0 : min(1, log(v / low) / log(strong * 1.1 / low))
        }
        // Part of every bar is the voice as a whole, so an "s" does not tear a hole in the middle.
        let all = l.reduce(0, +) / Float(l.count); return l.map { $0 * 0.6 + all * 0.45 }.map { min(1, $0) }
    }
    private func settle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in guard let s = self else { return }
            if Date().timeIntervalSince(s.lock.withLock { s.loudAt }) > 0.7 { s.moving = false } else { s.settle() } }
    }
    func now(_ t: Date) -> [Float] { lock.withLock { frames.last { $0.at <= t && t.timeIntervalSince($0.at) < 0.15 }?.level } ?? [Float](repeating: 0, count: Tones.bands) }
    var newest: [Float] { lock.withLock { frames.last?.level } ?? [Float](repeating: 0, count: Tones.bands) }
    /// Lets the bars rise at once and sink softly.
    final class Soft { var level = [Float](repeating: 0, count: Tones.bands), last = Date()
        func move(to x: [Float], at t: Date, calm: Bool) -> [Float] {
            let dt = Float(min(0.1, max(0, t.timeIntervalSince(last)))); last = t
            for i in x.indices { let up = x[i] > level[i]; level[i] += (x[i] - level[i]) * (1 - exp(-dt / (calm ? 0.25 : up ? 0.03 : 0.11))) }
            return level
        }
    }
}

/// White bars that move with the user's voice, and rest as small dots.
struct WaveView: View {
    @ObservedObject var tones: Tones
    var small = false
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var soft = Tones.Soft()
    private var dot: CGFloat { small ? 2.5 : 3.5 }
    private var tall: CGFloat { small ? 16 : BubbleView.row }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !tones.moving)) { t in
            let l = tones.moving ? soft.move(to: tones.now(t.date), at: t.date, calm: calm) : [Float](repeating: 0, count: Tones.bands)
            Canvas { c, s in
                for i in 0..<Tones.bars {
                    let k = i < Tones.bands ? Tones.bands - 1 - i : i - Tones.bands // the lowest tones are in the middle
                    let h = dot + (tall - dot) * CGFloat(l[k]) * (1 - CGFloat(k) / 11) * (calm ? 0.5 : 1)
                    c.fill(Path(roundedRect: CGRect(x: CGFloat(i) * dot * 2, y: (s.height - h) / 2, width: dot, height: h), cornerRadius: dot / 2), with: .color(.white))
                }
            }
        }
        .frame(width: dot * CGFloat(Tones.bars * 2 - 1), height: tall).accessibilityElement().accessibilityLabel("Dora is listening")
    }
}
