import Foundation

/// How a sentence should feel. Claude marks it, the voice and the face follow. No mark means Dora's normal voice.
enum Feeling: String, CaseIterable {
    case calm, happy, excited, playful, gentle
    /// Small differences on purpose: a big change in speed or loudness sounds like acting.
    var speed: Double { switch self { case .excited: return 1.07; case .happy, .playful: return 1.03; case .gentle: return 0.92; case .calm: return 1 } }
    var loud: Float { self == .gentle ? 0.85 : 1 }
    /// Little human sounds, as the voice engine names them.
    static let sounds = ["laugh": "[laughter]", "sigh": "[sigh]", "oh": "[surprise-oh]", "wow": "[surprise-wa]", "mm": "[confirmation-en]"]
    private static let mark = try! NSRegularExpression(pattern: #"\[(calm|happy|excited|playful|gentle|laugh|sigh|oh|wow|mm)\]\s*"#, options: .caseInsensitive)

    /// The words without any marks, for the bubble and the log.
    static func plain(_ t: String) -> String { mark.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
    /// The part of a reply that is ready to be read: up to its closing tag, or to a mark that is still being written.
    static func ready(_ t: String) -> String {
        var from = t.startIndex
        while let i = t[from...].firstIndex(of: "[") {
            guard let e = t[i...].firstIndex(of: "]"), mark.firstMatch(in: String(t[i...e]), range: NSRange(location: 0, length: t[i...e].utf16.count)) != nil else { return String(t[..<i]) }
            from = t.index(after: e)
        }
        return t
    }
    /// Splits a reply where the feeling changes. At most one sound is kept, because more quickly becomes silly.
    static func parts(_ t: String, from start: Feeling) -> [(feeling: Feeling, sound: String?, text: String)] {
        var out: [(feeling: Feeling, sound: String?, text: String)] = [], now = start, sound: String?, at = t.startIndex
        func close(_ end: String.Index) { let s = String(t[at..<end]); if s.contains(where: { $0.isLetter || $0.isNumber }) { out.append((now, sound, s)); sound = nil } }
        for m in mark.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
            let r = Range(m.range, in: t)!, name = t[Range(m.range(at: 1), in: t)!].lowercased()
            close(r.lowerBound); at = r.upperBound
            if let f = Feeling(rawValue: name) { now = f } else if let s = sounds[name] { sound = s }
        }
        close(t.endIndex); if let s = sound, let l = out.indices.last { out[l].text += " " + s } // a laugh at the very end
        return out
    }
}
