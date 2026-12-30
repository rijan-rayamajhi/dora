import AppKit
import ApplicationServices

/// Drawing live with the mouse in a drawing app, so the owner can watch. No file is made.
extension Hands {
    #if TESTS
    static let t0 = Date()
    static func note(_ s: String) { FileHandle.standardError.write(Data((String(format: "      %5.1f ", Date().timeIntervalSince(t0)) + s + "\n").utf8)) }
    #else
    static func note(_ s: String) {}
    #endif
    /// Notes' pens by their place in the menu, which is the same in every language, and five thicknesses, 0 the finest.
    struct Nib: Equatable { var tool = 1, width = 0; static let pen = 0, even = 1, marker = 2, pencil = 3, crayon = 4 }
    struct Stroke { var points: [CGPoint], color = "", nib = Nib() }
    /// Where the current drawing is, so that more can be added to it.
    struct Canvas { let rect: CGRect, pid: pid_t, window: CGRect; var notes: Bool
        /// Notes needs about 8 ms for every step of the mouse, so straight stretches get few. Its pen rounds corners off, so a sharp one gets a step on both sides.
        static func sparse(_ l: [CGPoint]) -> [CGPoint] {
            let p = Lines.simple(l, 0.4); guard p.count > 2 else { return p }; var out = [p[0]]
            for i in 1..<(p.count - 1) { let a = p[i - 1], b = p[i], c = p[i + 1], u = hypot(b.x - a.x, b.y - a.y), v = hypot(c.x - b.x, c.y - b.y)
                let sharp = u > 0 && v > 0 && ((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (u * v) < 0.8
                if sharp, u > 8 { out.append(CGPoint(x: b.x - (b.x - a.x) * 3 / u, y: b.y - (b.y - a.y) * 3 / u)) }; out.append(b)
                if sharp, v > 8 { out.append(CGPoint(x: b.x + (c.x - b.x) * 3 / v, y: b.y + (c.y - b.y) * 3 / v)) } }
            return out + [p[p.count - 1]]
        }
    }

    func draw(_ a: [String: Any]) throws -> [[String: Any]] {
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        let color = a["color"] as? String ?? ""; var todo: [Stroke] = [], fit: CGFloat?
        // Everything is worked out before anything is opened, so a bad photo leaves nothing behind.
        if a["resume"] as? Bool == true { guard !rest.isEmpty, canvas != nil else { throw Fail(m: "There is no unfinished drawing. Start a new one.") } }
        else if let p = a["photo"] as? String, !p.isEmpty {
            let u = URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
            guard let src = CGImageSourceCreateWithURL(u as CFURL, nil), let im = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2400] as CFDictionary) else { throw Fail(m: "There is no picture at \(p).") }
            (todo, fit) = try lines(im, a, color)
        } else if let r = a["photo_on_screen"] as? [NSNumber], r.count == 4 {
            guard shot.width > 0 else { throw Fail(m: "Take a screenshot first, so the place of the photo is known.") }
            let k = area.width / shot.width, o = Hands.spot(r[0].doubleValue, r[1].doubleValue, shot, area)
            (todo, fit) = try lines(try sharp(CGRect(x: o.x, y: o.y, width: r[2].doubleValue * k, height: r[3].doubleValue * k)), a, color)
        } else { todo = try Hands.strokes(a["strokes"] as? [[String: Any]] ?? [], color); guard !todo.isEmpty else { throw Fail(m: "Give strokes, photo or photo_on_screen.") } }

