import SwiftUI

final class BubbleModel: ObservableObject {
    struct Choice { let title: String, why: String, detail: String, yes: String, no: String, act: (Bool) -> Void }
    /// A short line of hers above a question. What she heard is never shown.
    @Published var hint = ""
    @Published var text = "" { didSet { if !text.isEmpty { wave = false; song = false; if !stillTalking() { hearing = false } } } }
    /// The white bars: she listens, or thinks about what she heard. Her words take their place.
    @Published var wave = false { didSet { tones.wanted = bars } }
    /// She listens to music in the room: the bars move with it.
    @Published var song = false { didSet { tones.wanted = bars } }
    var nepali = false
    var bars: Bool { wave || hearing || song }
    /// The user is speaking now, so the bars lie over her last words until it is clear what becomes of it.
    @Published var hearing = false { didSet { tones.wanted = bars } }
    var stillTalking: () -> Bool = { false }
    let tones = Tones()
    @Published var typing = false {
        // Tells the tools that keys now go to her typing bar, not to an app.
        didSet { guard typing != oldValue, !testArgs.contains("--snapshot") else { return }; if typing { FileManager.default.createFile(atPath: Human.typingFlag.path, contents: nil) } else { try? FileManager.default.removeItem(at: Human.typingFlag) } }
    }
    @Published var draft = ""
    @Published var choice: Choice?
    @Published var busy = false
    /// Where Dora is, seen from the middle of the bubble, so the tail can point there.
    @Published var tail: CGFloat = 0
    @Published var below = false
    var send: (String) -> Void = { _ in }, close: () -> Void = {}, stop: () -> Void = {}, changed: () -> Void = {}
}

/// Everything Dora shows is native Liquid Glass: a card for words, with the buttons and typing bar as their own pieces of glass.
struct BubbleView: View {
    @ObservedObject var m: BubbleModel
    @FocusState private var focus: Bool
    static let margin: CGFloat = 14, row: CGFloat = 26 // room for the glass edge and shadow; the height of the bars and of one line of words
    private let night = Color(red: 0.10, green: 0.08, blue: 0.30), violet = Color(red: 0.42, green: 0.40, blue: 0.96)
    var body: some View {
        GlassEffectContainer(spacing: 2) {
            VStack(alignment: .center, spacing: 8) {
                // Dora's own bubble is always the one next to Dora.
                if m.below { speech; mine } else { mine; speech }
            }
        }
        .padding(BubbleView.margin).fixedSize().environment(\.colorScheme, .dark).environment(\.appearsActive, true)
    }
    /// What the user said or is typing.
    @ViewBuilder private var mine: some View {
        if !m.hint.isEmpty {
            Text(m.hint).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13).padding(.vertical, 8).frame(maxWidth: 230)
                .background(violet.opacity(0.8), in: .rect(cornerRadius: 16)).glassEffect(.regular, in: .rect(cornerRadius: 16))
                .accessibilityLabel(m.hint)
        }
        if m.typing { bar }
    }
    /// What Dora says, with a tail that points at it.
    @ViewBuilder private var speech: some View {
        if !m.text.isEmpty || m.choice != nil || bars {
            // Beside the wide typing bar a small bubble moves over to Dora, so its tail can point straight at her.
            let room: CGFloat = m.typing ? 280 : 0, shape = SpeechShape(target: m.tail, up: m.below, room: room)
            card.padding(.horizontal, 16).padding(.vertical, 10).frame(width: wide ? 280 : nil, alignment: .leading).frame(minWidth: 126)
                .padding(m.below ? .top : .bottom, SpeechShape.tail)
                .background(night.opacity(0.6), in: shape).glassEffect(.regular, in: shape)
                .alignmentGuide(HorizontalAlignment.center) { d in d.width / 2 - SpeechShape.shift(m.tail, d.width, room) }
        }
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let c = m.choice {
                Text(c.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                if !c.why.isEmpty { Text(c.why).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true) }
                if !c.detail.isEmpty {
                    ScrollView { Text(c.detail).font(.system(size: 11, design: .monospaced)).foregroundStyle(.white).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(9) }
                        .frame(height: min(150, max(34, CGFloat(lines(c.detail, 33)) * 14 + 18))).background(.black.opacity(0.38), in: .rect(cornerRadius: 11))
                }
                HStack(spacing: 9) {
                    Button { c.act(true) } label: { Text(c.yes).padding(.horizontal, 20).frame(height: 32) }.buttonStyle(GlassPill(color: violet.opacity(0.85)))
                    Button { c.act(false) } label: { Text(c.no).padding(.horizontal, 20).frame(height: 32) }.buttonStyle(GlassPill(color: .white.opacity(0.14)))
                }.padding(.top, 4)
                if bars { WaveView(tones: m.tones, small: true).frame(maxWidth: .infinity).padding(.top, 3) }
            } else if m.song {
                WaveView(tones: m.tones).frame(maxWidth: .infinity)
                Text(m.nepali ? "गीत सुन्दैछु…" : "Listening to the music…").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.85)).fixedSize()
            } else if bars { WaveView(tones: m.tones)
            } else if !m.text.isEmpty {
                if lines(m.text, 38) > 11 { ScrollView { words }.frame(height: 190) } else { words.frame(minHeight: BubbleView.row) }
            }
        }
    }
    private var bar: some View {
        HStack(spacing: 8) {
            TextField("Ask Dora", text: $m.draft, prompt: Text("Ask Dora to do something").foregroundStyle(.white.opacity(0.65))).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(.white).focused($focus)
                .onSubmit(submit).onExitCommand { m.close() }
                .padding(.horizontal, 15).frame(height: 36).background(night.opacity(0.6), in: .capsule).glassEffect(.regular.interactive(), in: .capsule)
            if m.busy { round("stop.fill", "Stop") { m.stop() } } else { round("arrow.up", "Send", submit) }
        }.frame(width: 280).onAppear { focus = true }
    }
    private func submit() { let t = m.draft.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { m.draft = ""; m.send(t) } }
    private func round(_ icon: String, _ name: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: icon).font(.system(size: 14, weight: .bold)).frame(width: 36, height: 36) }
            .buttonStyle(GlassPill(color: violet.opacity(0.85))).help(name).accessibilityLabel(name)
    }
    private var bars: Bool { m.bars }
    private var wide: Bool { m.choice != nil || !bars && m.text.count > 34 }
    private var words: some View { Text(m.text).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
    private func lines(_ s: String, _ per: Int) -> Int { s.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + max(1, ($1.count + per - 1) / per) } }
}

