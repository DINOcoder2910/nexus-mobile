import Foundation

// Money › Messages › What works, and an idea's own part of it (nexus `desktop/src/income/Tried.tsx`, `whatistried.ts`): the next steps by
// day, the ideas being tried with what came of each, a test's versions with their companies, and the words they are said in.
extension MoneyTried {
    /// a moment on this device's clock: its day, and its time when one was written
    public struct Moment: Hashable, Comparable, Sendable {
        public var day = ""
        public var clock = ""

        public var isEmpty: Bool { day.isEmpty }
        public static func < (a: Moment, b: Moment) -> Bool { (a.day, a.clock) < (b.day, b.clock) }
        /// "Mon 7 Dec, 10:20"
        public var words: String { isEmpty ? "" : clock.isEmpty ? Days.label(day) : "\(Days.label(day)), \(clock)" }

        /// "2026-12-07T10:20", or the day alone
        public var stamp: String { clock.isEmpty ? day : "\(day)T\(clock)" }

        public init(day: String = "", clock: String = "") {
            self.day = day
            self.clock = clock
        }

        /// "2026-12-07T04:50:00.000Z", "…+05:30", or a day alone; a time with no zone is this device's own
        public init(_ text: String, zone: TimeZone = .current) {
            let day = String(text.prefix(10))
            guard Days.isIso(day) else { return }
            self.day = day
            let rest = Array(text.dropFirst(10))
            guard rest.count >= 6, rest[3] == ":", let h = Int(String(rest[1...2])), let m = Int(String(rest[4...5])), (0..<24).contains(h), (0..<60).contains(m) else { return }
            var minutes = h * 60 + m
            if let shift = Self.shift(String(rest[6...])) {
                minutes -= shift
                let utc = Double(Days.between("1970-01-01", day)) * 86400 + Double(minutes) * 60
                minutes += zone.secondsFromGMT(for: Date(timeIntervalSince1970: utc)) / 60
            }
            let whole = Int((Double(minutes) / 1440).rounded(.down))
            let left = minutes - whole * 1440
            self.day = Days.add(day, whole)
            clock = String(format: "%02d:%02d", left / 60, left % 60)
        }

        /// the minutes ahead of UTC a time's end says; nil when it says no zone
        private static func shift(_ end: String) -> Int? {
            if end.hasSuffix("Z") || end.hasSuffix("z") { return 0 }
            guard let i = end.lastIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
            let digits = end[end.index(after: i)...].filter(\.isNumber)
            guard digits.count == 4, let h = Int(digits.prefix(2)), let m = Int(digits.suffix(2)) else { return nil }
            return (h * 60 + m) * (end[i] == "-" ? -1 : 1)
        }
    }

    /// one thing to do on one day, and whose emails it is about
    public struct NextStep: Equatable, Sendable {
        public var what: String
        public var rows: [Row]
    }

    public struct NextDay: Equatable, Identifiable, Sendable {
        /// "Late", "Today", "Tomorrow", "Tue 15 Dec", "Any time"
        public var id: String
        public var steps: [NextStep]
        public var late: Bool { id == "Late" }
    }