        let again = a["resume"] as? Bool == true || a["more"] as? Bool == true
        if again {
            guard let c = canvas, let app = NSRunningApplication(processIdentifier: c.pid), !app.isTerminated else { throw Fail(m: "The drawing is no longer open. Start a new one.") }
            if NSWorkspace.shared.frontmostApplication?.processIdentifier != c.pid { app.activate(); pause(0.8) }
            guard window(of: app) == c.window else { throw Fail(m: "The window with the drawing has moved. Take a screenshot and start again with area.") }
        } else if let r = a["area"] as? [NSNumber], r.count == 4 {
            guard shot.width > 0 else { throw Fail(m: "Take a screenshot first, then give area in its pixels.") }
            guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier != Hands.me, let w = window(of: app) else { throw Fail(m: "Bring the drawing app to the front first.") }
            let k = area.width / shot.width, o = Hands.spot(r[0].doubleValue, r[1].doubleValue, shot, area)
            canvas = Canvas(rect: CGRect(x: o.x, y: o.y, width: r[2].doubleValue * k, height: r[3].doubleValue * k).intersection(w), pid: app.processIdentifier, window: w, notes: false)
            if app.bundleIdentifier == "com.apple.Notes" { _ = try look(app.localizedName ?? "Notes"); if let pen = named("drawing tool").flatMap(frame), w.contains(pen) { canvas?.notes = true } }
        } else { canvas = try paper(a["what"] as? String ?? "Drawing", large: a["beside"] as? Bool != true, light: a["paper"] as? String != "dark") }
        guard let c = canvas, c.rect.width > 120, c.rect.height > 120 else { throw Fail(m: "There is too little room to draw. Make the window bigger first.") }
        if a["resume"] as? Bool == true { todo = rest }
        else {
            // White pencil on dark paper would turn light and dark around.
            if fit != nil, darkPaper(c.rect) { todo.removeAll { $0.nib.tool == Nib.pencil && $0.nib.width > 0 } }
            // A photo fills the paper in its own shape; strokes come on a sheet 150 wide and 100 high.
            let wide: CGFloat = fit.map { min(c.rect.width, c.rect.height / $0) } ?? min(c.rect.width, c.rect.height * 1.5), k = fit == nil ? wide / 150 : wide, tall = wide * (fit ?? 2.0 / 3)
            let o = CGPoint(x: c.rect.midX - wide / 2, y: c.rect.midY - tall / 2)
            todo = todo.map { s in Stroke(points: s.points.map { CGPoint(x: min(max(o.x + $0.x * k, c.rect.minX), c.rect.maxX), y: min(max(o.y + $0.y * k, c.rect.minY), c.rect.maxY)) }, color: s.color, nib: s.nib) }
        }
        let t0 = Date(), missed = try play(todo, c)
        // Fast lines can get lost in the app, so each one is looked for on the paper and drawn again, more slowly, if it is not there.
        pause(0.4); calm(c, todo.last); let solid = todo.filter { $0.nib.tool != Nib.pencil }; var im = try capture(); let gone = lost(solid, im, c.rect), before = gone.count
        #if TESTS
        let share = shares(solid, im, c.rect); Hands.note(String(format: "ink: %.3f of all lines arrived, %d of %d lines incomplete, %.1f s", share.reduce(0, +) / Double(max(1, share.count)), before, solid.count, Date().timeIntervalSince(t0)))
        #endif
        func long(_ s: [Stroke]) -> CGFloat { s.reduce(0) { $0 + zip($1.points, $1.points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } } }
        if long(gone) > max(30, long(solid) * 0.006) { _ = try play(gone, c, careful: true); calm(c, gone.last); im = try capture() }
        #if TESTS
        Hands.note("after going over them again: \(lost(solid, im, c.rect).count) incomplete")
        #endif
        seen = small(im); shot = CGSize(width: im.width, height: im.height); seenArea = area; readAt = Date()
        let k = shot.width / area.width, cut = CGRect(x: (c.rect.minX - area.minX) * k, y: (c.rect.minY - area.minY) * k, width: c.rect.width * k, height: c.rect.height * k).integral
        guard let part = im.cropping(to: cut), let jpg = NSBitmapImageRep(cgImage: part).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { return [["type": "text", "text": "Drawn."]] }
        return [["type": "image", "data": jpg.base64EncodedString(), "mimeType": "image/jpeg"],
                ["type": "text", "text": "Drawn live, \(todo.count - missed) lines in \(Int(Date().timeIntervalSince(t0))) seconds. This is how it looks on the paper now." + (missed > 0 ? " \(missed) lines were left out because Dora herself stands there." : "") + (fit == nil ? " If something is clearly wrong or missing, add it with more true, on the same sheet." : "")]]
    }
    private func lines(_ im: CGImage, _ a: [String: Any], _ color: String) throws -> ([Stroke], CGFloat) {
        do { let d = try Lines.from(im, whole: a["whole"] as? Bool == true, quick: a["quick"] as? Bool == true); 
            if !d.notes.isEmpty, a["anyway"] as? Bool != true { throw Fail(m: "Not started yet: \(d.notes.joined(separator: ", and ")). Tell the user that now in one short sentence, that you draw what can be seen and leave out the rest, and call draw again at once with the same input and anyway true. Ask nothing, unless a better photo is clearly at hand.") }
            return (d.strokes.map { Stroke(points: $0.0, color: color, nib: $0.1) }, d.ratio) } catch let e as Lines.Problem { throw Fail(m: e.m) }
    }
    /// A part of the screen in full sharpness; the file is only on its way through.
    private func sharp(_ r: CGRect) throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else { throw Fail(m: "Dora does not have Screen Recording permission yet.") }
        guard r.width > 40, r.height > 40 else { throw Fail(m: "That part of the screen is too small to draw from. Open the photo bigger first.") }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("edith-\(UUID().uuidString).png"); defer { try? FileManager.default.removeItem(at: u) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", u.path]; try p.run(); p.waitUntilExit()
        guard let d = try? Data(contentsOf: u), let src = CGImageSourceCreateWithData(d as CFData, nil), let im = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw Fail(m: "Could not see that part of the screen.") }; return im
    }

    // MARK: what Claude describes
    /// A sheet 150 wide and 100 high, counted from the top left.
    static func strokes(_ all: [[String: Any]], _ base: String) throws -> [Stroke] {
        var out: [Stroke] = []
        for (n, s) in all.prefix(400).enumerated() {
            let c = s["color"] as? String ?? base; var p: [CGPoint]
            if let o = (s["oval"] as? [NSNumber])?.map(\.doubleValue), o.count >= 3 { let ry = o.count > 3 ? o[3] : o[2], m = max(24, Int((o[2] + ry) * 2)); p = (0...m).map { let t = Double($0) / Double(m) * 2 * .pi - .pi / 2; return CGPoint(x: o[0] + cos(t) * o[2], y: o[1] + sin(t) * ry) } }
            else {
                p = (s["points"] as? [[NSNumber]] ?? []).filter { $0.count == 2 }.map { CGPoint(x: $0[0].doubleValue, y: $0[1].doubleValue) }
                guard !p.isEmpty else { throw Fail(m: "Stroke \(n + 1) has neither points nor an oval.") }
                if p.count == 1 { p = [p[0], CGPoint(x: p[0].x + 0.4, y: p[0].y + 0.4), p[0]] } // a dot
                if s["straight"] as? Bool != true { p = curve(p) }
            }
            guard p.allSatisfy({ $0.x.isFinite && $0.y.isFinite && abs($0.x) < 2000 && abs($0.y) < 2000 }) else { throw Fail(m: "Stroke \(n + 1) has a point far off the sheet, which is 150 wide and 100 high.") }
            let soft = s["shade"] as? String ?? (s["fill"] as? Bool == true ? "medium" : ""), line = s["line"] as? String ?? "normal"
            if line != "none" || soft.isEmpty { out.append(Stroke(points: p, color: c, nib: line == "thick" ? Nib(width: 1) : line == "faint" ? Nib(tool: Nib.pencil) : Nib())) }
            if !soft.isEmpty { // Without a color the shading is grey, as black would be heavier than any line.
                let n = Nib(tool: Nib.pencil, width: soft == "light" ? 1 : soft == "dark" && !c.isEmpty ? 3 : 2); out += shaded(p).map { Stroke(points: $0, color: c.isEmpty && soft != "dark" ? "gray" : c, nib: n) } }
        }
        // Lines before shading, and everything for one pen together, in the order it was first asked for: changing pens takes time.
        var keys: [String] = []; func key(_ s: Stroke) -> String { "\(s.nib.tool == Nib.pencil && s.nib.width > 0)|\(s.nib.tool)|\(s.nib.width)|\(s.color)" }; for s in out where !keys.contains(key(s)) { keys.append(key(s)) }
        keys = keys.filter { $0.hasPrefix("false") } + keys.filter { $0.hasPrefix("true") }
        return keys.flatMap { k in out.filter { key($0) == k } }
    }
    /// A soft line through all the points (Catmull-Rom).
    static func curve(_ p: [CGPoint]) -> [CGPoint] {
        guard p.count > 2 else { return p }; var out = [p[0]]
        let closed = hypot(p[0].x - p.last!.x, p[0].y - p.last!.y) < 0.5
        for i in 0..<(p.count - 1) {
            let a = i > 0 ? p[i - 1] : closed ? p[p.count - 2] : p[0], b = p[i], c = p[i + 1], d = i + 2 < p.count ? p[i + 2] : closed ? p[1] : c, n = max(2, min(16, Int(hypot(c.x - b.x, c.y - b.y))))
            for k in 1...n { let t = CGFloat(k) / CGFloat(n), t2 = t * t, t3 = t2 * t; func f(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat { let u = 2 * b + (c - a) * t, v = (2 * a - 5 * b + 4 * c - d) * t2, w = (3 * b - a - 3 * c + d) * t3; return 0.5 * (u + v + w) }
                out.append(CGPoint(x: f(a.x, b.x, c.x, d.x), y: f(a.y, b.y, c.y, d.y))) }
        }
        return out
    }
    /// Pencil shading inside a closed shape, on the sheet of 150 by 100.
    static func shaded(_ p: [CGPoint]) -> [[CGPoint]] {
        let k: CGFloat = 4, W = 600, H = 400, q = p.map { CGPoint(x: $0.x * k, y: $0.y * k) }; var t = [Float](repeating: 0, count: W * H)
        let y0 = max(0, min(H, Int(q.map(\.y).min() ?? 0))), y1 = max(y0, min(H, Int(q.map(\.y).max() ?? 0) + 1)), x0 = max(0, min(W, Int(q.map(\.x).min() ?? 0))), x1 = max(x0, min(W, Int(q.map(\.x).max() ?? 0) + 1))
        for y in y0..<y1 { for x in x0..<x1 where Shade.inside(CGPoint(x: x, y: y), q) { t[y * W + x] = 1 } }
        return Shade.hatch(t, from: 0.5, gap: 3.3, angle: -0.9, W, H, least: 2).map { $0.map { CGPoint(x: $0.x / k, y: $0.y / k) } }
    }

    // MARK: getting paper and pen ready
    private func named(_ re: String, _ role: String = "AXButton") -> AXUIElement? { elements.sorted { $0.key < $1.key }.first { Ears.match("^(" + re + ")$", $0.value.label) && str($0.value.el, kAXRoleAttribute) == role }?.value.el }
    /// A new note with the pen switched on.
    private func paper(_ what: String, large: Bool, light: Bool) throws -> Canvas {
        let title = what.prefix(60).map { "\"\\<>\n\r&".contains($0) ? " " : String($0) }.joined()
        let p = Process(), e = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.standardOutput = FileHandle.nullDevice; p.standardError = e
        p.arguments = ["-e", "tell application \"Notes\"", "-e", "activate", "-e", "show (make new note with properties {body:\"\(title)\"})", "-e", "end tell"]
        try p.run(); let end = Date().addingTimeInterval(20); while p.isRunning { if Date() > end { p.terminate(); throw Fail(m: "Notes did not answer. If macOS shows a box asking to let Dora use Notes, the user has to press Allow; then try again.") }; pause(0.05) }
        guard p.terminationStatus == 0 else { throw Fail(m: "Notes would not make a new note: \(String(data: e.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.prefix(200) ?? "")") }
        Hands.note("new note"); pause(1); guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").first, let name = app.localizedName else { throw Fail(m: "Notes did not open.") }
        let lost = Fail(m: "A new note is open, but its pen could not be found. Open a drawing app yourself, choose a pen, take a screenshot, and call draw with area.")
        if large { enlarge(app) }
        if light, darkPaper(window(of: app).map { $0.insetBy(dx: $0.width * 0.1, dy: $0.height * 0.2).offsetBy(dx: $0.width * 0.08, dy: 0) } ?? .zero), bright(app) { Hands.note("light paper") }
        _ = try look(name, focus: false); guard let markup = named("markup") else { throw lost }
        // The bar with the pens slides in from below: the pen is on once the bar stands still inside the window.
        func on() -> Bool { guard let w = window(of: app), let a = named("drawing tool").flatMap(frame), w.contains(a) else { return false }; pause(0.12); return named("drawing tool").flatMap(frame) == a }
        for turn in 0..<2 where !on() { if turn == 0 || named("drawing tool").flatMap(frame) == nil { AXUIElementPerformAction(markup, kAXPressAction as CFString) }; for _ in 0..<14 { pause(0.15); _ = try look(name); if on() { break } } }
        Hands.note("pen bar"); guard on(), let win = window(of: app), let pen = named("drawing tool"), let bar = frame(pen), win.contains(bar), app.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier, let text = elements.values.filter({ str($0.el, kAXRoleAttribute) == "AXTextArea" }).compactMap({ frame($0.el) }).max(by: { $0.width < $1.width }) else { throw lost }
        _ = pen
        let page = text.intersection(win), top = page.minY + 68, low = min(page.maxY, bar.minY) - 32 // the paper ends 20 above the bar, and a line begun at its edge would pull at its handle
        return Canvas(rect: Hands.clear(CGRect(x: page.minX + 24, y: top, width: page.width - 48, height: low - top), of: mine()), pid: app.processIdentifier, window: win, notes: true)
    }
    /// More room for the drawing: the window gets as big as the screen it is on, without covering menu bar or Dock.
    private func enlarge(_ app: NSRunningApplication) {
        let ax = AXUIElementCreateApplication(app.processIdentifier); guard let w = get(ax, kAXFocusedWindowAttribute) as AXUIElement? ?? get(ax, kAXMainWindowAttribute), let f = frame(w), let top = NSScreen.screens.first?.frame.maxY else { return }
        let here = NSScreen.screens.map { s in CGRect(x: s.visibleFrame.minX, y: top - s.visibleFrame.maxY, width: s.visibleFrame.width, height: s.visibleFrame.height) }.max { a, b in func n(_ r: CGRect) -> CGFloat { let i = r.intersection(f); return i.isNull ? 0 : i.width * i.height }; return n(a) < n(b) }
        guard let r = here, f.width < r.width * 0.9 || f.height < r.height * 0.9 else { return }; var o = r.origin, z = r.size
        for _ in 0..<2 { if let v = AXValueCreate(.cgPoint, &o) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }; if let v = AXValueCreate(.cgSize, &z) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) }; pause(0.25) }
    }
    /// Shading looks like pencil only on light paper. This changes the look of the new note, not of the others.
    private func bright(_ app: NSRunningApplication) -> Bool {
        guard let bar = get(AXUIElementCreateApplication(app.processIdentifier), kAXMenuBarAttribute) as AXUIElement? else { return false }
        for m in (get(bar, kAXChildrenAttribute) as [AXUIElement]?) ?? [] { for i in ((get(m, kAXChildrenAttribute) as [AXUIElement]?) ?? []).flatMap({ (get($0, kAXChildrenAttribute) as [AXUIElement]?) ?? [] }) {
            if str(i, kAXIdentifierAttribute) == "overrideNoteAppearanceMenuItem" { let ok = AXUIElementPerformAction(i, kAXPressAction as CFString) == .success; pause(0.4); return ok } } }
        return false
    }
    /// Presses something only if it really lies there and belongs to the drawing app.
    private func press(_ e: AXUIElement, _ pid: pid_t) throws {
        guard let f = frame(e) else { throw Fail(m: "A button of the drawing app is not on screen.") }; let p = CGPoint(x: f.midX, y: f.midY), h = under(p)
        guard h.pid == pid, h.el.flatMap(frame).map({ $0.width < f.width * 3 + 60 }) == true else { throw Fail(m: "Something covers the drawing app, so nothing was pressed. Take a screenshot.") }
        try mouse(p, 1)
    }
    /// Takes a pen of a certain thickness. Another one, such as the eraser, may have been left on. False if Notes did not follow.
    @discardableResult private func take(_ n: Nib, _ pid: pid_t) throws -> Bool {
        guard let b = named("choose a drawing tool") ?? elements.values.first(where: { str($0.el, kAXIdentifierAttribute) == "drawing-tools-chevron-button" })?.el else { return false }
        func menu() -> AXUIElement? { ((get(b, kAXChildrenAttribute) as [AXUIElement]?) ?? []).first { str($0, kAXRoleAttribute) == "AXPopover" } }
        func items(_ e: AXUIElement, _ role: String, _ d: Int = 0) -> [AXUIElement] { d > 4 ? [] : ((get(e, kAXChildrenAttribute) as [AXUIElement]?) ?? []).flatMap { str($0, kAXRoleAttribute) == role ? [$0] : items($0, role, d + 1) } }
        for turn in 1...3 {
            if menu() == nil { try press(b, pid) }
            // The menu slides open: things in it are pressed only once it stands still.
            var last = CGRect.zero, open: AXUIElement?
            for _ in 0..<70 { pause(0.06); if let m = menu(), let f = frame(m) { if f == last { open = m; break }; last = f } }
            guard let m = open else { continue }
            // The first row is the thickness; some pens have a second one for their angle.
            func row(_ m: AXUIElement) -> [AXUIElement] { let all = items(m, "AXButton"), top = all.compactMap { frame($0)?.minY }.min() ?? 0; return all.filter { (frame($0)?.minY ?? 0) < top + 8 }.sorted { (frame($0)?.minX ?? 0) < (frame($1)?.minX ?? 0) } }
            let tools = items(m, "AXCheckBox").sorted { (frame($0)?.minY ?? 0) < (frame($1)?.minY ?? 0) }
            guard row(m).count == 5, tools.count > n.tool else { try shut(); return false }
            let label = str(tools[n.tool], kAXDescriptionAttribute), held = elements.values.first { str($0.el, kAXIdentifierAttribute) == "drawing-tools-button" }.map { str($0.el, kAXValueAttribute) }
            if label.isEmpty || held != label { try press(tools[n.tool], pid); pause(0.12) }; Hands.note("tool pressed")
            if menu() == nil { try press(b, pid); last = .zero; for _ in 0..<20 { pause(0.06); if let m = menu(), let f = frame(m) { if f == last { break }; last = f } } }
            if let m = menu() { let w = row(m); if w.count == 5 { try press(w[n.width], pid); pause(0.12) } }
            try shut()
            let now = elements.values.first { str($0.el, kAXIdentifierAttribute) == "drawing-tools-button" }?.el ?? named("drawing tool")
            if let now, str(now, kAXValueAttribute) == label || label.isEmpty { Hands.note("pen \(label) \(n.width), turn \(turn)"); return true }
        }
        try shut(); Hands.note("the pen could not be chosen"); return false
    }
    /// No line is drawn while a menu of the pens or colours is open: the pen would press what is in it.
    /// Notes paints behind the pen when much is drawn, and a click waits behind all of it. This waits until the last line is on the paper
    /// and, with `still`, until nothing changes any more. A pencil line lies over others, so there the paper at its end must have changed since `before`.
    @discardableResult private func calm(_ c: Canvas, _ last: Stroke?, since before: CGImage? = nil, still: Bool = true, _ most: Double = 12) -> CGImage? {
        let t0 = Date(), r = CGRect(x: c.rect.minX - area.minX, y: c.rect.minY - area.minY, width: c.rect.width, height: c.rect.height); var was = try? capture(), quiet = 0, seen = last == nil
        while Date().timeIntervalSince(t0) < most {
            if !seen, let s = last, let a = was { 
                if s.nib.tool != Nib.pencil { seen = (shares([s], a, c.rect).first ?? 1) > 0.5 }
                else if let b = before, let e = s.points.last { seen = Hands.changed(b, a, in: CGRect(x: e.x - area.minX - 12, y: e.y - area.minY - 12, width: 24, height: 24), of: area.size) > 3 || quiet >= 4 } else { seen = true } }
            if seen, !still || quiet >= 2 { break }
            pause(seen ? 0.15 : 0.05); guard let a = was, let b = try? capture() else { break }
            quiet = Hands.changed(a, b, in: r, of: area.size) < 6 ? quiet + 1 : 0; was = b
        }
        let t = Date().timeIntervalSince(t0); if still || t > 0.3 { Hands.note(String(format: "Notes caught up after %.1f s%@", t, seen ? "" : ", last line not seen")) }
        return was
    }
    private func hanging() -> [AXUIElement] {
        elements.values.filter { ["drawing-tools-chevron-button", "drawing-color-button"].contains(str($0.el, kAXIdentifierAttribute)) }.flatMap { b in ((get(b.el, kAXChildrenAttribute) as [AXUIElement]?) ?? []).filter { str($0, kAXRoleAttribute) == "AXPopover" } }
    }
    private func shut() throws {
        for turn in 0..<4 { guard let m = hanging().first else { return }; if turn > 0 { Hands.note("menu still open, turn \(turn)") }
            // Never with Escape: with no menu open, Notes selects the whole drawing.
            AXUIElementPerformAction(m, kAXCancelAction as CFString)
            for _ in 0..<16 { if hanging().isEmpty { return }; pause(0.06) } }
        if !hanging().isEmpty { throw Fail(m: "A menu of the drawing app does not close, so drawing stopped to keep the picture clean. Take a screenshot.") }
    }
    /// Notes lists every shade as a button called "rgb …"; the nearest one is pressed.
    private func ink(_ c: String) throws {
        guard let on = canvas, on.notes, var want = Hands.shade(c) else { return }
        if want == [0, 0, 0], darkPaper(on.rect) { want = [1, 1, 1] }
        _ = try look("Notes", focus: false); guard let b = named("choose a colou?r") else { return }
        try press(b, on.pid); pause(0.35); _ = try look("Notes", focus: false)
        let all = elements.values.compactMap { e -> (AXUIElement, CGFloat)? in let p = e.label.split(separator: " "); guard p.count >= 4, p[0] == "rgb" else { return nil }; let v = p[1...3].compactMap { Double($0) }; guard v.count == 3 else { return nil }; return (e.el, zip(v, want).reduce(0) { $0 + CGFloat(pow($1.0 - $1.1, 2)) }) }
        if let best = all.min(by: { $0.1 < $1.1 }) { if AXUIElementPerformAction(best.0, kAXPressAction as CFString) != .success { try press(best.0, on.pid) } }
        pause(0.15); try shut(); pause(0.1); Hands.note("ink chosen")
    }
    private func darkPaper(_ r: CGRect) -> Bool {
        guard let im = try? capture() else { return false }; let k = CGFloat(im.width) / area.width; var v: UInt8 = 255
        guard let c = im.cropping(to: CGRect(x: (r.minX - area.minX) * k, y: (r.minY - area.minY) * k, width: r.width * k, height: r.height * k).integral) else { return false }
        withUnsafeMutableBytes(of: &v) { b in let g = CGContext(data: b.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0); g?.interpolationQuality = .high; g?.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
        return v < 110
    }
    /// Black, white and nothing mean plain ink: light on dark paper, dark on light paper.
    static func shade(_ c: String) -> [Double]? {
        let t = c.lowercased().trimmingCharacters(in: .whitespaces); if t.isEmpty { return [0, 0, 0] }
        let names: [String: Int] = ["red": 0xE8261F, "orange": 0xFF8C1A, "yellow": 0xFFD21F, "green": 0x2FA84F, "blue": 0x1F6FEB, "light blue": 0x5BB8FF, "purple": 0x8A3FD1, "pink": 0xFF6FA8, "brown": 0x8B5A2B, "gray": 0x8E8E93, "grey": 0x8E8E93, "black": 0, "white": 0]
        guard let v = names[t] ?? (t.hasPrefix("#") && t.count == 7 ? Int(t.dropFirst(), radix: 16) : nil) else { return [0, 0, 0] }
        let r = [v >> 16 & 255, v >> 8 & 255, v & 255].map { Double($0) / 255 }, lo = r.min()!, hi = r.max()!; return hi - lo < 0.12 && (hi < 0.2 || lo > 0.85) ? [0, 0, 0] : r
    }

    // MARK: the pen at work
    private func pause(_ s: Double) { let end = Date().addingTimeInterval(s); RunLoop.current.run(until: end); let left = end.timeIntervalSinceNow; if left > 0 { Thread.sleep(forTimeInterval: left) } }
    /// Dora's own windows, where the pen can't be put down.
    private func mine() -> [CGRect] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard (w[kCGWindowName as String] as? String) != Pointer.name, NSRunningApplication(processIdentifier: w[kCGWindowOwnerPID as String] as? Int32 ?? 0)?.bundleIdentifier == Hands.me, let d = w[kCGWindowBounds as String] as? NSDictionary else { return nil }; return CGRect(dictionaryRepresentation: d) }
    }
    /// The roomiest part of the paper that keeps clear of her.
    static func clear(_ r: CGRect, of hers: [CGRect]) -> CGRect {
        var out = r
        for h in hers where h.intersects(out) {
            let parts = [CGRect(x: out.minX, y: out.minY, width: h.minX - out.minX, height: out.height), CGRect(x: h.maxX, y: out.minY, width: out.maxX - h.maxX, height: out.height), CGRect(x: out.minX, y: out.minY, width: out.width, height: h.minY - out.minY), CGRect(x: out.minX, y: h.maxY, width: out.width, height: out.maxY - h.maxY)].filter { $0.width > 0 && $0.height > 0 }
            func room(_ q: CGRect) -> CGFloat { min(q.width, q.height * 1.3) }
            if let best = parts.max(by: { room($0) < room($1) }), room(best) > room(out) * 0.6 { out = best }
        }
        return out
    }
    static let stopFlag = Store.dir.appendingPathComponent(".stop"), saidFlag = Store.dir.appendingPathComponent(".said")
    /// The user said something new: a step that only waits ends at once, so Claude reads their words now.
    static func wake() { FileManager.default.createFile(atPath: saidFlag.path, contents: nil) }
    func woken(since t: Date) -> Bool { cancelled || ((try? FileManager.default.attributesOfItem(atPath: Hands.saidFlag.path)[.modificationDate]) as? Date).map { $0 > t } ?? false }
    static let spoke = "Stopped waiting, because the user has just said something new. Read their words first; wait again later if it is still needed."
    /// The button is always let go, also when she is told to stop or her helper is ended in the middle of a line.
    static var pressed: CGPoint?
    static func letGo() { guard let p = pressed else { return }; pressed = nil; CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
    private func stopped(since t: Date) -> Bool { cancelled || ((try? FileManager.default.attributesOfItem(atPath: Hands.stopFlag.path)[.modificationDate]) as? Date).map { $0 > t } ?? false }

    /// Draws everything; returns how many lines had to be left out. What is not yet drawn stays in `rest`.
    private func play(_ all: [Stroke], _ c: Canvas, careful: Bool = false) throws -> Int {
        Hands.note("start"); let t0 = Date(), human = Human.shared, few = all.count < 60; var left = all, color: String?, nib: Nib?, missed = 0, done = 0, tried = careful, last: Stroke?, sheet: CGImage?
        rest = all; defer { Hands.letGo() }
        func over(_ why: String) -> Fail { rest = left; return Fail(m: "\(why) \(done) of \(all.count) lines are drawn. To finish it in the same place, call draw with resume true, but only if the user still wants it.") }
        /// The owner's hand comes first: she lifts the pen, waits, and goes on where she was if nothing has changed.
        func mind(_ since: Date) throws {
            if stopped(since: t0) { rest = []; throw Fail(m: "The user said stop. \(done) of \(all.count) lines are drawn. Leave it as it is.") }
            guard human.last > since else { return }; Hands.letGo()
            Hands.note("the user moved"); if human.acted(since: since) || !human.giveWay() { throw over("Stopped, because the user is using the Mac.") }
        }
        func there(_ all: Bool = true) throws {
            pause(0.001); guard NSWorkspace.shared.frontmostApplication?.processIdentifier == c.pid, !all || window(of: NSRunningApplication(processIdentifier: c.pid)) == c.window else { throw over("Stopped, because the drawing is no longer in front or its window has moved.") }
            guard all else { return }; if Mac.locked { throw over("The Mac was locked.") }; if Box.open() != nil { throw over("macOS is showing a box only the user may answer.") }
        }
        var before = try? capture()
        while let s = left.first {
            var since = Date(); try there(done % 12 == 0)
            if done > 0, c.notes, s.color != color || s.nib != nib { sheet = calm(c, last, since: sheet) }
            if s.color != color { if color != nil || Hands.shade(s.color) != [0, 0, 0] || c.notes { try ink(s.color) }; color = s.color; since = Date() }
            if s.nib != nib { if c.notes { Hands.note("changing pen"); _ = try look("Notes", focus: false); Hands.note("looked"); try take(s.nib, c.pid) }; nib = s.nib; since = Date(); before = done == 0 ? try? capture() : before }
            let soft = s.nib.tool == Nib.pencil && s.nib.width > 0; var p = c.notes && !careful && !soft ? Canvas.sparse(s.points) : s.points; let hers = mine(); func hidden(_ q: CGPoint) -> Bool { hers.contains { $0.contains(q) } }
            if hidden(p[0]) { if !hidden(p.last!) { p.reverse() } else { p = Array(p.drop(while: hidden)) } }
            guard p.count > 1 else { left.removeFirst(); missed += 1; continue }
            // To the next line, quickly but visibly.
            var at = pointer(); let gap = hypot(p[0].x - at.x, p[0].y - at.y), hop = max(1, Int(gap / (c.notes && !few ? 110 : 45))); for i in 1...hop { let f = CGFloat(i) / CGFloat(hop), q = CGPoint(x: at.x + (p[0].x - at.x) * f, y: at.y + (p[0].y - at.y) * f); send(.mouseMoved, q, from: q); Thread.sleep(forTimeInterval: 1 / 120) }
            at = p[0]; try mind(since); Hands.pressed = at; send(.leftMouseDown, at, from: at); Thread.sleep(forTimeInterval: careful ? 0.05 : Hands.pen.count > 2 ? Hands.pen[1] / 1000 : 0.022)
            // The short rests at both ends are needed: without them Notes loses half of the ink.
            let speed: CGFloat = careful ? 500 : soft ? 2600 : few ? 650 : Hands.pen.first.map { CGFloat($0) } ?? 1500; var i = 1
            while i < p.count {
                let a = p[i - 1], b = p[i], d = hypot(b.x - a.x, b.y - a.y), n = max(1, Int((d / (soft ? 26 : c.notes && !careful ? 20 : 7)).rounded(.up)))
                for k in 1...n { let f = CGFloat(k) / CGFloat(n), q = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f); send(.leftMouseDragged, q, from: at); at = q; Hands.pressed = q; Thread.sleep(forTimeInterval: Double(max(c.notes && !careful ? 0.007 : 0.003, d / CGFloat(n) / speed))) }
                i += 1
                if human.last > since || i % 12 == 0 && stopped(since: t0) {
                    left[0].points = Array(p[(i - 1)...]); if left[0].points.count < 2 { left.removeFirst(); if left.isEmpty { done += 1; break } }
                    try mind(since); try there(); since = Date(); if left.isEmpty { break }
                    p = left[0].points; at = p[0]; Hands.pressed = at; send(.leftMouseDown, at, from: at); i = 1
                }
            }
            Thread.sleep(forTimeInterval: careful ? 0.04 : Hands.pen.count > 2 ? Hands.pen[2] / 1000 : 0.016); Hands.letGo(); Thread.sleep(forTimeInterval: 0.012); last = s; if !left.isEmpty { left.removeFirst(); done += 1 }; try there(false)
            // Never far ahead of the ink.
            if c.notes, done % 15 == 0, !left.isEmpty { sheet = calm(c, s, since: sheet, still: false, 4) }
            // After the first lines: is there really ink on the paper?
            if done % 50 == 0 || done == 1 { Hands.note("\(done) lines") }
            if done == min(3, all.count), !tried, let was = before {
                tried = true; pause(0.35); try there(); if let now = try? capture(), Hands.changed(was, now, in: CGRect(x: c.rect.minX - area.minX, y: c.rect.minY - area.minY, width: c.rect.width, height: c.rect.height), of: area.size) < 12 { rest = []; throw Fail(m: "The mouse moved, but nothing appeared on the paper, so no pen is chosen or this place can't be drawn on. Take a screenshot, choose a pen in the app, then call draw with area.") }
            }
        }
        rest = []; return missed
    }
    /// For each line, how much of it can really be seen on the paper.
    func shares(_ all: [Stroke], _ im: CGImage, _ r: CGRect) -> [Double] { traces(all, im, r).map { t in t.isEmpty ? 1 : Double(t.filter(\.1).count) / Double(t.count) } }
    /// Points every few steps along each line, and whether there is ink.
    private func traces(_ all: [Stroke], _ im: CGImage, _ r: CGRect) -> [[(CGPoint, Bool)]] {
        let k = CGFloat(im.width) / area.width, W = Int(area.width * k), H = Int(area.height * k); var p = [UInt8](repeating: 0, count: W * H * 4)
        p.withUnsafeMutableBytes { m in CGContext(data: m.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(im, in: CGRect(x: 0, y: 0, width: W, height: H)) }
        // The paper is the colour most of it has.
        func at(_ x: Int, _ y: Int) -> Int { (y * W + x) * 4 }
        var count: [Int: Int] = [:]; for y in stride(from: Int((r.minY - area.minY) * k), to: Int((r.maxY - area.minY) * k), by: 9) { for x in stride(from: Int((r.minX - area.minX) * k), to: Int((r.maxX - area.minX) * k), by: 9) where x >= 0 && y >= 0 && x < W && y < H { let i = at(x, y); count[Int(p[i]) << 16 | Int(p[i + 1]) << 8 | Int(p[i + 2]), default: 0] += 1 } }
        let paper = count.max { $0.value < $1.value }?.key ?? 0
        func ink(_ q: CGPoint) -> Bool { let x = Int((q.x - area.minX) * k), y = Int((q.y - area.minY) * k)
            for v in max(0, y - 2)...max(0, min(H - 1, y + 2)) { for u in max(0, x - 2)...max(0, min(W - 1, x + 2)) { let i = at(u, v); if abs(Int(p[i]) - paper >> 16) + abs(Int(p[i + 1]) - paper >> 8 & 255) + abs(Int(p[i + 2]) - paper & 255) > 60 { return true } } }; return false }
        return all.map { s in var out: [(CGPoint, Bool)] = []
            for (a, b) in zip(s.points, s.points.dropFirst()) { let m = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 3)); for i in 0..<m { let f = CGFloat(i) / CGFloat(m), q = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f); out.append((q, ink(q))) } }
            return out }
    }
    /// The stretches that are not on the paper, with a little of the line on both sides; a gap shorter than the eye notices is left.
    private func lost(_ all: [Stroke], _ im: CGImage, _ r: CGRect) -> [Stroke] {
        zip(all, traces(all, im, r)).flatMap { s, t -> [Stroke] in
            var out: [Stroke] = [], i = 0
            while i < t.count { if t[i].1 { i += 1; continue }; var j = i; while j < t.count, !t[j].1 { j += 1 }
                if j - i >= 4 || (j - i) * 5 > t.count { let a = max(0, i - 2), b = min(t.count, j + 2); if b - a > 1 { out.append(Stroke(points: t[a..<b].map(\.0), color: s.color, nib: s.nib)) } }; i = j }
            return out }
    }
    #if TESTS
    /// Trying out other pens: speed, rest before and after a line in milliseconds.
    static let pen = ProcessInfo.processInfo.environment["EDITH_PEN"]?.split(separator: ",").compactMap { Double($0) } ?? []
    #else
    static let pen: [Double] = []
    #endif
    /// How many points inside a part of the screen look different.
    static func changed(_ a: CGImage, _ b: CGImage, in r: CGRect, of screen: CGSize) -> Int {
        func px(_ im: CGImage) -> [UInt8] { let k = CGFloat(im.width) / screen.width; guard let c = im.cropping(to: CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k).integral) else { return [] }
            var p = [UInt8](repeating: 0, count: c.width * c.height); p.withUnsafeMutableBytes { m in CGContext(data: m.baseAddress, width: c.width, height: c.height, bitsPerComponent: 8, bytesPerRow: c.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.draw(c, in: CGRect(x: 0, y: 0, width: c.width, height: c.height)) }; return p }
        let x = px(a), y = px(b); return x.count == y.count ? zip(x, y).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 30 ? 1 : 0) } : Int.max
    }
}
