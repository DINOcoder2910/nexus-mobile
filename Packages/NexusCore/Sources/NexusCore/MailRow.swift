import Foundation

// What Mail's lists and rows say (the laptop's Mail.tsx as redrawn, Dec 28 2026).

extension MailBox {
    /// The one label that matters on a row.
    public struct Mark: Equatable, Sendable {
        public enum Kind: String, Sendable { case reply, due, wait, add, own }
        public var kind: Kind
        public var word: String
        public init(_ kind: Kind, _ word: String) { self.kind = kind; self.word = word }
    }

    /// An answer owed, a day it is due, someone he waits on, what Claude found to add, else his own label (the laptop's rowMark, in its
    /// order). `here` is the list being shown ("" in a search), whose own label says nothing on its rows.
    public static func mark(_ r: Row, _ s: Status, here: String, today: String, read: Read?) -> Mark? {
        func duet(_ name: String) -> String? { s.duetLabels.first { $0.name.lowercased() == name }?.id }
        func has(_ id: String?) -> Bool { id.map { r.labels.contains($0) && here != "label:" + $0 } ?? false }

        if here != "flagged", has(s.flagId) { return Mark(.reply, s.flagLabel) }
        let suggestions = read?.suggestions ?? []
        let days = suggestions.filter { $0.what == "task" || $0.what == "date" }.compactMap(\.due).filter { $0 >= today }
        if let due = days.min() { return Mark(.due, "Due " + dueWord(due, today: today)) }
        if has(duet("deadline")) { return Mark(.due, "Deadline") }
        if has(duet("waiting on them")) { return Mark(.wait, "Waiting") }
        if !suggestions.isEmpty { return Mark(.add, "\(suggestions.count) to add") }
        // (Needs reply in its own list, and Duet's bare parent label, are no labels of his)
        let own = (s.labels.map { ($0.id, $0.name) } + s.duetLabels.map { ($0.id, $0.name) })
            .first { has($0.0) && $0.0 != s.flagId && $0.1.lowercased() != "duet" }
        return own.map { Mark(.own, $0.1.split(separator: "/").last.map(String.init) ?? $0.1) }
    }

    /// today, tomorrow, Thu, then 14 Jan
    static func dueWord(_ due: String, today: String) -> String {
        switch Days.between(today, due) {
        case 0: return "today"
        case 1: return "tomorrow"
        case ..<7: return Days.shortDay(due)
        default: return String(Days.label(due).drop { $0 != " " }.dropFirst())
        }
    }

    /// A list's day bands, on the first row of each: Today, Yesterday, This week, Earlier. Only over a list in the order it came
    /// (Snoozed and Scheduled go by when they come back or leave), and only from three rows on.
    public static func bands(_ rows: [Row], in view: String, today: String) -> [String: String] {
        guard view != "snoozed", view != "outbox", rows.count > 2 else { return [:] }
        var out: [String: String] = [:]
        var last = ""
        for r in rows {
            let b = band(r.at, today: today)
            if b != last, !b.isEmpty { out[r.id] = b }
            last = b
        }
        return out
    }

    static func band(_ ms: Double, today: String) -> String {
        guard ms > 0 else { return "" }
        let n = Days.between(today, Days.iso(Date(timeIntervalSince1970: ms / 1000)))
        return n >= 0 ? "Today" : n == -1 ? "Yesterday" : n > -7 ? "This week" : "Earlier"
    }

    /// The lists as they stand in the left column, a gap between the groups: the Inbox with Claude's, the places, People, his labels.
    public static func groups(_ views: [ViewItem]) -> [[ViewItem]] {
        func group(_ v: ViewItem) -> Int { v.id == "inbox" || v.duet ? 0 : v.id == "people" ? 2 : v.id.hasPrefix("label:") ? 3 : 1 }
        return (0...3).map { n in views.filter { group($0) == n } }
    }

    /// Reply to all would reach someone Reply doesn't: another than the writer and him
    public static func reachesMore(_ m: Message, me: String) -> Bool {
        let everyone = Set((addresses(m.to) + addresses(m.cc)).map { address($0).lowercased() })
        let others = everyone.subtracting([me.lowercased(), m.fromAddr.lowercased(), ""])
        return m.mine ? others.count > 1 : !others.isEmpty
    }

    /// A draft's first words in the answer box: on one run, without the email it answers
    public static func firstWords(_ text: String) -> String {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .prefix { !$0.hasPrefix(">") }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
