import Foundation

/// Conversation manners: what counts as really cutting in. People say "uh-huh" to mean "go on", so that must not stop Dora.
enum Manners {
    static func words(_ t: String) -> [String] { t.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" && !$0.unicodeScalars.contains { $0.properties.generalCategory == .nonspacingMark || $0.properties.generalCategory == .spacingMark } }).map(String.init) }
    static let nods: Set = ["uh", "huh", "um", "hmm", "hm", "mm", "mhm", "mmhmm", "yeah", "yes", "yep", "yup", "ok", "okay", "right", "sure", "oh", "ah", "i", "see", "wow", "nice", "cool", "good", "great", "really", "ho", "hajur", "la", "ae", "e", "hunchha", "huncha", "thik", "cha", "ramro", "हो", "हजुर", "अँ", "ल", "ए", "हुन्छ", "ठीक", "छ"]
    static let urgent: Set = ["stop", "wait", "no", "hold", "hey", "dora", "sorry", "actually", "excuse", "but", "what", "why", "how", "parkha", "parkhanu", "roka", "hoina", "ek", "ekchin", "रोक", "पर्ख", "होइन", "एकछिन"]
    static let goOn: Set = ["go on", "continue", "carry on", "keep going", "go ahead", "please continue", "sorry go on", "sorry continue", "yes go on", "yeah go on", "okay go on", "okay continue", "yes continue", "bhana", "bhannus", "bhanna", "भन", "भन्नुस्", "भनिराख"]
    // MARK: spoken answers to "Can I…?"
    private static let agree: Set = ["यस", "yes", "yeah", "yep", "yup", "sure", "ok", "okay", "allow", "approve", "approved", "confirm", "confirmed", "hunchha", "huncha", "hunxa", "hajur", "ho", "gara", "garnus", "garnu", "हुन्छ", "हो", "हजुर", "गर", "गर्नुस्", "गरौं"]
    private static let along: Set = ["please", "it", "do", "go", "ahead", "that", "this", "dora", "डोरा", "दोरा", "अगाडि", "बढ", "बढ्नुस्", "बढ्नु", "agadi", "badha", "badhnus", "you", "can", "now", "just", "la", "ल", "na", "न", "of", "course", "thanks", "allowed", "permission", "granted"]
    /// "Yes, send it" is a yes to a question about sending; "okay, open that" is something new.
    private static let deeds: Set = ["send", "open", "delete", "click", "press", "run", "move"]
    private static let refuse: Set = ["no", "nope", "nah", "don't", "dont", "never", "hoina", "nagara", "nagar", "nagarnus", "pardaina", "होइन", "नगर", "नगर्नुस्", "पर्दैन"]
    private static let agreeing: Set = ["do it", "go ahead", "please do", "you can", "of course", "please do it", "just do it", "go ahead please", "you can do it", "yes go on"]
    private static let hesitations: Set = ["um", "umm", "uh", "uhh", "uhm", "hmm", "hm", "ah", "er", "erm", "oh", "अ", "उम"]
    /// Not a clear answer, but there was an agreeing word in it, so she asks aloud instead of only waiting.
    static func almostYes(_ heard: [String]) -> Bool { heard.contains { words($0).contains(where: agree.contains) } }
    /// true = yes, false = no, nil = something else. Only a short answer made of agreeing words counts as yes, so talk in the room does not.
    /// `about` is the question that was asked, when it is known.
    static func answer(_ t: String, about: String? = nil) -> Bool? {
        // "Uh, yes" and "oh yes" are a yes: the sounds before it mean nothing.
        let w = Array(words(t.replacingOccurrences(of: "’", with: "'")).drop(while: hesitations.contains)); guard let f = w.first else { return nil }
        if w.contains(where: refuse.contains) { return refuse.contains(f) || w.count <= 4 ? false : nil }
        if agreeing.contains(w.joined(separator: " ")) { return true }
        let asked = about.map(words), s = w.joined(separator: " ")
        if s.contains("can you") { return nil } // "okay, can you open that" asks for something
        // "Yes, yes, yes. Yes, you can do that" is as clear as one yes, however often it is said.
        return Set(w).count <= 8 && w.count <= 20 && agree.contains(f) && w.allSatisfy { agree.contains($0) || hesitations.contains($0) || along.contains($0) || (deeds.contains($0) && asked?.contains($0) ?? true) } ? true : nil
    }
    /// What was said while a question of hers is open.
    enum Reply { case yes, no, unclear, words }
    /// `heard`: the same words from each recogniser. `fresh`: they were begun after the question appeared.
    /// Only a clear yes is a yes. Anything with a request or a correction in it is `words`: then the step is not done and Claude gets them.
    static func reply(_ heard: [String], about: String, fresh: Bool = true) -> Reply {
        let all = heard.map { $0.replacingOccurrences(of: "’", with: "'") }.filter { !words($0).isEmpty }; if all.isEmpty { return .unclear }
        if fresh, all.contains(where: plainNo) { return .no }
        if let y = all.first(where: { answer($0, about: about) == true }) {
            // The other recogniser heard a "no" in it, or a good deal more.
            let clear = all.allSatisfy { let w = words($0); return !w.contains(where: refuse.contains) && w.count <= words(y).count + 2 }
            if clear { return fresh ? .yes : .unclear }
        }
        if all.allSatisfy({ isFiller($0, awaiting: false) || goodbye($0) != nil || asksProgress($0) }) { return .unclear }
        return .words
    }
    /// "No", "no don't do that": nothing in it but the refusal. "No, use Safari" says what to do instead.
    private static func plainNo(_ t: String) -> Bool {
        let w = words(t); guard w.count <= 6, w.contains(where: refuse.contains) else { return false }
        let firm = w.contains { !["no", "nope", "nah"].contains($0) && refuse.contains($0) }
        return w.allSatisfy { refuse.contains($0) || along.contains($0) || hums.contains($0) || ["thank", "okay", "ok", "wait", "stop"].contains($0) || (firm && deeds.contains($0)) } && w.filter(deeds.contains).count <= 1
    }
    /// A question must be answered out loud, even if Claude marked the answer as one to show quietly.
    static func isQuestion(_ t: String) -> Bool {
        let w = words(t); if t.trimmingCharacters(in: .whitespaces).hasSuffix("?"), !["can", "could", "will", "would", "please"].contains(w.first ?? "") { return true }
        return ["what", "what's", "whats", "who", "who's", "when", "where", "where's", "why", "how", "how's", "which", "is", "are", "am", "do", "does", "did", "ke", "kati", "kasto", "kaha", "kahile", "kina", "ko"].contains(w.first ?? "") || w.contains { ["के", "कति", "कस्तो", "कहाँ", "कहिले", "किन", "kati", "kasto"].contains($0) }
    }
    /// A question that can only be answered by looking at this Mac now: who is singing, what is on the screen, has it loaded.
    static func asksNow(_ t: String) -> Bool {
        isQuestion(t) && Ears.match(#"\b(singing|playing|loading|loaded)\b|\bon (the|my|this) screen\b|\b(this|the) (song|video|page|window|tab)\b.*\?|\bgairaheko\b|गाइरहेको|बजिरहेको|स्क्रिनमा"#, t)
            && !Ears.match(#"\b(know how|how (do|can|to)|what (song|music) is (this|that|it))\b"#, t)
    }
    /// "I'm opening it", "Looking at the page": what she is about to do, not an answer.
    static func announces(_ t: String) -> Bool {
        let x = Feeling.plain(t).trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "’", with: "'")
        return Ears.match(#"^((okay|sure|yes|oh|right)\W+)?((i'm|i am|i'll|i will|let me|let's)\b|(?!(nothing|something|anything|everything|king|bring|sing|during)\b)[a-z]+ing\b)|(दैछु|्छु|ँछु)\s*[।.!]?$"#, x)
    }
    static func isNod(_ t: String) -> Bool { let w = words(t); return !w.isEmpty && w.count <= 4 && w.allSatisfy(nods.contains) }
    /// Takes out runs of words that Dora herself is saying, in case some of her voice leaks into the microphone.
    static func withoutEcho(_ t: String, saying: String) -> String {
        guard !saying.isEmpty else { return t }
        let parts = t.split(separator: " ").map(String.init), w = parts.map { words($0).joined() }, mine = " " + words(saying).joined(separator: " ") + " "; var keep = [Bool](repeating: true, count: w.count), i = 0
        while i < w.count {
            var j = i; while j < w.count, mine.contains(" " + w[i...j].filter { !$0.isEmpty }.joined(separator: " ") + " ") { j += 1 }
            if j - i >= 2 || (j == w.count && i == 0 && j > i && !w[i..<j].contains(where: urgent.contains)) { for k in i..<j { keep[k] = false }; i = j } else { i += 1 }
        }
        return zip(parts, keep).filter(\.1).map(\.0).joined(separator: " ")
    }
    // MARK: when to stay quiet
    private static let hums: Set = ["um", "umm", "uh", "uhh", "hmm", "hm", "ah", "er", "erm", "so", "well", "like", "oh", "अ", "उम"]
    /// Sounds and words that ask for nothing. While she waits for an answer, "okay" is an answer but "um" still isn't.
    static func isFiller(_ t: String, awaiting: Bool) -> Bool {
        let w = words(t.lowercased().replacingOccurrences(of: "you know", with: "um").replacingOccurrences(of: "let me see", with: "um")); guard let f = w.first else { return true }
        if w.count >= 4, w.allSatisfy({ $0 == f }) { return true } // singing along
        return w.allSatisfy(hums.contains) || (!awaiting && w.count <= 8 && !t.hasSuffix("?") && w.allSatisfy { hums.contains($0) || nods.contains($0) })
    }
    private static let names: Set = ["dora", "dorah", "dorra", "doora", "dura", "dara", "zora", "adora", "डोरा", "दोरा"]
    /// "That's enough", "stop talking to them", "back to me": the owner ends her chat with a guest.
    static func backToMe(_ t: String) -> Bool {
        Ears.match(#"\b(back to me|come back|listen to me|(that'?s|that is) enough|(stop|enough|finish|done|quit) (talking|chatting|speaking)|talk to me|follow (only )?me)\b"#, t.replacingOccurrences(of: "’", with: "'")) || Ears.match(#"(मसँग बोल|पुग्यो|अब मेरो)|\b(pugyo|masanga bola)"#, t)
    }
    static func named(_ t: String) -> Bool { let w = words(t); return w.contains("dora") || w.contains("डोरा") || names.contains(w.first ?? "") || names.contains(w.last ?? "") || (w.count > 1 && ["hey", "hi", "okay", "ok", "uh", "um", "so"].contains(w[0]) && names.contains(w[1])) }
    enum Bye { case thanks, bye }
    private static let byes: [[String]] = ["good night", "goodnight", "bye", "goodbye", "good bye", "see you", "see you later", "see you tomorrow", "see you soon", "see ya", "talk to you later", "talk later", "catch you later", "talk to you tomorrow", "stop listening", "don't listen", "go to sleep", "go away", "leave me alone", "take care", "have a good night", "have a good day", "i'm going to bed", "i'm going to sleep",
        "feri bhetaula", "bholi bhetaula", "pachi bhetaula", "subha ratri", "shubha ratri", "suta", "शुभ रात्रि", "शुभ रात्री", "शुभरात्रि", "फेरि भेटौंला", "फेरि भेटौला", "भोलि भेटौंला", "भोलि भेटौला", "बाइ", "बाई", "गुड नाइट", "सुत"].map(words).sorted { $0.count > $1.count }
    private static let thanks: [[String]] = ["thank you", "thanks", "thank you so much", "thank you very much", "thanks a lot", "that's all", "that is all", "that's it", "that is it", "that will be all", "that'll be all", "nothing else", "nothing", "i'm good", "i'm done", "i am done", "we're done", "we are done", "all done",
        "dhanyabad", "dhanyabaad", "dhanyavad", "pugyo", "bhayo", "yeti nai", "yati nai", "धन्यवाद", "पुग्यो", "भयो", "यति नै"].map(words).sorted { $0.count > $1.count }
    private static let around: Set = ["okay", "ok", "alright", "all", "right", "then", "now", "for", "today", "and", "please", "la", "ल", "guys", "everyone", "again", "dear", "aile", "lai", "अहिले", "लाई", "hai", "है", "no", "nope", "yes", "yeah", "hey", "hi", "just", "great", "perfect", "cool", "nice"]
    /// "Okay, good night, Dora" and the like: the whole sentence has to be a farewell, so "good night mode" or "bye bye by which band" is not.
    static func goodbye(_ t: String) -> Bye? {
        let w = words(t.replacingOccurrences(of: "’", with: "'")); var i = 0, found: Bye?
        guard !w.isEmpty, w.count <= 14 else { return nil }
        while i < w.count {
            if let p = byes.first(where: { w[i...].starts(with: $0) }) { found = .bye; i += p.count; continue }
            if let p = thanks.first(where: { w[i...].starts(with: $0) }) { found = found ?? .thanks; i += p.count; continue }
            // Her name comes out of the recogniser as "Dura", "daughter" and so on.
            if around.contains(w[i]) || hums.contains(w[i]) || names.contains(w[i]) || (i == w.count - 1 && found != nil && w[i].range(of: "^(a?d[aou]+r+(a|ah|e|is)|daughter|nora)$", options: .regularExpression) != nil) { i += 1; continue }
            return nil
        }
        return found
    }
    /// Words that only make sense as more of what was just said, or as a correction of it.
    static func carriesOn(_ t: String) -> Bool {
        let w = words(t); guard let f = w.first(where: { !hums.contains($0) }) else { return false }
        return ["and", "or", "but", "to", "for", "with", "in", "on", "at", "from", "which", "because", "not", "no", "actually", "also", "then", "than", "about", "into", "using", "called", "only", "except", "instead", "ani", "ra", "tara", "ma", "lai", "अनि", "र", "तर"].contains(f) || t.lowercased().contains("i mean") || t.lowercased().hasPrefix("the one ")
    }
    /// One or two words with no request in them, right after a sentence: probably its missing end ("…the capital of" "Nepal?").
    static func isFragment(_ t: String) -> Bool {
        let w = words(t); return (1...2).contains(w.count) && !isFiller(t, awaiting: false) && answer(t) == nil && !["what", "why", "how", "who", "when", "where", "which", "open", "play", "pause", "close", "stop", "wait", "show", "next", "back", "go", "help", "hello", "hey", "yes"].contains(w[0])
    }
    /// "Is it done?", "you seem stuck": asked while she works, so the app can answer at once.
    /// The same thing said again, perhaps with a word more or less. Other numbers make it a different thing.
    static func same(_ a: String, _ b: String) -> Bool {
        let little: Set = ["the", "a", "an", "is", "are", "it", "it's", "i'm", "i", "to", "your", "you", "now", "in", "on", "of", "and", "so", "for", "that", "still", "म", "छ", "है", "अब", "नै"]
        func key(_ t: String) -> Set<String> { Set(words(t.replacingOccurrences(of: "’", with: "'")).filter { !little.contains($0) }) }
        let x = key(a), y = key(b); guard x.count > 1, y.count > 1 else { return !x.isEmpty && x == y && words(a).count > 2 }
        let d = CharacterSet.decimalDigits; guard Set(x.filter { $0.rangeOfCharacter(from: d) != nil }) == Set(y.filter { $0.rangeOfCharacter(from: d) != nil }) else { return false }
        return Double(x.intersection(y).count) / Double(x.union(y).count) >= 0.75
    }
    static func asksProgress(_ t: String) -> Bool {
        let w = words(t.replacingOccurrences(of: "’", with: "'")).filter { !hums.contains($0) && !["okay", "ok", "hey", "dora", "yeah", "and", "now", "please"].contains($0) }, s = w.joined(separator: " "); guard (1...8).contains(w.count) else { return false }
        return s.range(of: #"^((is|are) (it|that|this|you|the (task|upload|job)|everything) (all )?(done|finished|ready|complete|completed|stuck|working|still working|uploaded|sent|there)( yet)?|(is|are) (it|you) still (working|going|doing it|on it|there)( on it)?|are you (almost )?(done|there)( yet)?|have you (finished|done it)( yet)?|did you (finish|do it)( yet)?|you (seem|look|are|got) stuck|(is it|it's|it is|it seems) stuck|(what's|what is) (taking|happening|going on|the status|the progress)( long| there| with it)*|why (is it|are you) (taking )?(long|slow)|how (long|much longer|much more|far)( is it| are you| will it| does it| more| time| left| take)*|what are you doing( right)?|(is |it |it's |that )*(done|finished|ready)( done| yet)?|(is the )?task (done|completed|finished))$"#, options: .regularExpression) != nil
            || s.range(of: #"^((kaam |kam )?(sakiyo|sakyo|bhayo|vayo)( ta| ki| ta ho)?|kati (bela|time|samaya)( lagcha| lagchha)?|ke (gardai|garirako|hudai|hudaicha).{0,20}|(काम )?(सकियो|भयो)( त| कि)?|कति (बेला|समय|टाइम).{0,16}|के (गर्दै|हुँदै|भइरहेको).{0,16})$"#, options: .regularExpression) != nil && (t.contains("?") || !["bhayo", "भयो"].contains(s))
    }
    /// The Nepali recogniser also writes English words, so the words decide which language she answers in while she works.
    static func soundsNepali(_ t: String) -> Bool {
        if Voice.isNepali(t) { return true }
        let ours: Set = ["mero", "malai", "timi", "timro", "tapai", "tapaiko", "cha", "chha", "xa", "ho", "hoina", "ko", "ma", "lai", "le", "ra", "ani", "kati", "kasto", "kaha", "kahile", "kina", "ke", "yo", "tyo", "gara", "garnu", "garnus", "gari", "garideu", "gardeu", "khola", "kholnu", "kholdeu", "banda", "pathau", "pathaideu", "bhana", "bhanna", "aile", "aja", "bholi", "na", "ta", "euta", "sakiyo", "bhayo", "sanga", "bata", "herna", "deu"]
        let theirs: Set = ["the", "a", "an", "is", "are", "it", "to", "in", "on", "of", "and", "my", "your", "you", "i", "me", "what", "how", "until", "then", "this", "that", "for", "with", "can", "do"]
        let w = words(t); return w.filter(ours.contains).count > w.filter(theirs.contains).count
    }
    static func declined(_ t: String) -> Bool { ["no", "nope"].contains(words(t).first { !hums.contains($0) } ?? "") }
    /// What Claude can't hear for itself, so it can tell a request from talk in the room.
    static func setting(_ h: Heard, gap: Double?) -> String { place(h, gap) + (h.doubt.isEmpty ? "" : " (least sure of: \(h.doubt.suffix(4).joined(separator: ", ")))") }
    private static func place(_ h: Heard, _ gap: Double?) -> String {
        if h.first { return " (said right after calling you)" }
        if h.named { return " (they said your name)" }
        let sure = h.nepali ? h.neSure : h.enSure
        return " (no name said\(gap.map { $0 < 600 ? ", \(Int($0))s after you last spoke" : "" } ?? "")\(sure > 0 && sure < 0.75 ? ", heard unclearly" : ""))"
    }
    static func hasUrgent(_ heard: String, saying: String) -> Bool { words(withoutEcho(heard, saying: saying)).contains(where: urgent.contains) }
    enum Kind { case nothing, nod, cutIn }
    static func judge(_ heard: String, saying: String) -> Kind {
        let t = withoutEcho(heard, saying: saying), w = words(t)
        if w.isEmpty { return .nothing }; if goodbye(t) != nil { return .cutIn }; if isNod(t) { return .nod }
        return w.contains(where: urgent.contains) || w.filter({ !nods.contains($0) }).count >= 2 ? .cutIn : .nothing
    }
}