/// A rounded bubble with a curved tail on the side facing Dora.
struct SpeechShape: Shape {
    static let tail: CGFloat = 11
    var target: CGFloat, up: Bool, room: CGFloat = 0
    /// How far a bubble narrower than the row it stands in moves towards her.
    static func shift(_ target: CGFloat, _ width: CGFloat, _ room: CGFloat) -> CGFloat { let free = max(0, (room - width) / 2); return min(max(target, -free), free) }
    /// Where the tail is. It always points straight, because a leaning one folds over itself at the rounded corner.
    static func tail(_ target: CGFloat, _ r: CGRect, _ R: CGFloat, _ half: CGFloat) -> CGFloat { min(max(r.midX + target, r.minX + R + half), max(r.minX + R + half, r.maxX - R - half)) }
    func path(in r: CGRect) -> Path {
        let t = SpeechShape.tail, R = min(20, (r.height - t) / 2), b = CGRect(x: r.minX, y: r.minY + (up ? t : 0), width: r.width, height: r.height - t)
        let half: CGFloat = 17, base = SpeechShape.tail(target - SpeechShape.shift(target, r.width, room), b, R, half), tip = base
        var p = Path()
        p.move(to: CGPoint(x: b.minX + R, y: b.minY))
        if up { p.addLine(to: CGPoint(x: base - half, y: b.minY)); tailTo(&p, base, tip, half, b.minY, r.minY) }
        p.addLine(to: CGPoint(x: b.maxX - R, y: b.minY)); p.addArc(tangent1End: CGPoint(x: b.maxX, y: b.minY), tangent2End: CGPoint(x: b.maxX, y: b.minY + R), radius: R)
        p.addLine(to: CGPoint(x: b.maxX, y: b.maxY - R)); p.addArc(tangent1End: CGPoint(x: b.maxX, y: b.maxY), tangent2End: CGPoint(x: b.maxX - R, y: b.maxY), radius: R)
        if !up { p.addLine(to: CGPoint(x: base + half, y: b.maxY)); tailTo(&p, base, tip, -half, b.maxY, r.maxY) }
        p.addLine(to: CGPoint(x: b.minX + R, y: b.maxY)); p.addArc(tangent1End: CGPoint(x: b.minX, y: b.maxY), tangent2End: CGPoint(x: b.minX, y: b.maxY - R), radius: R)
        p.addLine(to: CGPoint(x: b.minX, y: b.minY + R)); p.addArc(tangent1End: CGPoint(x: b.minX, y: b.minY), tangent2End: CGPoint(x: b.minX + R, y: b.minY), radius: R)
        p.closeSubpath(); return p
    }
    private func tailTo(_ p: inout Path, _ base: CGFloat, _ tip: CGFloat, _ h: CGFloat, _ y0: CGFloat, _ y1: CGFloat) {
        // Soft shoulders into a round tip; the control points line up so there is no corner anywhere.
        let s: CGFloat = h > 0 ? 1 : -1, d = y1 - y0, side = y0 + d * 0.5
        p.addQuadCurve(to: CGPoint(x: tip - 7.5 * s, y: side), control: CGPoint(x: base - h * 0.66, y: y0))
        p.addQuadCurve(to: CGPoint(x: tip + 7.5 * s, y: side), control: CGPoint(x: tip, y: y1 + d * 0.5))
        p.addQuadCurve(to: CGPoint(x: base + h, y: y0), control: CGPoint(x: base + h * 0.66, y: y0))
    }
}

/// Native glass over a steady colour. The system's own tint fades to grey whenever Dora isn't the active window, which is most of the time.
struct GlassPill: ButtonStyle {
    let color: Color
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).contentShape(.capsule)
            .background(color.opacity(c.isPressed ? 0.7 : 1), in: .capsule).glassEffect(.regular.interactive(), in: .capsule)
    }
}

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
final class ClickHost<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
