import Foundation
import Yams

/// Roadmap on the iPad and iPhone (Dec 2026, the laptop's desktop/src/claude/roadmap.ts and backend ideas.rs): the Ideas list is also
/// the one list of everything the user asked for. An idea with a `status` is an ask, tracked to the end by whichever Claude works on it:
/// who has it (`owner`), the next step, the question only the user can answer (`waits`) and the answer (`answer`, on the day
/// `answered`), the day a "later" comes back (`due`), the branch. These keys ride in `Idea.extra` as written, so the iPad keeps what
/// it doesn't change; a change here rewrites only those keys and stamps `edited`, and Shipped ticks the ask done as on the laptop.
public enum Roadmap {
    /// the keys of an ask, in the order the laptop writes them (ideas.rs ASK_KEYS)
    /// (why, rule: a suggestion's reason and, for a change to how Claude works, the file it changes; Dec 10)
    public static let keys = ["status", "owner", "next", "waits", "due", "branch", "answer", "answered", "ref", "ship", "why", "rule"]
    public static let statuses = ["asked", "building", "built", "waiting", "later", "shipped", "parked", "suggested"]
    /// the sections, most pressing first (roadmap.ts ASK_STATUS)
    public static let order = ["waiting", "asked", "building", "built", "later", "parked"]
    public static let word: [String: String] = [
        "waiting": "Waits on you", "asked": "Nobody on it", "building": "Being built", "built": "Built, ships by itself",
        "later": "Later", "parked": "Parked", "shipped": "Shipped", "suggested": "Suggested",
    ]
    public static let line: [String: String] = [
        "waiting": "Only you can answer these", "asked": "Asked, and nobody has it yet", "building": "A thread is on it",
        "built": "Done and tested: each ships by itself, nothing for you to do", "later": "Each comes back on its day", "parked": "Set aside by you",
    ]

