import AppKit
import ApplicationServices

@_silgen_name("_AXUIElementGetWindow") private func windowID(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// A box from macOS itself (Allow, password, Touch ID). Only the user may answer these; Dora says that one is there and what is on it.
struct Box: Equatable {
    let id: Int, text: String, buttons: [String], secret: Bool
    private static let owners: Set = ["com.apple.UserNotificationCenter", "com.apple.SecurityAgent", "com.apple.coreservices.uiagent", "com.apple.LocalAuthentication.UIAgent"]
    private static let names: Set = ["UserNotificationCenter", "SecurityAgent", "CoreServicesUIAgent", "coreautha", "coreauthd", "AuthorizationPromptService", "universalAccessAuthWarn"]
    static func system(_ pid: pid_t) -> Bool { pid != 0 && NSRunningApplication(processIdentifier: pid).map { owners.contains($0.bundleIdentifier ?? "") || names.contains($0.localizedName ?? "") } == true }

    static func open() -> Box? {
        for w in Windows.list(all: false) where names.contains(w.app) || system(w.pid) {
            guard w.size.width > 120, w.size.height > 60 else { continue }
            var said: [String] = [], buttons: [String] = [], secret = ["SecurityAgent", "coreautha", "coreauthd", "AuthorizationPromptService"].contains(w.app)
            func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
            func walk(_ e: AXUIElement, _ depth: Int) {
                if depth > 8 { return }
                let role = get(e, kAXRoleAttribute) as? String ?? ""
                if role == "AXStaticText", let t = get(e, kAXValueAttribute) as? String, !t.isEmpty { said.append(t) }
                if role == "AXButton", let t = get(e, kAXTitleAttribute) as? String, !t.isEmpty { buttons.append(t) }
                if get(e, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole as String { secret = true }
                for k in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(k, depth + 1) }
            }
            let ax = AXUIElementCreateApplication(w.pid); AXUIElementSetMessagingTimeout(ax, 0.5)
            // Freshly opened, the box can take a moment before its words can be read.
            for _ in 0..<3 where buttons.isEmpty {
                for e in get(ax, kAXChildrenAttribute) as? [AXUIElement] ?? [] where get(e, kAXRoleAttribute) as? String == "AXWindow" { said = []; walk(e, 0) }
                if buttons.isEmpty { Thread.sleep(forTimeInterval: 0.1) }
            }
            return Box(id: w.id, text: said.joined(separator: " "), buttons: buttons, secret: secret)
        }
        return nil
    }
    /// What she says about it. She names the button, but the choice stays with the user, above all when the box is not about her.
    func words(nepali: Bool) -> String {
        if secret { return nepali ? "म्याकले पासवर्ड वा टच आईडी मागेको छ। त्यो तपाईं आफैंले हाल्नुस् है, म पर्खिन्छु।" : "Your Mac is asking for your password or Touch ID. Please do that part yourself, and I'll wait." }
        let go = buttons.first { ["Allow", "Always Allow", "Allow While Using App", "Allow Once", "OK", "Open", "Continue"].contains($0) } ?? (buttons.isEmpty ? "Allow" : "")
        let line = String(text.split(whereSeparator: { ".?\n".contains($0) }).first ?? "").replacingOccurrences(of: #"[“”"]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces).prefix(140)
        let mine = text.isEmpty || text.contains("Dora")
        if nepali { return "म्याकले एउटा बक्स देखाएको छ\(line.isEmpty ? "" : ": \(line)")। " + (go.isEmpty ? "त्यसको जवाफ तपाईंले दिनुस् है।" : mine ? "मलाई अगाडि बढ्न दिन \(go) थिच्नुस् है।" : "यो मेरो होइन, चिन्नुहुन्छ भने मात्र \(go) थिच्नुस्।") }
        let head = line.isEmpty ? "Your Mac is showing a box I can't press. " : "Your Mac is asking: \(line). "
        return head + (go.isEmpty ? "Please answer it, and I'll wait." : mine ? "Press \(go) so I can go on." : "That one isn't from me, so press \(go) only if you know it.")
    }
}

/// Which windows exist, so she can tell the ones she opened from the user's own.
struct Windows {
    struct Win { let id: Int, pid: pid_t, app: String, title: String, size: CGSize, layer: Int }
    static func list(all: Bool) -> [Win] {
        (CGWindowListCopyWindowInfo(all ? [.optionAll] : [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard let id = w[kCGWindowNumber as String] as? Int, let pid = w[kCGWindowOwnerPID as String] as? Int32 else { return nil }
            let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:], n = { (k: String) in CGFloat((b[k] as? NSNumber)?.doubleValue ?? 0) }
            return Win(id: id, pid: pid, app: w[kCGWindowOwnerName as String] as? String ?? "", title: w[kCGWindowName as String] as? String ?? "", size: CGSize(width: n("Width"), height: n("Height")), layer: w[kCGWindowLayer as String] as? Int ?? 0)
        }
    }
    /// Presses the window's own close button. Something unsaved keeps it open, and that is never thrown away.
    static func close(_ id: Int) -> String {
        guard let w = list(all: true).first(where: { $0.id == id }) else { return "already closed" }
        let ax = AXUIElementCreateApplication(w.pid); AXUIElementSetMessagingTimeout(ax, 1); var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &v) == .success, let wins = v as? [AXUIElement],
              let win = wins.first(where: { var n: CGWindowID = 0; return windowID($0, &n) == .success && Int(n) == id }) else { return "could not be reached" }
        var b: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, kAXCloseButtonAttribute as CFString, &b) == .success, let b, CFGetTypeID(b) == AXUIElementGetTypeID() else { return "has no close button" }
        AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
        for _ in 0..<8 { Thread.sleep(forTimeInterval: 0.15); if !list(all: false).contains(where: { $0.id == id }) { return "closed" } }
        return "still open, it probably asks about saving: leave it and tell the user"
    }
}

/// One task from start to finish: its parts, whether the result was looked at, and which windows it opened.
struct Job {
    var steps: [(what: String, state: String)] = [], now = ""
    /// Something was clicked or typed and nobody has looked since.
    var unseen = false
    /// Something was looked at, or asked of the app itself, for this request.
    private(set) var looked = false
    private(set) var opened: [Int: Windows.Win] = [:]
    var sorted = false, nudges = 0
    private var before: Set<Int> = [], used = "", lastStep = Date.distantPast

    init(windows: [Windows.Win] = []) { before = Set(windows.map(\.id)) }
    static let hands: Set = ["mcp__mac__click", "mcp__mac__click_at", "mcp__mac__drag", "mcp__mac__type_text", "mcp__mac__press_key", "mcp__mac__draw"]
    static let eyes: Set = ["mcp__mac__look", "mcp__mac__screenshot", "mcp__mac__wait_for", "mcp__mac__point", "mcp__mac__draw", "mcp__mac__listen", "mcp__mac__what_song", "mcp__mac__explore"]

    mutating func did(_ tool: String, _ i: [String: Any], front: String = "") {
        lastStep = Date()
        if Job.hands.contains(tool) { unseen = true; used += " " + front.lowercased() }
        if tool == "mcp__mac__open_app" { used += " " + (i["name"] as? String ?? "").lowercased() }
        if tool == "mcp__mac__open_site" { used += " " + (i["browser"] as? String ?? "Safari").lowercased() }
        if tool == "mcp__mac__open_file" { used += " *" }
        if tool == "Bash" {
            let c = (i["command"] as? String ?? "").lowercased(); used += " " + c
            if c.hasPrefix("open "), !c.contains(" -a ") { used += " *" }
        }
        if tool == "mcp__mac__close_windows" { sorted = true }
        if tool == "mcp__mac__plan" {
            now = i["now"] as? String ?? now
            if let s = i["steps"] as? [[String: Any]] { steps = s.map { (String(($0["what"] as? String ?? "").prefix(100)), $0["state"] as? String ?? "todo") } }
        }
    }
    /// A step has come back. Looking, or asking the app or file itself, counts as having checked.
    mutating func saw(_ tool: String, _ command: String) { if Job.eyes.contains(tool) || (tool == "Bash" && !command.hasPrefix("sleep")) || tool == "Read" { unseen = false; if tool != "mcp__mac__point" { looked = true } } }
    /// Windows that came up within three seconds of one of her steps, in an app she was using.
    mutating func watch(_ on: [Windows.Win], at t: Date = Date()) {
        for w in on where !before.contains(w.id) && opened[w.id] == nil {
            guard w.layer == 0, w.title != Pointer.name, w.size.width >= 180, w.size.height >= 120, !Box.system(w.pid) else { continue }
            if t.timeIntervalSince(lastStep) < 3, used.contains("*") || (!w.app.isEmpty && used.contains(w.app.lowercased())) { opened[w.id] = w } else { before.insert(w.id) }
        }
        let live = Set(on.map(\.id)); for k in opened.keys where !live.contains(k) { opened[k] = nil }
    }
    var open: [String] { steps.filter { !["done", "blocked"].contains($0.state) }.map(\.what) }
    /// What is still missing before "done" may be said. Nil means it may.
    var missing: String? {
        guard nudges < 2 else { return nil }
        var m: [String] = []
        if !open.isEmpty { m.append("Your plan still has unfinished parts: \(open.joined(separator: "; ")). Do them now, or mark a part blocked if it really cannot be done, and tell the user exactly which part and why.") }
        if unseen { m.append("You have not looked at the screen since your last click or typing. Look now, compare it with what was asked, and fix what is wrong.") }
        if opened.count > 1, !sorted { m.append("Your steps opened these windows: \(listed). Keep the one that shows the result and any the user asked to have open; close the rest with close_windows.") }
        return m.isEmpty ? nil : m.joined(separator: " ")
    }
    var listed: String { opened.values.sorted { $0.id < $1.id }.map { "[\($0.id)] \($0.app)\($0.title.isEmpty ? "" : " “\($0.title.prefix(60))”")" }.joined(separator: ", ") }
    var mine: [[String: Any]] { opened.values.sorted { $0.id < $1.id }.map { ["id": $0.id, "app": $0.app, "title": String($0.title.prefix(60))] } }
    var count: String { steps.count < 2 ? "" : "\(steps.filter { $0.state == "done" }.count) of \(steps.count) parts are done" }
}
