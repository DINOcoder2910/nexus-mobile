import Foundation

/// Which events in the calendar were a meeting with someone (nexus desktop/backend/src/person.rs `Names::met_in`, keep the two the
/// same): stricter than finding a name in a title, so "Mom birthday ideas" is never a meeting with Mom.
public extension PersonPage {
    /// Words that make a title an occasion to meet someone, and the little words around them.
    private static let meetWords: Set<String> = ["meeting", "meet", "meetup", "call", "phone", "video", "facetime", "zoom", "chat", "catch",
        "catchup", "up", "check", "checkin", "in", "sync", "session", "1on1", "appointment", "appt", "lunch", "coffee", "dinner", "breakfast",
        "interview", "counselling", "counseling", "counsellor", "counselor", "tutoring", "tutor", "lesson", "visit", "see", "talk",
        "conference", "consultation", "review", "weekly", "monthly", "quick", "my", "the", "a", "our", "office"]
    private static let small: Set<String> = ["my", "the", "a", "our", "up", "in"]
    /// Words after "with …" that end the list of people.
    private static let meetStop: Set<String> = ["about", "re", "regarding", "on", "for", "at", "to", "in", "from", "before", "after", "over", "via", "the"]
    /// A sender of many people, never one person.
    private static let orgs: Set<String> = ["university", "college", "school", "admissions", "academy", "institute", "office", "department",
        "team", "club", "society", "foundation", "council", "newsletter", "noreply", "support"]

    private enum Tok { case word(String), join, stop }

    private static func tokens(_ title: String) -> [Tok] {
        var t = " " + title.lowercased().replacingOccurrences(of: "’", with: "'") + " "
        let swaps: [(String, String)] = [("one-on-one", " 1on1 "), ("1-on-1", " 1on1 "), ("1 on 1", " 1on1 "), ("1:1", " 1on1 "), ("1-1", " 1on1 "),
                                         ("w/", " with "), (" - ", " | "), (" – ", " | "), (" — ", " | ")]
        for (a, b) in swaps { t = t.replacingOccurrences(of: a, with: b) }
        var out: [Tok] = []
        var w = ""
        func flush() {
            let x = w.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            if !x.isEmpty { out.append(x == "and" ? .join : .word(x)) }
            w = ""
        }
        for c in t {
            if c.isLetter || c.isNumber || c == "'" { w.append(c); continue }
            flush()
            if ",&+/".contains(c) { out.append(.join) } else if ":|()[];@–—?!".contains(c) { out.append(.stop) }
        }
        flush()
        return out
    }

    /// Whether these words of a title are the person: whole words, one of their short names, never another title ("Ms Lopez" for
    /// Mr Lopez) nor an organisation.
    private static func isThem(_ names: [String], _ who: [String]) -> Bool {
        if who.contains(where: { orgs.contains($0) }) { return false }
        let titled = Set(who.filter { titles.contains($0) })
        let short = who.filter { !titles.contains($0) && $0.count > 1 }
        for n in names where !n.contains("@") {
            let w = nameWords(n), t = Set(words(n).filter { titles.contains($0) })
            if w.isEmpty || (!t.isEmpty && !titled.isEmpty && t.isDisjoint(with: titled)) { continue }
            if w.allSatisfy({ who.contains($0) }) { return true }
            if !short.isEmpty, short.count <= 2, short.allSatisfy({ w.contains($0) }) { return true }
        }
        return false
    }

    /// Whether an event's title names the person as someone met: after "with" ("Lunch with Ana and Mom"), as all that is left beside
    /// meeting words ("Mr Lopez 1:1", "Call Mom"), or as the whole title. Never a possessive, never a title that only holds the name.
    static func metIn(_ title: String, names: [String]) -> Bool {
        let toks = tokens(title)
        let known = Set(names.filter { !$0.contains("@") }.flatMap(nameWords))
        func ok(_ ws: [String], strict: Bool) -> Bool {
            if ws.isEmpty || ws.contains(where: { $0.hasSuffix("'s") || $0.hasSuffix("s'") }) { return false }
            if strict && !ws.allSatisfy({ titles.contains($0) || $0.count == 1 || known.contains($0) }) { return false }
            return isThem(names, ws)
        }
        for (i, t) in toks.enumerated() {
            guard case .word(let w) = t, w == "with" || w == "w" else { continue }
            var cur: [String] = []
            people: for t in toks[(i + 1)...] {
                switch t {
                case .word(let w):
                    if meetStop.contains(w) && !cur.isEmpty { break people }
                    cur.append(w)
                case .join:
                    if ok(cur, strict: false) { return true }
                    cur = []
                case .stop: break people
                }
            }
            if ok(cur, strict: false) { return true }
        }
        var parts: [[String]] = [[]]
        for t in toks { if case .word(let w) = t { parts[parts.count - 1].append(w) } else { parts.append([]) } }
        parts.removeAll { $0.isEmpty }
        let meeting = parts.contains { p in p.contains { meetWords.contains($0) && !small.contains($0) } }
        if !meeting && parts.count != 1 { return false }
        for p in parts where !p.contains("with") && !p.contains("w") {
            if ok(p.filter { !meetWords.contains($0) }, strict: true) { return true }
        }
        return false
    }

    /// Of the device's `events`, the ones over by `now` that were with the person: a title that says so, or a guest of a small one.
    static func past(_ events: [Meeting], names: [String], now: Date) -> [Int] {
        events.indices.filter { i in
            let e = events[i]
            guard e.start <= now else { return false }
            return metIn(e.title, names: names) || (e.people.count <= 12 && e.people.contains { matches(names, $0) })
        }
    }
}
