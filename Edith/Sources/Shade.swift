import AppKit
import Vision

/// Light and dark, and the parts of a face: what turns the lines of a photo into a pencil drawing.
enum Shade {
    typealias Nib = Hands.Nib
    /// A part of a face, in the points of the picture, counted from the top left.
    struct Face { var box: CGRect, eyes: [[CGPoint]], pupils: [CGPoint?], brows: [[CGPoint]], inner: [CGPoint], outer: [CGPoint], nose: [CGPoint], turn: Double, covered: [String] }

    // MARK: faces
    static func faces(_ im: CGImage, _ W: Int, _ H: Int) -> [Face] {
        let r = VNDetectFaceLandmarksRequest(), hand = VNDetectHumanHandPoseRequest(); hand.maximumHandCount = 4
        try? VNImageRequestHandler(cgImage: im).perform([r]); try? VNImageRequestHandler(cgImage: im).perform([hand])
        let all = CGSize(width: W, height: H)
        // Fingers and palm, as thick lines between the joints.
        var bones: [(CGPoint, CGPoint)] = []
        for h in hand.results ?? [] { guard let p = try? h.recognizedPoints(.all) else { continue }
            func at(_ n: VNHumanHandPoseObservation.JointName) -> CGPoint? { p[n].flatMap { $0.confidence > 0.3 ? CGPoint(x: $0.location.x * CGFloat(W), y: (1 - $0.location.y) * CGFloat(H)) : nil } }
            for f in [[.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip], [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip], [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip], [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip], [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip]] as [[VNHumanHandPoseObservation.JointName]] {
                let q = f.compactMap(at); bones += zip(q, q.dropFirst()) } }
        return (r.results ?? []).filter { $0.boundingBox.width * CGFloat(W) > 40 }.map { f in
            func pts(_ x: VNFaceLandmarkRegion2D?) -> [CGPoint] { (x?.pointsInImage(imageSize: all) ?? []).map { CGPoint(x: $0.x, y: CGFloat(H) - $0.y) } }
            let b = f.boundingBox, box = CGRect(x: b.minX * CGFloat(W), y: (1 - b.maxY) * CGFloat(H), width: b.width * CGFloat(W), height: b.height * CGFloat(H)), l = f.landmarks
            var o = Face(box: box, eyes: [pts(l?.leftEye), pts(l?.rightEye)], pupils: [pts(l?.leftPupil).first, pts(l?.rightPupil).first], brows: [pts(l?.leftEyebrow), pts(l?.rightEyebrow)], inner: pts(l?.innerLips), outer: pts(l?.outerLips), nose: pts(l?.nose), turn: f.yaw?.doubleValue ?? 0, covered: [])
            func hidden(_ p: [CGPoint]) -> Bool { guard !p.isEmpty else { return false }; let near = box.width * 0.07
                return Double(p.filter { q in bones.contains { a, b in distance(q, a, b) < near } }.count) > Double(p.count) * 0.3 }
            // From the side only one eye can be seen; the other one is a guess.
            func wide(_ e: [CGPoint]) -> CGFloat { (e.map(\.x).max() ?? 0) - (e.map(\.x).min() ?? 0) }
            let a = wide(o.eyes[0]), z = wide(o.eyes[1]); if a < z * 0.62 { o.eyes[0] = [] } else if z < a * 0.62 { o.eyes[1] = [] }
            if hidden(o.outer) { o.covered.append("mouth"); o.inner = []; o.outer = [] }
            for i in 0..<2 where hidden(o.eyes[i]) { o.covered.append("one eye"); o.eyes[i] = [] }
            return o
        }
    }
    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy, t = l < 0.001 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l)); return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
    static func inside(_ p: CGPoint, _ poly: [CGPoint]) -> Bool {
        var on = false; for i in poly.indices { let a = poly[i], b = poly[(i + 1) % poly.count]; if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { on.toggle() } }; return on
    }
    static func grown(_ poly: [CGPoint], _ k: CGFloat, _ ky: CGFloat) -> [CGPoint] { let n = CGFloat(max(1, poly.count)), m = CGPoint(x: poly.reduce(0) { $0 + $1.x } / n, y: poly.reduce(0) { $0 + $1.y } / n); return poly.map { CGPoint(x: m.x + ($0.x - m.x) * k, y: m.y + ($0.y - m.y) * ky) } }

    /// Lids, iris and pupil, where they really are.
    static func eye(_ e: [CGPoint], _ pupil: CGPoint?) -> [([CGPoint], Nib)] {
        guard e.count >= 6, let l = e.min(by: { $0.x < $1.x }), let r = e.max(by: { $0.x < $1.x }) else { return [] }
        let w = hypot(r.x - l.x, r.y - l.y); guard w > 6 else { return [] }
        func above(_ p: CGPoint) -> CGFloat { (l.y + (r.y - l.y) * (p.x - l.x) / max(1, r.x - l.x)) - p.y }
        let up = e.filter { above($0) > 0.01 && $0 != l && $0 != r }.sorted { $0.x < $1.x }, low = e.filter { above($0) < -0.01 && $0 != l && $0 != r }.sorted { $0.x < $1.x }
        let open = (up.map(above).max() ?? 0) - (low.map(above).min() ?? 0), top = Hands.curve([l] + up + [r])
        guard open > w * 0.13 else { return [(top.isEmpty ? [l, r] : top, Nib(width: 1))] }
        var out: [([CGPoint], Nib)] = [(top, Nib(width: 1))]
        if !low.isEmpty { out.append((Hands.curve([l] + low + [r]), Nib())) }
        let lid = top + Hands.curve([l] + low + [r]).reversed(), c = pupil ?? CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2 - open * 0.05), R = min(w * 0.21, open * 0.62)
        var arc: [CGPoint] = []; for i in 0...40 { let t = Double(i) / 40 * 2 * .pi - .pi / 2, q = CGPoint(x: c.x + cos(t) * R, y: c.y + sin(t) * R); if inside(q, lid) { arc.append(q) } else { if arc.count > 3 { out.append((arc, Nib())) }; arc = [] } }
        if arc.count > 3 { out.append((arc, Nib())) }
        func coil(_ m: CGPoint, _ k: CGFloat, _ turns: Double) -> [CGPoint] { (0...Int(turns * 12)).map { i in let t = Double(i) / (turns * 12), a = t * turns * 2 * .pi; return CGPoint(x: m.x + cos(a) * k * t, y: m.y + sin(a) * k * t) }.filter { inside($0, lid) } }
        out.append((coil(c, R * 0.55, max(2, Double(R) * 0.35)), Nib(width: 1))); out.append((coil(c, R * 0.9, max(2, Double(R) * 0.35)), Nib(tool: Nib.pencil, width: 1)))
        return out.filter { $0.0.count > 1 }
    }

    // MARK: light and dark
    static func blur(_ a: [Float], _ W: Int, _ H: Int, _ r: Int) -> [Float] {
        var t = a, o = a; guard r > 0 else { return a }
        for y in 0..<H { var s: Float = 0, n: Float = 0; for x in 0..<min(r, W) { s += a[y * W + x]; n += 1 }; for x in 0..<W { if x + r < W { s += a[y * W + x + r]; n += 1 }; if x - r - 1 >= 0 { s -= a[y * W + x - r - 1]; n -= 1 }; t[y * W + x] = s / n } }
        for x in 0..<W { var s: Float = 0, n: Float = 0; for y in 0..<min(r, H) { s += t[y * W + x]; n += 1 }; for y in 0..<H { if y + r < H { s += t[(y + r) * W + x]; n += 1 }; if y - r - 1 >= 0 { s -= t[(y - r - 1) * W + x]; n -= 1 }; o[y * W + x] = s / n } }
        return o
    }
    /// How dark each point should look, 0 to 1. Skin is measured against itself, so every face stays clear.
    static func tone(_ light: [Float], _ W: Int, _ H: Int, _ on: [UInt8]?, _ faces: [Face]) -> [Float] {
        let L = blur(blur(light, W, H, 2), W, H, 2), some = (0..<(W * H / 7)).map { $0 * 7 }.filter { (on?[$0] ?? 255) > 127 }.map { L[$0] }.sorted(); guard some.count > 50 else { return L.map { _ in 0 } }
        let lo = some[some.count / 25], hi = max(lo + 0.15, some[some.count * 24 / 25]); var t = L.map { l in max(0, min(1, 1 - (0.65 * (l - lo) / (hi - lo) + 0.35 * l))) }
        for f in faces { let b = f.box.insetBy(dx: f.box.width * 0.22, dy: f.box.height * 0.25); var skin: [Float] = []
            for y in stride(from: max(0, Int(b.minY)), to: min(H, Int(b.maxY)), by: 2) { for x in stride(from: max(0, Int(b.minX)), to: min(W, Int(b.maxX)), by: 2) { skin.append(L[y * W + x]) } }
            guard skin.count > 20 else { continue }; skin.sort(); let s = max(0.08, skin[skin.count * 6 / 10]), big = f.box.insetBy(dx: -f.box.width * 0.12, dy: -f.box.height * 0.2)
            for y in max(0, Int(big.minY))..<min(H, Int(big.maxY)) { for x in max(0, Int(big.minX))..<min(W, Int(big.maxX)) {
                let u = (Double(x) - big.midX) / big.width * 2, v = (Double(y) - big.midY) / big.height * 2, d = (u * u + v * v).squareRoot(), k = Float(max(0, min(1, (1.0 - d) * 4))); guard k > 0 else { continue }
                let i = y * W + x, own = max(0, min(0.66, (s - L[i]) / s * 0.95 + (1 - s) * 0.1)); t[i] = t[i] * (1 - k) + own * k } } }
        if let on { for i in t.indices where on[i] < 128 { t[i] = 0 } }
        return t
    }
    /// Shades everything darker than `from` the way a hand does: back and forth, without lifting the pencil.
    static func hatch(_ t: [Float], from: Float, gap: CGFloat, angle: Double, _ W: Int, _ H: Int, least: CGFloat) -> [[CGPoint]] {
        let dx = cos(angle), dy = sin(angle), far = hypot(CGFloat(W), CGFloat(H)), mid = CGPoint(x: W / 2, y: H / 2); var done: [[CGPoint]] = [], open: [[CGPoint]] = [], n = 0
        func dark(_ p: CGPoint) -> Bool { let x = Int(p.x), y = Int(p.y); return x > 3 && y > 3 && x < W - 4 && y < H - 4 && t[y * W + x] > from }
        for v in stride(from: -far / 2, to: far / 2, by: gap) {
            var runs: [(CGPoint, CGPoint)] = [], a: CGPoint?, z = CGPoint.zero, miss = 0
            func close() { if let a, hypot(z.x - a.x, z.y - a.y) >= least { runs.append((a, z)) } }
            for u in stride(from: -far / 2, to: far / 2, by: 1.5) { let p = CGPoint(x: mid.x + u * dx - v * dy, y: mid.y + u * dy + v * dx)
                if dark(p) { if a == nil { a = p }; z = p; miss = 0 } else if a != nil { miss += 1; if miss > 3 { close(); a = nil } } }
            close(); var next: [[CGPoint]] = []
            for (a, b) in runs { n += 1; let wave = CGFloat((n * 7919) % 5 - 2) * 0.35, a = CGPoint(x: a.x + dx * wave * 2, y: a.y + dy * wave * 2)
                // On from the line before, if that is close and nothing light lies between.
                var best: (i: Int, flip: Bool, d: CGFloat)?
                for (i, o) in open.enumerated() { let e = o.last!; for flip in [false, true] { let s = flip ? b : a, d = hypot(s.x - e.x, s.y - e.y); if d < best?.d ?? gap * 4, dark(CGPoint(x: (s.x + e.x) / 2, y: (s.y + e.y) / 2)) || d < gap * 1.8 { best = (i, flip, d) } } }
                if let k = best { next.append(open.remove(at: k.i) + (k.flip ? [b, a] : [a, b])) } else { next.append([a, b]) } }
            // Very long strokes make Notes fall behind.
            func long(_ o: [CGPoint]) -> CGFloat { zip(o, o.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
            done += open + next.filter { long($0) > 900 }; open = next.filter { long($0) <= 900 }
        }
        return done + open
    }
}
