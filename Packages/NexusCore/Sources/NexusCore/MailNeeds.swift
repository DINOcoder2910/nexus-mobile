import Foundation

/// Mail with nothing open: "Needs you" (Dec 23 2026, the laptop's NeedsMail.tsx). What waits on him in his mail: replies he owes, the
/// longest wait first, deadlines, the people he waits on, and drafts to finish; and the same mail as time, who has waited left of now
/// and what is due right of it. The time sums are the laptop's `needstime.ts`, on the same cases (nexus dev/shared/mail-needs).
public enum MailNeeds {
    // MARK: the time sums (needstime.ts)

    static let day = 86_400_000.0

    /// "20 minutes", "3 hours", "2 days", "5 weeks" (times in ms)
    public static func waited(_ at: Double, now: Double) -> String {
        if at <= 0 { return "" }
        func n(_ v: Int, _ w: String) -> String { "\(v) \(w)\(v == 1 ? "" : "s")" }
        let m = max(1, Int(((now - at) / 60_000).rounded(.down)))
        if m < 60 { return n(m, "minute") }
        if m < 1440 { return n(m / 60, "hour") }
        let d = m / 1440
        return d < 14 ? n(d, "day") : n(d / 7, "week")
    }

    static let week = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    private static func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    /// the day a mail's own words mean ("friday", "12 dec", "tomorrow"), counted from the day it was written
    public static func dueFrom(_ hint: String?, at: Double) -> String? {
        guard let hint, !hint.isEmpty, at > 0 else { return nil }
        let w = hint.lowercased()
        let base = Date(timeIntervalSince1970: at / 1000)
        let from = Days.iso(base)
        if has(w, "^[0-9]{4}-[0-9]{2}-[0-9]{2}$") { return w }
        if has(w, "\\btoday\\b") { return from }
        if has(w, "\\btomorrow\\b") { return Days.add(from, 1) }
        var n = 0
        if let r = w.range(of: "\\b[0-9]{1,2}\\b", options: .regularExpression) { n = Int(w[r]) ?? 0 }
        if n > 0, let mo = months.firstIndex(where: { has(w, "\\b" + $0) }) {
            let y = Days.calendar.component(.year, from: base)
            func on(_ year: Int) -> Date? { Days.calendar.date(from: DateComponents(year: year, month: mo + 1, day: n)) }
            guard let d = on(y) else { return nil }
            let long = d.timeIntervalSince(base) < -60 * 86_400
            return (long ? on(y + 1) : d).map { Days.iso($0) }
        }
        guard n == 0, let wd = week.firstIndex(where: { has(w, "\\b" + $0) }) else { return nil }
        let on = (wd - Days.weekday(from) + 7) % 7
        return Days.add(from, on == 0 ? 7 : on)
    }

    /// The line's scale, in % of its width: now at the right end when all of it is behind, at the left when all is ahead. Near now is
    /// wide and a week is the end of it.
    public struct Line: Equatable, Sendable {
        let zero: Double
        let left: Double
        let right: Double
        public init(past: Bool, ahead: Bool) {
            if past && ahead { zero = 52; left = 46; right = 42 } else if past { zero = 92; left = 86; right = 0 } else { zero = 6; left = 0; right = 86 }
        }
        /// `d` days from now
        public func x(_ d: Double) -> Double {
            let far = min(1, log2(1 + abs(d)) / 3)
            return zero + (d < 0 ? -left * far : right * far)
        }
        public func time(_ at: Double, now: Double) -> Double { x(min(0, (at - now) / MailNeeds.day)) }
        public func day(_ iso: String, today: String) -> Double { x(Double(max(0, Days.between(today, iso)))) }
    }

    public struct Place<T> {
        public let x: Double
        public var items: [T]
    }
    /// those that would sit on each other share a place, in order
    public static func clusters<T>(_ all: [(x: Double, item: T)], gap: Double = 7) -> [Place<T>] {
        var out: [Place<T>] = []
        let inOrder = all.enumerated().sorted { a, b in a.element.x == b.element.x ? a.offset < b.offset : a.element.x < b.element.x }
        for (_, e) in inOrder {
            if let last = out.last, e.x - last.x < gap { out[out.count - 1].items.append(e.item) } else { out.append(Place(x: e.x, items: [e.item])) }
        }
        return out
    }

    // MARK: what needs him

    public enum Kind: String, CaseIterable, Sendable {
        case reply, due, wait, draft
        public var title: String {
            switch self {
            case .reply: return "Waiting for your reply"
            case .due: return "Due"
            case .wait: return "You are waiting on"
            case .draft: return "Drafts to finish"
            }
        }
    }

