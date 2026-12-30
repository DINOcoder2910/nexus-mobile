import Foundation

/// Settings' find field (Dec 11 2026, the laptop's settingsFind.ts, Roadmap iwm6tf81): every word typed must be among a section's
/// words, small words ("the", "my") are skipped, and when nothing matches as written a second pass forgives a typo ("notifcation",
/// "calender"): one letter off for words of 4 to 7 letters, two from 8, against a word or the start of one.
public enum SettingsFind {
    /// One of Settings' sections: its key, its name as ⌘K lists it, and the words the find field finds it by.
    public struct Section: Sendable, Equatable {
        public let key: String
        public let name: String
        public let words: String
    }
    /// Settings' sections, in the order SettingsView checks them (each one's words differ, so a section is found by its words).
    /// ⌘K's settings + Tab (Dec 19 2026, the laptop's Ctrl K and Alt+Space) lists them by the same find.
    public static let sections: [Section] = [
        .init(key: "actions", name: "Your actions (History)", words: "actions undo history what i did done hard ticked"),
        .init(key: "smarthome", name: "Smart home", words: "smart home lights light wipro tuya smart life alexa echo wake-up wake schedule bulb"),
        .init(key: "folder", name: "Data folder", words: "data folder files workstreams tasks sample read"),
        .init(key: "shortcuts", name: "Shortcuts", words: "shortcuts keys keyboard gestures conflicts"),
        .init(key: "homeicons", name: "Home screen icons", words: "home screen icons icon app apps place open"),
        .init(key: "notes", name: "Notes", words: "notes notebooks pencil writing handwriting"),
        .init(key: "look", name: "Look", words: "look appearance layout normal compact density spacing tighter glass liquid frosted blur see through translucent"),
        .init(key: "sync", name: "Sync", words: "sync hub g14 download upload backup"),
        .init(key: "laptop", name: "Laptop", words: "laptop duo computer"),
        .init(key: "calendar", name: "Calendar", words: "calendar events google outlook"),
        .init(key: "reminders", name: "Reminders", words: "reminders notifications alerts nudges"),
        .init(key: "share", name: "Share", words: "share sheet send"),
        .init(key: "claude", name: "Claude", words: "claude ai model key api memory remembers remember forget facts engine engines dictation ollama runs"),
        .init(key: "voice", name: "My writing voice", words: "my writing voice tone tones formal casual school sound human like me emails"),
        .init(key: "duet", name: "What Claude did", words: "claude duet changes undo changed"),
        .init(key: "usage", name: "Usage", words: "usage tokens cost spend limit"),
        .init(key: "chat", name: "Claude chat", words: "claude chat conversation"),
        .init(key: "tutor", name: "Tutor", words: "tutor study textbooks"),
        .init(key: "recordings", name: "Recordings", words: "recordings microphone audio transcripts meetings record"),
        .init(key: "live", name: "Live Activities", words: "live activity activities lock screen dynamic island timer"),
        .init(key: "widgets", name: "Widgets", words: "widgets home screen"),
        .init(key: "about", name: "About", words: "about version day starts midnight hour install expires reinstall sideloadly"),
    ]
    /// a section's name by its key
    public static func name(of key: String) -> String { sections.first { $0.key == key }?.name ?? "Settings" }
    /// a section's words by its key
    public static func words(of key: String) -> String { sections.first { $0.key == key }?.words ?? "" }
    /// the sections a query finds, the way the find field shows them (all of them for no words)
    public static func found(_ q: String) -> [Section] {
        let on = shown(q, sections.map(\.words))
        return sections.indices.filter { on[$0] }.map { sections[$0] }
    }
    /// the few sections ⌘K's plain search shows among everything else (Dec 24 2026, the laptop's Ctrl K `namedSettings`): every word
    /// typed starts one of the section's words, and no typo is guessed at, so an ordinary word brings no noise
    public static func named(_ q: String, limit: Int = 3) -> [Section] {
        let ws = words(q)
        if q.count < 3 || ws.isEmpty { return [] }
        let hits = sections.filter { s in
            let toks = words(s.name) + s.words.split(separator: " ").map(String.init)
            return ws.allSatisfy { w in toks.contains { $0.hasPrefix(w) } }
        }
        return Array(hits.prefix(limit))
    }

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