    /// one of an ask's keys as plain text (nil when not there or empty)
    public static func get(_ x: Idea, _ key: String) -> String? {
        guard let e = x.extra.first(where: { $0.key == key }) else { return nil }
        let v: String
        if let s = (try? Yams.load(yaml: e.yaml)) as? String { v = s } else if let d = (try? Yams.load(yaml: e.yaml)) as? Date {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC"); v = f.string(from: d)
        } else { v = e.yaml }
        let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
    public static func status(_ x: Idea) -> String? { get(x, "status").flatMap { statuses.contains($0) ? $0 : nil } }
    /// who added it (roadmap.ts addedByClaude): a Claude (a thread's ref, or `from` a Claude: Duet, the panel) or the user himself
    public static func addedByClaude(_ x: Idea) -> Bool {
        get(x, "ref") != nil || (x.from ?? "").range(of: "claude|duet|panel", options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// the row's "added by" words, with the day it was added
    public static func addedLine(_ x: Idea) -> String { (addedByClaude(x) ? "Added by Claude" : "Added by you") + (x.added.map { " \($0)" } ?? "") }
    /// an open ask: a status, not shipped, not ticked done, not a repeat shown under another idea
    public static func isAsk(_ x: Idea) -> Bool { guard let s = status(x) else { return false }; return s != "shipped" && s != "suggested" && x.done == nil && x.sameAs == nil }
    /// a suggestion from the daily self-improvement run (Dec 10, roadmap.ts isSuggested) waiting on his Accept or Not now: shown on
    /// its own, never among his asks or ideas; Accept makes it an ask, Not now parks it
    public static func isSuggested(_ x: Idea) -> Bool { status(x) == "suggested" && x.done == nil && x.sameAs == nil }
    /// where a suggested rule change goes, in his words (the laptop's RunSuggestions.tsx)
    public static func ruleWord(_ r: String) -> String {
        ["memory": "Project memory", "nexus CLAUDE.md": "Laptop CLAUDE.md", "nexus-mobile CLAUDE.md": "iPad CLAUDE.md",
         "project instructions": "Project instructions", "loop": "The daily run's checks"][r] ?? r
    }

    /// where an ask stands today: a later whose day came (or with no day), or a build nobody owns, is nobody's
    public static func standing(_ x: Idea, today: String) -> String {
        let s = status(x) ?? "asked"
        if s == "later", (get(x, "due") ?? "") <= today { return "asked" }
        if s == "building", get(x, "owner") == nil { return "asked" }
        return s
    }

    public struct Section: Equatable, Sendable, Identifiable {
        public var key: String; public var title: String; public var line: String; public var asks: [Idea]
        public var id: String { key }
    }
    /// owner unclear (Dec 8, his "an owner unclear thing as well as you or me"): nobody knows yet whose it is, so it comes first
    /// until he picks Claude or Me (roadmap.ts's Needs you); a parked one stays parked
    public static func unclear(_ x: Idea) -> Bool { x.who == "unclear" && status(x) != "parked" }
    /// the open asks by where they stand, each section in the list's order (Owner unclear first); empty sections left out
    public static func sections(_ items: [Idea], today: String) -> [Section] {
        let all = items.filter(isAsk)
        let mixed: [Idea] = all.filter(unclear)
        let open = all.filter { !unclear($0) }
        var out: [Section] = []
        if !mixed.isEmpty { out.append(Section(key: "unclear", title: "Owner unclear", line: "Nobody knows yet whose it is: pick Claude or Me", asks: mixed)) }
        for k in order {
            let a: [Idea] = open.filter { standing($0, today: today) == k }
            if !a.isEmpty { out.append(Section(key: k, title: word[k] ?? k, line: line[k] ?? "", asks: a)) }
        }
        return out
    }
    /// "6 open asks: 1 waits on you, 2 with nobody on them, 1 built, shipping by itself" (roadmap.ts's line)
    public static func countLine(_ items: [Idea], today: String) -> String {
        let open = items.filter(isAsk)
        if open.isEmpty { return "No open asks" }
        var by: [String: Int] = [:]
        for x in open { by[unclear(x) ? "unclear" : standing(x, today: today), default: 0] += 1 }
        let u: Int = by["unclear"] ?? 0
        let w: Int = by["waiting"] ?? 0
        let a: Int = by["asked"] ?? 0
        let b: Int = by["built"] ?? 0
        var bits: [String] = []
        if u > 0 { bits.append("\(u) owner unclear") }
        if w > 0 { bits.append(w == 1 ? "1 waits on you" : "\(w) wait on you") }
        if a > 0 { bits.append(a == 1 ? "1 with nobody on it" : "\(a) with nobody on them") }
        if b > 0 { bits.append(b == 1 ? "1 built, shipping by itself" : "\(b) built, shipping by themselves") }
        let head: String = open.count == 1 ? "1 open ask" : "\(open.count) open asks"
        return bits.isEmpty ? head : head + ": " + bits.joined(separator: ", ")
    }

    /// Sets an ask's keys on one idea (nil or "" takes a key away), in the laptop's order after the other kept keys; `edited` stamped.
    /// Shipped ticks it done today; a status off shipped un-ticks it. The same list when nothing changes.
    public static func set(_ items: [Idea], _ id: String, _ values: [String: String?], today: String, now: String?) -> [Idea] {
        Ideas.change(items, id, now: now) { y in
            var changed = false
            for (k, v) in values where keys.contains(k) {
                let t = v?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if k == "status", !t.isEmpty, !statuses.contains(t) { continue }
                let had = y.extra.firstIndex(where: { $0.key == k })
                if t.isEmpty { if let i = had { y.extra.remove(at: i); changed = true }; continue }
                let yaml = Ideas.scalar(t)
                if let i = had { if y.extra[i].yaml != yaml { y.extra[i].yaml = yaml; changed = true } }
                else { y.extra.append(.init(key: k, yaml: yaml)); changed = true }
            }
            if changed {
                // the ask's keys together, in the laptop's order, after the user's own
                let own = y.extra.filter { !keys.contains($0.key) }
                let ask = keys.compactMap { k in y.extra.first(where: { $0.key == k }) }
                y.extra = own + ask
            }
            if let s = values["status"] ?? nil {
                if s == "shipped", y.done == nil { y.done = today; changed = true }
                else if s != "shipped", statuses.contains(s), y.done != nil, status(y) == s { y.done = nil; changed = true }
            }
            return changed
        }
    }
    /// his answer to the question waiting on him: kept on the ask with the day, where the thread on it reads it; the ask goes back to
    /// that thread, or to nobody (roadmap.ts answerAsk)
    public static func answer(_ items: [Idea], _ id: String, _ text: String, today: String, now: String?) -> [Idea] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let x = items.first(where: { $0.id == id }) else { return items }
        return set(items, id, ["answer": t, "answered": today, "status": get(x, "owner") == nil ? "asked" : "building"], today: today, now: now)
    }
}
