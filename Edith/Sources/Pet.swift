import AppKit
import SwiftUI
import WebKit

private final class Files: NSObject, WKURLSchemeHandler {
    let root = Bundle.main.resourceURL!.appendingPathComponent("web").standardizedFileURL
    func webView(_ w: WKWebView, start t: WKURLSchemeTask) {
        let url = t.request.url!, file = root.appendingPathComponent(url.path).standardizedFileURL
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else { t.didFailWithError(URLError(.fileDoesNotExist)); return }
        let type = ["html": "text/html", "js": "text/javascript"][file.pathExtension] ?? "application/octet-stream"
        t.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": type, "Content-Length": "\(data.count)"])!)
        t.didReceive(data); t.didFinish()
    }
    func webView(_ w: WKWebView, stop t: WKURLSchemeTask) {}
}
private final class Touch: NSView {
    var click: () -> Void = {}, moved: () -> Void = {}, dropped: () -> Void = {}, menuFor: () -> NSMenu = { NSMenu() }
    private var start = NSPoint.zero, origin = NSPoint.zero, dragged = false
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { start = NSEvent.mouseLocation; origin = window!.frame.origin; dragged = false }
    override func mouseDragged(with e: NSEvent) {
        let p = NSEvent.mouseLocation; if hypot(p.x - start.x, p.y - start.y) > 4 { dragged = true }
        if dragged { window!.setFrameOrigin(NSPoint(x: origin.x + p.x - start.x, y: origin.y + p.y - start.y)); moved() }
    }
    override func mouseUp(with e: NSEvent) { dragged ? dropped() : click() }
    override func rightMouseDown(with e: NSEvent) { NSMenu.popUpContextMenu(menuFor(), with: e, for: self) }
}

/// The same character inside a window.
struct PetFace: NSViewRepresentable {
    var mood: String
    final class Keeper: NSObject, WKScriptMessageHandler {
        var web: WKWebView?, mood = "idle", ready = false
        func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) { guard !ready else { return }; ready = true; js("edith.load('\(Store.d.string(forKey: "coat") ?? "midnight")')"); set(mood) }
        func set(_ m: String) { mood = m; if ready { js("edith.mood('\(m)')") } }
        private func js(_ s: String) { web?.evaluateJavaScript(s + ";0", completionHandler: nil) }
    }
    func makeCoordinator() -> Keeper { Keeper() }
    func makeNSView(context x: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.setURLSchemeHandler(Files(), forURLScheme: "edith"); c.userContentController.add(x.coordinator, name: "edith")
        let w = WKWebView(frame: .zero, configuration: c); w.setValue(false, forKey: "drawsBackground"); x.coordinator.web = w; w.load(URLRequest(url: URL(string: "edith://app/index.html")!)); return w
    }
    func updateNSView(_ w: WKWebView, context x: Context) { if x.coordinator.mood != mood { x.coordinator.set(mood) } }
    static func dismantleNSView(_ w: WKWebView, coordinator: Keeper) { w.configuration.userContentController.removeAllScriptMessageHandlers() }
}

