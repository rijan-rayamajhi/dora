import AppKit
import MetalPerformanceShadersGraph
import Vision

/// Turns a photo into pen lines, on this Mac. The lines are then drawn with the mouse; no picture is made.
enum Lines {
    /// One line of the pen. Points run from 0 to 1 across the width of the drawing, and down on the same scale.
    struct Drawing { var strokes: [([CGPoint], Hands.Nib)], ratio: CGFloat, face: Bool, notes: [String] = [], shade: CGFloat = 0 }
    struct Problem: Error { let m: String }

    static func from(_ photo: CGImage, whole: Bool, quick: Bool = false, most: Int = 260) throws -> Drawing {
        var im = photo, faces = [CGRect](), full = CGRect(x: 0, y: 0, width: im.width, height: im.height)
        let look = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cgImage: im).perform([look])
        faces = (look.results ?? []).map { let b = $0.boundingBox; return CGRect(x: b.minX * full.width, y: (1 - b.maxY) * full.height, width: b.width * full.width, height: b.height * full.height) }.filter { $0.width > full.width * 0.03 }
        // A portrait: head and shoulders, for everybody who is about as near as the nearest.
        if !whole, let big = faces.max(by: { $0.width < $1.width }) {
            let near = faces.filter { $0.width > big.width * 0.5 }, all = near.reduce(near[0]) { $0.union($1) }, f = big.width
            let cut = CGRect(x: all.minX - f * 0.95, y: all.minY - f * 0.85, width: all.width + f * 1.9, height: all.height + f * 1.75).intersection(full).integral
            if cut.width > 60, cut.height > 60, let c = im.cropping(to: cut) { im = c; faces = near.map { $0.offsetBy(dx: -cut.minX, dy: -cut.minY) }; full = CGRect(x: 0, y: 0, width: c.width, height: c.height) }
        }
        // The net sees 768 points along the longer side, in steps of 8.
        let k = 768 / max(full.width, full.height), W = max(64, Int((full.width * k / 8).rounded()) * 8), H = max(64, Int((full.height * k / 8).rounded()) * 8)
        var dark = try net(im, W, H); let sx = CGFloat(W) / full.width, sy = CGFloat(H) / full.height
        faces = faces.map { CGRect(x: $0.minX * sx, y: $0.minY * sy, width: $0.width * sx, height: $0.height * sy).insetBy(dx: -$0.width * sx * 0.06, dy: -$0.height * sy * 0.12) }
        let m = whole ? nil : subject(im, W, H, person: !faces.isEmpty)
        if let m { for i in 0..<(W * H) where m[i] < 60 { dark[i] = 0 } }
        for y in 0..<H { for x in 0..<W where x < 4 || y < 4 || x >= W - 4 || y >= H - 4 { dark[y * W + x] = 0 } }
        let px = pixels(im, W, H), light = (0..<(W * H)).map { i in (Float(px[i * 4]) * 0.299 + Float(px[i * 4 + 1]) * 0.587 + Float(px[i * 4 + 2]) * 0.114) / 255 }
        let on = whole ? nil : m, parts = Shade.faces(im, W, H).filter { p in faces.isEmpty || faces.contains { $0.contains(CGPoint(x: p.box.midX, y: p.box.midY)) } }
        var notes: [String] = [], shade: CGFloat = 0
        if let f = parts.max(by: { $0.box.width < $1.box.width }) {
            let wide = f.box.width / sx, i = f.box.insetBy(dx: f.box.width * 0.2, dy: f.box.height * 0.2); var sum: Float = 0, n: Float = 0
            for y in stride(from: max(0, Int(i.minY)), to: min(H, Int(i.maxY)), by: 3) { for x in stride(from: max(0, Int(i.minX)), to: min(W, Int(i.maxX)), by: 3) { sum += light[y * W + x]; n += 1 } }
            if wide < 90 { notes.append("the face is very small in the photo") }; if n > 0, sum / n < 0.13 { notes.append("the face is very dark") }
            notes += parts.flatMap(\.covered).map { "a hand covers " + ($0 == "mouth" ? "the mouth" : $0) } }
        // A face is read a second time from close by, and that replaces what was seen of it from far.
        var lines: [[CGPoint]] = []
        for f in parts { let b = f.box.insetBy(dx: -f.box.width * 0.2, dy: -f.box.height * 0.22).intersection(CGRect(x: 0, y: 0, width: W, height: H)), cut = CGRect(x: b.minX / sx, y: b.minY / sy, width: b.width / sx, height: b.height / sy).integral.intersection(full)
            guard f.box.width > 120, cut.width > 80, cut.height > 80, let c = im.cropping(to: cut) else { continue }
            let q = 560 / max(cut.width, cut.height), w = max(64, Int((cut.width * q / 8).rounded()) * 8), h = max(64, Int((cut.height * q / 8).rounded()) * 8); guard var d = try? net(c, w, h) else { continue }
            let kx = cut.width * sx / CGFloat(w), ky = cut.height * sy / CGFloat(h); func back(_ p: CGPoint) -> CGPoint { CGPoint(x: cut.minX * sx + p.x * kx, y: cut.minY * sy + p.y * ky) }
            func mine(_ p: CGPoint) -> Bool { let u = (p.x - f.box.midX) / (f.box.width * 0.56), v = (p.y - f.box.midY) / (f.box.height * 0.58); return u * u + v * v < 1 }
            for y in 0..<h { for x in 0..<w { let p = back(CGPoint(x: x, y: y)); if !mine(p) || x < 4 || y < 4 || x >= w - 4 || y >= h - 4 || (on.map { $0[min(H - 1, Int(p.y)) * W + min(W - 1, Int(p.x))] < 60 } ?? false) { d[y * w + x] = 0 } } }
            for y in max(0, Int(b.minY))..<min(H, Int(b.maxY)) { for x in max(0, Int(b.minX))..<min(W, Int(b.maxX)) where mine(CGPoint(x: x, y: y)) { dark[y * W + x] = 0 } }
            lines += trace(thin(mark(d, w, h, 0.34, 0.2), w, h), w, h).map { smooth($0, 5).map(back) }
        }
        lines += trace(thin(mark(dark, W, H), W, H), W, H); lines = join(lines)
        func near(_ p: CGPoint) -> Bool { faces.contains { $0.contains(p) } }
        func size(_ l: [CGPoint]) -> CGFloat { zip(l, l.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
        lines = lines.filter { l in size(l) > (faces.first { $0.contains(l[l.count / 2]) }.map { max(7, $0.width * 0.05) } ?? 14) }
        // The photo's own frame is not part of the picture.
        lines = lines.filter { l in let x = l.map(\.x), y = l.map(\.y), e = CGFloat(W) * 0.025; func flat(_ v: [CGFloat], _ most: CGFloat) -> Bool { let a = v.min()!, b = v.max()!; return b - a < 5 && (b < e || a > most - e) }; return !(size(l) > 40 && (flat(x, CGFloat(W)) || flat(y, CGFloat(H)))) }
        // Where a line runs on into the frame, only that stretch goes.
        lines = lines.flatMap { l -> [[CGPoint]] in
            let e = CGFloat(W) * 0.025; func side(_ p: CGPoint) -> Int { p.y < e ? 1 : p.y > CGFloat(H) - e ? 2 : p.x < e ? 3 : p.x > CGFloat(W) - e ? 4 : 0 }
            var out: [[CGPoint]] = [], now: [CGPoint] = [], i = 0
            while i < l.count { let s = side(l[i]); var j = i; while j < l.count, side(l[j]) == s { j += 1 }; let run = Array(l[i..<j])
                if s != 0, size(run) > 30 { if now.count > 1 { out.append(now) }; now = [] } else { now += run }; i = j }
            if now.count > 1 { out.append(now) }; return out.count == 1 && out[0].count == l.count ? [l] : out.filter { size($0) > 14 } }
        guard lines.count > 3 else { throw Problem(m: "There is hardly anything to draw in that picture. Use a clearer photo, or a tighter part of it.") }
        // The eyes are drawn on their own, so what the net saw inside them goes.
        let lids = parts.flatMap(\.eyes).filter { $0.count >= 6 }.map { Shade.grown($0, 1.15, 1.5) }
        lines = lines.filter { l in !lids.contains { e in l.filter { Shade.inside($0, e) }.count * 10 > l.count * 6 } }
        // Where the net saw no edge, the outline of the person closes it, and the nose gets its lower edge.
        if let on { var ink = [Bool](repeating: false, count: W * H), edge = ink
            for l in lines { for p in l { for v in max(0, Int(p.y) - 11)...max(0, min(H - 1, Int(p.y) + 11)) { for u in max(0, Int(p.x) - 11)...max(0, min(W - 1, Int(p.x) + 11)) { ink[v * W + u] = true } } } }
            let rim = W / 30; for y in rim..<(H - rim) { for x in rim..<(W - rim) { let i = y * W + x; if on[i] > 127, !ink[i], on[i - 1] <= 127 || on[i + 1] <= 127 || on[i - W] <= 127 || on[i + W] <= 127 { edge[i] = true } } }
            lines += trace(thin(edge, W, H), W, H).filter { size($0) > 26 } }
        for f in parts where f.box.width > 120 && f.nose.count > 4 { let b = f.nose.map(\.y).max()!, a = f.nose.map(\.y).min()!, low = f.nose.filter { $0.y > a + (b - a) * 0.6 }.sorted { $0.x < $1.x }; guard low.count > 2 else { continue }
            let c = Hands.curve(low), seen = c.filter { p in lines.contains { $0.contains { hypot($0.x - p.x, $0.y - p.y) < f.box.width * 0.035 } } }.count; if seen * 2 < c.count { lines.append(c) } }
        let tone = Shade.tone(light, W, H, on, parts)
        func at(_ a: [Float], _ p: CGPoint) -> Float { a[min(H - 1, max(0, Int(p.y))) * W + min(W - 1, max(0, Int(p.x)))] }
        /// How much light changes across a line, and how dark it is around it.
        func step(_ l: [CGPoint]) -> Float { var s: Float = 0; for i in stride(from: 0, to: l.count, by: 3) { let p = l[i], a = [CGPoint(x: p.x - 4, y: p.y), CGPoint(x: p.x + 4, y: p.y), CGPoint(x: p.x, y: p.y - 4), CGPoint(x: p.x, y: p.y + 4)].map { at(light, $0) }; s += max(abs(a[0] - a[1]), abs(a[2] - a[3])) }; return s / Float((l.count + 2) / 3) }
        func deep(_ l: [CGPoint]) -> Float { l.reduce(0) { $0 + at(tone, $1) } / Float(l.count) }
        // What makes the likeness comes first when there is too much: the face, then long and clear lines.
        func worth(_ l: [CGPoint]) -> CGFloat { size(l) * CGFloat(0.12 + step(l)) * (near(l[l.count / 2]) ? 4 : 1) }
        if lines.count > most { lines = Array(lines.sorted { worth($0) > worth($1) }.prefix(most)) }
        let s = 1 / CGFloat(W), long = size(lines.max { size($0) < size($1) } ?? []); var thick: [[CGPoint]] = [], plain: [[CGPoint]] = [], faint: [[CGPoint]] = []
        for l in lines { let e = step(l), n = size(l), face = near(l[l.count / 2]), t = deep(l)
            if parts.contains(where: { $0.box.width < 120 && $0.box.contains(l[l.count / 2]) }) { plain.append(l) } else if e > 0.3 && n > (face ? 30 : 60) || n > long * 0.45 && e > 0.16 { thick.append(l) } else if e < 0.1 || (!face && t > 0.5 && n < 60) { faint.append(l) } else { plain.append(l) } }
        func tidy(_ l: [CGPoint]) -> [CGPoint] { simple(smooth(l, near(l[l.count / 2]) ? 3 : 5), 0.35) }
        typealias Nib = Hands.Nib; let own = parts.flatMap { f in (0..<2).flatMap { Shade.eye(f.eyes[$0], f.pupils[$0]) } }
        func eyes(_ n: Nib) -> [([CGPoint], Nib)] { own.filter { $0.1 == n } }
        var done = order(plain, faces, size).map { (tidy($0), Nib()) }; done += eyes(Nib())
        done += order(thick, faces, size).map { (tidy($0), Nib(width: 1)) } + eyes(Nib(width: 1))
        if quick { done += order(faint, faces, size).map { (tidy($0), Nib()) } }
        else {
            done += order(faint, faces, size).map { (tidy($0), Nib(tool: Nib.pencil, width: 1)) } + eyes(Nib(tool: Nib.pencil, width: 1))
            // Lighter away from the face, as in a portrait drawn by hand.
            var t = tone; if !parts.isEmpty, !whole { for y in 0..<H { for x in 0..<W { let d = parts.map { hypot(CGFloat(x) - $0.box.midX, (CGFloat(y) - $0.box.midY) * 0.9) / $0.box.width }.min()!; if d > 0.95 { t[y * W + x] *= Float(max(0.45, 1 - (d - 0.95) * 0.5)) } } } }
            for e in parts.flatMap(\.eyes).filter({ $0.count > 5 }).map({ Shade.grown($0, 1.5, 2.6) }) { let b = e.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }; for y in max(0, Int(b.minY))..<max(0, min(H, Int(b.maxY))) { for x in max(0, Int(b.minX))..<max(0, min(W, Int(b.maxX))) where Shade.inside(CGPoint(x: x, y: y), e) { t[y * W + x] = min(0.44, t[y * W + x]) } } }
            t = Shade.blur(t, W, H, 3); let slant = -0.9; var loose: CGFloat = 1, soft: [[CGPoint]] = [], mid = soft, deep = soft
            // Much dark in the picture: the pencil goes further apart rather than taking longer.
            for _ in 0..<5 { soft = Shade.hatch(t, from: 0.3, gap: 6.5 * loose, angle: slant, W, H, least: 9); mid = Shade.hatch(t, from: 0.5, gap: 8 * loose, angle: slant - 0.12, W, H, least: 9); deep = Shade.hatch(t, from: 0.72, gap: 9 * loose, angle: slant - 0.5, W, H, least: 10)
                shade = (soft + mid + deep).reduce(0) { $0 + size($1) } / CGFloat(H); if shade < 58 { break }; loose *= 1.1 }
            done += order(soft, [], size).map { ($0, Nib(tool: Nib.pencil, width: 1)) } + order(mid, [], size).map { ($0, Nib(tool: Nib.pencil, width: 2)) } + order(deep, [], size).map { ($0, Nib(tool: Nib.pencil, width: 2)) }
        }
        return Drawing(strokes: done.filter { $0.0.count > 1 }.map { ($0.0.map { CGPoint(x: $0.x * s, y: $0.y * s) }, $0.1) }, ratio: CGFloat(H) / CGFloat(W), face: !faces.isEmpty, notes: notes, shade: shade)
    }

