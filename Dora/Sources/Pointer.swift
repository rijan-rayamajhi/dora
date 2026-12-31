import AppKit
import SwiftUI

/// The glowing ring with a short label that shows where something is. Clicks go straight through it.
final class Pointer {
    static let name = "Dora pointer"
    private var win: NSPanel?, hide: Timer?, watch: [Any] = []
    private(set) var target: CGRect?

    /// `r` is in screen points from the top left, the way accessibility and clicks count.
    func show(_ r: CGRect, _ label: String, seconds: Double = 14) {
        clear(); guard let main = NSScreen.screens.first else { return }
        target = r
        let flip = NSRect(x: r.minX, y: main.frame.height - r.maxY, width: r.width, height: r.height)
        let scr = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: flip.midX, y: flip.midY)) } ?? main).frame
        let l = Pointer.layout(flip, in: scr, label: label)
        let p = NSPanel(contentRect: l.window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.title = Pointer.name; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .statusBar; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; p.setAccessibilityElement(false)
        p.contentView = NSHostingView(rootView: Ring(ring: l.ring.size, label: label, above: l.above, ringX: l.ring.midX - l.window.midX))
        p.alphaValue = 0; p.orderFrontRegardless(); win = p
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; p.animator().alphaValue = 1 }
        hide = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.clear() }
        // Once they click there it has done its job.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] _ in if flip.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.clear() } } }) { watch.append(m) }
    }
    /// While she waits for their click the ring stays.
    func stay(_ s: Double) { guard win != nil else { return }; hide?.invalidate(); hide = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in self?.clear() } }
    func clear() {
        hide?.invalidate(); watch.forEach(NSEvent.removeMonitor); watch = []; target = nil
        guard let w = win else { return }; win = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; w.animator().alphaValue = 0 }, completionHandler: { w.orderOut(nil) })
    }
    /// Where the ring and its window go: the label sits below, or above when there is no room, and never leaves the screen.
    static func layout(_ t: NSRect, in scr: NSRect, label: String) -> (window: NSRect, ring: NSRect, above: Bool) {
        var ring = t.insetBy(dx: -8, dy: -8)
        if ring.width < 44 { ring = ring.insetBy(dx: (ring.width - 44) / 2, dy: 0) }; if ring.height < 44 { ring = ring.insetBy(dx: 0, dy: (ring.height - 44) / 2) }
        ring = ring.intersection(scr.insetBy(dx: 2, dy: 2))
        let room: CGFloat = label.isEmpty ? 0 : 46, glow: CGFloat = 20, above = ring.minY - room - glow < scr.minY
        let wide = max(ring.width + glow * 2, label.isEmpty ? 0 : min(300, CGFloat(label.count) * 8.5 + 60))
        var w = NSRect(x: ring.midX - wide / 2, y: ring.minY - glow - (above ? 0 : room), width: wide, height: ring.height + glow * 2 + room)
        w.origin.x = min(max(w.minX, min(scr.minX, ring.minX - glow)), max(scr.maxX - wide, ring.maxX + glow - wide))
        return (w, ring, above)
    }
}

private struct Ring: View {
    let ring: CGSize, label: String, above: Bool, ringX: CGFloat
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var still
    private let violet = Color(red: 0.55, green: 0.50, blue: 1), night = Color(red: 0.10, green: 0.08, blue: 0.30)
    var body: some View {
        VStack(spacing: 0) {
            if above { tag }
            RoundedRectangle(cornerRadius: min(ring.width, ring.height) / 2 > 34 ? 18 : min(ring.width, ring.height) / 2)
                .strokeBorder(.white.opacity(0.95), lineWidth: 1.5)
                .background(RoundedRectangle(cornerRadius: min(ring.width, ring.height) / 2 > 34 ? 18 : min(ring.width, ring.height) / 2).strokeBorder(violet, lineWidth: 5))
                .shadow(color: violet, radius: pulse ? 14 : 5).shadow(color: violet.opacity(0.7), radius: 3)
                .frame(width: ring.width, height: ring.height).scaleEffect(pulse ? 1.03 : 1)
                .offset(x: ringX).padding(20)
            if !above { tag }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if !still { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true } } }
    }
    @ViewBuilder private var tag: some View {
        if !label.isEmpty {
            Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, 14).frame(height: 32).background(night.opacity(0.75), in: .capsule).glassEffect(.regular, in: .capsule).frame(height: 46)
        }
    }
}
