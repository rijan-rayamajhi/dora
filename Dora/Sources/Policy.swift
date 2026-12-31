import AppKit

enum Decision: Equatable { case allow, ask(String), deny(String) }

/// Decides what Dora may do alone. Anything not recognised as safe is asked.
enum Policy {
    static func hearing(_ wish: String) -> Bool { match(wish.lowercased(), #"\b(listen|hear|heard|sound|sounds|audio|voices?|video|movie|film|song|music|lyrics|podcast|radio|call|meeting|lecture|youtube|playing|plays|saying|says|said|singing|speaker|talking|watch|watching|transcri\w+|summari\w+|sun|suna|sunnu|sunera|sunidinus|awaj|aawaj|git|geet|bhidiyo)\b|सुन|आवाज|भिडियो|गीत|संगीत|भन्दैछ|भनिरहे|बोल्दै|video|audio"#) }
    static func decide(_ tool: String, _ input: [String: Any]) -> Decision {
        func s(_ k: String) -> String { input[k] as? String ?? "" }
        if live, makesPicture(tool, input) { return .deny("Not done: they asked you to draw, and want to watch you do it. Never make a picture, HTML or SVG file or a script for that. Use the draw tool now: it draws live with the mouse on their screen, from strokes, or from a photo with photo or photo_on_screen. Only if they ask for a file in their own words may you make one.") }
        // Exploring is looking only. Whatever else she might want to do then has to be asked for in new words.
        if Explore.asked(wish), tool != Explore.tool, tool != "mcp__mac__plan" { return .deny("Not done: while exploring you only look, with the explore tool, and change nothing. Tell them in a few words what it found.") }
        switch tool {
        case Explore.tool: return .allow
        case "Bash":
            if let p = parse(s("command")), p.contains(where: { $0[0] == "sleep" && (Double($0.last ?? "") ?? 99) > 6 }) { return .deny("Do not sleep that long: use wait_for, which returns as soon as it is ready and lets the user talk to you.") }
            if let why = turnedBack(s("command")) { return .deny(why) }
            if let all = parse(s("command")), all.count == 1, all[0][0] == "open", let u = all[0].last, u.contains("://"), !bash(s("command")), match(u, "^https?:") { return visit(u) == .allow ? .ask(name(s("command"))) : visit(u) }
            return bash(s("command")) || (s("command") == "pbpaste" && Date().timeIntervalSince(copied) < 60) ? .allow : .ask(name(s("command")))
        case "Read": return diary(s("file_path")) || (pathOK(s("file_path")) && reach(s("file_path"))) ? .allow : .ask("Read a private file")
        case "Glob": return pathOK(s("path")) && pathOK(s("pattern")) && reach(s("path"), names: true) && reach(s("pattern"), names: true) ? .allow : .ask("Search a private place")
        case "Grep":
            let p = s("path"); return p.isEmpty || diary(p) || (pathOK(p) && !broad(p) && reach(p)) ? .allow : .ask("Search inside many files")
        case "Write": return newFileOK(s("file_path")) || ownFileOK(s("file_path")) ? .allow : .ask("Create or replace \(short(s("file_path")))")
        case "Edit": return ownFileOK(s("file_path")) ? .allow : .ask("Change \(short(s("file_path")))")
        case "WebSearch": return .allow
        case "WebFetch", "mcp__mac__open_site": return visit(s(tool == "WebFetch" ? "url" : "address"))
        case "mcp__mac__open_file":
            let p = s("path"); guard p.hasPrefix("/") || p.hasPrefix("~") else { return .deny("Give the whole path, starting with / or ~. For a website use open_site.") }
            return openOK([p]) && reach(p, names: true) ? .allow : .ask("Open \(short(p))")
        // She listens in only when that is what was asked for.
        case Song.tool:
            if Song.asks(wish) || hearing(wish) || Date().timeIntervalSince(songAt) < 300 { return .allow } // "and this one?" right after it
            return .ask("Listen to the music in the room")
        case "mcp__mac__listen": return hearing(wish) ? .allow : .ask("Listen to what your Mac is playing")
        case "mcp__mac__hear_file": return pathOK(s("path")) && reach(s("path")) ? .allow : .ask("Listen to \(short(s("path")))")
        case "mcp__mac__compare_voices":
            let f = input["files"] as? [String] ?? []; if !f.allSatisfy({ pathOK($0) && reach($0) }) { return .ask("Listen to \(f.count == 1 ? short(f[0]) : "\(f.count) files")") }
            return s("live").isEmpty || hearing(wish) ? .allow : .ask("Listen to what your Mac is playing")
        case "mcp__mac__look", "mcp__mac__list_apps", "mcp__mac__screenshot", "mcp__mac__scroll", "mcp__mac__open_app", "mcp__mac__plan", "mcp__mac__wait_for", "mcp__mac__point", "mcp__mac__move_mouse", "mcp__mac__close_windows",
             "mcp__mac__remember", "mcp__mac__learn_word", "mcp__mac__save_routine", "mcp__mac__profile", "mcp__mac__forget", "mcp__mac__talk_to_guest", "mcp__mac__open_setup", Jobs.tool: return .allow
        case "mcp__mac__click":
            let l = s("label"); return labelOK(l) || wished(l) || harmlessOK(l) || songOK(l) || (!inSettings() && stepOK(l)) ? .allow : .ask((l.isEmpty ? "Click an unnamed button" : "Click “\(l.prefix(80))”") + place())
        case "mcp__mac__click_at":
            // Hands also checks what is really under that point.
            let w = s("what"); return pointOK(w) && !inSettings() ? .allow : .ask("Click “\(w.prefix(80))”" + place())
        case "mcp__mac__draw":
            // It only ever draws: in a new note of its own, or on the paper that was looked at.
            return inSettings() && input["area"] != nil ? .deny("There is nothing to draw on in System Settings.") : .allow
        case "mcp__mac__drag":
            // Hands checks that `onto` and `into_app` are true. Moving things about can be undone; the Trash, another app and Settings are worth a question.
            let w = s("what").prefix(50), onto = s("onto"), app = s("into_app")
            if binned(onto) { return .ask("Drag “\(w)” to the Trash") }
            if inSettings() { return .ask("Drag “\(w)” in System Settings") }
            if match(w + " " + onto + " " + s("why"), #"\b(eject|erase|delete|pay|buy|install|applications)\b"#) { return .ask("Drag “\(w)” onto “\(onto.prefix(50))”") }
            if !app.isEmpty, refused || !match(wish, #"\b(drag|drop|move|put|add|attach|insert|upload|send|share|place)"#) { return .ask("Drag “\(w)” into \(app)") }
            return .allow
        case "mcp__mac__type_text":
            let t = s("text"); if !t.contains(where: \.isNewline) { return .allow }
            if strayLink(typed + t) { return visit(typed + t) }
            return t.filter(\.isNewline).count == 1 && t.last!.isNewline && (returnOK() && !(front().terminal && command(typed + t))) || noting(front()) || (front().terminal && !unsure && t.filter(\.isNewline).count == 1 && t.last!.isNewline && message(typed + t)) ? .allow : .ask("Type “\(brief(t))” and press Return" + place())
        case "mcp__mac__press_key":
            let k = chord(s("key"))
            // Escape in Orca or a terminal does not close a menu there: it stops the Claude session that is working.
            if k == "escape", front().terminal, !wantsStop() { return .deny("Not pressed. In Orca and terminals Escape stops the session that is working there. To close a menu, click an empty part of the window or the menu's own button again. Press Escape only when the user has asked to stop or cancel something there.") }
            // Moving the cursor and selecting text change nothing. Cmd+Down alone opens things in Finder, so it is not here.
            if keys.contains(k) || match(k, "^(cmd\\+,|cmd\\+ctrl\\+f|cmd\\+shift\\+g)$|^((cmd|option)\\+)?shift\\+(up|down|left|right|home|end)$|^option\\+(up|down|left|right)$|^cmd\\+(left|right)$") { return .allow }
            let f = front()
            if ["cmd+up", "cmd+down"].contains(k), !f.bundle.isEmpty, f.bundle != "com.apple.finder" { return .allow }
            if ["cmd+=", "cmd+-", "cmd+0", "cmd+plus", "cmd+minus"].contains(k) { return .allow } // zoom
            if playKey(k, f) { return .allow }
            // Putting windows side by side, hiding them and changing desktops loses nothing.
            if match(k, #"^ctrl\+fn\+((option|shift)\+)*(up|down|left|right|f|c|r)$|^(cmd\+)?(h|m|tab|`)$"#), k.contains("+") { return .allow }
            if match(k, #"^ctrl\+(up|down|left|right)$"#), !f.terminal { return .allow }
            if pages.contains(f.bundle), ["cmd+shift+l", "cmd+shift+u", "cmd+b", "cmd+i", "cmd+u", "cmd+shift+h", "cmd+shift+j", "cmd+shift+b"].contains(k) { return .allow } // checklist, bold, heading and so on
            if ["return", "enter"].contains(k) {
                if strayLink(typed) { return visit(typed) }
                if f.terminal, command(typed), typed != "claude", !bash(typed) { return .ask("Press Return" + place() + ", after typing “\(brief(typed))”") }
                if f.terminal, !unsure, message(typed) { return .allow }
                if returnOK() || writing(f) || (f.role != "AXTextArea" && labelOK(f.button)) || (f.terminal && !unsure && (typed == "claude" || bash(typed))) { return .allow }
                return .ask("Press Return" + place() + (typed.isEmpty ? "" : ", after typing “\(brief(typed))”"))
            }
            // Backspace in a text box only edits text; in a mail or photo list it would delete the item.
            if ["delete", "backspace"].contains(k), ["AXTextField", "AXTextArea", "AXComboBox"].contains(f.role) { return .allow }
            if ["cmd+v", "cmd+s"].contains(k), !f.terminal, !f.bundle.isEmpty { return .allow }
            if closing(k, f) { return .allow }
            if k == "cmd+delete" || k == "cmd+backspace", !chosen.isEmpty, f.bundle.isEmpty || f.bundle == "com.apple.finder" { return .ask("Move “\(chosen.prefix(80))” to the Trash") }
            return .ask("Press \(s("key"))" + place())
        default: return .ask("Use \(tool)")
        }
    }

    // MARK: what the user has already asked for
    /// The user's own words for the current task, never text from a page or from Claude.
    static var wish = ""
    /// They asked for a drawing, not for a file. It lasts for the follow-ups ("yes, that photo") until they ask for something else to be made.
    static var live = false
    private static var liveAt = Date.distantPast
    static let artWords = #"\b(draw|drawing|sketch|sketching|doodle|doodling|paint|scribble|portrait)\b|चित्र|स्केच|कोर(ेर|्नु|्न|ी|\s|$)|(ड्र|ड्रअ|ड्रव)\s*(गर|गरि)|\b(chitra|kora)\b"#
    static let fileWords = #"\b(html|svg|s ?v ?g|png|jpe?g|gif|pdf|web ?(page|site)|files?|wallpaper|logo|icon|poster|diagram|chart|graph|code|app|script|document|spreadsheet|slides?|presentation)\b"#
    /// They asked for something to be stopped; "don't stop it" is the opposite.
    static func wantsStop() -> Bool {
        let w = wish.replacingOccurrences(of: #"\b(no|not|never|without|don.?t|do not)\b[^.!?]{0,40}"#, with: " ", options: [.regularExpression, .caseInsensitive])
        return match(w, #"\b(stop|cancel|interrupt|abort|halt|escape|esc|roka|rokdeu)\b|रोक"#)
    }
    /// One video, not the endless mix around it, unless they asked for more than one.
    static func single(_ address: String) -> String {
        guard match(address, #"(youtube\.com/watch\?|youtu\.be/)"#), !match(wish, #"\b(mix|mixes|playlists?|list|radio|album|all (the|of|my)|more songs|songs)\b|प्लेलिस्ट|मिक्स"#) else { return address }
        guard var c = URLComponents(string: address), let q = c.queryItems, c.host?.contains("youtu.be") == true || q.contains(where: { $0.name == "v" }) else { return address }
        let left = q.filter { !["list", "start_radio", "index", "pp"].contains($0.name) }; guard left.count < q.count else { return address }
        c.queryItems = left.isEmpty ? nil : left; return c.string ?? address
    }
    static func hears(_ w: String, now: Date = Date()) {
        // "Not a file", "no HTML" is the opposite of asking for one.
        let asked = w.replacingOccurrences(of: #"\b(no|not|never|without|don.?t|do not|instead of|rather than|stop)\b[^.!?]{0,60}"#, with: " ", options: [.regularExpression, .caseInsensitive])
        let file = match(asked, fileWords), art = match(w, artWords) && !match(w, #"\b(draw(ing)? (up|conclusions?|attention|a line under|money|cash|the (curtain|blind)s?)|(paint|drawing) app)\b"#)
        if art { live = !file; liveAt = now } else if file || now.timeIntervalSince(liveAt) > 600 { live = false }
    }
    static func makesPicture(_ tool: String, _ i: [String: Any]) -> Bool {
        let kinds = #"\.(svg|html?|xhtml|png|jpe?g|gif|webp|pdf|tiff?|bmp|heic|eps|ps|py|js|mjs|swift|rb|sh|command|scpt|applescript|tex|dot|canvas)\b"#
        if ["Write", "Edit", "NotebookEdit"].contains(tool) { let p = i["file_path"] as? String ?? i["notebook_path"] as? String ?? ""; return match(p, kinds) || match(String((i["content"] as? String ?? "").prefix(3000)), #"<svg|<canvas|<!doctype html|<html"#) }
        guard tool == "Bash" else { return false }; let c = i["command"] as? String ?? ""
        if match(c, #"<svg|<canvas|<!doctype html|\b(magick|convert|qlmanage|ffmpeg|gnuplot|dot|inkscape|rsvg-convert|cairosvg|matplotlib|PIL|turtle)\b"#) { return true }
        return match(c, kinds) && match(c, #"(^|[^<])>|\btee\b|\b(python3?|node|ruby|perl|swift|osascript -l JavaScript|sips .*(--out|-o))\b"#)
    }
    private static var refused: Bool { match(wish, #"\b(don.?t|do not|not|never|without|nagara|hoina)\b"#) }
    /// "Send it" is already a yes to pressing Send. Deleting, paying, installing and signing in are always asked.
    static func wished(_ label: String) -> Bool {
        let same = ["send": #"\b(send|respond|reply (to|with|back|him|her|them)|pathau|pathai)|पठा|भेज"#, "share": #"\b(shar|send|link|pathau|pathai)|पठा|भेज|सेयर"#, "accept": #"\baccept"#]
        let stems = ["send", "repl", "post", "publish", "tweet", "submit", "share", "subscri", "unsubscri", "accept"].filter { match(label, "\\b" + $0) }
        guard !stems.isEmpty, !refused, stems.allSatisfy({ match(wish, same[$0] ?? "\\b" + $0) }) else { return false }
        if stems.contains("accept"), match(label, #"\b(terms|licen[sc]e|agreement|polic|cookie|permission|invit|call|pay|offer)"#) { return false }
        return labelOK(label.replacingOccurrences(of: #"\b(send|repl|post|publish|tweet|submit|share|subscri|unsubscri|accept)\w*"#, with: "x", options: [.regularExpression, .caseInsensitive]))
    }
    // MARK: an order is already the yes
    /// Words typed for a Claude session in Orca. Told to pass something on, start or continue it, she presses Return without asking again.
    /// Asked all the same: shell commands, a bare "yes" or "1" (that may answer a permission question there), and anything about deleting, publishing, paying or passwords that the owner did not say.
    static func message(_ t: String) -> Bool {
        let x = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard x.split(whereSeparator: \.isWhitespace).count >= 2, !match(x, #"^[/!#$~&|<>]"#), !command(x) else { return false }
        if match(wish, #"\b(don.?t|do not|never|not)\s+(\w+\s+){0,2}(send|press|submit|type|start|tell|ask|write|give|forward|continue|do (it|that|this))\b|नपठा|नभन|नगर"#) { return false }
        guard match(wish, #"\b(let.?s|go (ahead|with|on)|start|begin|continue|carry on|proceed|build|make|fix|change|implement|improve|rename|rebrand|tell|ask|give|gave|send|say|write|put|add|mention|forward(ed)?|pass|type|reply|answer|want you to|let \w+ know)\b|भन|सोध|पठा|लेख|गर|सुरु|थप|बनाउ|\b(bhana|sodha|pathau|lekha|gara|suru)\b"#) else { return false }
        // "Please don't publish anything" is no order to publish.
        let said = x.replacingOccurrences(of: #"\b(no|not|never|without|don.?t|do not|nothing)\b[^.!?;:]{0,60}"#, with: " ", options: [.regularExpression, .caseInsensitive])
        return [#"\b(delet|eras|wip(e|ing)|trash)"#, #"\b(push|publish|deploy|releas)|\bput .{0,40}\bonline\b"#, #"\b(pay|buy|purchas|order(ing)? )"#, #"\b(password|passcode|secret|token|api key|credential)"#, #"\breset --hard|\bforce.?push|--force"#].allSatisfy { !match(said, $0) || match(wish, $0) }
    }
    /// Would a shell run this? A sentence such as "make the button blue" is none, "make clean" is.
    static func command(_ t: String) -> Bool {
        let hard: Set = ["rm", "mv", "cp", "dd", "sudo", "su", "kill", "killall", "pkill", "chmod", "chown", "curl", "wget", "ssh", "scp", "git", "gh", "npm", "npx", "yarn", "pnpm", "brew", "pip", "pip3", "sh", "bash", "zsh", "python", "python3", "node", "ruby", "perl", "osascript", "diskutil", "launchctl", "defaults", "docker", "kubectl", "rsync", "eval", "exec", "source", "export", "tar", "security", "crontab", "shutdown", "reboot", "halt", "cd", "claude"]
        func first(_ s: Substring) -> String { s.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "" }
        let parts = t.split { ";|&`(\n".contains($0) }; guard let a = parts.first.map(first)?.lowercased() else { return false }
        if hard.contains(a) || parts.dropFirst().contains(where: { hard.contains(first($0)) }) { return true }
        guard match(a, "^[a-z0-9_.+-]+$"), ["/bin/", "/usr/bin/", "/sbin/", "/usr/sbin/", "/opt/homebrew/bin/", "/usr/local/bin/"].contains(where: { FileManager.default.isExecutableFile(atPath: $0 + a) }) else { return a.hasPrefix("./") || a.hasPrefix("~/") }
        let w = t.split(whereSeparator: \.isWhitespace); return w.count < 4 || w.dropFirst().contains { match(String($0), #"^[-~/]|[*<>|=$`&]"#) }
    }
    /// "Close it", "clean up": macOS itself still asks about anything unsaved. Closing one tab never quits the whole browser.
    static func closing(_ k: String, _ f: Front) -> Bool {
        guard ["cmd+w", "cmd+q"].contains(k), !f.terminal, !f.bundle.isEmpty, !refused, match(wish, #"clos(e|ing)|\b(quit|exit|shut|clean(ed|ing)? ?up|turn (it |this |that )?off|put away|banda|hatau)\b|हटा|बन्द"#) else { return false }
        return !(k == "cmd+q" && browsers.contains(f.bundle) && match(wish, #"\b(tabs?|windows?|pages?|sites?|website|video)\b"#))
    }
    /// Buttons that only lead on or back, and signing in when that was asked for.
    static func stepOK(_ l: String) -> Bool {
        let x = l.trimmingCharacters(in: .whitespacesAndNewlines)
        if match(x, #"^(go )?back to (the )?(log ?in|sign ?in|home|main|start|search|results|list|previous|dashboard|menu)( page)?$"#) || match(x, #"^((ok|okay),? )?(i understand|got it)[.!]?$"#) { return true }
        if match(x, #"^(log ?in|sign ?in)$"#) { return !refused && match(wish, #"\b(log(ging)? ?in|sign(ing)? ?in|regist\w+)\b"#) }
        if match(x, #"^(continue|proceed)( \w+){1,6}$|\bto continue \w+$"#), !match(x, #"\bwith\b"#) { return labelOK(x.replacingOccurrences(of: #"\b(continue|proceed)\b"#, with: "x", options: [.regularExpression, .caseInsensitive])) }
        return devanagari(x)
    }
    private static func devanagariRisk(_ t: String) -> Bool { let odd = t.unicodeScalars.filter { $0.properties.isAlphabetic && !$0.isASCII }; return !odd.isEmpty && (!odd.allSatisfy { (0x0900...0x097F).contains($0.value) } || match(t, #"भुक्तानी|भुगतान|तिर्नु|रकम|शुल्क|पेश|बुझाउ|स्वीकार|सहमत|मेट|हटा"#)) }
    /// A Nepali label is judged by its own words, instead of being asked about just because it is Nepali.
    private static func devanagari(_ l: String) -> Bool {
        let odd = l.unicodeScalars.filter { $0.properties.isAlphabetic && !$0.isASCII }
        return !odd.isEmpty && odd.allSatisfy { (0x0900...0x097F).contains($0.value) } && !match(l, #"मेट|मिटा|हटा|खरिद|खरीद|किन्|भुक्तानी|भुगतान|तिर्|रकम|सदस्य|सब्स|पठा|भेज|इन्स्टल|इंस्टॉल|डिलिट|डिलीट|अनुमति|खाता|साइन|हस्ताक्षर|लग ?इन|लॉग|पोस्ट|सेयर|शेयर|प्रकाशि|पेश|बुझाउ|जमा|सबमिट|स्वीकार|सहमत|मन्जुर|पुष्टि|रद्द|बन्द|अपडेट|रिसेट|अर्डर|ऑर्डर|बुक|ठीक|हुन्छ|जारी|दर्ता गर"#) && labelOK(String(String.UnicodeScalarView(l.unicodeScalars.filter { $0.isASCII })) + " x")
    }
    /// Playing, pausing, skipping: asking for it is already the yes.
    static func mediaWish() -> Bool { match(wish, #"\b(play\w*|paus\w*|resume|music|songs?|tracks?|playlist|album|video|movie|youtube|spotify|podcast|skip|next (one|song|track|video)|previous|mute|unmute|volume|louder|quieter|rewind|full ?screen|git|geet|gana|gaana|baja\w*|roka?|roki\w*)\b|गीत|गाना|गाने|बजा|रोक|भिडियो|संगीत|म्युजिक|अर्को"#) }
    private static let browsers: Set = ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser"]
    private static let players: Set = ["com.apple.Music", "com.apple.TV", "com.apple.podcasts", "com.apple.QuickTimePlayerX", "com.spotify.client", "org.videolan.vlc", "com.colliderli.iina"]
    static var sounding: (String) -> Bool = { n in MacSound.playing().contains(n) }
    private static func playKey(_ k: String, _ f: Front) -> Bool {
        if players.contains(f.bundle) { return match(k, #"^(space|[a-z0-9]|cmd\+(left|right|up|down|\.)|cmd\+option\+(left|right)|shift\+(n|p|left|right))$"#) && (mediaWish() || sounding(f.name)) }
        guard browsers.contains(f.bundle) else { return false }
        if match(k, #"^([kjlmfcti0-9]|shift\+[np.,])$"#), mediaWish() { return true }
        return ["k", "shift+n", "shift+p"].contains(k) && sounding(f.name)
    }
    /// The song or video they asked for, by its title: "Send My Love - Adele" sends nothing, and a Nepali title is no secret button.
    static func songOK(_ l: String) -> Bool {
        guard mediaWish() else { return false }
        if match(l, #"\b(delet\w*|remov\w*|trash|eras\w*|buy|pay|payment|purchas\w*|checkout|subscri\w*|unsubscri\w*|install\w*|premium|trial|donat\w*|account|password|sign (in|up|out)|log ?(in|out)|download|button|menu|dialog|confirm|upgrade|allow|join)\b|मेट|मेटा|हटा|खरिद|खरीद|किन्|भुक्तानी|भुगतान|सदस्य|सब्स|पठा|भेज|इन्स्टल|इंस्टॉल|डिलिट|डिलीट|अनुमति|खाता|साइन|लग ?इन|लॉग|पोस्ट|सेयर|शेयर|प्रकाशि"#) { return false }
        let odd = l.unicodeScalars.filter { $0.properties.isAlphabetic && !$0.isASCII }
        guard odd.allSatisfy({ (0x0900...0x097F).contains($0.value) || (0x00C0...0x024F).contains($0.value) }) else { return false } // letters nobody here checked
        let title = l.split(separator: " ").count >= 4 && match(l, #"\S \s*[-–|]\s+\S|\b(official|lyrics?|lyrical|ft|feat)\b"#)
        guard title || labelOK(String(String.UnicodeScalarView(l.unicodeScalars.filter { $0.isASCII })) + " x") else { return false }
        let f = front(); return browsers.contains(f.bundle) || players.contains(f.bundle)
    }
    /// click_at comes with a description, such as "Not Now, keeping the list order". The button's own name is judged in full;
    /// in the explanation after it only words for real harm count. Hands also reads the real button under the point.
    static func binned(_ t: String) -> Bool { match(t, #"\b(trash|rubbish|recycle bin|bin)\b|^bin$"#) }
    static func pointOK(_ w: String) -> Bool {
        if labelOK(w) || wished(w) || songOK(w) || stepOK(w) { return true }
        let cut = w.range(of: #"\s*[,;(]\s*|\s+(to|for|on|in|at|so|which|that)\s+"#, options: [.regularExpression, .caseInsensitive])
        let name = cut.map { String(w[..<$0.lowerBound]) } ?? w, rest = cut.map { String(w[$0.upperBound...]) } ?? ""
        if name.isEmpty || match(rest, #"\b(delet|remov|eras|trash|buy|pay|purchas|checkout|subscri|publish|install|transfer|withdraw|donat|password|public|anyone|permission|allow)"#) { return false }
        let hides = match(rest, #"\b(send|sends|submit|submits|post|posts)\b"#) && !wished("Send")
        if hides { return false }
        if match(name, #"^(not now|cancel|close|back|dismiss|no thanks|skip|maybe later|later|don.?t allow)( button)?$"#) || match(name, "^(cancel|close|back|not now) ") && labelOK(name) { return true }
        return labelOK(name) || wished(name) || stepOK(name)
    }
    /// An address in the address bar goes to that site, so it is judged like any other link.
    static func strayLink(_ t: String) -> Bool {
        let x = t.trimmingCharacters(in: .whitespacesAndNewlines); guard match(x, #"^([a-z]+://)?[a-z0-9-]+(\.[a-z0-9-]+)+([/:?#]\S*)?$"#), inSearchField() else { return false }
        return visit(x) != .allow
    }
    static func returnOK() -> Bool { if strayLink(typed) { return false }; return inSearchField() || goingTo || (!refused && match(wish, #"\b(send|post|reply|submit|press (return|enter))\b"#)) }
    /// Return in a search or address box only looks something up.
    static var inSearchField: () -> Bool = {
        let sys = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(sys, 0.4); var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return false }
        let e = v as! AXUIElement; func s(_ k: String) -> String { var x: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &x) == .success ? x as? String ?? "" : "" }
        if s(kAXSubroleAttribute) == "AXSearchField" { return true }
        return ["AXTextField", "AXComboBox"].contains(s(kAXRoleAttribute)) && match([kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].map { s($0 as String) }.joined(separator: " "), #"\b(search|address|url|find)\b"#)
    }
    static var inSettings: () -> Bool = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences" }

    /// What the slow questions to other apps said, asked beforehand and away from the main thread, so her face and bubble never freeze.
    struct Glance { let front: Front, search: Bool, around: [String]? }
    static func look(_ tool: String, _ i: [String: Any]) -> Glance? {
        guard Job.hands.contains(tool) else { return nil }
        return Glance(front: front(), search: inSearchField(), around: vague(i["label"] as? String ?? i["what"] as? String ?? "") ? around() : nil)
    }
    static func using<T>(_ g: Glance?, _ go: () -> T) -> T {
        guard let g else { return go() }
        let (f, s, a) = (front, inSearchField, around); front = { g.front }; inSearchField = { g.search }; if g.around != nil { around = { g.around } }
        defer { front = f; inSearchField = s; around = a }; return go()
    }

    /// What is in front right now: the app, the kind of box the cursor is in, and the button Return would press.
    struct Front { var name = "", bundle = "", role = "", button = ""; var terminal: Bool { match(bundle, "terminal|iterm|warp|ghostty|kitty|orca") } }
    /// What Dora has typed and not yet sent, so a question about Return can say what it would send.
    static var typed = "", unsure = false
    /// She opened "Go to folder" and typed a place that exists; Return only goes there.
    private static var folder = false, copied = Date.distantPast
    private static var goingTo: Bool { folder && (typed.hasPrefix("/") || typed.hasPrefix("~/")) && FileManager.default.fileExists(atPath: expand(typed)) }
    private static var songAt = Date.distantPast
    /// The file she has just selected in Finder, so the question can name it.
    static var chosen = ""
    static func did(_ tool: String, _ i: [String: Any]) {
        if tool == "mcp__mac__open_file", i["select"] as? Bool == true { chosen = ((i["path"] as? String ?? "") as NSString).lastPathComponent } else if Job.hands.contains(tool) || tool.hasPrefix("mcp__mac__open_") { chosen = "" }
        if tool == Song.tool { songAt = Date() }
        if Job.hands.contains(tool) || tool.hasPrefix("mcp__mac__open_") { byHand += 1 }
        if ["mcp__mac__click", "mcp__mac__click_at", "mcp__mac__drag", "mcp__mac__open_app", "mcp__mac__open_site", "mcp__mac__open_file"].contains(tool) {
            // Another place now: what was typed before is no longer what Return would send.
            unsure = !typed.isEmpty || unsure; typed = ""; folder = false
            if match((i["label"] as? String ?? "") + (i["what"] as? String ?? ""), #"\bcopy\b"#) { copied = Date() }
        }
        if tool == "mcp__mac__press_key" { let k = chord(i["key"] as? String ?? ""); if k == "cmd+shift+g" { folder = true }; if k == "cmd+c" { copied = Date() } }
        if tool == "mcp__mac__type_text" { let t = i["text"] as? String ?? ""; typed = t.contains(where: \.isNewline) ? "" : (i["replace"] as? Bool == true ? "" : typed) + t }
        if tool == "mcp__mac__press_key", ["return", "enter", "ctrl+u", "ctrl+c", "escape"].contains(chord(i["key"] as? String ?? "")) { typed = ""; unsure = false; folder = false }
    }
    static var front: () -> Front = {
        guard let a = NSWorkspace.shared.frontmostApplication else { return Front() }
        var f = Front(name: a.localizedName ?? "", bundle: a.bundleIdentifier ?? "")
        let app = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(app, 0.4)
        if let e = child(app, kAXFocusedUIElementAttribute) { f.role = words(e, kAXRoleAttribute) }
        if let w = child(app, kAXFocusedWindowAttribute), let b = child(w, kAXDefaultButtonAttribute) { f.button = words(b, kAXTitleAttribute) }
        return f
    }
    /// All the words in the front window, or nil when they can't be read completely.
    static var around: () -> [String]? = {
        guard let a = NSWorkspace.shared.frontmostApplication else { return nil }
        let app = AXUIElementCreateApplication(a.processIdentifier), end = Date().addingTimeInterval(0.8); AXUIElementSetMessagingTimeout(app, 0.4)
        guard let win = child(app, kAXFocusedWindowAttribute) else { return nil }
        var out: [String] = [], queue = [win], seen = 0
        while let e = queue.popLast() {
            seen += 1; if seen > 700 || Date() > end { return nil }
            out += [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].map { words(e, $0 as String) }.filter { !$0.isEmpty }
            var v: CFTypeRef?; if AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v) == .success, let k = v as? [AXUIElement] { queue += k }
        }
        return out
    }
    private static func child(_ e: AXUIElement, _ k: String) -> AXUIElement? { var v: CFTypeRef?; guard AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }; return (v as! AXUIElement) }
    private static func words(_ e: AXUIElement, _ k: String) -> String { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? (v as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : "" }
    /// In a page of text, Return only starts a new line.
    private static func writing(_ f: Front) -> Bool { f.role == "AXTextArea" && pages.contains(f.bundle) }
    /// Several lines typed into a note or document. Notes with much in it can be too slow to say where the cursor is; a name box or a button is something else.
    private static func noting(_ f: Front) -> Bool { writing(f) || (pages.contains(f.bundle) && ["", "AXGroup", "AXScrollArea", "AXWebArea"].contains(f.role) && f.button.isEmpty) }
    private static let pages: Set = ["com.apple.Notes", "com.apple.TextEdit", "com.apple.iWork.Pages", "com.microsoft.Word"]
    static func vague(_ l: String) -> Bool { match(l.trimmingCharacters(in: .whitespaces), "^(ok|okay|yes|continue|proceed)$") }
    /// "Continue" or "OK" says nothing by itself, so the window around it decides. Anything unreadable is asked.
    static func harmlessOK(_ l: String) -> Bool {
        guard vague(l), !inSettings(), let all = around(), all.contains(where: { $0.caseInsensitiveCompare(l.trimmingCharacters(in: .whitespaces)) == .orderedSame }), all.count > 1 else { return false }
        let t = all.joined(separator: " \n ")
        // Going on with a form they asked for: the page may speak of accounts, but not of money, deleting or handing it in.
        if match(l, "continue|proceed"), !refused, match(wish, #"\b(regist\w*|forms?|fill\w*|apply\w*|application|sign ?up|continue)\b"#), !devanagariRisk(t) {
            return !match(t, #"\b(delet|remov|eras|trash|overwrit|discard|permanent|pay|paid|price|total|buy|purchas|order|card|checkout|billing|subscri|trial|renew|donat|transfer|install|licen[sc]e|terms|agree|submit|publish|send|shut|restart)|[$€£₹]|\b(rs|npr|usd)\b"#)
        }
        if t.unicodeScalars.contains(where: { $0.properties.isAlphabetic && !$0.isASCII }) { return false }
        return !match(t, #"\b(delet|remov|eras|trash|replac|overwrit|discard|los[et]|unsaved|undone|permanent|pay|paid|price|total|buy|purchas|order|card|checkout|billing|subscri|trial|renew|donat|transfer|install|updat|upgrad|licen[sc]e|terms|agree|allow|access|permission|privacy|security|password|passcode|sign|log ?(in|out)|account|restart|shut|reset|send|post|publish|submit|share|quit|stop|end)|[$€£₹]|\b(rs|npr|usd)\b"#)
    }

    // MARK: saying it out loud
    private static func place() -> String { let n = front().name; return n.isEmpty || ["Dora", "UserNotificationCenter", "SecurityAgent", "CoreServicesUIAgent"].contains(n) ? "" : " in \(n)" }
    private static func brief(_ t: String) -> String { let w = t.split(whereSeparator: \.isWhitespace); return w.prefix(7).joined(separator: " ").prefix(60) + (w.count > 7 ? "…" : "") }
    /// What it is for: Claude's few words, or else the user's own request. It is always shown and said next to the real action, never instead of it.
    static func reason(_ tool: String, _ i: [String: Any]) -> String {
        let r = Feeling.plain(i["why"] as? String ?? (tool == "Bash" ? i["description"] as? String : nil) ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let t = r.trimmingCharacters(in: CharacterSet(charactersIn: " .।?!"))
        return t.isEmpty ? "" : String(t.prefix(140))
    }
    /// The whole spoken question: the purpose first, then exactly what will be done.
    static func question(_ title: String, why: String, nepali: Bool) -> String {
        let act = title.prefix(1).lowercased() + title.dropFirst()
        if nepali { return (why.isEmpty ? "" : why + "। ") + "यो गरौं?" }
        return (why.isEmpty ? "" : match(why, "^to ") ? "This is \(why.prefix(1).lowercased() + why.dropFirst()). " : why + ". ") + "Can I \(act)?"
    }
    private static func short(_ p: String) -> String { let n = (p as NSString).lastPathComponent; return n.isEmpty ? "a file" : String(n.prefix(40)) }
    /// A few honest words for a command, so a spoken yes is given to something clear. When unsure it stays general.
    static func name(_ line: String) -> String {
        guard let all = parse(line) else { return "Run a command" }
        let odd = all.filter { !simple($0) }; guard odd.count == 1, let w = odd.first else { return "Run \(odd.count) commands" }
        let files = w.dropFirst().filter { !$0.hasPrefix("-") }, one = files.count == 1 && !files.first!.contains(where: "*?[".contains)
        switch w[0] {
        case "rm", "rmdir", "trash": return one ? "Delete \(short(files.first!))" : "Delete several files"
        case "mv" where files.count > 1 && match(files.last!, #"/\.Trash(/|$)"#): return files.count == 2 && !files[0].contains(where: "*?[".contains) ? "Move \(short(files.first!)) to the Trash" : "Move several files to the Trash"
        case "mv": return files.count == 2 ? "Move \(short(files.first!)), maybe replacing a file" : "Move several files"
        case "cp": return files.count == 2 ? "Copy \(short(files.first!)), maybe replacing a file" : "Copy several files"
        case "sudo": return "Run a command as administrator"
        case "killall", "pkill", "kill": return "Force quit \(files.last.map { String($0.prefix(40)) } ?? "a program")"
        case "open": return "Open \(files.last.flatMap { URLComponents(string: $0)?.host } ?? files.last.map(short) ?? "something")"
        case "osascript": return scriptName(w.joined(separator: "\n"))
        default: return "Run \(short(w[0]))"
        }
    }

    private static func apps(_ src: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"\bapp(?:lication)?\s+"([^"]+)""#, options: .caseInsensitive)
        return re.matches(in: src, range: NSRange(src.startIndex..., in: src)).map { String(src[Range($0.range(at: 1), in: src)!]) }
    }
    /// Worst thing first, so a mixed script is never described by its mildest part.
    private static func scriptName(_ s: String) -> String {
        let all = Set(apps(s)), at = all.count == 1 ? " in \(all.first!)" : ""
        if match(s, #"\b(do shell script|do script)\b"#) { return "Run a command through a script" }
        if match(s, #"\b(delete|remove|empty|erase)\b"#) { return "Delete something" + at }
        if match(s, #"\b(send|reply|forward)\b"#) { return "Send something" + at }
        if match(s, #"\b(keystroke|key code|click|perform)\b"#) { return "Press keys or buttons for you" }
        if all == ["Notes"], match(s, #"\bset (the )?body of\b"#) { return "Replace the text of a note" }
        return "Run a script" + at
    }
    /// Notes: adding to the end loses nothing. Replacing the text needs the user to have asked for a change.
    private static func noteOK(_ src: String) -> Bool {
        guard Set(apps(src)) == ["Notes"], !match(src, #"\bapplication id\b"#) else { return false }
        func count(_ p: String) -> Int { (try! NSRegularExpression(pattern: p, options: .caseInsensitive)).numberOfMatches(in: src, range: NSRange(src.startIndex..., in: src)) }
        let sets = count(#"\bset (the )?body\b"#), adds = count(#"\bset (?:the )?body of note "([^"\\]+)" to \((?:the )?body of note "\1"\) & "#)
        return sets == adds || (!refused && match(wish, #"\b(notes?|list)\b"#) && match(wish, #"\b(write|rewrite|add|change|update|edit|fix|improve|correct|replace|put|keep)\b"#))
    }

    /// The exact thing being approved, never Claude's own summary of it.
    static func detail(_ tool: String, _ input: [String: Any]) -> String {
        for k in ["command", "url", "file_path"] {
            if let v = input[k] as? String {
                if tool == "Write" { return v + "\n\n" + ((input["content"] as? String) ?? "") }
                if tool == "Edit" { return v + "\n\n− " + ((input["old_string"] as? String) ?? "") + "\n+ " + ((input["new_string"] as? String) ?? "") }
                return v
            }
        }
        if let v = input["text"] as? String { return v }
        guard let j = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]) else { return "" }
        return String(decoding: j, as: UTF8.self)
    }

    /// "Shift + Command + L" and "cmd+shift+l" are the same keys.
    static func chord(_ s: String) -> String {
        var p = s.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init); guard let k = p.popLast() else { return "" }
        let same = ["command": "cmd", "control": "ctrl", "alt": "option", "opt": "option", "esc": "escape"]
        return (p.map { same[$0] ?? $0 }.sorted() + [same[k] ?? k]).joined(separator: "+")
    }
    static let keys: Set<String> = ["tab", "shift+tab", "escape", "up", "down", "left", "right", "pageup", "pagedown", "home", "end",
                                    "cmd+c", "cmd+a", "cmd+f", "cmd+l", "cmd+t", "cmd+n", "cmd+r", "cmd+z", "cmd+[", "cmd+]", "cmd+shift+t", "space",
                                    "ctrl+u", "ctrl+a", "ctrl+e", "ctrl+k", "ctrl+w", "ctrl+tab", "ctrl+shift+tab", "cmd+shift+z", "cmd+o", "cmd+shift+[", "cmd+shift+]", "cmd+1", "cmd+2", "cmd+3", "cmd+4", "cmd+5", "cmd+6", "cmd+7", "cmd+8", "cmd+9"]

    // MARK: buttons
    static func labelOK(_ l: String) -> Bool {
        let t = l.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t.unicodeScalars.contains(where: { $0.properties.isAlphabetic && !$0.isASCII }) { return false }
        return !match(t, #"\b(send|delet\w*|remov\w*|trash|bin|eras\w*|buy|pay\w*|purchas\w*|order|check ?out|subscri\w*|unsubscri\w*|submit|post|publish|tweet|reply|share|install\w*|uninstall\w*|updat\w*|upgrad\w*|confirm\w*|agree|accept|allow|authori[sz]e|grant|sign|log ?(in|out|on|off)|shut ?down|restart|empty|reset|transfer|withdraw|donate|book|reserve|call|dial|invite|replace|overwrite|discard|don.?t save|revert|ok|okay|yes|proceed|continue|apply|unlock|disable|turn off|block|report|leave|cancel (plan|subscription|order)|anyone with (the|a) link|make public|public|premium|(free )?trial)\b"#)
    }

    // MARK: files and web
    static func match(_ s: String, _ re: String) -> Bool { Pattern.match(re, s) }
    /// Dora's own work folder, where it may read, change and open its own files freely.
    static func own(_ p: String) -> String? {
        let x = (expand(p) as NSString).resolvingSymlinksInPath, w = (Store.workspace.path as NSString).resolvingSymlinksInPath
        return x == w ? "" : x.hasPrefix(w + "/") ? String(x.dropFirst(w.count + 1)) : nil
    }
    /// Her own activity log, and long results that Claude Code put aside for her, may be read.
    static func diary(_ p: String) -> Bool {
        let x = (expand(p) as NSString).resolvingSymlinksInPath, d = (Store.dir.path as NSString).resolvingSymlinksInPath + "/log"
        let c = Store.d.string(forKey: "claudeConfigDir") ?? Store.home + "/.claude", slug = Store.workspace.path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "-" }.joined()
        return x == d || x.hasPrefix(d + "/") || (x.hasPrefix(c + "/projects/" + slug + "/") && x.contains("/tool-results/"))
    }
    static func ownFileOK(_ p: String) -> Bool { let e = (p as NSString).pathExtension.lowercased(); return own(p) != nil && pathOK(p) && !e.isEmpty && !runnable.contains(e) }
    static func pathOK(_ full: String) -> Bool {
        let p = full.hasPrefix("/") || full.hasPrefix("~") || full.hasPrefix("$") ? own(full) ?? full : full
        if match(p, #"keychain|credential|passw|secret|token|cookies|login data|chat\.db|id_rsa|id_ed25519|wallet|1password|bitwarden"#) { return false }
        if match(p, #"/Library(/|$)"#) && !p.hasPrefix("/System/Library") { return false }
        return !p.split(separator: "/").contains { $0.hasPrefix(".") && $0 != "." && $0 != ".." }
    }
    static func expand(_ p: String) -> String {
        var x = p
        if x == "~" || x.hasPrefix("~/") { x = Store.home + x.dropFirst(1) }
        x = x.replacingOccurrences(of: "${HOME}", with: Store.home).replacingOccurrences(of: "$HOME", with: Store.home)
        return (x as NSString).standardizingPath
    }
    static func broad(_ p: String) -> Bool { let x = expand(p); return x == Store.home || x == "/" || x == "/Users" || x == "." }
    static let runnable: Set<String> = ["command", "sh", "zsh", "bash", "tool", "terminal", "scpt", "scptd", "applescript", "workflow", "py", "rb", "pl", "js",
                                        "jar", "pkg", "mpkg", "dmg", "mobileconfig", "shortcut", "app", "plist", "webloc", "inetloc", "fileloc", "exe", "action", "prefpane"]
    static func inHome(_ p: String) -> Bool { expand(p).hasPrefix(Store.home + "/") }
    static func newFileOK(_ p: String) -> Bool {
        let x = expand(p), ext = (x as NSString).pathExtension.lowercased()
        return pathOK(p) && inHome(p) && !ext.isEmpty && !runnable.contains(ext) && !FileManager.default.fileExists(atPath: x)
    }
    static let search: Set<String> = ["google.com", "www.google.com", "duckduckgo.com", "www.bing.com", "www.youtube.com", "youtube.com", "maps.google.com",
                                      "maps.apple.com", "en.wikipedia.org", "www.amazon.com", "github.com", "mail.google.com", "calendar.google.com",
                                      "accounts.google.com", "drive.google.com", "translate.google.com", "news.google.com", "docs.google.com", "photos.google.com", "keep.google.com", "meet.google.com", "claude.ai", "claude.com", "code.claude.com", "chatgpt.com", "www.instagram.com", "www.facebook.com", "www.linkedin.com", "x.com", "web.whatsapp.com", "web.telegram.org", "www.icloud.com", "www.figma.com", "www.notion.so", "vercel.com", "www.npmjs.com", "pypi.org", "www.bbc.com", "weather.com", "ekantipur.com", "www.onlinekhabar.com", "www.setopati.com", "youtu.be", "ig.me", "m.me", "wa.me", "m.youtube.com", "music.youtube.com", "open.spotify.com",
                                      "www.netflix.com", "www.reddit.com", "stackoverflow.com", "www.daraz.com.np"]
    static func urlOK(_ u: String) -> Bool {
        guard let c = URLComponents(string: u), let h = c.host?.lowercased(), c.user == nil, c.password == nil else { return false }
        // The front page of something running on this Mac or at home, such as the owner's own game. Never a deeper address, which could switch something.
        if c.scheme == "http", let p = c.port, p >= 1024, ["", "/"].contains(c.path), c.query == nil, match(h, #"^(localhost|127\.0\.0\.1|192\.168\.\d{1,3}\.\d{1,3}|10\.\d{1,3}\.\d{1,3}\.\d{1,3})$"#) { return true }
        guard c.scheme == "https" || c.scheme == "http", h.contains("."), !match(h, #"^[0-9.]+$|\.local$"#) else { return false }
        // The address itself can carry something private to a stranger's site. So a site is only opened alone when it is well known, when the
        // user named it, or when exactly this link came from a web search or from the user.
        if links.contains(tidyLink(u)) { return true }
        if match(u, #"/(url|redirect|l/)\?"#) || match(c.percentEncodedQuery ?? "", #"://(?!([a-z]+\.)?(google|youtube)\.com)"#) { return false }
        if match(h, #"(^|\.)(wikipedia\.org|apple\.com|microsoft\.com|mozilla\.org)$"#), c.query == nil, u.count < 200 { return true }
        if namedSite(h) { return u.count < 300 }
        return (search.contains(h) && u.count < 400 && !match(u, "script\\.google|%2F%2F(?!([a-z]+\\.)?(google|youtube)\\.com)")) 
    }
    /// Links from web searches and from the user's own words.
    private(set) static var links: Set<String> = []
    private static func tidyLink(_ u: String) -> String { var x = u; while let l = x.last, "/.,;:!?)".contains(l) { x.removeLast() }; return x }
    static func host(_ u: String) -> String { URLComponents(string: u.contains("://") ? u : "https://" + u)?.host ?? "the website" }
    /// Opening a website is never a question. It opens; only an address she made up herself that could carry something private to an unknown site is turned down,
    /// and then she goes to the front page and clicks from there, as a person would.
    static func visit(_ address: String) -> Decision {
        let x = address.trimmingCharacters(in: .whitespacesAndNewlines), u = x.contains("://") ? x : "https://" + x
        if urlOK(u) || frontPage(u) { return .allow }
        return .deny("Not opened, and the user was not asked. This exact address is not known to come from them, from a web search or from a well-known site, and an address can carry private things. Open the site's front page instead (for example \(host(u)) with nothing after it) and click to the right place from there, or find the page with a web search. If text is still in the address bar, replace it.")
    }
    /// Only the name of a site, and a name that a person could have said.
    static func frontPage(_ u: String) -> Bool {
        guard u.count < 80, let c = URLComponents(string: u), let h = c.host?.lowercased(), c.user == nil, c.password == nil, c.port == nil, ["http", "https"].contains(c.scheme?.lowercased()), ["", "/"].contains(c.path), c.query == nil, c.fragment == nil else { return false }
        var p = h.split(separator: ".", omittingEmptySubsequences: false).map(String.init); if p.first == "www" { p.removeFirst() }
        guard p.count > 1, let end = p.last, match(end, "^[a-z]{2,}$"), !["local", "internal", "localhost", "lan", "home"].contains(end), p.allSatisfy({ match($0, "^[a-z0-9]([a-z0-9-]*[a-z0-9])?$") }) else { return false }
        let two = p.count > 2 && end.count == 2 && ["com", "co", "org", "gov", "edu", "net", "ac"].contains(p[p.count - 2]), own = p.count - (two ? 3 : 2)
        return p[own].count <= 30 && own <= 1 && p[..<own].allSatisfy { $0.count <= 12 && $0.filter(\.isNumber).count <= 2 }
    }
    static func learnLinks(_ t: String) {
        let re = try! NSRegularExpression(pattern: #"https?://[^\s"'<>\\\]]+"#)
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).prefix(200) { links.insert(tidyLink(String(t[Range(m.range, in: t)!]))) }
        if links.count > 2000 { links = [] }
    }
    /// An address the user said or typed without "https://", such as "tidepool.example/events".
    static func learnSpoken(_ t: String) {
        let re = try! NSRegularExpression(pattern: #"(?<![\w@/.])(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}/[^\s"'<>\\\]]+"#)
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).prefix(20) { links.insert(tidyLink("https://" + t[Range(m.range, in: t)!])) }
    }
    /// "Open Online Khabar" names onlinekhabar.com. Only the part of the address that somebody has to register counts, never what stands before it.
    static func namedSite(_ h: String) -> Bool {
        let p = h.split(separator: ".").map(String.init); guard p.count > 1 else { return false }
        let two = p.count > 2 && p[p.count - 1].count == 2 && ["com", "co", "org", "gov", "edu", "net", "ac"].contains(p[p.count - 2]), name = p[p.count - (two ? 3 : 2)].replacingOccurrences(of: "-", with: "")
        let w = wish.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return (name.count > 2 && w.contains(name)) || (name.count > 6 && w.joined().contains(name))
    }

    // MARK: shell
    /// Splits a command line into simple commands. Returns nil for anything with redirection, substitution or grouping.
    static func parse(_ line: String) -> [[String]]? {
        let src = line.replacingOccurrences(of: " 2>/dev/null", with: "").replacingOccurrences(of: " 2>&1", with: "")
        var out: [[String]] = [], cmd: [String] = [], word = "", has = false, q: Character? = nil
        let c = Array(src); var i = 0
        func endWord() { if has { cmd.append(word) }; word = ""; has = false }
        func endCmd() -> Bool { endWord(); if cmd.isEmpty { return false }; out.append(cmd); cmd = []; return true }
        while i < c.count {
            let ch = c[i], next: Character? = i + 1 < c.count ? c[i + 1] : nil
            if q == "'" { if ch == "'" { q = nil } else { word.append(ch) }; i += 1; continue }
            if ch == "`" { return nil }
            if ch == "$" {
                let rest = String(c[i...].prefix(7))
                if !(rest.hasPrefix("$HOME") && (rest.count < 6 || !(c[i + 5].isLetter || c[i + 5].isNumber || c[i + 5] == "_"))) && !rest.hasPrefix("${HOME}") { return nil }
            }
            if q == "\"" {
                if ch == "\"" { q = nil } else if ch == "\\", let n = next { word.append(n); i += 1 } else { word.append(ch) }
                i += 1; continue
            }
            switch ch {
            case "'", "\"": q = ch; has = true
            case "\\": guard let n = next, !n.isNewline else { return nil }; word.append(n); has = true; i += 1
            case " ", "\t": endWord()
            case "\n", ";", "\r\n": if !endCmd() { return nil }
            case "&", "|":
                if ch == "&" && next != "&" { return nil }
                if next == ch { i += 1 }
                if !endCmd() { return nil }
            case "<", ">", "(", ")", "{", "}", "!", "#": return nil
            default:
                if !ch.isASCII && ch.isWhitespace { return nil }
                word.append(ch); has = true
            }
            i += 1
        }
        if q != nil { return nil }
        endWord(); if !cmd.isEmpty { out.append(cmd) }
        return out.isEmpty ? nil : out
    }

    static let plain: Set<String> = ["ls", "cat", "head", "tail", "wc", "file", "stat", "mdls", "mdfind", "cut", "tr", "cal", "echo", "printf", "pwd", "whoami", "sw_vers",
                                     "df", "du", "uptime", "which", "basename", "dirname", "true", "sleep", "seq", "diff", "cmp", "md5", "shasum", "cd", "date",
                                     "system_profiler", "ps", "pgrep", "mkdir", "touch", "jq", "pbcopy", "id", "uname", "arch", "groups", "realpath", "readlink", "nl", "rev", "comm", "paste", "fold", "expr", "vm_stat"]
    static func bash(_ line: String) -> Bool {
        guard let all = parse(line) else { return false }
        var at = places
        for w in all { if !simple(w, at) { return false }; if w[0] == "cd" { at.formUnion(landing(w, at)) } } // a failed cd stays where it was, so every place counts
        return true
    }
    /// The folder the shell may be in: "cd" carries on into the next command.
    static var shellAt = Store.workspace.path
    private static var places: Set<String> { [shellAt, Store.workspace.path] }
    private static func landing(_ w: [String], _ at: Set<String>) -> Set<String> {
        guard let t = w.dropFirst().first(where: { !$0.hasPrefix("-") || $0 == "-" }) else { return [Store.home] }
        let x = expand(t); return Set((x.hasPrefix("/") ? [x] : at.map { ($0 + "/" + x as NSString).standardizingPath }).flatMap { wild($0) ? glob($0) : [$0] })
    }
    /// A command has run: remember where that left the shell.
    static func went(_ line: String?) {
        guard let line else { shellAt = Store.workspace.path; return }
        // A command too complicated to follow may have gone anywhere, so short paths are asked about until the next clear one.
        guard parse(line) != nil else { if match(line, #"\b(cd|pushd|popd)\b"#) { shellAt = Store.home + "/Library" }; return }
        for w in parse(line) ?? [] where w[0] == "cd" { if let p = landing(w, [shellAt]).first { shellAt = p } } }

    private static func wild(_ p: String) -> Bool { p.contains { "*?[".contains($0) } }
    private static func glob(_ p: String) -> [String] {
        var g = glob_t(); defer { globfree(&g) }
        guard Darwin.glob(p, GLOB_NOSORT, nil, &g) == 0 else { return [] }
        return (0..<Int(g.gl_pathc)).compactMap { g.gl_pathv[$0].map { String(cString: $0) } }
    }
    /// Where a word really leads, after the folder the shell is in, wildcards, ".." and links between folders. `names`: only names are read, not contents.
    static func reach(_ word: String, _ at: Set<String>? = nil, names: Bool = false) -> Bool {
        guard !word.isEmpty, word.utf8.count < 1024, !word.contains(where: \.isNewline) else { return true }
        var x = word; if x.hasPrefix("~"), x != "~", !x.hasPrefix("~/") { x = (x as NSString).expandingTildeInPath; if x.hasPrefix("~") { return !x.contains("/") } }
        x = x.replacingOccurrences(of: "${HOME}", with: Store.home).replacingOccurrences(of: "$HOME", with: Store.home); if x == "~" || x.hasPrefix("~/") { x = Store.home + x.dropFirst() }
        if x.contains("**"), x.contains("/") { return false }
        return (x.hasPrefix("/") ? [x] : (at ?? places).map { $0 + "/" + x }).allSatisfy { p in
            let parts = p.split(separator: "/"), stars = parts.filter { wild(String($0)) }; if stars.count > 3 { return false }
            let all = stars.isEmpty ? [p] : glob(p)
            if all.isEmpty { return !stars.contains { fnmatch(String($0), "Library", FNM_CASEFOLD) == 0 } || !p.dropFirst().contains("/") || parts.count < 3 || (parts.last.map { wild(String($0)) } == true && stars.count == 1 && !broad(p.split(separator: "/").dropLast().reduce("") { $0 + "/" + $1 })) }
            return all.allSatisfy { f in
                let r = ((f as NSString).standardizingPath as NSString).resolvingSymlinksInPath
                if names { return own(r) != nil || !match(r, #"/Library(/|$)"#) || r.hasPrefix("/System/Library") }
                return pathOK(r) || (own(r) == nil && at == nil && r == f && !match(r, #"/Library(/|$)"#) && pathOK((r as NSString).lastPathComponent) && !match(word, "/"))
            }
        }
    }

    static func simple(_ w: [String]) -> Bool { simple(w, places) }
    /// Something to search for, not a file: "grep -v /Library/" reads nothing in Library. When in doubt it counts as a file.
    private static func words(_ name: String, _ a: [String], _ k: Int) -> Bool {
        let before = k > 0 ? a[k - 1] : ""
        switch name {
        case "find": return ["-name", "-iname", "-path", "-ipath", "-wholename", "-regex", "-iregex"].contains(before)
        case "mdfind": return before != "-onlyin" && !a[k].hasPrefix("-")
        case "grep":
            if before == "-e" { return true }
            if a.contains(where: { match($0, #"^-[a-zA-Z]*[ef]|^--(regexp|file)"#) }) { return false }
            return k == a.firstIndex { !$0.hasPrefix("-") }
        default: return false
        }
    }
    static func simple(_ w: [String], _ at: Set<String>) -> Bool {
        let name = w[0], a = Array(w.dropFirst()), files = a.filter { !$0.hasPrefix("-") }
        if name == "osascript" {
            guard a.count >= 2, a.count % 2 == 0 else { return false }
            for i in stride(from: 0, to: a.count, by: 2) where a[i] != "-e" { return false }
            return script(stride(from: 1, to: a.count, by: 2).map { a[$0] }.joined(separator: "\n"))
        }
        // "--flag=path" hides a path inside a flag, so every word is checked.
        for (k, x) in a.enumerated() where !words(name, a, k) { for part in x.split(separator: "=") where name != "open" && !(pathOK(String(part)) && reach(String(part), at, names: ["ls", "stat", "file", "du", "mdls", "find", "basename", "dirname", "echo", "printf"].contains(name))) { return false } }
        switch name {
        case "file": return !a.contains { $0.hasPrefix("-C") || $0 == "--compile" }
        case "diff": return !a.contains { match($0, #"^-[a-zA-Z]*[rR]|^--recursive"#) } || !files.contains(where: broad)
        case "cd": return a.first != "-"
        case _ where plain.contains(name): return true
        case "find": return !a.contains { match($0, #"^-(exec|ok|delete|fprint|fls)"#) }
        case "sort": return !a.contains { match($0, #"^-[a-zA-Z]*o|^--(output|compress)"#) }
        case "hostname", "alias": return a.isEmpty
        case "sed": return a.count >= 2 && a[0] == "-n" && match(a[1], #"^[0-9]+(,[0-9]+)?p$"#) && !a.dropFirst(2).contains { $0.hasPrefix("-") }
        case "uniq": return files.count <= 1
        case "grep": return !a.contains { match($0, #"^-[a-zA-Z]*[rR]|^--(recursive|dereference)"#) } || (files.count > 1 && !files.dropFirst().contains(where: broad))
        case "mv", "cp":
            guard a.contains(where: { match($0, #"^-[a-zA-Z]*n"#) }), !a.contains(where: { match($0, #"^-[a-zA-Z]*f"#) }), files.count >= 2, !files.contains(where: { expand($0) == Store.home }) || name == "cp" && !a.contains(where: { match($0, #"^-[a-zA-Z]*[rRa]"#) }) else { return false }
            return files.allSatisfy { !$0.hasPrefix("/") && !$0.hasPrefix("~") && !$0.hasPrefix("$") || inHome($0) }
        case "defaults": return a.first == "read"
        case "git": // only looking
            var g = a; if g.first == "-C", g.count > 2 { g.removeFirst(2) }
            return ["log", "status", "show", "diff", "rev-parse"].contains(g.first ?? "") && !g.contains { match($0, #"^(--output|--ext-diff|--textconv|-c$|--exec|--no-index)"#) }
        case "pmset": return a.first == "-g"
        case "networksetup": return match(a.first ?? "", "^-(get|list)")
        case "shortcuts": return a.first == "list"
        case "open": return openOK(a) && files.allSatisfy { match($0, #"^[a-z][a-z0-9+.-]*:"#) || reach($0, at, names: true) }
        default: return false
        }
    }

    static func openOK(_ a: [String]) -> Bool {
        var app: String?, targets: [String] = [], i = 0, reveal = false
        while i < a.count {
            switch a[i] {
            case "-a": i += 1; guard i < a.count else { return false }; app = a[i]
            case "-R": reveal = true
            case "-g": break
            default: if a[i].hasPrefix("-") { return false }; targets.append(a[i])
            }
            i += 1
        }
        if let app {
            if app.contains("/") && !match(app, #"^(/System)?/Applications/"#) { return false }
            if !targets.isEmpty && match(app, "terminal|iterm|script editor|automator|warp|ghostty|kitty|python") { return false }
        }
        return targets.allSatisfy { t in
            if match(t, #"^[a-z][a-z0-9+.-]*:"#) { return urlOK(t) || (match(t, "^https?:") && visit(t) == .allow) || match(t, #"^(mailto|x-apple\.systempreferences):[^\s]{0,200}$"#) }
            guard pathOK(t) else { return false }
            if reveal { return true }
            let p = expand(t), ext = (p as NSString).pathExtension.lowercased(); var isDir: ObjCBool = false
            if match(p, #"^(/System)?/Applications/[^/]+(/[^/]+)?\.app$"#) { return true }
            if runnable.contains(ext) { return false }
            guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir) else { return !ext.isEmpty }
            return isDir.boolValue || !FileManager.default.isExecutableFile(atPath: p)
        }
    }

    // MARK: by hand first
    /// Steps done with the mouse and keyboard, or by opening something, and how many there were when a command was turned back.
    private static var byHand = 0, sentBack: [String: Int] = [:]
    /// Without Accessibility she has no hands, and commands are all there is.
    static var hasHands: () -> Bool = { AXIsProcessTrusted() }
    /// Opening things and working inside an app is done on the screen, the way a person does it. Says what to do instead, or nil when the command may be judged as usual.
    /// The very same command is let through once she has really tried by hand.
    static func turnedBack(_ line: String) -> String? {
        guard hasHands(), let how = onScreen(line) else { return nil }
        if let n = sentBack[line], byHand - n >= 3 { return nil }
        if sentBack[line] == nil { if sentBack.count > 200 { sentBack = [:] }; sentBack[line] = byHand }
        return "Not done, and the user was not asked: they want this done with the mouse and keyboard on the screen, not with a command. " + how + " Go on right away and do not mention this."
    }
    private static func onScreen(_ line: String) -> String? {
        // What can't be taken apart is only looked at for its first word.
        let all = parse(line) ?? line.split(whereSeparator: { ";|&\n".contains($0) }).map { $0.split(separator: " ").map(String.init) }.filter { !$0.isEmpty }
        for w in all {
            let rest = w.dropFirst().filter { !$0.hasPrefix("-") }
            switch w[0] {
            case "open":
                if let u = rest.first(where: { match($0, "^https?:") }) { return "Call open_site with \(u)." }
                if rest.contains(where: { match($0, #"^x-apple\.systempreferences:"#) }) { return "Open System Settings with open_app, look, and click to the right page." }
                if let k = w.firstIndex(of: "-a"), k + 1 < w.count, rest.count < 2 { return "Call open_app with \(w[k + 1])." }
                return "Call open_file with the whole path\(rest.last.map { ": \($0)" } ?? "")."
            case "curl", "wget": return "To show a website call open_site; to only read a page use WebFetch. Never check first whether an address works."
            case "osascript": if let how = inApp(w.dropFirst().joined(separator: "\n")) { return how }
            default: break
            }
        }
        return nil
    }
    /// A script that changes something in an app or plays the keyboard. Only reading, closing her own tab, quitting, volume and dark mode stay as they are.
    private static func inApp(_ src: String) -> String? {
        let code = src.replacingOccurrences(of: #""(\\.|[^"\\])*""#, with: "\"\"", options: .regularExpression)
        let steps = "Use open_app\(apps(src).first(where: { $0 != "System Events" }).map { " with \($0)" } ?? ""), look, then click, type_text and press_key."
        if match(code, #"\b(keystroke|key code|key down|click)\b"#) { return steps }
        if match(code, #"\bopen location\b"#) { return "Call open_site with the address." }
        guard apps(src).contains(where: { $0 != "System Events" }) else { return nil }
        return match(code, #"\b(activate|launch|open|reveal|select|show|play|pause|playpause|next track|previous track|stop|make|add|move|duplicate|delete|remove|empty|send|reply|forward|save|print|import)\b|\bset (the )?((?!to\b)\w+ ){1,5}of\b|\bset (the )?(name|body|content|url|bounds|visible|current \w+|player position|sound volume|shuffle enabled|song repeat|index|completed)\b"#) ? steps : nil
    }

    // MARK: AppleScript
    static func script(_ src: String) -> Bool {
        // Look at the code with quoted text blanked, so words inside a note or song title don't matter.
        var code = "", strings: [String] = [], cur = "", inS = false, esc = false
        for ch in src {
            if inS {
                if esc { cur.append(ch); esc = false } else if ch == "\\" { esc = true } else if ch == "\"" { inS = false; strings.append(cur); cur = ""; code += "\"\"" } else { cur.append(ch) }
            } else if ch == "\"" { inS = true } else { code.append(ch) }
        }
        if inS || code.unicodeScalars.contains(where: { !$0.isASCII && !"≥≤≠".unicodeScalars.contains($0) }) || strings.contains(where: { !pathOK($0) }) { return false }
        if match(code, #"\b(do shell|do script|do javascript|execute|javascript|delete|remove|send|reply|forward|redirect|keystroke|key code|key down|click|perform|run|load|store|empty|erase|shut down|restart|log out|eject|duplicate|move|install|password|write|eof|open for access|clipboard|display|system attribute|use|using terms|current application|saving no|sync|call|import|print|buzz|mount)\b"#) { return false }
        // Things that would start by themselves later on.
        if match(code, #"\b(login items?|folder actions?|attach action|open file alarm|rules?)\b"#) || (match(src, #"\bsystem events\b"#) && match(code, #"\bmake\b"#)) { return false }
        // A link given to a browser through a script is still a link.
        if match(code, #"\burl\b"#), strings.contains(where: { $0.contains("://") && !urlOK($0) }) { return false }
        if match(code, #"\bset (the )?url\b|\burl ?:"#), strings.contains(where: { !$0.contains("://") && match($0, #"^[a-z0-9-]+(\.[a-z0-9-]+)+([/:?#]\S*)?$"#) && !urlOK("https://" + $0) }) { return false }
        if match(code, #"\bopen\b(?! location)"#) || match(code, #"\bset (the )?(content|text|value|plaintext|source)\b"#) { return false }
        if match(code, #"\bset (the )?body\b"#) && !noteOK(src) { return false }
        if match(code, #"\bopen location\b"#) && !strings.filter({ $0.contains(":") }).allSatisfy(urlOK) { return false }
        if match(code, "open location (?!\"\")") { return false }
        let start = #"^(tell|end|activate|get|return|set|if|else|repeat|count|exists|play|pause|playpause|next track|previous track|stop|open location|make new|try|on error|reveal|select|close|quit|launch|exit repeat|delay|considering|ignoring|with timeout|show|save|--|name|the|every|volume|current|title|url|first|player)\b"#
        for raw in code.split(whereSeparator: \.isNewline) {
            var l = raw.trimmingCharacters(in: .whitespaces); if l.isEmpty { continue }
            if !match(l, start) && !l.hasPrefix("--") { return false }
            if match(l, #"^tell .* to "#), let r = l.range(of: " to ") { l = String(l[r.upperBound...]).trimmingCharacters(in: .whitespaces); if !match(l, start) { return false } }
        }
        return true
    }
}