    /// the next steps by day (everything late together, first), the same words once with every company they are for
    public func nextSteps(today: String) -> [NextDay] {
        func rank(_ r: Row) -> String { let d = r.email?.due ?? ""; return Days.isIso(d) ? d : "9999" }
        let order = Dictionary(emails.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list = rows.filter { !($0.email?.next ?? "").isEmpty }.sorted { (rank($0), order[$0.id] ?? 0) < (rank($1), order[$1.id] ?? 0) }
        var out: [NextDay] = []
        for r in list {
            guard let e = r.email else { continue }
            let word = Self.dayWord(e.due, today: today)
            if out.last?.id != word { out.append(NextDay(id: word, steps: [])) }
            let d = out.count - 1
            if let i = out[d].steps.firstIndex(where: { $0.what == e.next }) { out[d].steps[i].rows.append(r) } else { out[d].steps.append(NextStep(what: e.next, rows: [r])) }
        }
        return out
    }

    public static func dayWord(_ due: String, today: String) -> String {
        guard Days.isIso(due) else { return "Any time" }
        if due < today { return "Late" }
        return due == today ? "Today" : due == Days.add(today, 1) ? "Tomorrow" : Days.label(due)
    }

    /// an idea being tried, and what came of it so far: "5 sent, 1 good reply", else the newest thing noted on it
    public struct Trying: Equatable, Identifiable, Sendable {
        public var stream: MoneyMap.Stream
        public var line: String
        public var id: String { stream.id }
    }

    /// every open idea with anything tried: the ones companies were written to about first, then the last touched
    public func trying(_ streams: [MoneyMap.Stream]) -> [Trying] {
        let all: [(row: Trying, mails: Bool, last: String)] = streams.filter(\.open).compactMap { s in
            let mine = rows.filter { $0.stream == s.id }, notes = entries.filter { $0.stream == s.id }
            guard !mine.isEmpty || !notes.isEmpty else { return nil }
            let newest = notes.enumerated().sorted { ($1.element.day, $0.offset) < ($0.element.day, $1.offset) }.map(\.element)
            let mails = mine.filter { $0.email != nil }, sent = mails.filter { $0.back != .unsent }
            let line: String
            if !sent.isEmpty {
                line = "\(sent.count) sent, \(Self.good(sent.filter { $0.tone == .good }.count))"
            } else {
                line = newest.first { !$0.text.isEmpty }?.text ?? (mails.isEmpty ? MoneyIdeas.count(mine.count, "message") : "\(MoneyIdeas.count(mails.count, "email")) written, none sent yet")
            }
            return (Trying(stream: s, line: line), !mails.isEmpty, (mine.map(\.at) + notes.map(\.day)).max() ?? "")
        }
        return all.enumerated().sorted { a, b in
            if a.element.mails != b.element.mails { return a.element.mails }
            if a.element.last != b.element.last { return a.element.last > b.element.last }
            return a.offset < b.offset
        }.map(\.element.row)
    }

    /// a test's version's emails that are still there, the good answers first
    public func rows(of arm: Test.Arm) -> [Row] {
        let first: [Tone] = [.good, .out, .none, .no, .bad]
        let list = arm.emails.compactMap { id in rows.first { $0.id == id && $0.email != nil } }
        return list.enumerated().sorted { a, b in
            let x = first.firstIndex(of: a.element.tone) ?? 2, y = first.firstIndex(of: b.element.tone) ?? 2
            return (x, a.offset) < (y, b.offset)
        }.map(\.element)
    }

    private static func good(_ n: Int) -> String { "\(n) good \(n == 1 ? "reply" : "replies")" }

    /// "7 written", "5 sent", "2 wrote back", "1 good reply": nothing said about what hasn't happened, but for a first email not sent yet
    public var totals: [String] {
        func n(_ k: String) -> Int { Int(exactly: (total[k] ?? 0).rounded()) ?? 0 }
        var out: [String] = []
        if n("written") > 0 { out.append("\(n("written")) written") }
        if n("written") > 0 || n("sent") > 0 { out.append("\(n("sent")) sent") }
        if n("sent") > 0 { out.append("\(n("replied")) wrote back"); out.append(Self.good(n("good"))) }
        if n("won") > 0 { out.append("\(n("won")) said yes") }
        if n("paid") > 0 { out.append("\(MoneyMap.rupees(n("paid"))) paid") }
        return out
    }

    /// the first sentence of what Claude thinks
    public static func firstSentence(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var i = t.startIndex
        while i < t.endIndex {
            let after = t.index(after: i)
            if t[i].isNewline { return String(t[..<i]).trimmingCharacters(in: .whitespaces) }
            if ".!?".contains(t[i]), after == t.endIndex || t[after].isWhitespace { return String(t[...i]) }
            i = after
        }
        return t
    }

    public static func sureWord(_ s: String) -> String {
        switch s {
        case "hint": return "Only a hint"
        case "likely": return "Likely"
        case "solid": return "Solid"
        default: return ""
        }
    }
}

extension MoneyTried.Test.Arm {
    /// "1 of 3 good replies"
    public var score: String { sent == 0 ? "None sent yet" : "\(good) of \(sent) good \(sent == 1 ? "reply" : "replies")" }
    /// what the score leaves out
    public var rest: String {
        [won > 0 ? "\(won) said yes" : "", planned > 0 ? "\(planned) not sent yet" : "", bounced > 0 ? "\(bounced) bounced" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
    /// how full its bar is, among the kinds beside it
    public var share: Double { sent > 0 ? min(1, max(0, Double(good) / Double(sent))) : 0 }
}
