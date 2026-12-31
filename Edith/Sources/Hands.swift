import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ScreenCaptureKit

/// `Dora --hands`: a small tool server that Claude talks to for reading and using apps.
final class Hands {
    let sound = MacSound(); var recorded = 0, heardUntil = 0.0, liveVoices: [VoiceFacts] = []
    var rest: [Stroke] = [], canvas: Canvas?
    private(set) var elements: [Int: (el: AXUIElement, label: String)] = [:], next = 1; var shot = CGSize.zero
    struct Fail: Error { let m: String }
    static let me = "local.edith.app"

    func run() -> Never {
        Human.shared.start()
        // Ended in the middle of a line or a drag: the mouse button must not stay down.
        signal(SIGTERM, SIG_IGN); let ended = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global()); ended.setEventHandler { Hands.letGo(); exit(0) }; ended.resume()
        Thread.detachNewThread { [self] in // read apart from the work, so a step that was taken back is known at once
            while let line = readLine(strippingNewline: true) {
                guard let m = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                inbox.lock(); if m["method"] as? String == "notifications/cancelled", let id = (m["params"] as? [String: Any])?["requestId"] { takenBack.insert("\(id)") } else { waiting.append(m) }; inbox.signal(); inbox.unlock()
            }
            inbox.lock(); over = true; inbox.signal(); inbox.unlock()
        }
        while let m = nextMessage() {
            guard let method = m["method"] as? String, let id = m["id"] else { continue }
            let p = m["params"] as? [String: Any] ?? [:]; var out: [String: Any] = ["jsonrpc": "2.0", "id": id]
            switch method {
            case "initialize": out["result"] = ["protocolVersion": p["protocolVersion"] ?? "2025-06-18", "capabilities": ["tools": [String: Any]()], "serverInfo": ["name": "mac", "version": "1"]] as [String: Any]
            case "ping": out["result"] = [String: Any]()
            case "tools/list": out["result"] = ["tools": Hands.tools]
            case "tools/call" where takenBack(id): continue // the user stopped or changed it before it began
            case "tools/call":
                current = "\(id)"
                RunLoop.current.run(until: Date().addingTimeInterval(0.03))
                do { out["result"] = ["content": try call(p["name"] as? String ?? "", p["arguments"] as? [String: Any] ?? [:])] }
                catch { out["result"] = ["content": [["type": "text", "text": (error as? Fail)?.m ?? "\(error)"]], "isError": true] as [String: Any] }
            default: out["error"] = ["code": -32601, "message": "unknown method"] as [String: Any]
            }
            print(Brain.json(out)); fflush(stdout)
        }
        exit(0)
    }

    private let inbox = NSCondition()
    private var waiting: [[String: Any]] = [], takenBack: Set<String> = [], over = false, current = ""
    private func nextMessage() -> [String: Any]? { inbox.lock(); defer { inbox.unlock() }; while waiting.isEmpty { if over { return nil }; inbox.wait() }; return waiting.removeFirst() }
    private func takenBack(_ id: Any) -> Bool { inbox.withLock { takenBack.contains("\(id)") } }
    /// The step being done now was cancelled.
    var cancelled: Bool { inbox.withLock { takenBack.contains(current) } }

    static let tools: [[String: Any]] = {
        func t(_ n: String, _ d: String, _ p: [String: [String: Any]] = [:], _ req: [String] = []) -> [String: Any] {
            ["name": n, "description": d, "inputSchema": ["type": "object", "properties": p, "required": req] as [String: Any]]
        }
        let s: [String: Any] = ["type": "string"], i: [String: Any] = ["type": "integer"], b: [String: Any] = ["type": "boolean"], n: [String: Any] = ["type": "number"]
        let why: [String: Any] = ["type": "string", "description": "What this step is for, said to the user if they must approve it. Give it whenever the step sends, submits, confirms, deletes, pays or changes a setting, and for Return."]
        return [
            t("list_apps", "List running apps and which one is in front."),
            t("open_app", "Open an app or bring it to the front, by clicking it in the Dock or finding it with Spotlight.", ["name": s], ["name"]),
            t("open_site", "Open a website the way a person does: brings Safari to the front, opens a new tab, types the address and presses Return. Always use this for websites; it needs no permission. browser only if they want another one.", ["address": s, "browser": s], ["address"]),
            t("open_file", "Open a file or show a folder in Finder with the keyboard; a folder that is already open is used again. path is the whole path. select true shows the file selected in its folder without opening it: do that before deleting, renaming, copying or sharing it.", ["path": s, "select": b], ["path"]),
            t("look", "Read the front window (or a named app's window) as numbered elements. Do this before click or type_text and again after acting.", ["app": s]),
            t("click", "Click an element from the latest look. label must be exactly the label shown for that number.", ["id": i, "label": s, "double": b, "why": why], ["id", "label"]),
            t("type_text", "Type into an element from the latest look, or into the focused field when id is left out. replace clears the field first. Never for passwords.", ["id": i, "text": s, "replace": b, "why": why], ["text"]),
            t("press_key", "Press a key or shortcut such as return, tab, escape, down, cmd+t.", ["key": s, "why": why], ["key"]),
            t("scroll", "Scroll the window you last looked at, or the front one. For one list or pane inside it, give the id of something in that pane.", ["id": i, "direction": ["type": "string", "enum": ["up", "down"]], "pages": n], ["direction"]),
            t("screenshot", "See the screen as a picture. Use only when look is not enough. With more than one screen it shows the one with the front window; give screen (1 is the main one) for another.", ["screen": i]),
            t("click_at", "Click a point in the latest screenshot, in its pixels. Last resort; what is the exact name on the button; put any reason in why.", ["x": n, "y": n, "what": s, "why": why], ["x", "y", "what"]),
            t("plan", "Your task list. Call it first, together with the first real step, for any request with more than one part or more than about four steps; call it again, together with other steps, as parts are finished. Before the final reply every part must be done, or blocked if it truly cannot be done.",
              ["steps": ["type": "array", "items": ["type": "object", "properties": ["what": s, "state": ["type": "string", "enum": ["todo", "doing", "done", "blocked"]]], "required": ["what", "state"]] as [String: Any]],
               "now": ["type": "string", "description": "What you are doing now, as one short sentence the app can say out loud in the user's language, such as: I'm uploading the garden folder."]], ["steps", "now"]),
            t("explore", "Look around this Mac: what they are doing now, how the Mac is, what they use and work on. Reads only names and numbers, changes nothing, and leaves out messages, passwords and private-sounding things."),
            t("what_song", "Name the song that is playing in the room (a phone, a radio, a cafe, or this Mac's loudspeaker), with title and singer. Listens through the microphone, usually 4 seconds, at most 26. Write no words before calling it: your voice would spoil the recording."),
            t("listen", "Hear what an app on this Mac is playing (a video, a song, a call) and get the words, with times. Only when the user asked you to listen to something. app is the app that plays, such as Safari; leave it out for everything that plays. Returns after `seconds` (5 to 90, usual 30), or when the sound ends or the user speaks. To go on with the same sound call it again with more true: nothing in between is lost. It needs no permission from you; the first time macOS asks the user itself.",
              ["app": s, "seconds": i, "more": b]),
            t("hear_file", "Get the words of a sound or video file, much faster than playing it. from and seconds choose a part (at most 600 seconds at a time).", ["path": s, "from": i, "seconds": i], ["path"]),
            t("compare_voices", "Measure how voices sound: pitch, melody, pace, pauses, clarity, tone. Give files (whole paths), or live with a short name for the voice that is playing right now, once for each voice; voices heard live are remembered for the next call.", ["files": ["type": "array", "items": s] as [String: Any], "live": s, "app": s, "seconds": i]),
            t("wait_for", "Wait for something slow (loading, an upload, a file) and return the moment it is there, at most 25 seconds. Give text that will show in the window, or gone true to wait until that text disappears, or file for a path, or click true to wait until the user has clicked where you last pointed. With none of these it waits until the picture on screen changes and settles. Call it again if more time is needed. Always use this instead of sleep.",
              ["text": s, "gone": b, "file": s, "click": b, "app": s, "seconds": i]),
            t("close_windows", "Close windows that your own steps opened during this task. Without ids it lists them. Never closes the user's windows, and never throws away unsaved work.", ["ids": ["type": "array", "items": i] as [String: Any]]),
            t("move_mouse", "Move the pointer, visibly, without clicking: to an element (id from look), to x and y in the latest screenshot, or by dx and dy points from where it is now (right and down are positive). Also for hovering to open a menu or see a tip.",
              ["id": i, "x": n, "y": n, "dx": n, "dy": n]),
            t("drag", "Press, move and let go: files, windows by their title bar, sliders, selecting text, resizing. For drawing use draw. Start and end are ids from the latest look or points in the latest screenshot. path adds points to pass through. what is the thing dragged and onto is the exact name of where it lands. into_app is needed only when it lands in another app. The result tells what changed.",
              ["from_id": i, "from_x": n, "from_y": n, "to_id": i, "to_x": n, "to_y": n, "path": ["type": "array", "items": ["type": "array", "items": n] as [String: Any]], "hold": ["type": "string", "enum": ["shift", "option", "cmd"]], "what": s, "onto": s, "into_app": s, "slider_value": ["type": "number", "description": "For a slider: the exact value wanted, on the slider's own scale as look shows it."], "why": why], ["what", "onto"]),
            t("draw", "Draw live with the mouse, line by line, while the user watches. This is the way to do every request to draw, sketch, doodle or paint. By itself it opens a new note in Notes, turns on the pen and draws there, so open nothing first. Either describe it with strokes, or give photo (a picture file) or photo_on_screen (a photo visible in the latest screenshot), which is then drawn from the photo by itself, faces included. For another drawing app: open it, choose a pen, take a screenshot and give area. It returns a picture of the result.",
              ["what": ["type": "string", "description": "Title of the drawing, two to five words"],
               "strokes": ["type": "array", "description": "In the order a person would draw: big shapes first, then details. The sheet is 150 wide and 100 high, 0,0 at the top left, the middle at 75,50. Fill most of it. Give the 6 to 12 big shapes in the first call, and the details in the next with more true.", "items": ["type": "object", "properties": [
                   "part": ["type": "string", "description": "what this line is, such as left ear"], "points": ["type": "array", "items": ["type": "array", "items": n] as [String: Any], "description": "points the line runs through; they become a soft curve. One point is a dot. Repeat the first point at the end to close a shape."],
                   "straight": ["type": "boolean", "description": "true for corners and straight lines"], "oval": ["type": "array", "items": n, "description": "instead of points: middle x, middle y, half width, half height"],
                   "color": ["type": "string", "description": "red, orange, yellow, green, blue, light blue, purple, pink, brown, gray or #rrggbb. Leave it out for the normal pen, which is always visible. Keep lines of one color together."],
                   "line": ["type": "string", "enum": ["thick", "normal", "faint", "none"], "description": "thick for outer edges and the side away from the light, normal for the rest, faint for hair, fur, folds and far things, none for shading without an edge"], "shade": ["type": "string", "enum": ["light", "medium", "dark"], "description": "soft pencil shading inside a closed shape, in its color. A shadow is its own closed shape with line none on the side away from the light."]] as [String: Any]] as [String: Any]],
               "photo": ["type": "string", "description": "full path of a picture file"], "photo_on_screen": ["type": "array", "items": n, "description": "x, y, width, height of the photo in the latest screenshot"],
               "quick": ["type": "boolean", "description": "for a photo: only lines, no shading; when they want it fast or simple"], "anyway": ["type": "boolean", "description": "draw although the tool said something about the photo"],
               "beside": ["type": "boolean", "description": "true only if they want the drawing next to something else on the screen; otherwise the Notes window is made large"], "paper": ["type": "string", "enum": ["light", "dark"], "description": "light unless they ask for dark"],
               "whole": ["type": "boolean", "description": "for a photo: draw all of it with the background, not only the person or main thing"], "color": ["type": "string", "description": "one color for everything"],
               "area": ["type": "array", "items": n, "description": "x, y, width, height of the empty paper in the latest screenshot, for apps other than Notes"],
               "more": ["type": "boolean", "description": "add these strokes to the drawing just made, on the same sheet"], "resume": ["type": "boolean", "description": "finish a drawing that was interrupted"]]),
            t("point", "Show the user where something is: a glowing ring with a short label around it, on their real screen. Use it whenever they ask where or how, or are learning; do not click it for them then. Give id and label_seen from the latest look (best), or x and y from the latest screenshot, with w and h for the size. One thing at a time.",
              ["id": i, "label_seen": s, "x": n, "y": n, "w": n, "h": n, "say": ["type": "string", "description": "Label beside the ring, two to five words in their language, such as: Click here first"]], ["say"]),
            t("remember", "Save a lasting fact or preference about the user. Never secrets.", ["fact": s], ["fact"]),
            t("profile", "Correct one line of the owner's profile. It replaces the whole line, so repeat what is still true. Empty text clears it. Never secrets.", ["topic": ["type": "string", "enum": Profile.topics.map(\.key)], "text": s], ["topic", "text"]),
            t("forget", "Remove a saved note about the owner. Give a few words exactly as they stand in that note.", ["words": s], ["words"]),
            t("talk_to_guest", "The owner asks you to talk to somebody in the room. Until they call you back, you only chat with that person and can do nothing on the Mac.", ["who": ["type": "string", "description": "for example: the owner's brother"]], ["who"]),
            t("background", "Jobs that go on by themselves while you stay free to talk. start: a second Claude searches and reads the web, reads files, or writes a new file; it knows nothing of this conversation. watch: wait until a Claude session in Orca has finished or asks something. add: pass new words on to a running job. stop: end one. status: what is running and how far it is. The app itself tells the owner the result.", [
                "do": ["type": "string", "enum": ["start", "watch", "add", "stop", "status"]], "title": ["type": "string", "description": "for start: two to five words, such as: phone prices in Nepal"], "task": ["type": "string", "description": "for start: everything it must know, with names, places and what the result should look like. For add: the new words"],
                "session": ["type": "string", "description": "for watch: the name of the project folder, or empty for the only one at work"], "job": ["type": "integer", "description": "for add and stop: its number"]], ["do"]),
            t("open_setup", "Open one of Dora's own windows: settings (her voice, color, size, listening, starting at login), voice (learn the owner's voice again), about (their profile), permissions, or start.", ["page": ["type": "string", "enum": ["settings", "voice", "about", "permissions", "start"]]], ["page"]),
            t("learn_word", "Save a name or word that gets misheard, so it is recognised next time. meaning is a few words on who or what it is.", ["word": s, "misheard_as": s, "meaning": s], ["word"]),
            t("save_routine", "Save a named series of steps the user can ask for later.", ["name": s, "steps": s], ["name", "steps"])]
    }()

    private func text(_ s: String) -> [[String: Any]] { [["type": "text", "text": s]] }
    func call(_ name: String, _ a: [String: Any]) throws -> [[String: Any]] {
        func s(_ k: String) -> String { a[k] as? String ?? "" }
        func num(_ k: String) -> Double? { (a[k] as? NSNumber)?.doubleValue }
        if !["wait_for", "screenshot", "look", "plan"].contains(name) { restless = false }
        switch name {
        case "list_apps":
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            return text(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map { ($0.localizedName ?? "?") + ($0.processIdentifier == front ? " (in front)" : "") }.joined(separator: "\n"))
        case "open_app" where !AXIsProcessTrusted(): try launch(s("name")); target = nil; Thread.sleep(forTimeInterval: 0.8); return text("Opened \(s("name")).")
        case "plan": return text("Noted.")
        case "close_windows":
            // Dora's own app fills in `mine`; anything else is not hers to close.
            let mine = a["mine"] as? [[String: Any]] ?? [], ids = (a["ids"] as? [NSNumber] ?? []).map(\.intValue)
            func name(_ w: [String: Any]) -> String { "[\(w["id"] ?? "?")] \(w["app"] ?? "")\((w["title"] as? String ?? "").isEmpty ? "" : " “\(w["title"]!)”")" }
            if ids.isEmpty { return text(mine.isEmpty ? "You have not opened any windows in this task." : "You opened: " + mine.map(name).joined(separator: ", ")) }
            guard AXIsProcessTrusted() else { throw Fail(m: "Dora does not have Accessibility permission yet.") }
            return text(ids.map { i in mine.contains { ($0["id"] as? NSNumber)?.intValue == i } ? "[\(i)] \(Windows.close(i))" : "[\(i)] is not a window you opened, so it was left alone" }.joined(separator: "\n"))
        case "remember" where Profile.secret(s("fact")), "profile" where Profile.secret(s("text")): throw Fail(m: "Not saved: passwords, codes, card and ID numbers are never written down. Tell the user so.")
        case "profile":
            var d = Profile.read(); guard Profile.topics.contains(where: { $0.key == s("topic") }) else { throw Fail(m: "No such topic.") }
            let old = d[s("topic")] ?? ""; d[s("topic")] = s("text"); Profile.write(d); return text("Saved. \(s("topic")) is now: \(Profile.tidy(s("text"))). Before: \(old.isEmpty ? "(empty)" : old)")
        case "forget":
            let gone = Profile.forget(s("words")); if gone.isEmpty { throw Fail(m: "Nothing removed: no note contains exactly those words, or more than three do. Notes:\n\(Store.read(Store.memory).suffix(3000))") }
            return text("Removed: " + gone.joined(separator: " | "))
        case "talk_to_guest": return text("Ready. Greet them now; from their next words on it is only a chat.")
        case "open_setup": return text("The window is open.")
        case "background": return text(s("told").isEmpty ? "Nothing done: only the Dora app can do this." : s("told")) // the app has done it and filled this in
        case "remember": Store.append("- " + s("fact").replacingOccurrences(of: "\n", with: " "), to: Store.memory); return text("Saved.")
        case "learn_word":
            func one(_ k: String) -> String { String(s(k).split(whereSeparator: { $0.isNewline || "=()".contains($0) }).joined(separator: " ").prefix(80)) }
            Store.append(one("word") + " = " + one("misheard_as") + (one("meaning").isEmpty ? "" : " (\(one("meaning")))"), to: Words.file); return text("Saved.")
        case "save_routine": Store.append("## \(s("name"))\n\(s("steps"))\n", to: Store.routines); return text("Saved.")
        case "screenshot": unpicked = false; return try screenshot(num("screen").map { Int($0) })
        case "explore": return text(Explore.survey())
        case "what_song": return text(try whatSong())
        case "listen": return text(try listen(s("app"), min(90, max(5, num("seconds") ?? 30)), more: a["more"] as? Bool == true))
        case "hear_file": return text(try hearFile(s("path"), max(0, num("from") ?? 0), min(600, max(1, num("seconds") ?? 600))))
        case "compare_voices": return text(try compare(a["files"] as? [String] ?? [], live: s("live"), app: s("app"), seconds: min(60, max(4, num("seconds") ?? 12))))
        case "wait_for" where a["click"] as? Bool == true:
            guard let r = pointed else { throw Fail(m: "Point at something first.") }
            let t0 = Date(), end = t0.addingTimeInterval(min(25, max(1, num("seconds") ?? 25)))
            while Date() < end { if let p = Human.shared.click(since: pointedAt) { settle(); readAt = Date(); return text(r.insetBy(dx: -8, dy: -8).contains(p) ? "They clicked it. Look, then show the next thing." : "They clicked somewhere else. Look at the screen and help them back.") }; if woken(since: t0) { return text(Hands.spoke) }; Thread.sleep(forTimeInterval: 0.1) }
            return text("They have not clicked yet. If they said nothing either, end your turn and let them take their time.")
        case "wait_for": return text(try wait(s("text"), gone: a["gone"] as? Bool == true, file: s("file"), app: s("app"), limit: min(25, max(1, num("seconds") ?? 20))))
        default: break
        }
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            throw Fail(m: "Dora does not have Accessibility permission yet. Tell the user to turn on Dora in System Settings, Privacy & Security, Accessibility, then ask again. Do not try another way.")
        }
        if Mac.locked { throw Fail(m: "Nothing was done: the Mac is locked. Stop here and end your turn; say what is left to do.") }
        // While macOS itself is asking something, keys and clicks could land in that box.
        if Job.hands.contains("mcp__mac__" + name) || name.hasPrefix("open_"), let b = Box.open() { throw Fail(m: "Nothing was done: macOS is showing a box only the user may answer (“\(b.text.prefix(200))”). The app has told them. Use wait_for with that text and gone true, then carry on.") }
        if ["click_at", "drag", "move_mouse", "point", "draw"].contains(name), shot.width > 0, a["x"] ?? a["from_x"] ?? a["to_x"] ?? a["area"] ?? a["photo_on_screen"] != nil, gone { throw Fail(m: "The screens have changed since the last screenshot. Take a new one.") }
        // The owner's hands come first: wait until they let go, and look again if they clicked or typed.
        if Job.hands.contains("mcp__mac__" + name) || name == "scroll" || name == "move_mouse" { try yield(since: num("asked").map(Date.init(timeIntervalSince1970:)) ?? readAt) }
        if name.hasPrefix("open_"), !Human.shared.giveWay() { throw Fail(m: "Nothing was done: the user has been using the mouse or keyboard for a minute. The app has told them you are waiting. Try the same step again; it waits for them.") }
        // Keys go to whatever is in front, so that has to be the app she just looked at.
        if name == "press_key" || name == "type_text", let t = target, let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != t.processIdentifier, f.bundleIdentifier != Hands.me, !t.isTerminated {
            throw Fail(m: "Nothing was typed: you looked at \(t.localizedName ?? "another app"), but \(f.localizedName ?? "another app") is in front and would have received it. Call open_app for the app you mean, look again, then go on.")
        }
        switch name {
        case "open_app": let how = try show(s("name")); target = nil; readAt = Date(); return text("Opened \(s("name"))\(how).")
        case "open_site": return text(try visit(s("address"), in: s("browser")))
        case "open_file": return text(try a["select"] as? Bool == true ? pick(s("path")) : openFile(s("path")))
        case "point":
            var r: CGRect
            if a["id"] != nil {
                let e = try element(a); guard s("label_seen").isEmpty || s("label_seen") == e.label else { throw Fail(m: "Element \(a["id"]!) is now “\(e.label)”. Look again.") }
                guard let f = frame(e.el) else { throw Fail(m: "That is not on screen. Scroll to it or open what contains it, then look again.") }; r = f
            } else {
                guard shot.width > 0, let x = num("x"), let y = num("y") else { throw Fail(m: "Take a screenshot first, or give an id from look.") }
                if let now = try moved(x, y, "point") { return now }
                let k = area.width / shot.width, w = (num("w") ?? 40) * k, h = (num("h") ?? 40) * k, c = Hands.spot(x, y, shot, area); r = CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
                // Snap to the real button under that point when there is one of about that size.
                var under: AXUIElement?
                if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(c.x), Float(c.y), &under) == .success, let u = under, let f = frame(u), f.width < max(260, w * 2), f.height < max(90, h * 2), ["AXButton", "AXMenuItem", "AXLink", "AXPopUpButton", "AXCheckBox", "AXTextField", "AXRadioButton", "AXMenuBarItem", "AXMenuButton", "AXTab"].contains(str(u, kAXRoleAttribute)) { r = f }
            }
            guard NSScreen.screens.contains(where: { g in CGRect(x: g.frame.minX, y: NSScreen.screens[0].frame.height - g.frame.maxY, width: g.frame.width, height: g.frame.height).contains(CGPoint(x: r.midX, y: r.midY)) }) else { throw Fail(m: "That is outside the screen. Scroll to it, then look again.") }
            pointed = r; pointedAt = Date()
            return text("Shown. ring=\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))")
        case "look": unpicked = false; return text(try look(s("app")) + mix() + (Box.open().map { "\n(macOS is showing a box only the user may answer: \($0.text.prefix(200)))" } ?? ""))
        case "click":
            let e = try element(a), label = s("label")
            guard label == e.label else { throw Fail(m: "Element \(a["id"] ?? "?") is now “\(e.label)”, not “\(label)”. Look again.") }
            // A vague button was judged by the window in front, so it has to be in that app.
            if Policy.vague(label) { var pid: pid_t = 0; AXUIElementGetPid(e.el, &pid); if pid != NSWorkspace.shared.frontmostApplication?.processIdentifier { throw Fail(m: "That window is not in front. Use open_app on it, look again, then click.") } }
            if a["double"] as? Bool != true { let was = state(); if AXUIElementPerformAction(e.el, kAXPressAction as CFString) == .success { settle(); return text("Clicked “\(label)”." + (state() == was ? " No change noticed yet: look again before going on." : "")) } }
            guard let f = frame(e.el) else { throw Fail(m: "That element is not on screen.") }
            try mouse(CGPoint(x: f.midX, y: f.midY), a["double"] as? Bool == true ? 2 : 1); return text("Clicked “\(label)”.")
        case "click_at":
            guard shot.width > 0, let x = num("x"), let y = num("y") else { throw Fail(m: "Take a screenshot first.") }
            let pt = Hands.spot(x, y, shot, area); var under: AXUIElement?, sure = false
            // The description was judged, so it has to match a risky button that is really there.
            if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(pt.x), Float(pt.y), &under) == .success, let u = under, ["AXButton", "AXMenuItem", "AXLink", "AXPopUpButton"].contains(str(u, kAXRoleAttribute)) {
                let l = label(u); sure = l.count > 1 && s("what").localizedCaseInsensitiveContains(l) // the button itself is still there under its name
                if !l.isEmpty, !Policy.labelOK(l), !Policy.songOK(l), !Policy.stepOK(l), !s("what").localizedCaseInsensitiveContains(l) { throw Fail(m: "The button there is “\(l)”. Call click_at again with what set to exactly that.") }
            }
            if !sure, let now = try moved(x, y, "click_at") { return now }
            try mouse(pt, 1); return text("Clicked." + same())
        case "move_mouse":
            var p = pointer()
            if a["id"] != nil { guard let f = frame(try element(a).el) else { throw Fail(m: "That is not on screen.") }; p = CGPoint(x: f.midX, y: f.midY) }
            else if let x = num("x"), let y = num("y") { p = try spot(x, y) }
            else if num("dx") != nil || num("dy") != nil { p.x += num("dx") ?? 0; p.y += num("dy") ?? 0 }
            else { throw Fail(m: "Say where to: id, x and y, or dx and dy.") }
            p = Hands.inside(p); try glide(to: p); settle(); return text("The pointer is there now.")
        case "draw": return try draw(a)
        case "drag":
            func end(_ k: String) throws -> CGPoint {
                if a[k + "_id"] != nil { let e = try element(["id": a[k + "_id"]!]); guard let f = frame(e.el) else { throw Fail(m: "“\(e.label)” is not on screen.") }; return CGPoint(x: f.midX, y: f.midY) }
                guard let x = num(k + "_x"), let y = num(k + "_y") else { throw Fail(m: "Give \(k)_id or \(k)_x and \(k)_y.") }; return try spot(x, y)
            }
            let from = try end("from"), to = try end("to"), via = try (a["path"] as? [[NSNumber]] ?? []).filter { $0.count == 2 }.map { try spot($0[0].doubleValue, $0[1].doubleValue) }
            let start = under(from), stop = under(to)
            for (p, h) in [(from, start), (to, stop)] { if h.pid != 0, NSRunningApplication(processIdentifier: h.pid)?.bundleIdentifier == Hands.me { throw Fail(m: "Dora is in the way at \(Int(p.x)), \(Int(p.y)). Choose another point.") }; if Box.system(h.pid) { throw Fail(m: "That box is from macOS. Only the user may answer it.") } }
            // What was judged has to match where it really lands.
            if Policy.binned(stop.label), !Policy.binned(s("onto")) { throw Fail(m: "That would drop it on “\(stop.label)”. If the user wants that, call drag again with onto set to exactly that.") }
            if start.pid != 0, stop.pid != 0, start.pid != stop.pid, let there = NSRunningApplication(processIdentifier: stop.pid), there.bundleIdentifier != "com.apple.dock", s("into_app").caseInsensitiveCompare(there.localizedName ?? "") != .orderedSame { throw Fail(m: "That would land in another app, \(there.localizedName ?? "unknown"). If that is meant, call drag again with into_app set to that name; otherwise look again.") }
            let slider = start.el.flatMap { e in [e, get(e, kAXParentAttribute) as AXUIElement?].compactMap { $0 }.first { str($0, kAXRoleAttribute) == "AXSlider" } }
            try drag([from] + via + [to], hold: ["shift": .maskShift, "option": .maskAlternate, "cmd": .maskCommand][s("hold")] ?? [])
            var more = ""
            if let e = slider, let want = num("slider_value") { AXUIElementSetAttributeValue(e, kAXValueAttribute as CFString, want as CFNumber); Thread.sleep(forTimeInterval: 0.15) }
            if let e = slider, let v: NSNumber = get(e, kAXValueAttribute) { let lo = (get(e, kAXMinValueAttribute) as NSNumber?)?.doubleValue ?? 0, hi = (get(e, kAXMaxValueAttribute) as NSNumber?)?.doubleValue ?? 1; more = String(format: " The slider now stands at %.0f%% (value %g); tell the user this real number.", hi > lo ? (v.doubleValue - lo) / (hi - lo) * 100 : 0, v.doubleValue) }
            else if let f: AXUIElement = get(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute), str(f, kAXSubroleAttribute) != kAXSecureTextFieldSubrole as String { let t = str(f, kAXSelectedTextAttribute); if !t.isEmpty { more = " Selected text: “\(t.prefix(200))”." } }
            return text("Dragged." + more + same() + " Look to check where it ended up.")
        case "type_text":
            var target: AXUIElement?
            if a["id"] != nil { let e = try element(a).el; target = e; if AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue) != .success, let f = frame(e) { try mouse(CGPoint(x: f.midX, y: f.midY), 1) }; Thread.sleep(forTimeInterval: 0.15) }
            let focus: AXUIElement? = get(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute)
            for e in [target, focus].compactMap({ $0 }) where str(e, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String) { throw Fail(m: "That is a password field. Ask the user to fill it in.") }
            if IsSecureEventInputEnabled() { throw Fail(m: "A password field is active. Ask the user to handle it.") }
            if a["replace"] as? Bool == true { try key("cmd+a"); Thread.sleep(forTimeInterval: 0.05) }
            try type(s("text")); settle()
            // Say what is in the field now, so doubled or missing text is noticed.
            if let f: AXUIElement = get(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute), str(f, kAXSubroleAttribute) != kAXSecureTextFieldSubrole as String { let v = str(f, kAXValueAttribute); if !v.isEmpty { return text("Typed. The field now \(v.count > 300 ? "ends with" : "reads"): “\(v.suffix(300))”") } }
            return text("Typed." + same())
        case "press_key":
            if unpicked, Policy.chord(s("key")).contains("delete") || Policy.chord(s("key")).contains("backspace") { throw Fail(m: "Nothing was pressed: it is not certain that the right file is selected. Take a screenshot first.") }
            let was = state(); try key(s("key")); settle(); return text("Pressed \(s("key"))." + (state() == was ? same() : ""))
        case "scroll":
            // The Mac scrolls whatever lies under the pointer, so the pointer goes over the right window first.
            let app = target.flatMap { $0.isTerminated ? nil : $0 } ?? NSWorkspace.shared.frontmostApplication
            if a["id"] != nil { guard let f = frame(try element(a).el) else { throw Fail(m: "That is not on screen.") }; try glide(to: Hands.inside(CGPoint(x: f.midX, y: f.midY))) }
            else if let app, app.bundleIdentifier != Hands.me, let w = window(of: app), !(w.contains(pointer()) && under(pointer()).pid == app.processIdentifier) {
                // The middle first; other places if something else, such as Dora herself, covers it.
                guard let p = [(0.5, 0.5), (0.5, 0.75), (0.5, 0.3), (0.3, 0.5), (0.75, 0.5), (0.7, 0.8)].map({ Hands.inside(CGPoint(x: w.minX + w.width * $0.0, y: w.minY + w.height * $0.1)) }).first(where: { under($0).pid == app.processIdentifier }) else { throw Fail(m: "Nothing was scrolled: another window covers \(app.localizedName ?? "that window"). Use open_app on it, then scroll again.") }
                try glide(to: p)
            }
            let n = Int32(max(-600, min(600, (num("pages") ?? 1) * 12))), up = s("direction") == "up"
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: up ? n : -n, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap); settle(); return text("Scrolled\(app?.localizedName.map { " in \($0)" } ?? "").")
        default: throw Fail(m: "Unknown tool.")
        }
    }
    // MARK: opening things the way a person does
    private func launch(_ name: String) throws {
        guard !name.isEmpty, !name.hasPrefix("-"), !name.contains("/") else { throw Fail(m: "Give the app's name only.") }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-a", name]
        p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit(); if p.terminationStatus != 0 { throw Fail(m: "No app called \(name).") }
    }
    private func inFront(_ path: String, within s: Double) -> Bool {
        let end = Date().addingTimeInterval(s)
        repeat { RunLoop.current.run(until: Date().addingTimeInterval(0.1)); if NSWorkspace.shared.frontmostApplication?.bundleURL?.resolvingSymlinksInPath().path == path { return true } } while Date() < end
        return false
    }
    /// Clicks the app in the Dock; if it is not there, types its name in Spotlight. Only if neither brings it up is it started directly.
    private func show(_ name: String) throws -> String {
        guard !name.isEmpty, !name.hasPrefix("-"), !name.contains("/") else { throw Fail(m: "Give the app's name only.") }
        let bare = name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
        guard let found = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && $0.localizedName?.caseInsensitiveCompare(bare) == .orderedSame })?.bundleURL?.path ?? NSWorkspace.shared.fullPath(forApplication: bare) else { throw Fail(m: "No app called \(name).") }
        let path = URL(fileURLWithPath: found).resolvingSymlinksInPath().path, title = (FileManager.default.displayName(atPath: found) as NSString).replacingOccurrences(of: ".app", with: "")
        func windows() -> Int { NSWorkspace.shared.frontmostApplication.map { (get(AXUIElementCreateApplication($0.processIdentifier), kAXWindowsAttribute) as [AXUIElement]?)?.count ?? 0 } ?? 0 }
        if inFront(path, within: 0), windows() > 0 { return "; it was in front already" }
        if let spot = dock(path, title) {
            try mouse(spot, 1)
            if inFront(path, within: 10) { Thread.sleep(forTimeInterval: 0.5); return " from the Dock" }
        } else if spotlight() {
            try type(title); Thread.sleep(forTimeInterval: 0.9); try key("return")
            if inFront(path, within: 3) { Thread.sleep(forTimeInterval: 0.5); return " with Spotlight" }
            // Some apps start behind the other windows; now they are in the Dock.
            if !spotlightOpen, let spot = dock(path, title) { try mouse(spot, 1); if inFront(path, within: 7) { Thread.sleep(forTimeInterval: 0.5); return " with Spotlight and the Dock" } }
            if spotlightOpen { try key("escape"); Thread.sleep(forTimeInterval: 0.2); if spotlightOpen { try key("escape") } }
        }
        try launch(bare); _ = inFront(path, within: 5); Thread.sleep(forTimeInterval: 0.5); return ""
    }
    /// The middle of the app's picture in the Dock, if the Dock is on screen.
    private func dock(_ path: String, _ title: String) -> CGPoint? {
        guard let d = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let ax = AXUIElementCreateApplication(d.processIdentifier); AXUIElementSetMessagingTimeout(ax, 1)
        for list in get(ax, kAXChildrenAttribute) as [AXUIElement]? ?? [] {
            for e in get(list, kAXChildrenAttribute) as [AXUIElement]? ?? [] where str(e, kAXSubroleAttribute) == "AXApplicationDockItem" {
                let u: URL? = (get(e, kAXURLAttribute) as NSURL?).map { $0 as URL }
                guard u.map({ $0.resolvingSymlinksInPath().path == path }) ?? (str(e, kAXTitleAttribute).caseInsensitiveCompare(title) == .orderedSame), let f = frame(e) else { continue }
                let p = CGPoint(x: f.midX, y: f.midY); guard Hands.inside(p) == p else { return nil } // hidden
                // Right after a page or app has opened, the Dock can be slow to say that it is there.
                for _ in 0..<4 { if under(p).pid == d.processIdentifier { return p }; Thread.sleep(forTimeInterval: 0.25) }
                return nil // covered by something
            }
        }
        return nil
    }
    private var spotlightOpen: Bool { Windows.list(all: false).contains { ["Spotlight", "Siri"].contains($0.app) && $0.layer > 0 && $0.size.width > 300 && $0.size.height > 40 } } // from macOS 27 on it is Siri's panel
    private func spotlight() -> Bool {
        if spotlightOpen { return true }; try? key("cmd+space")
        for _ in 0..<12 { Thread.sleep(forTimeInterval: 0.1); if spotlightOpen { Thread.sleep(forTimeInterval: 0.25); return true } }
        return false
    }
    private static let browsers = ["safari": "Safari", "chrome": "Google Chrome", "google chrome": "Google Chrome", "firefox": "Firefox", "arc": "Arc", "brave": "Brave Browser", "brave browser": "Brave Browser", "edge": "Microsoft Edge", "microsoft edge": "Microsoft Edge"]
    private func focused() -> AXUIElement? { get(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute) }
    private func visit(_ address: String, in browser: String) throws -> String {
        let to = address.trimmingCharacters(in: .whitespacesAndNewlines); guard !to.isEmpty, !to.contains(where: \.isWhitespace) else { throw Fail(m: "Give one web address.") }
        guard let app = browser.isEmpty ? "Safari" : Hands.browsers[browser.lowercased()] else { throw Fail(m: "\(browser) is not a browser I know. Leave browser out for Safari.") }
        _ = try show(app); let began = Date()
        guard let run = NSWorkspace.shared.frontmostApplication, run.localizedName == app else { throw Fail(m: "\(app) did not come to the front. Look at the screen.") }
        let ax = AXUIElementCreateApplication(run.processIdentifier); AXUIElementSetMessagingTimeout(ax, 1)
        func title() -> String { (get(ax, kAXFocusedWindowAttribute) as AXUIElement?).map { str($0, kAXTitleAttribute) } ?? "" }
        try key((get(ax, kAXWindowsAttribute) as [AXUIElement]?)?.isEmpty == false ? "cmd+t" : "cmd+n"); Thread.sleep(forTimeInterval: 0.6); let was = title()
        // The cursor has to be in the address bar, not in a page.
        var ready = false
        for _ in 0..<8 { try key("cmd+l"); Thread.sleep(forTimeInterval: 0.25); if let f = focused(), ["AXTextField", "AXComboBox"].contains(str(f, kAXRoleAttribute)), str(f, kAXSubroleAttribute) != kAXSecureTextFieldSubrole as String { ready = true; break } }
        guard ready, NSWorkspace.shared.frontmostApplication?.processIdentifier == run.processIdentifier else { throw Fail(m: "Nothing was typed: the address bar of \(app) could not be reached. Look at the screen, then try again.") }
        if Human.shared.acted(since: began) { throw Fail(m: "Stopped, because the user started using the mouse or keyboard. Look again before going on.") }
        // Forward delete takes off what the browser added to the address by itself.
        try type(to); Thread.sleep(forTimeInterval: 0.15); try key("forwarddelete"); Thread.sleep(forTimeInterval: 0.1); try key("return")
        let end = Date().addingTimeInterval(8); while Date() < end, title() == was || title().isEmpty { Thread.sleep(forTimeInterval: 0.2) }
        Thread.sleep(forTimeInterval: 0.6); target = run; readAt = Date(); let now = title()
        return "Typed \(to) in a new \(app) tab and pressed Return. " + (now == was || now.isEmpty ? "The page has not shown its name yet: use wait_for or a screenshot." : "The window now says “\(clip(now))”.")
    }
    private func titles(_ app: NSRunningApplication) -> [String] { let ax = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(ax, 1); return (get(ax, kAXWindowsAttribute) as [AXUIElement]? ?? []).map { str($0, kAXTitleAttribute) } }
    /// A file should have been selected, but nobody has seen that it is: then nothing may be deleted by key.
    private var unpicked = false
    /// Shows one file selected in its folder, in the window that is already open if there is one.
    private func pick(_ given: String) throws -> String {
        unpicked = true; let path = Policy.expand(given), name = (path as NSString).lastPathComponent, shown = FileManager.default.displayName(atPath: path)
        guard FileManager.default.fileExists(atPath: path) else { throw Fail(m: "There is nothing at \(given).") }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]); let end = Date().addingTimeInterval(3); var got: [String] = []
        while Date() < end {
            Thread.sleep(forTimeInterval: 0.25)
            guard let f = NSWorkspace.shared.frontmostApplication, f.bundleIdentifier == "com.apple.finder" else { continue }
            got = picked(f); if got == [name] || got == [shown] { unpicked = false; target = nil; readAt = Date(); return "“\(name)” is selected in Finder, and nothing else is." }
        }
        target = nil; readAt = Date(); return "Finder was asked to select “\(name)”, but that could not be checked\(got.isEmpty ? "" : " (selected: \(got.prefix(5).joined(separator: ", ")))"). Take a screenshot before you press anything."
    }
    /// The names of what is selected in the front Finder window, whatever its view.
    private func picked(_ app: NSRunningApplication) -> [String] {
        let ax = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(ax, 0.5)
        guard let list: AXUIElement = get(ax, kAXFocusedUIElementAttribute) else { return [] }
        func name(_ e: AXUIElement, _ deep: Int = 0) -> String? {
            if ["AXTextField", "AXStaticText", "AXImage"].contains(str(e, kAXRoleAttribute)) { for k in [kAXFilenameAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] { let v = str(e, k); if !v.isEmpty { return v } } }
            guard deep < 4 else { return nil }; for k in get(e, kAXChildrenAttribute) as [AXUIElement]? ?? [] { if let n = name(k, deep + 1) { return n } }; return nil
        }
        let on: [AXUIElement] = get(list, kAXSelectedRowsAttribute) ?? get(list, kAXSelectedChildrenAttribute) ?? []; return on.map { name($0) ?? "?" }
    }
    private func openFile(_ given: String) throws -> String {
        let path = Policy.expand(given); var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &dir) else { throw Fail(m: "There is nothing at \(given).") }
        let old = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }.map { titles($0).count } ?? 0
        _ = try show("Finder"); guard let f = NSWorkspace.shared.frontmostApplication, f.bundleIdentifier == "com.apple.finder" else { throw Fail(m: "Finder did not come to the front. Look at the screen.") }
        let began = Date(), folder = dir.boolValue && !NSWorkspace.shared.isFilePackage(atPath: path)
        // Already open: macOS brings that very window to the front instead of making a second one.
        if folder, titles(f).contains(FileManager.default.displayName(atPath: path)) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path)); Thread.sleep(forTimeInterval: 0.5); target = nil; readAt = Date(); return "The folder was already open and is in front now."
        }
        // Without any window, coming to the front already makes one; a second would only be in the way.
        var made = false; if old == 0 { for _ in 0..<4 where !made { made = !titles(f).isEmpty; if !made { Thread.sleep(forTimeInterval: 0.15) } } }
        if !made { try key("cmd+n"); Thread.sleep(forTimeInterval: 0.6) }; try key("cmd+shift+g"); Thread.sleep(forTimeInterval: 0.7)
        guard let box = focused(), ["AXTextField", "AXComboBox"].contains(str(box, kAXRoleAttribute)), NSWorkspace.shared.frontmostApplication?.processIdentifier == f.processIdentifier else { throw Fail(m: "Finder's “Go to Folder” box did not open. Look at the screen.") }
        try key("cmd+a"); try type(path); Thread.sleep(forTimeInterval: 0.5); try key("return"); Thread.sleep(forTimeInterval: 0.9)
        if Human.shared.acted(since: began) { throw Fail(m: "Stopped, because the user started using the mouse or keyboard. Look again before going on.") }
        target = nil; readAt = Date(); if folder { return "The folder is shown in Finder." }
        // Only open it when Finder really went to the folder it is in.
        let ax = AXUIElementCreateApplication(f.processIdentifier), name = FileManager.default.displayName(atPath: path), home = FileManager.default.displayName(atPath: (path as NSString).deletingLastPathComponent)
        let at = (get(ax, kAXFocusedWindowAttribute) as AXUIElement?).map { str($0, kAXTitleAttribute) } ?? ""
        guard at == home, NSWorkspace.shared.frontmostApplication?.processIdentifier == f.processIdentifier else { throw Fail(m: "Finder shows “\(at)”, not “\(home)”, so nothing was opened. Look, find \(name) and open it with a double click.") }
        try key("cmd+o"); let end = Date().addingTimeInterval(6)
        while Date() < end, NSWorkspace.shared.frontmostApplication?.processIdentifier == f.processIdentifier { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        settle(); readAt = Date()
        return "Found \(name) in Finder and opened it. In front now: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")."
    }
    // MARK: noticing whether anything happened
    /// A small picture of the screen without Dora and the menu bar, from the last screenshot, to compare with.
    var seen: [UInt8] = []
    private static let grid = (w: 240, h: 150)
    func small(_ im: CGImage) -> [UInt8] {
        let (w, h) = Hands.grid; var px = [UInt8](repeating: 0, count: w * h)
        px.withUnsafeMutableBytes { b in guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }; c.interpolationQuality = .medium; c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h)) }
        for i in 0..<(w * 6) { px[i] = 0 }
        do { let on = area, scr = on.size
            for info in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] where NSRunningApplication(processIdentifier: info[kCGWindowOwnerPID as String] as? Int32 ?? 0)?.bundleIdentifier == Hands.me {
                guard let d = info[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d)?.offsetBy(dx: -on.minX, dy: -on.minY), r.intersects(CGRect(origin: .zero, size: scr)) else { continue }
                let x0 = max(0, Int(r.minX / scr.width * CGFloat(w)) - 1), x1 = min(w, Int(r.maxX / scr.width * CGFloat(w)) + 2), y0 = max(0, Int(r.minY / scr.height * CGFloat(h)) - 1), y1 = min(h, Int(r.maxY / scr.height * CGFloat(h)) + 2)
                if x0 < x1 && y0 < y1 { for y in y0..<y1 { for x in x0..<x1 { px[y * w + x] = 0 } } }
            }
        }
        return px
    }
    /// The last screenshot itself and where Dora's own windows were in it, to see whether a place still looks as it did.
    private var picture: CGImage?, minesThen: [CGRect] = [], moves = 0
    /// Dora's own windows, in the pixels of the screenshot.
    private func mines() -> [CGRect] {
        let on = area, k = shot.width / max(1, on.width)
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).filter { NSRunningApplication(processIdentifier: $0[kCGWindowOwnerPID as String] as? Int32 ?? 0)?.bundleIdentifier == Hands.me }
            .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
            .map { CGRect(x: ($0.minX - on.minX) * k, y: ($0.minY - on.minY) * k, width: $0.width * k, height: $0.height * k) }
    }
    /// Seconds pass between a screenshot and what is done with it. If that place has changed meanwhile, nothing is done and the new picture goes back at once.
    /// Something that never stands still, such as a video, is let through the third time.
    private func moved(_ x: Double, _ y: Double, _ tool: String) throws -> [[String: Any]]? {
        guard let old = picture, let now = try? capture(), now.width == old.width, now.height == old.height else { return nil }
        let r = CGRect(x: x - 80, y: y - 80, width: 160, height: 160).intersection(CGRect(x: 0, y: 0, width: old.width, height: old.height)), hide = minesThen + mines()
        guard r.width > 40, r.height > 40, Hands.alike(Hands.patch(old, r), Hands.patch(now, r), without: hide.map { $0.offsetBy(dx: -r.minX, dy: -r.minY) }.map { CGRect(x: $0.minX * 80 / r.width, y: $0.minY * 80 / r.height, width: $0.width * 80 / r.width, height: $0.height * 80 / r.height) }) < Hands.still else { moves = 0; return nil }
        guard moves < 2 else { moves = 0; return nil }; moves += 1
        return text("Not done: that place has changed since your screenshot. This is the screen now. Find the place again in this picture and call \(tool) again straight away.") + (try screenshot(Hands.displays.firstIndex(of: screen).map { $0 + 1 }))
    }
    static let still = 0.8
    /// A piece of a picture as 80 by 80 grey squares.
    static func patch(_ im: CGImage, _ r: CGRect) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: 6400); guard let c = im.cropping(to: r) else { return px }
        px.withUnsafeMutableBytes { b in guard let g = CGContext(data: b.baseAddress, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 80, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }; g.interpolationQuality = .medium; g.draw(c, in: CGRect(x: 0, y: 0, width: 80, height: 80)) }
        return px
    }
    /// How alike two such pieces are, 1 being the same (structural similarity over squares of 8). Squares under Dora's own windows do not count.
    static func alike(_ a: [UInt8], _ b: [UInt8], without: [CGRect] = []) -> Double {
        var sum = 0.0, n = 0.0
        for by in 0..<10 { for bx in 0..<10 where !without.contains(where: { $0.intersects(CGRect(x: bx * 8, y: by * 8, width: 8, height: 8)) }) {
            var sa = 0.0, sb = 0.0, aa = 0.0, bb = 0.0, ab = 0.0
            for y in by * 8..<by * 8 + 8 { for x in bx * 8..<bx * 8 + 8 { let p = Double(a[y * 80 + x]), q = Double(b[y * 80 + x]); sa += p; sb += q; aa += p * p; bb += q * q; ab += p * q } }
            let ma = sa / 64, mb = sb / 64, va = aa / 64 - ma * ma, vb = bb / 64 - mb * mb, c = ab / 64 - ma * mb
            sum += (2 * ma * mb + 6.5) * (2 * c + 58.5) / ((ma * ma + mb * mb + 6.5) * (va + vb + 58.5)); n += 1
        } }
        return n < 20 ? 1 : sum / n
    }
    /// Says when the page in front is a YouTube mix or playlist, so that one song does not turn into fifty.
    private func mix() -> String {
        guard let app = NSWorkspace.shared.frontmostApplication, Hands.browsers.values.contains(app.localizedName ?? "") else { return "" }
        let ax = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(ax, 0.4)
        guard let w: AXUIElement = get(ax, kAXFocusedWindowAttribute) else { return "" }
        var at = str(w, kAXDocumentAttribute), queue = [w], n = 0; let end = Date().addingTimeInterval(0.4)
        while at.isEmpty, n < queue.count, n < 200, Date() < end { let e = queue[n]; n += 1; if str(e, kAXRoleAttribute) == "AXWebArea" { at = (get(e, kAXURLAttribute) as NSURL?)?.absoluteString ?? ""; break }; queue += get(e, kAXChildrenAttribute) ?? [] }
        return Hands.mixed(at)
    }
    static func mixed(_ url: String) -> String {
        guard let c = URLComponents(string: url), c.host?.hasSuffix("youtube.com") == true, let q = c.queryItems, q.contains(where: { $0.name == "list" }), let v = q.first(where: { $0.name == "v" })?.value else { return "" }
        return "\n(This page is a YouTube mix or playlist: other videos will follow. If the user asked for one song or video only, open it alone with open_site: https://www.youtube.com/watch?v=\(v))"
    }
    /// How many of the small squares differ; a blinking cursor stays below five.
    static func differs(_ a: [UInt8], _ b: [UInt8]) -> Int { a.count == b.count ? zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 12 ? 1 : 0) } : Int.max }
    private func same() -> String {
        guard !seen.isEmpty else { return "" }
        for wait in [0, 0.7] {
            Thread.sleep(forTimeInterval: wait); guard let im = try? capture() else { return "" }
            let now = small(im); if Hands.differs(seen, now) >= 5 { seen = now; return "" }
        }
        return " But the screen looks exactly as before, so it probably did not work. Do not repeat the same step; look, then try another way."
    }
    /// The front window in a few words: enough to see that a click or key did something.
    private func state() -> String {
        guard let app = NSWorkspace.shared.frontmostApplication else { return "" }
        let ax = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(ax, 0.4)
        var t = "\(app.processIdentifier) \((get(ax, kAXWindowsAttribute) as [AXUIElement]?)?.count ?? 0)"
        for k in [kAXFocusedWindowAttribute, kAXFocusedUIElementAttribute] { if let e: AXUIElement = get(ax, k) { t += "|" + str(e, kAXTitleAttribute) + str(e, kAXRoleAttribute) + String(str(e, kAXValueAttribute).suffix(400)); if let f = frame(e) { t += "\(f)" }; if let v: AnyObject = get(e, kAXValueAttribute), !(v is String) { t += "\(v)" }; if let r: AnyObject = get(e, kAXSelectedTextRangeAttribute) { t += "\(r)" } } }
        return t
    }
    private func shows(_ want: String, _ name: String) -> Bool? {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier != Hands.me }
        guard let app = name.isEmpty ? NSWorkspace.shared.frontmostApplication : apps.first(where: { $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        let ax = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(ax, 1); AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var queue: [AXUIElement] = get(ax, kAXWindowsAttribute) ?? [], n = 0, words = 0; let end = Date().addingTimeInterval(3)
        while n < queue.count, n < 6000, Date() < end {
            let e = queue[n]; n += 1; if str(e, kAXSubroleAttribute) == kAXSecureTextFieldSubrole as String { continue }
            for k in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] { let v = str(e, k as String); if !v.isEmpty { words += 1; if v.localizedCaseInsensitiveContains(want) { return true } } }
            queue += get(e, kAXChildrenAttribute) ?? []
        }
        return words < 4 ? nil : false
    }
    /// The last wait ended because the screen never stood still.
    private var restless = false
    private func wait(_ want: String, gone: Bool, file: String, app: String, limit: Double) throws -> String {
        let t0 = Date(); func spent() -> String { String(format: "after %.0f seconds", Date().timeIntervalSince(t0)) }
        let box = Box.open(), path = Policy.expand(file); var size = -1, last: [UInt8] = [], moved = false, blind = false, calm = 0, since: Date?
        if want.isEmpty, file.isEmpty { last = try small(capture()) }
        while Date().timeIntervalSince(t0) < limit {
            if !file.isEmpty { // there, and no longer growing
                let now = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int ?? -1
                if now >= 0, now == size, !FileManager.default.fileExists(atPath: path + ".download"), !FileManager.default.fileExists(atPath: path + ".crdownload") { return "The file is there \(spent())." }; size = now
            } else if !want.isEmpty {
                if let b = box, b.text.localizedCaseInsensitiveContains(want) || want.localizedCaseInsensitiveContains(b.text.prefix(60)) { if Box.open()?.id != b.id { return "That box has been answered \(spent()). Check whether they allowed it." } }
                else if let there = shows(want, app) { if there != gone { return gone ? "It is gone \(spent())." : "It is there \(spent())." } } else { blind = true; break }
            } else {
                let now = try small(capture()), d = Hands.differs(last, now); last = now
                if d >= 5 { moved = true; calm = 0; since = since ?? Date() } else { calm += 1 }
                // A video or a working session never settles; waiting longer is only useful when it is asked for again.
                if let f = since, calm < 2, !restless, Date().timeIntervalSince(f) > 5 { restless = true; return "The screen keeps changing \(spent()), so it will not settle: a video, or something still at work. Take a screenshot. To wait for a result, use wait_for with text that will show when it is there, or call it again as it was to wait the whole time." }
                if moved, calm >= 2 { return "The screen changed and has settled \(spent()). Take a screenshot." }
            }
            if box == nil, let b = Box.open() { return "macOS is now showing a box only the user may answer: “\(b.text.prefix(200))”. The app has told them. Use wait_for with that text and gone true." }
            for _ in 0..<4 { if woken(since: t0) { return Hands.spoke }; Thread.sleep(forTimeInterval: 0.1) }
        }
        return blind ? "This window's text can't be read. Use wait_for without text, then a screenshot." : "Not yet, \(spent()). Look at the screen, then wait again if it is still moving, or tell the user what holds it up."
    }

    // MARK: giving way and pointing
    private var pointed: CGRect?, pointedAt = Date.distantPast
    /// When the screen was last read; what the owner did after that may have changed it.
    var readAt = Date()
    private func yield(since asked: Date) throws {
        let h = Human.shared; h.start()
        guard h.giveWay() else { throw Fail(m: "Nothing was done: the user has been using the mouse or keyboard for a minute. The app has told them you are waiting. Try the same step again; it waits for them.") }
        if h.acted(since: max(readAt, asked)) { throw Fail(m: "Nothing was done: the user just clicked or typed something themselves, so the screen may be different. Look again, keep what they did, and carry on from there. If they already did this step, skip it.") }
    }

    private func settle() { Thread.sleep(forTimeInterval: 0.35) }

    // MARK: reading
    func get<T>(_ e: AXUIElement, _ k: String) -> T? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v as? T : nil }
    /// Many details of one element in a single question; asking one by one is what makes big windows slow.
    private func many(_ e: AXUIElement, _ keys: [String]) -> [String: AnyObject] {
        var v: CFArray?; guard AXUIElementCopyMultipleAttributeValues(e, keys as CFArray, AXCopyMultipleAttributeOptions(), &v) == .success, let all = v as? [AnyObject], all.count == keys.count else { return [:] }
        var out: [String: AnyObject] = [:]
        for (k, x) in zip(keys, all) where !(x is NSNull) && !(CFGetTypeID(x) == AXValueGetTypeID() && AXValueGetType(x as! AXValue) == .axError) { out[k] = x }
        return out
    }
    private static let facts = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXValueAttribute, kAXHelpAttribute, kAXFocusedAttribute, kAXEnabledAttribute, "AXVisibleRows", kAXVisibleChildrenAttribute, kAXChildrenAttribute]
    func str(_ e: AXUIElement, _ k: String) -> String { (get(e, k) as String?)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    func frame(_ e: AXUIElement) -> CGRect? {
        guard let p: AXValue = get(e, kAXPositionAttribute), let z: AXValue = get(e, kAXSizeAttribute) else { return nil }
        var o = CGPoint.zero, s = CGSize.zero; AXValueGetValue(p, .cgPoint, &o); AXValueGetValue(z, .cgSize, &s); return s.width > 0 && s.height > 0 ? CGRect(origin: o, size: s) : nil
    }
    private func element(_ a: [String: Any]) throws -> (el: AXUIElement, label: String) {
        guard let i = (a["id"] as? NSNumber)?.intValue, let e = elements[i] else { throw Fail(m: "No such element. Look again.") }
        // Read the label fresh, in case the button changed after it was listed or approved.
        return (e.el, label(e.el))
    }
    private func label(_ e: AXUIElement) -> String { label(many(e, Hands.facts)) }
    private func label(_ d: [String: AnyObject]) -> String {
        func str(_ d: [String: AnyObject], _ k: String) -> String { (d[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let e = d
        if str(e, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String) { return "password field" }
        for k in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute] { let v = str(e, k as String); if !v.isEmpty { return clip(v) } }
        if ["AXStaticText", "AXLink"].contains(str(e, kAXRoleAttribute)) { let v = str(e, kAXValueAttribute); if !v.isEmpty { return clip(v) } }
        let kids = e[kAXChildrenAttribute] as? [AXUIElement] ?? []
        let inner = kids.prefix(6).compactMap { k -> String? in let x = many(k, [kAXValueAttribute, kAXTitleAttribute]), v = str(x, kAXValueAttribute), t = str(x, kAXTitleAttribute); return v.isEmpty ? (t.isEmpty ? nil : t) : v }.joined(separator: " ")
        if inner.isEmpty, ["AXTextArea", "AXTextField"].contains(str(e, kAXRoleAttribute)) { return "text box" }
        return inner.isEmpty ? clip(str(e, kAXHelpAttribute)) : clip(inner)
    }
    private func clip(_ s: String) -> String { String(s.replacingOccurrences(of: "\n", with: " ").prefix(120)) }

    /// The app she last looked at; nil after a screenshot or after opening an app, when the one in front is meant.
    private var target: NSRunningApplication?
    /// `focus: false` leaves out which item has the keyboard. Notes needs up to half a second per item for that while it has much drawn.
    func look(_ name: String, focus: Bool = true) throws -> String {
        let facts = focus ? Hands.facts : Hands.facts.filter { $0 != kAXFocusedAttribute }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier != Hands.me }
        guard let app = name.isEmpty ? NSWorkspace.shared.frontmostApplication : apps.first(where: { $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame }), app.bundleIdentifier != Hands.me
        else { throw Fail(m: "\(name.isEmpty ? "No app" : name) is not open.") }
        let ax = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(ax, 1.5)
        AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        guard let win: AXUIElement = get(ax, kAXFocusedWindowAttribute) ?? (get(ax, kAXWindowsAttribute) as [AXUIElement]?)?.first else { throw Fail(m: "\(app.localizedName ?? "The app") has no open window.") }
        elements = [:]; next = 1; target = app; readAt = Date()
        var lines = ["\(app.localizedName ?? "App") — \(str(win, kAXTitleAttribute))"], visited = 0
        let end = Date().addingTimeInterval(8)
        let act: Set<String> = ["AXButton", "AXLink", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXComboBox", "AXSlider", "AXRow", "AXCell", "AXTab", "AXDisclosureTriangle", "AXImage", "AXIncrementor", "AXSearchField", "AXSwitch"]
        func walk(_ e: AXUIElement, _ depth: Int) {
            if visited > 2500 || lines.count > 260 || depth > 45 || Date() > end { return }
            visited += 1; let d = many(e, facts), role = (d[kAXRoleAttribute] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if role == "AXMenuBar" { return }
            if act.contains(role) || role == "AXStaticText" || role == "AXHeading" {
                let l = label(d)
                if role == "AXStaticText" || role == "AXHeading" { let v = role == "AXStaticText" ? clip((d[kAXValueAttribute] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) : ""; let whole = v.isEmpty || v == l ? l : l.isEmpty ? v : "\(l): \(v)"; if !whole.isEmpty { lines.append("    \(whole)") } }
                else if !(l.isEmpty && ["AXImage", "AXCell", "AXRow"].contains(role)) {
                    var x = "[\(next)] \(role.dropFirst(2)) “\(l)”"
                    if l != "password field" { let v: Any? = d[kAXValueAttribute]; if let v, let t = (v as? String) ?? (v as? NSNumber)?.stringValue, !t.isEmpty, t != l { x += " = " + clip(t) } }
                    if (d[kAXFocusedAttribute] as? Bool) == true { x += " (focused)" }
                    if (d[kAXEnabledAttribute] as? Bool) == false { x += " (disabled)" }
                    elements[next] = (e, l); next += 1; lines.append(x)
                }
                if ["AXStaticText", "AXHeading", "AXButton", "AXLink", "AXCheckBox", "AXTextField", "AXTextArea"].contains(role) { return }
            }
            let kids = (d["AXVisibleRows"] ?? d[kAXVisibleChildrenAttribute] ?? d[kAXChildrenAttribute]) as? [AXUIElement] ?? []
            for k in kids { walk(k, depth + 1) }
        }
        walk(win, 0)
        if lines.count > 260 || visited > 2500 { lines.append("(more not shown; scroll or use screenshot)") }
        if app.processIdentifier != NSWorkspace.shared.frontmostApplication?.processIdentifier { lines.append("(This window is not in front. Use open_app on it and look again before typing, pressing keys or clicking.)") }
        if lines.count < 3 { lines.append("(This app shows little text. Try screenshot.)") }
        return lines.joined(separator: "\n")
    }

    // MARK: acting
    func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
    func spot(_ x: Double, _ y: Double) throws -> CGPoint {
        guard shot.width > 0 else { throw Fail(m: "Take a screenshot first.") }
        return Hands.inside(Hands.spot(x, y, shot, area))
    }
    // MARK: more than one screen
    /// The screen in the latest screenshot, and where it lies. All places count from the top left of the main screen; other screens can lie left of it or above.
    private var screen = CGMainDisplayID()
    var area: CGRect { CGDisplayBounds(screen) }
    static func spot(_ x: Double, _ y: Double, _ shot: CGSize, _ area: CGRect) -> CGPoint { CGPoint(x: area.minX + x * area.width / shot.width, y: area.minY + y * area.height / shot.height) }
    /// The main screen first.
    static var displays: [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0; CGGetActiveDisplayList(16, &ids, &n)
        let all = ids.prefix(Int(n)).filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }, main = CGMainDisplayID(); return [main] + all.filter { $0 != main }
    }
    /// Which of these screens holds most of a window.
    static func holding(_ w: CGRect, _ areas: [CGRect]) -> Int? {
        let part = areas.map { a -> CGFloat in let i = a.intersection(w); return i.isNull ? 0 : i.width * i.height }
        return part.max().flatMap { $0 > 0 ? part.firstIndex(of: $0) : nil }
    }
    func window(of app: NSRunningApplication?) -> CGRect? {
        guard let app else { return nil }; let ax = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(ax, 0.5)
        guard let w: AXUIElement = get(ax, kAXFocusedWindowAttribute) ?? (get(ax, kAXWindowsAttribute) as [AXUIElement]?)?.first else { return nil }; return frame(w)
    }
    /// A picture taken before a screen was unplugged or moved no longer fits.
    private var gone: Bool { !Hands.displays.contains(screen) || area != seenArea }
    var seenArea = CGRect.zero
    static func inside(_ p: CGPoint) -> CGPoint {
        let main = NSScreen.screens.first?.frame ?? .zero, all = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: main.height - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        if all.contains(where: { $0.contains(p) }) { return p }
        return CGPoint(x: min(max(p.x, 1), main.width - 2), y: min(max(p.y, 1), main.height - 2))
    }
    func under(_ p: CGPoint) -> (el: AXUIElement?, pid: pid_t, label: String) {
        var e: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e else { return (nil, 0, "") }
        AXUIElementGetPid(e, &pid); return (e, pid, label(e))
    }
    /// Points on the way, slow at both ends like a hand, about 120 a second.
    static func route(_ pts: [CGPoint], seconds: Double) -> [CGPoint] {
        guard let first = pts.first else { return [] }
        let legs = zip(pts, pts.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }, total = legs.reduce(0, +); guard total > 0 else { return [first] }
        let n = max(2, Int(seconds * 120))
        return (1...n).map { i in
            let t = Double(i) / Double(n); var d = (t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2) * total
            for (k, l) in legs.enumerated() { if d <= l || k == legs.count - 1 { let f = l > 0 ? min(1, d / l) : 1; return CGPoint(x: pts[k].x + (pts[k + 1].x - pts[k].x) * f, y: pts[k].y + (pts[k + 1].y - pts[k].y) * f) }; d -= l }
            return pts.last!
        }
    }
    func send(_ t: CGEventType, _ p: CGPoint, from: CGPoint, _ f: CGEventFlags = []) {
        let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left); e?.flags = f
        e?.setDoubleValueField(.mouseEventDeltaX, value: p.x - from.x); e?.setDoubleValueField(.mouseEventDeltaY, value: p.y - from.y)
        if t != .mouseMoved { e?.setIntegerValueField(.mouseEventClickState, value: 1) }; e?.post(tap: .cghidEventTap)
    }
    /// Moves so that the eye can follow; the owner's hand on the mouse stops it.
    private func glide(to p: CGPoint) throws {
        var at = pointer(); let far = hypot(p.x - at.x, p.y - at.y), began = Date(); guard far > 1 else { return }
        for q in Hands.route([at, p], seconds: min(0.6, max(0.12, far / 1800))) {
            if Human.shared.last > began { throw Fail(m: "Stopped, because the user took the mouse. Look again before going on.") }
            send(.mouseMoved, q, from: at); at = q; Thread.sleep(forTimeInterval: 1 / 120)
        }
    }
    private func drag(_ pts: [CGPoint], hold: CGEventFlags) throws {
        guard let a = pts.first, let z = pts.last else { return }
        try glide(to: a); Thread.sleep(forTimeInterval: 0.08); let began = Date(); var at = a
        Hands.pressed = a; defer { Hands.pressed = nil }; send(.leftMouseDown, a, from: a, hold); Thread.sleep(forTimeInterval: 0.18) // Finder only starts a drag after a short hold
        let far = zip(pts, pts.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        for q in Hands.route(pts, seconds: min(4, max(0.45, far / 700))) {
            if Human.shared.last > began { // let go without dropping it somewhere: Escape cancels, then release where it began
                try? key("escape"); send(.leftMouseDragged, a, from: at, hold); send(.leftMouseUp, a, from: at, hold)
                throw Fail(m: "The user took the mouse, so the drag was cancelled and let go where it began. Look again to see how things stand.")
            }
            send(.leftMouseDragged, q, from: at, hold); at = q; Thread.sleep(forTimeInterval: 1 / 120)
        }
        // A short rest over the target, so it notices what is about to land.
        for _ in 0..<4 { send(.leftMouseDragged, z, from: z, hold); Thread.sleep(forTimeInterval: 0.08) }
        send(.leftMouseUp, z, from: z, hold); settle()
    }
    func mouse(_ p: CGPoint, _ count: Int) throws {
        // Dora must never press its own Yes button.
        var hit: AXUIElement?, pid: pid_t = 0
        if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit) == .success, let hit { AXUIElementGetPid(hit, &pid) }
        if pid != 0, NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == Hands.me { throw Fail(m: "Dora is in the way there. Use look and click instead.") }
        if Box.system(pid) { throw Fail(m: "That box is from macOS. Only the user may answer it.") }
        try glide(to: p)
        for n in 1...count { for t in [CGEventType.leftMouseDown, .leftMouseUp] { let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left); e?.setIntegerValueField(.mouseEventClickState, value: Int64(n)); e?.post(tap: .cghidEventTap); Thread.sleep(forTimeInterval: 0.03) } }
        settle()
    }
    private func type(_ s: String) throws {
        let began = Date(), app = NSWorkspace.shared.frontmostApplication?.processIdentifier, all = Array(s); var done = 0, pieces = all.count > 30, checked = false
        while done < all.count {
            let ch = all[done]
            // They clicked or typed in the middle: stop, so the rest doesn't land in the wrong place.
            if Human.shared.acted(since: began) { throw Fail(m: "Stopped after typing \(done) of \(s.count) characters, because the user started using the mouse or keyboard\(NSWorkspace.shared.frontmostApplication?.processIdentifier != app ? " and another app is in front now" : ""). Typed so far ends with “\(s.prefix(done).suffix(30))”. Look again before typing the rest.") }
            if pieces || done % 10 == 0, Mac.locked || IsSecureEventInputEnabled() { throw Fail(m: "Stopped after typing \(done) of \(s.count) characters: the Mac was locked, or a password field became active.") }
            if ch.isNewline { done += 1; try? key("return"); if pieces { Thread.sleep(forTimeInterval: 0.02) }; continue }
            // Long text goes in small pieces, but only where the text can be read back to see that the pieces really arrive.
            var part = String(ch); if pieces { for c in all[(done + 1)...].prefix(17) { if c.isNewline || part.utf16.count + c.utf16.count > 18 { break }; part.append(c) } }
            let was = pieces && !checked ? field() : nil; if pieces, !checked, was == nil { pieces = false; part = String(ch) }
            done += part.count; let u = Array(part.utf16)
            for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down); e?.flags = []; e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); e?.post(tap: .cghidEventTap) }
            Thread.sleep(forTimeInterval: pieces ? 0.012 : 0.006)
            if pieces, !checked, let was {
                checked = true; var more = 0
                for _ in 0..<20 { more = (field() ?? was) - was; if more >= u.count { break }; Thread.sleep(forTimeInterval: 0.03) }
                if more < u.count { pieces = false; if more > 0, more < part.count { done -= part.count - more } } // this app takes one letter at a time
            }
        }
    }
    /// How much text the field with the cursor holds; nil when it cannot be read.
    private func field() -> Int? {
        guard let f: AXUIElement = get(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute) else { return nil }
        let d = many(f, [kAXRoleAttribute, kAXSubroleAttribute, kAXValueAttribute, kAXNumberOfCharactersAttribute])
        guard ["AXTextArea", "AXTextField", "AXComboBox"].contains(d[kAXRoleAttribute] as? String ?? ""), d[kAXSubroleAttribute] as? String != kAXSecureTextFieldSubrole as String else { return nil }
        // An empty web field may show its hint as its value, so only a real count or a value is trusted.
        return (d[kAXNumberOfCharactersAttribute] as? NSNumber)?.intValue ?? (d[kAXValueAttribute] as? String)?.utf16.count
    }
    static let codes: [String: Int] = ["return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44,
        "[": 33, "]": 30, "=": 24, "plus": 24, "-": 27, "minus": 27, ";": 41, "'": 39, "\\": 42, "`": 50, "forwarddelete": 117,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111]
    func key(_ s: String) throws {
        var parts = s.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init), f: CGEventFlags = []
        guard let k = parts.popLast(), let code = Hands.codes[k] else { throw Fail(m: "Unknown key \(s).") }
        for m in parts { switch m { case "cmd", "command": f.insert(.maskCommand); case "shift": f.insert(.maskShift); case "option", "alt", "opt": f.insert(.maskAlternate); case "ctrl", "control": f.insert(.maskControl); case "fn", "globe": f.insert(.maskSecondaryFn); default: throw Fail(m: "Unknown key \(s).") } }
        for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: d); e?.flags = f; e?.post(tap: .cghidEventTap) }
    }
    private func screenshot(_ which: Int?) throws -> [[String: Any]] {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw Fail(m: "Dora does not have Screen Recording permission yet. Tell the user to turn on Dora in System Settings, Privacy & Security, Screen & System Audio Recording, then reopen Dora. Do not try another way.")
        }
        let all = Hands.displays
        if let which { guard which >= 1, which <= all.count else { throw Fail(m: "There \(all.count == 1 ? "is only one screen" : "are only \(all.count) screens").") }; screen = all[which - 1] }
        else { screen = all.count > 1 ? window(of: NSWorkspace.shared.frontmostApplication).flatMap { Hands.holding($0, all.map(CGDisplayBounds)) }.map { all[$0] } ?? all[0] : all[0] }
        readAt = Date(); let im = try capture(); seen = small(im); seenArea = area; target = nil
        guard let jpg = NSBitmapImageRep(cgImage: im).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { throw Fail(m: "Could not take a screenshot.") }
        shot = CGSize(width: im.width, height: im.height); picture = im; minesThen = mines()
        return [["type": "image", "data": jpg.base64EncodedString(), "mimeType": "image/jpeg"], ["type": "text", "text": "Screenshot\(all.count > 1 ? " of screen \((all.firstIndex(of: screen) ?? 0) + 1) of \(all.count)" : ""), \(im.width) by \(im.height) pixels." + (Box.open().map { " macOS is showing a box only the user may answer: “\($0.text.prefix(200))”." } ?? "") + mix()]]
    }
    /// The chosen screen, at most 1440 pixels wide, straight from macOS; the separate program is only the second choice.
    func capture() throws -> CGImage {
        let done = DispatchSemaphore(value: 0), id = screen; var got: CGImage?
        Task.detached {
            if let all = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), let d = all.displays.first(where: { $0.displayID == id }) {
                let f = SCContentFilter(display: d, excludingWindows: []), c = SCStreamConfiguration(), px = Double(max(d.width, d.height)) * Double(f.pointPixelScale), k = min(1, 1440 / px) * Double(f.pointPixelScale)
                c.width = Int((Double(d.width) * k).rounded()); c.height = Int((Double(d.height) * k).rounded()); c.showsCursor = false; c.capturesAudio = false
                got = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)
            }
            done.signal()
        }
        if done.wait(timeout: .now() + 2) == .success, let got { return got }
        return try captureSlowly()
    }
    func captureSlowly() throws -> CGImage {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("edith-\(UUID().uuidString).png"); defer { try? FileManager.default.removeItem(at: u) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-D", "\((Hands.displays.firstIndex(of: screen) ?? 0) + 1)", u.path]; try p.run(); p.waitUntilExit()
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil), let im = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1440] as CFDictionary) else { throw Fail(m: "Could not take a screenshot.") }
        return im
    }
}