    public struct Need: Identifiable, Equatable {
        public var id: String { kind.rawValue + ":" + row.id }
        public var kind: Kind
        public var row: MailBox.Row
        /// its day (YYYY-MM-DD), or the mail's own words for one
        public var due: String?
        public var hint: String?
        public init(kind: Kind, row: MailBox.Row, due: String? = nil, hint: String? = nil) {
            self.kind = kind; self.row = row; self.due = due; self.hint = hint
        }
    }

    /// The lists Mail keeps, as they come: the Needs reply label, the Deadline label, Waiting on them with Remind me if no reply, Drafts, the Inbox.
    public struct Lists {
        public var flagged: [MailBox.Row] = []
        public var due: [MailBox.Row] = []
        public var waiting: [MailBox.Row] = []
        public var drafts: [MailBox.Row] = []
        public var inbox: [MailBox.Row] = []
        public init() {}
    }

    /// Duet's label for deadlines and for the people he waits on, by its name ("deadline", "waiting on them")
    public static func label(_ s: MailBox.Status, _ name: String) -> String? {
        s.duetLabels.first { MailBox.duetName($0.name).lowercased() == name }?.id
    }
    /// the list a "3 more" opens
    public static func view(_ k: Kind, _ s: MailBox.Status) -> String {
        switch k {
        case .reply: return "flagged"
        case .due: return label(s, "deadline").map { "label:" + $0 } ?? "inbox"
        case .wait: return label(s, "waiting on them").map { "label:" + $0 } ?? "snoozed"
        case .draft: return "drafts"
        }
    }

    private static func dates(_ r: MailBox.Read) -> [String] { r.suggestions.filter { $0.what == "task" || $0.what == "date" }.compactMap(\.due) }

    /// a day Claude read in the mail: the first still ahead, else the last
    static func dated(_ read: MailBox.Read?, today: String) -> String? {
        guard let read else { return nil }
        var days = dates(read)
        var rest = Substring(read.summary)
        while let r = rest.range(of: "\\b[0-9]{4}-[0-9]{2}-[0-9]{2}\\b", options: .regularExpression) {
            days.append(String(rest[r]))
            rest = rest[r.upperBound...]
        }
        days.sort()
        return days.first { $0 >= today } ?? days.last
    }

    /// A draft left this many days, or with nothing in it, isn't waiting to be finished: Drafts keeps it, Needs you only counts it (Dec 28
    /// 2026, the laptop's NeedsMail.tsx `toFinish`: six drafts to no one, up to 124 weeks old, were all it had to say to him).
    public static let draftDays = 30.0
    /// what the laptop calls the reader of a draft that has none yet
    public static func nobody(_ r: MailBox.Row) -> Bool { r.from.isEmpty || r.from == "(no one yet)" }
    public static func toFinish(_ r: MailBox.Row, now: Double) -> Bool {
        let blank = nobody(r) && (r.subject.isEmpty || r.subject == "(no subject)") && r.snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return now - r.at < draftDays * day && !blank
    }
    /// how many drafts are only counted, and the words for it
    public static func older(_ l: Lists, now: Double) -> Int { Set(l.drafts.filter { !toFinish($0, now: now) }.map(\.id)).count }
    public static func olderWords(_ n: Int) -> String { n == 1 ? "One older or empty draft" : "\(n) older or empty drafts" }

    /// A mail shows once, under the first thing it needs; a deadline whose reply he owes keeps its date in that row.
    public static func gather(_ l: Lists, reads: [String: MailBox.Read], today: String, now: Double) -> [Need] {
        var seen = Set<String>()
        var out: [Need] = []
        for r in l.flagged where seen.insert(r.id).inserted { out.append(Need(kind: .reply, row: r, due: dated(reads[r.id], today: today))) }
        let found = l.inbox.filter { r in reads[r.id].map { dates($0).contains { $0 >= today } } ?? false }
        for r in l.due + found where seen.insert(r.id).inserted {
            let by = dated(reads[r.id], today: today)
            let hint = by == nil ? MailBox.deadlineHint(r.subject + " " + r.snippet) : nil
            out.append(Need(kind: .due, row: r, due: by ?? dueFrom(hint, at: r.at), hint: hint))
        }
        for r in l.waiting where seen.insert(r.id).inserted { out.append(Need(kind: .wait, row: r)) }
        var kept = Set<String>()
        for r in l.drafts where toFinish(r, now: now) && kept.insert(r.id).inserted { out.append(Need(kind: .draft, row: r)) }
        return sorted(out)
    }

    /// by kind; deadlines by their day (those without one last), the rest the longest first
    public static func sorted(_ all: [Need]) -> [Need] {
        Kind.allCases.flatMap { k in
            all.filter { $0.kind == k }.sorted { a, b in
                let x = a.due ?? "9999", y = b.due ?? "9999"
                if k == .due && x != y { return x < y }
                return a.row.at < b.row.at
            }
        }
    }