    // MARK: from photo to dark lines
    private static func pixels(_ im: CGImage, _ W: Int, _ H: Int) -> [UInt8] {
        var px = [UInt8](repeating: 255, count: W * H * 4)
        px.withUnsafeMutableBytes { b in guard let c = CGContext(data: b.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: W, height: H)); c.interpolationQuality = .high; c.draw(im, in: CGRect(x: 0, y: 0, width: W, height: H)) }
        return px
    }
    /// The generator of "Informative Drawings"; see Edith/draw/CREDITS.md. 0 is paper, 1 is ink.
    static func net(_ im: CGImage, _ W: Int, _ H: Int) throws -> [Float] {
        guard let u = Bundle.main.url(forResource: "lines", withExtension: "bin", subdirectory: "draw"), let raw = try? Data(contentsOf: u), let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else { throw Problem(m: "The part that turns photos into lines is missing.") }
        let g = MPSGraph(); var at = 0
        func take(_ shape: [Int]) throws -> MPSGraphTensor {
            let n = shape.reduce(1, *) * 2; guard at + n <= raw.count else { throw Problem(m: "The part that turns photos into lines is damaged.") }; defer { at += n }
            return g.cast(g.constant(raw.subdata(in: at..<(at + n)), shape: shape.map { $0 as NSNumber }, dataType: .float16), to: .float32, name: nil)
        }
        func conv(_ x: MPSGraphTensor, _ i: Int, _ o: Int, _ k: Int, stride: Int = 1, pad: Int = 0) throws -> MPSGraphTensor {
            let d = MPSGraphConvolution2DOpDescriptor(strideInX: stride, strideInY: stride, dilationRateInX: 1, dilationRateInY: 1, groups: 1, paddingLeft: pad, paddingRight: pad, paddingTop: pad, paddingBottom: pad, paddingStyle: .explicit, dataLayout: .NCHW, weightsLayout: .OIHW)!
            let w = try take([o, i, k, k]), b = try take([1, o, 1, 1]); return g.addition(g.convolution2D(x, weights: w, descriptor: d, name: nil), b, name: nil)
        }
        func up(_ x: MPSGraphTensor, _ i: Int, _ o: Int, _ h: Int, _ w: Int) throws -> MPSGraphTensor {
            let d = MPSGraphConvolution2DOpDescriptor(strideInX: 2, strideInY: 2, dilationRateInX: 1, dilationRateInY: 1, groups: 1, paddingLeft: 1, paddingRight: 1, paddingTop: 1, paddingBottom: 1, paddingStyle: .explicit, dataLayout: .NCHW, weightsLayout: .OIHW)!
            let k = try take([i, o, 3, 3]), b = try take([1, o, 1, 1]); return g.addition(g.convolutionTranspose2D(x, weights: k, outputShape: [1, o, h, w].map { $0 as NSNumber }, descriptor: d, name: nil), b, name: nil)
        }
        func mirror(_ x: MPSGraphTensor, _ n: Int) -> MPSGraphTensor { g.padTensor(x, with: .reflect, leftPadding: [0, 0, n as NSNumber, n as NSNumber], rightPadding: [0, 0, n as NSNumber, n as NSNumber], constantValue: 0, name: nil) }
        func norm(_ x: MPSGraphTensor) -> MPSGraphTensor { let m = g.mean(of: x, axes: [2, 3], name: nil), v = g.variance(of: x, mean: m, axes: [2, 3], name: nil); return g.division(g.subtraction(x, m, name: nil), g.squareRoot(with: g.addition(v, g.constant(1e-5, dataType: .float32), name: nil), name: nil), name: nil) }
        func relu(_ x: MPSGraphTensor) -> MPSGraphTensor { g.reLU(with: x, name: nil) }
        let shape = [1, 3, H, W].map { $0 as NSNumber }, x = g.placeholder(shape: shape, dataType: .float32, name: nil)
        var y = relu(norm(try conv(mirror(x, 3), 3, 64, 7))); y = relu(norm(try conv(y, 64, 128, 3, stride: 2, pad: 1))); y = relu(norm(try conv(y, 128, 256, 3, stride: 2, pad: 1)))
        for _ in 0..<3 { let a = relu(norm(try conv(mirror(y, 1), 256, 256, 3))); y = g.addition(y, norm(try conv(mirror(a, 1), 256, 256, 3)), name: nil) }
        y = relu(norm(try up(y, 256, 128, H / 2, W / 2))); y = relu(norm(try up(y, 128, 64, H, W))); y = g.sigmoid(with: try conv(mirror(y, 3), 64, 1, 7), name: nil)
        let px = pixels(im, W, H); var a = [Float](repeating: 0, count: 3 * W * H); for i in 0..<(W * H) { for c in 0..<3 { a[c * W * H + i] = Float(px[i * 4 + c]) / 255 } }
        let feed = MPSGraphTensorData(device: MPSGraphDevice(mtlDevice: dev), data: a.withUnsafeBufferPointer { Data(buffer: $0) }, shape: shape, dataType: .float32)
        guard let r = g.run(with: queue, feeds: [x: feed], targetTensors: [y], targetOperations: nil)[y] else { throw Problem(m: "The photo could not be turned into lines.") }
        var out = [Float](repeating: 0, count: W * H); r.mpsndarray().readBytes(&out, strideBytes: nil); return out.map { 1 - $0 }
    }
    /// Where the person, or else the main thing, is. Nil when nothing stands out.
    private static func subject(_ im: CGImage, _ W: Int, _ H: Int, person: Bool) -> [UInt8]? {
        let h = VNImageRequestHandler(cgImage: im); var b: CVPixelBuffer?
        if person { let r = VNGeneratePersonSegmentationRequest(); r.qualityLevel = .accurate; r.outputPixelFormat = kCVPixelFormatType_OneComponent8; try? h.perform([r]); b = r.results?.first?.pixelBuffer }
        else { let r = VNGenerateForegroundInstanceMaskRequest(); try? h.perform([r]); if let o = r.results?.first { b = try? o.generateScaledMaskForImage(forInstances: o.allInstances, from: h) } }
        guard let b, let c = CIContext().createCGImage(CIImage(cvPixelBuffer: b), from: CIImage(cvPixelBuffer: b).extent) else { return nil }
        let p = pixels(c, W, H); var m = (0..<(W * H)).map { p[$0 * 4] }; let part = Double(m.lazy.filter { $0 > 127 }.count) / Double(W * H); guard part > 0.04 else { return nil }
        // A little wider, so the outline itself stays.
        for _ in 0..<4 { var n = m; for y in 1..<(H - 1) { for x in 1..<(W - 1) { let i = y * W + x; n[i] = max(m[i], m[i - 1], m[i + 1], m[i - W], m[i + W]) } }; m = n }
        return m
    }

    // MARK: from dark lines to strokes
    /// Clearly dark points, and fainter ones that hang on to them.
    private static func mark(_ d: [Float], _ W: Int, _ H: Int, _ clear: Float = 0.42, _ weak: Float = 0.24) -> [Bool] {
        var on = [Bool](repeating: false, count: W * H), todo = d.indices.filter { d[$0] > clear }; for i in todo { on[i] = true }
        while let i = todo.popLast() { let x = i % W, y = i / W; for v in max(0, y - 1)...min(H - 1, y + 1) { for u in max(0, x - 1)...min(W - 1, x + 1) { let j = v * W + u; if !on[j], d[j] > weak { on[j] = true; todo.append(j) } } } }
        return on
    }
    /// Zhang and Suen: wears every line down to one point wide.
    private static func thin(_ a: [Bool], _ W: Int, _ H: Int) -> [Bool] {
        var p = a, again = true
        while again { again = false
            for step in 0..<2 { var gone = [Int]()
                for y in 1..<(H - 1) { for x in 1..<(W - 1) { let i = y * W + x; guard p[i] else { continue }
                    let n = [p[i - W], p[i - W + 1], p[i + 1], p[i + W + 1], p[i + W], p[i + W - 1], p[i - 1], p[i - W - 1]], b = n.lazy.filter { $0 }.count; guard b >= 2, b <= 6 else { continue }
                    var t = 0; for k in 0..<8 where !n[k] && n[(k + 1) % 8] { t += 1 }; guard t == 1 else { continue }
                    if step == 0 ? !(n[0] && n[2] && n[4]) && !(n[2] && n[4] && n[6]) : !(n[0] && n[2] && n[6]) && !(n[0] && n[4] && n[6]) { gone.append(i) } } }
                for i in gone { p[i] = false }; if !gone.isEmpty { again = true } } }
        return p
    }
    /// Follows the thin lines; where several meet, the straightest way on belongs to the same stroke.
    private static func trace(_ a: [Bool], _ W: Int, _ H: Int) -> [[CGPoint]] {
        var left = a; let ring = [-W, 1, W, -1, -W + 1, W + 1, W - 1, -W - 1]
        func round(_ i: Int) -> [Int] { ring.map { i + $0 }.filter { $0 >= 0 && $0 < W * H && left[$0] } }
        func pt(_ i: Int) -> CGPoint { CGPoint(x: i % W, y: i / W) }
        func walk(_ start: Int) -> [Int] {
            var path = [start]; left[start] = false
            while true { let i = path.last!, all = round(i); guard !all.isEmpty else { return path }
                let back = pt(path[max(0, path.count - 7)]), here = pt(i), dx = here.x - back.x, dy = here.y - back.y
                let best = path.count < 2 ? all[0] : all.max { m, n in func f(_ j: Int) -> CGFloat { let q = pt(j), u = q.x - here.x, v = q.y - here.y; return (u * dx + v * dy) / hypot(u, v) }; return f(m) < f(n) }!
                for j in all where j != best && ring.prefix(4).contains(where: { j + $0 == i }) && ring.contains(where: { j + $0 == best }) { left[j] = false } // the inside of a stair step
                left[best] = false; path.append(best) }
        }
        var out: [[CGPoint]] = []
        for ends in [true, false] { for i in a.indices where left[i] && (!ends || round(i).count == 1) { let one = walk(i); let two = ends ? [] : walk(i); out.append(((two.count > 1 ? Array(two.dropFirst().reversed()) : []) + one).map(pt)) } }
        return join(out.filter { $0.count > 2 })
    }
    /// Pieces that end close to each other and point the same way are drawn in one go.
    private static func join(_ all: [[CGPoint]]) -> [[CGPoint]] {
        var l = all, i = 0
        func way(_ s: [CGPoint]) -> CGPoint { let a = s[s.count - 1], b = s[max(0, s.count - 9)], d = max(0.01, hypot(a.x - b.x, a.y - b.y)); return CGPoint(x: (a.x - b.x) / d, y: (a.y - b.y) / d) }
        while i < l.count { var grown = false
            for flip in [false, true] { let me = flip ? Array(l[i].reversed()) : l[i], e = me.last!, w = way(me)
                var best: (j: Int, back: Bool, f: CGFloat)?
                for j in l.indices where j != i { for back in [false, true] { let s = back ? l[j].last! : l[j][0], d = hypot(s.x - e.x, s.y - e.y); guard d < 7 else { continue }
                    let o = way(back ? l[j] : l[j].reversed()), f = -(w.x * o.x + w.y * o.y); if f > 0.6, f - d * 0.05 > best?.f ?? 0.4 { best = (j, back, f - d * 0.05) } } }
                if let b = best { l[i] = me + (b.back ? l[b.j].reversed() : l[b.j]); l.remove(at: b.j); if b.j < i { i -= 1 }; grown = true; break } }
            if !grown { i += 1 } }
        return l
    }
    private static func smooth(_ l: [CGPoint], _ most: Int) -> [CGPoint] {
        guard l.count > 6 else { return l }
        return l.indices.map { i in let r = min(most, i, l.count - 1 - i), s = l[(i - r)...(i + r)], n = CGFloat(s.count); return CGPoint(x: s.reduce(0) { $0 + $1.x } / n, y: s.reduce(0) { $0 + $1.y } / n) }
    }
    /// Leaves out points that lie on a straight way between others.
    static func simple(_ l: [CGPoint], _ e: CGFloat = 0.45) -> [CGPoint] {
        guard l.count > 2, let a = l.first, let z = l.last else { return l }; let len = hypot(z.x - a.x, z.y - a.y); var far: CGFloat = 0, at = 0
        for i in 1..<(l.count - 1) { let d = len < 0.01 ? hypot(l[i].x - a.x, l[i].y - a.y) : abs((z.x - a.x) * (a.y - l[i].y) - (a.x - l[i].x) * (z.y - a.y)) / len; if d > far { far = d; at = i } }
        return far <= e ? [a, z] : simple(Array(l[...at]), e).dropLast() + simple(Array(l[at...]), e)
    }
    /// The way a person draws: the big lines, then the face, then the rest, always going on nearby.
    private static func order(_ all: [[CGPoint]], _ faces: [CGRect], _ size: ([CGPoint]) -> CGFloat) -> [[CGPoint]] {
        let long = all.map(size).max() ?? 1; var groups = [[[CGPoint]]](repeating: [], count: 3)
        for l in all { let m = l[l.count / 2]; groups[faces.contains { $0.insetBy(dx: $0.width * 0.1, dy: $0.height * 0.1).contains(m) } ? 1 : size(l) > long * 0.25 ? 0 : 2].append(l) }
        var out: [[CGPoint]] = [], pen = CGPoint(x: 300, y: 0)
        for var g in groups { while !g.isEmpty { var best = (0, false, CGFloat.infinity); for (i, l) in g.enumerated() { for b in [false, true] { let s = b ? l.last! : l[0], d = hypot(s.x - pen.x, s.y - pen.y); if d < best.2 { best = (i, b, d) } } }
            let l = g.remove(at: best.0); out.append(best.1 ? l.reversed() : l); pen = out.last!.last! } }
        return out
    }
}
