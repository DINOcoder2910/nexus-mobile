import Foundation

/// Settings' find field (Dec 11 2026, the laptop's settingsFind.ts, Roadmap iwm6tf81): every word typed must be among a section's
/// words, small words ("the", "my") are skipped, and when nothing matches as written a second pass forgives a typo ("notifcation",
/// "calender"): one letter off for words of 4 to 7 letters, two from 8, against a word or the start of one.
public enum SettingsFind {
    static let stop: Set<String> = ["a", "an", "the", "in", "of", "to", "you", "your", "can", "my", "me", "i", "at", "on", "is", "it", "its",
                                    "and", "or", "for", "when", "with", "what", "after", "by", "as", "this", "that", "while", "from", "new", "be",
                                    "was", "own", "has", "about"]

    /// the find field's words: lower case, no "'s", no small words
    public static func words(_ q: String) -> [String] {
        let plain = q.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'s", with: "").replacingOccurrences(of: "'", with: "")
        return plain.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init).filter { !stop.contains($0) }
    }

    /// which of the sections (each given by its words) the query shows: all of them for an empty query; as written first, and
    /// forgiving a typo only when that finds none
    public static func shown(_ q: String, _ sections: [String]) -> [Bool] {
        let ws = words(q)
        if ws.isEmpty { return sections.map { _ in true } }
        let exact = sections.map { s in ws.allSatisfy { s.contains($0) } }
        if exact.contains(true) { return exact }
        return sections.map { s in
            let toks = s.split(separator: " ").map(String.init)
            return ws.allSatisfy { w in s.contains(w) || near(w, toks) }
        }
    }

    static func near(_ w: String, _ toks: [String]) -> Bool {
        guard w.count >= 4 else { return false }
        let limit = w.count >= 8 ? 2 : 1
        return toks.contains { t in
            distance(w, t, limit) || (t.count > w.count && distance(w, String(t.prefix(w.count)), limit))
        }
    }

    /// edit distance at most `max`
    static func distance(_ a: String, _ b: String, _ limit: Int) -> Bool {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > limit { return false }
        if x.isEmpty { return y.count <= limit }
        var prev = Array(0...y.count)
        for i in 1...x.count {
            var cur = [i] + Array(repeating: 0, count: y.count)
            for j in stride(from: 1, through: y.count, by: 1) {
                let drop: Int = prev[j] + 1
                let add: Int = cur[j - 1] + 1
                let swap: Int = x[i - 1] == y[j - 1] ? prev[j - 1] : prev[j - 1] + 1
                cur[j] = Swift.min(drop, add, swap)
            }
            if cur.min()! > limit { return false }
            prev = cur
        }
        return prev[y.count] <= limit
    }
}
