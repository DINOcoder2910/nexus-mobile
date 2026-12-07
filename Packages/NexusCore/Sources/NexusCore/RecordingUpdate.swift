import Foundation

/// Claude's new notes for a filed recording, read again after its words or notes changed (`proposal-update.json` beside
/// `proposal.json`), as the laptop's read-again card shows them (nexus desktop/backend/src/recordings.rs `fresh_tasks`,
/// `fresh_waiting`; Recordings.tsx `UpdateCard`): which tasks and which promises are new since what was filed. Taking them is the
/// laptop's own `recordingUpdate` through the shared core.
public enum RecordingUpdate {
    public static let file = "proposal-update.json"

    /// Lowercased words only, one space between ("Do the sheet!" is "do the sheet").
    static func words(_ s: String) -> String {
        var out: [String] = []
        var word = ""
        for ch in s.lowercased() {
            if ch.isLetter || ch.isNumber {
                word.append(ch)
            } else if !word.isEmpty {
                out.append(word)
                word = ""
            }
        }
        if !word.isEmpty { out.append(word) }
        return out.joined(separator: " ")
    }

    /// The same words, or one holding the other when it is longer than 8 bytes.
    static func same(_ had: String, _ now: String) -> Bool {
        if had == now { return true }
        if had.utf8.count > 8 && now.contains(had) { return true }
        if now.utf8.count > 8 && had.contains(now) { return true }
        return false
    }

    /// The tasks in the new reading that weren't in the old one (their places in `new`'s `tasks`).
    public static func freshTasks(old: JSONValue, new: JSONValue) -> [Int] {
        var had: [String] = []
        for t in old["tasks"]?.array ?? [] { had.append(words(t["title"]?.string ?? "")) }
        var out: [Int] = []
        let list: [JSONValue] = new["tasks"]?.array ?? []
        for (i, t) in list.enumerated() {
            let n: String = words(t["title"]?.string ?? "")
            if n.isEmpty { continue }
            var known = false
            for h in had where same(h, n) { known = true }
            if !known { out.append(i) }
        }
        return out
    }

    /// What others promised in the new reading that the old one didn't have (their places in `new`'s `waiting`): the same person
    /// with the same words, or one holding the other.
    public static func freshWaiting(old: JSONValue, new: JSONValue) -> [Int] {
        func who(_ t: JSONValue) -> String { (t["who"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func key(_ t: JSONValue) -> String { words("\(t["who"]?.string ?? "") \(t["title"]?.string ?? "")") }
        var had: [(String, String)] = []
        for t in old["waiting"]?.array ?? [] { had.append((who(t), key(t))) }
        var out: [Int] = []
        let list: [JSONValue] = new["waiting"]?.array ?? []
        for (i, t) in list.enumerated() {
            let w: String = who(t)
            if w.isEmpty { continue }
            let n: String = key(t)
            var known = false
            for (hw, h) in had where hw == w && same(h, n) { known = true }
            if !known { out.append(i) }
        }
        return out
    }

    /// The summary changed in the new reading.
    public static func summaryChanged(old: JSONValue, new: JSONValue) -> Bool {
        (old["summary"]?.string ?? "") != (new["summary"]?.string ?? "")
    }

    /// The decisions in the new reading that the old one didn't have.
    public static func newlyDecided(old: JSONValue, new: JSONValue) -> [String] {
        var had: Set<String> = []
        for d in old["decisions"]?.array ?? [] { if let s = d.string { had.insert(s) } }
        var out: [String] = []
        for d in new["decisions"]?.array ?? [] {
            if let s = d.string, !had.contains(s) { out.append(s) }
        }
        return out
    }

    /// The Use button's words: "Use the new notes and add 2 tasks", "Use the new notes".
    public static func useLabel(_ n: Int) -> String {
        n == 0 ? "Use the new notes" : "Use the new notes and add \(n) task\(n == 1 ? "" : "s")"
    }
}