    /// Gmail's row speaks of the newest message, his own or a draft too: what counts is when they last wrote (a reply he owes), or when
    /// he last wrote and to whom (one he waits on).
    public static func turn(_ n: Need, in c: MailBox.Conversation) -> Need {
        let his = n.kind == .wait
        guard n.kind == .reply || his, let m = c.messages.last(where: { !$0.draft && $0.mine == his }) else { return n }
        var out = n
        out.row.at = m.at
        if his, let to = MailBox.addresses(m.to).first { out.row.from = MailBox.name(to) }
        return out
    }

    /// The sentence: how many wait and the longest wait, the next deadline, the drafts.
    public static func says(_ needs: [Need], today: String, now: Double) -> String {
        let replies = needs.filter { $0.kind == .reply }, due = needs.filter { $0.kind == .due }
        let drafts = needs.filter { $0.kind == .draft }.count
        var out: [String] = []
        if let first = replies.first {
            let long = waited(first.row.at, now: now), one = replies.count == 1
            let who = one ? "One person is" : "\(replies.count) people are"
            out.append("\(who) waiting for your reply" + (long.isEmpty ? "" : ", \(one ? "for" : "the longest for") \(long)") + ".")
        }
        if !due.isEmpty {
            let one = due.count == 1
            let next = due.first { ($0.due ?? "") >= today }?.due
            out.append((one ? "One deadline" : "\(due.count) deadlines") + (next.map { ", \(one ? "on" : "the next on") \(Days.label($0))" } ?? "") + ".")
        }
        if !replies.isEmpty && drafts > 0 { out.append(drafts == 1 ? "One draft to finish." : "\(drafts) drafts to finish.") }
        if out.isEmpty { return drafts > 0 ? "No one is waiting for you. There is something to finish." : "No one is waiting for you." }
        return out.joined(separator: " ")
    }

    /// The same in a few words, for the iPhone's one line over the list: "3 waiting, next due Fri". Empty when nothing needs him.
    public static func brief(_ needs: [Need], today: String) -> String {
        func count(_ k: Kind) -> Int { needs.filter { $0.kind == k }.count }
        let replies = count(.reply), due = count(.due), waits = count(.wait), drafts = count(.draft)
        var out: [String] = []
        if replies > 0 { out.append("\(replies) waiting") }
        if let next = needs.first(where: { $0.kind == .due && ($0.due ?? "") >= today })?.due {
            let r = Days.relative(next, today: today)
            out.append((due > 1 ? "next due " : "due ") + (r == "Today" || r == "Tomorrow" ? r.lowercased() : r))
        } else if due > 0 { out.append(due == 1 ? "1 deadline" : "\(due) deadlines") }
        if out.isEmpty && drafts > 0 { out.append(drafts == 1 ? "1 draft to finish" : "\(drafts) drafts to finish") }
        if out.isEmpty && waits > 0 { out.append("you wait on \(waits)") }
        return out.joined(separator: ", ")
    }

    /// what stands at the right of a row: how long they have waited, or its day
    public static func side(_ n: Need, today: String, now: Double) -> String {
        if n.kind == .due { return n.due.map { Days.label($0) } ?? n.hint.map { "by " + $0 } ?? "" }
        let w = waited(n.row.at, now: now)
        guard n.kind == .reply, let d = n.due, d >= today else { return w }
        return w + ", due " + Days.label(d)
    }

    /// the days Claude writes as YYYY-MM-DD in a line, the way Nexus shows them
    public static func friendly(_ text: String) -> String {
        var out = "", rest = Substring(text)
        while let r = rest.range(of: "\\b[0-9]{4}-[0-9]{2}-[0-9]{2}\\b", options: .regularExpression) {
            out += rest[..<r.lowerBound] + Days.label(String(rest[r]))
            rest = rest[r.upperBound...]
        }
        return out + rest
    }

    /// Make a task's line: "Reply to <who>: <subject> by <day>"
    public static func taskLine(_ n: Need) -> String {
        let by = n.due.map { Days.label($0) } ?? n.hint
        return "Reply to \(n.row.from): \(n.row.subject)" + (by.map { " by " + $0 } ?? "")
    }

    // MARK: the list's head

    /// Which `count` of the Inbox's tabs stay on its one line, in their own order (the laptop's `fitTabs`): the one he is on, the first
    /// two, those with something new, then the rest. The others are under More.
    public static func headTabs(_ ids: [String], on: String, unread: (String) -> Int, count: Int) -> [String] {
        func rank(_ id: String, _ i: Int) -> Int { id == on ? 0 : i < 2 ? 1 : unread(id) > 0 ? 2 : 3 }
        let ranked = ids.enumerated().map { (i: $0.offset, id: $0.element, r: rank($0.element, $0.offset)) }
        let kept = ranked.sorted { a, b in a.r == b.r ? a.i < b.i : a.r < b.r }.prefix(count).map(\.id)
        return ids.filter { kept.contains($0) }
    }
}
