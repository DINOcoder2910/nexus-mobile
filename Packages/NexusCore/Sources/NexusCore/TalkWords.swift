import Foundation

/// Talk to Claude's ears for its own words, the laptop's `desktop/src/voice/talkwords.ts`: what one stretch of speech (what was said
/// between two pauses) means. A send word counts only when it stands alone: the whole stretch ("Go."), or its last sentence ("…for
/// my IA? Go."). "I need to go to the shop" never sends.
public enum TalkWords {
    public static let sendWords = ["go", "send", "send it", "reply", "over"]

    public enum Said: Equatable {
        case words(String)
        case send(rest: String)
        case scratch
        case clear
        case stop
    }

    /// lower case, letters, digits and single spaces only
    public static func norm(_ s: String) -> String {
        let t = s.lowercased().replacingOccurrences(of: "[’']", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    static let lead = "^(?:(?:ok|okay|alright|all right|right|and|so|now|then|please|yeah|yes)\\s+)+"
    static let tail = "\\s+(?:please|now)$"
    static func bare(_ s: String) -> String {
        norm(s).replacingOccurrences(of: lead, with: "", options: .regularExpression)
            .replacingOccurrences(of: tail, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
    static let scratchWords: Set = ["scratch that", "delete that", "undo that", "remove that", "take that back"]
    static let clearWords: Set = ["start over", "clear that", "clear everything", "clear all", "clear it all"]
    static let stopWords: Set = ["stop listening", "stop talking", "stop talk mode", "stop talking mode", "talk mode off"]

    /// the sentences of a stretch, as the recogniser punctuated it
    public static func sentences(_ text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "[^.!?]+[.!?]*") else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range).trimmingCharacters(in: .whitespaces) }
            .filter { !norm($0).isEmpty }
    }

    /// what one stretch means: words for the message, or one of the commands
    public static func read(_ text: String, words: [String] = sendWords) -> Said {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = bare(t)
        if all.isEmpty { return .words("") }
        let send = Set(words.map(norm))
        if send.contains(all) { return .send(rest: "") }
        if scratchWords.contains(all) { return .scratch }
        if clearWords.contains(all) { return .clear }
        if stopWords.contains(all) { return .stop }
        let ss = sentences(t)
        if ss.count > 1, let last = ss.last, send.contains(bare(last)) { return .send(rest: ss.dropLast().joined(separator: " ")) }
        return .words(t)
    }

    /// the message: every stretch kept, in order, as one text
    public static func join(_ parts: [String]) -> String {
        parts.joined(separator: " ").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// an answer as it is read aloud: the prose without its markdown, code, links' addresses or tables
    public static func speakable(_ md: String) -> String {
        var s = md
        for (p, r) in [("```[\\s\\S]*?```", " "), ("(?m)^\\s*\\|.*\\|\\s*$", " "), ("!\\[[^\\]]*\\]\\([^)]*\\)", " "), ("\\[([^\\]]+)\\]\\([^)]*\\)", "$1"),
                       ("`([^`]*)`", "$1"), ("(?m)^#+\\s*", ""), ("(?m)^\\s*[-*+]\\s+", ""), ("(?m)^\\s*\\d+[.)]\\s+", ""), ("[*_~>#]", ""), ("\\s+", " ")] {
            s = s.replacingOccurrences(of: p, with: r, options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}