/// The floating character and its bubble.
final class Pet: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let win: NSPanel, web: WKWebView, bubble: KeyPanel, model = BubbleModel()
    private let touch = Touch(), host: ClickHost<BubbleView>
    private var ready = false, queue: [String] = [], lastMouse = NSPoint(x: -1, y: -1), watch: Any?, hide: Timer?
    var onReady: () -> Void = {}, takesKeys = true
    static let sizes: [(String, Int)] = [("Tiny", 110), ("Small", 150), ("Medium", 210)]
    static let coats = [("midnight", "Midnight blue"), ("snow", "Snow white"), ("coral", "Coral")]

    init(menu: @escaping () -> NSMenu, click: @escaping () -> Void) {
        func panel<T: NSPanel>(_ t: T.Type) -> T {
            let p = T(contentRect: NSRect(x: 0, y: 0, width: 120, height: 150), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .floating; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; return p
        }
        win = panel(NSPanel.self); bubble = panel(KeyPanel.self); bubble.becomesKeyOnlyIfNeeded = true
        let c = WKWebViewConfiguration(); c.setURLSchemeHandler(Files(), forURLScheme: "edith")
        web = WKWebView(frame: win.contentView!.bounds, configuration: c); host = ClickHost(rootView: BubbleView(m: model))
        super.init()
        c.userContentController.add(self, name: "edith"); web.navigationDelegate = self
        web.autoresizingMask = [.width, .height]; web.setValue(false, forKey: "drawsBackground"); win.contentView!.addSubview(web)
        touch.frame = web.frame; touch.autoresizingMask = [.width, .height]; win.contentView!.addSubview(touch)
        touch.click = click; touch.menuFor = menu; touch.moved = { [weak self] in self?.place() }
        touch.dropped = { [weak self] in guard let f = self?.win.frame else { return }; Store.d.set([f.maxX, f.minY], forKey: "place") }
        bubble.contentView = host
        resize(Store.d.object(forKey: "size") as? Int ?? 150)
        web.load(URLRequest(url: URL(string: "edith://app/index.html")!)); win.orderFrontRegardless()
        follow()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in guard let s = self else { return }; s.resize(Int(s.win.frame.height)) }
    }
    func resize(_ h: Int) {
        let H = CGFloat(h), W = H * 0.8, main = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        var right = main.maxX - 20, bottom = main.minY + 4
        if let p = Store.d.array(forKey: "place") as? [Double], p.count == 2 { right = p[0]; bottom = p[1] }
        var f = NSRect(x: right - W, y: bottom, width: W, height: H)
        let v = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: f.midX, y: f.midY)) } ?? NSScreen.screens[0]).visibleFrame
        f.origin.x = min(max(f.origin.x, v.minX), v.maxX - W); f.origin.y = min(max(f.origin.y, v.minY), v.maxY - H)
        win.setFrame(f, display: true); place()
    }
    func js(_ s: String) { if ready { web.evaluateJavaScript(s + ";0", completionHandler: nil) } else { queue.append(s) } }
    func mood(_ m: String) { feeling = m; if m != "sleep" { lastMouse = NSPoint(x: -1, y: -1); looked = NSPoint(x: 9, y: 9) }; js("edith.mood('\(m)')") }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard !ready else { return }
        ready = true; js("edith.load('\(Store.d.string(forKey: "coat") ?? "midnight")')"); queue.forEach(js); queue = []; onReady()
    }
    // If the drawing process ever dies, bring Dora back.
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { ready = false; onReady = {}; web.reload() }

    /// Follows the mouse closely while it moves, and only glances at it now and then while it rests.
    private func follow() {
        let t = Timer(timeInterval: Date().timeIntervalSince(movedAt) < 2 ? 1 / 15 : 0.25, repeats: false) { [weak self] _ in self?.track(); self?.follow() }
        t.tolerance = t.timeInterval / 5; RunLoop.main.add(t, forMode: .common)
    }
    private var movedAt = Date.distantPast, feeling = "idle", looked = NSPoint(x: 9, y: 9)
    private func track() {
        let p = NSEvent.mouseLocation, f = win.frame; guard p != lastMouse else { return }; lastMouse = p; movedAt = Date()
        let body = NSRect(x: f.minX + f.width * 0.18, y: f.minY + f.height * 0.03, width: f.width * 0.66, height: f.height * 0.72)
        if NSEvent.pressedMouseButtons == 0 { win.ignoresMouseEvents = !body.contains(p) }
        let l = NSPoint(x: max(-1, min(1, (p.x - f.midX) / 500)), y: max(-1, min(1, (p.y - f.midY) / 400)))
        guard feeling != "sleep", hypot(l.x - looked.x, l.y - looked.y) > 0.015 else { return } // closed eyes follow nothing
        looked = l; js("edith.look(\(l.x),\(l.y))")
    }
    /// Shows whatever the model holds. `for` seconds, or until changed when nil.
    func show(_ secs: Double? = nil) {
        hide?.invalidate(); let empty = model.text.isEmpty && model.hint.isEmpty && model.choice == nil && !model.typing && !model.bars
        if empty { bubble.orderOut(nil); return }
        DispatchQueue.main.async { self.place(); self.bubble.orderFrontRegardless(); if self.model.typing && self.takesKeys { self.bubble.makeKey() } }
        if let secs { hide = Timer.scheduledTimer(withTimeInterval: secs, repeats: false) { [weak self] _ in self?.clear() } }
    }
    /// The words may have changed size, but how long they stay does not change.
    func fit() { DispatchQueue.main.async { if self.bubble.isVisible { self.place() } } }
    func clear() { guard model.choice == nil else { return }; if model.hearing { hide = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in self?.clear() }; return }; if model.song { return }; model.wave = false; if model.typing && !model.draft.isEmpty { return }; model.hint = ""; model.text = ""; model.typing = false; bubble.orderOut(nil); onClear() }
    var onClear: () -> Void = {}
    func place() {
        host.layoutSubtreeIfNeeded(); var s = host.fittingSize; let f = win.frame, v = (win.screen ?? NSScreen.screens[0]).visibleFrame, g = BubbleView.margin
        let head = f.minY + f.height * 0.76, below = head - g + s.height > v.maxY // no room above: hang under Dora, tail up
        let x = max(v.minX - g + 6, min(f.midX - s.width / 2, v.maxX - s.width + g - 6)), dx = f.midX - (x + s.width / 2)
        if model.below != below { model.below = below; host.layoutSubtreeIfNeeded(); s = host.fittingSize }
        if abs(model.tail - dx) > 0.5 { model.tail = dx }
        bubble.setFrame(NSRect(x: x, y: below ? f.minY + g - s.height : head - g, width: s.width, height: s.height), display: true)
    }
}
