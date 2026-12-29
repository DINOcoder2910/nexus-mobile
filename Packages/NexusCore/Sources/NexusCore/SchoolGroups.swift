import Foundation

/// Applications › Schools (Dec 28 2026, the laptop's AppsSchools.tsx `groupsOf`): every school on the list once, under what it waits
/// for, with the one fact that decides whether he opens it and its day.
public enum SchoolGroups {
    public enum Kind: String, CaseIterable, Sendable {
        case send, wait, done, maybe
        public var name: String {
            switch self {
            case .send: return "To send"
            case .wait: return "Waiting for an answer"
            case .done: return "Answered"
            case .maybe: return "Considering"
            }
        }
    }
    public enum Tone: Sendable { case near, late }

    public struct Line: Identifiable, Equatable {
        public var id: String
        public var school: School
        /// the campuses it stands for (a system's are one application)
        public var ids: [String]
        public var name: String
        /// "regular", "early action, 3 campuses"
        public var sub: String
        /// a result's id, and its word: said in its colour before the fact
        public var result: String?
        public var said: String
        public var fact: String
        /// its day, at the right
        public var day: String
        public var tone: Tone?
        /// what it says under its name, or after it
        public var words: String { said.isEmpty ? fact : fact.isEmpty ? said : said + ", " + fact }
    }

    public struct Group: Identifiable, Equatable {
        public var kind: Kind
        public var lines: [Line]
        public var id: String { kind.rawValue }
    }

    static let rounds = ["ed": "early decision", "ed2": "early decision II", "ea": "early action", "rd": "regular"]
    static func plural(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

    /// "3 tasks, about 2h"
    public static func work(_ items: [WorkItem]) -> String {
        let hours: Double = items.reduce(0) { $0 + $1.hours }
        return plural(items.count, "task") + (hours > 0 ? ", about \(Apps.dur(hours))" : "")
    }

    /// What is left on an application: its essays, else its tasks, else what to tick off, and about how long.
    public static func left(_ m: AppsSeason.Mark, essays: [Essay], items: [WorkItem]) -> String {
        let ids = Set(m.campuses.map(\.id))
        let write = essays.filter { !$0.general && !$0.opt && !$0.done && ids.contains($0.school) }.count
        let mine = items.filter { i in i.school.map { ids.contains($0) } ?? false }
        let hours: Double = mine.reduce(0) { $0 + $1.hours }
        let tick = m.school.requirements.filter { !$0.done && !$0.na }.count
        let what: String
        if write > 0 { what = plural(write, "essay") + " left" }
        else if !mine.isEmpty { what = plural(mine.count, "task") + " left" }
        else if tick > 0 { what = plural(tick, "thing") + " to tick off" }
        else { what = "Nothing left but sending it" }
        return what + (hours > 0 ? ", about \(Apps.dur(hours))" : "")
    }

    /// `tier`: a school's tier in words, for the ones he only considers.
    public static func groups(schools: [School], essays: [Essay], items: [WorkItem], today: String, tier: (School) -> String = { _ in "" }) -> [Group] {
        var by: [Kind: [(line: Line, key: String)]] = [:]
        let going = schools.contains { SchoolStretch.committed($0) != nil }
        for m in AppsSeason.marks(schools: schools, essays: essays, items: items.filter { $0.step == nil }) {
            let (kind, line, key) = applying(m, essays: essays, items: items, today: today, going: going)
            by[kind, default: []].append((line, key))
        }
        for s in schools where !s.applying {
            let last = Apps.roundKeys.compactMap { s.research.rounds[$0]?.dl }.filter { $0 >= today }.max()
            let line = Line(id: s.id, school: s, ids: [s.id], name: s.short, sub: "", result: nil, said: "",
                            fact: last.map { "Closes \(Days.label($0))" } ?? "No deadline known yet", day: tier(s), tone: nil)
            by[.maybe, default: []].append((line, s.short.lowercased()))
        }
        return Kind.allCases.compactMap { k in
            guard let rows = by[k] else { return nil }
            let sorted = rows.enumerated().sorted { a, b in a.element.key != b.element.key ? a.element.key < b.element.key : a.offset < b.offset }
            return Group(kind: k, lines: sorted.map(\.element.line))
        }
    }

    /// one he applies to: where it goes, its line, and what it is sorted by there
    private static func applying(_ m: AppsSeason.Mark, essays: [Essay], items: [WorkItem], today: String, going: Bool) -> (Kind, Line, String) {
        let s = m.school, result = m.decision?.result
        let sub = [s.round.flatMap { rounds[$0] } ?? "", m.campuses.count > 1 ? "\(m.campuses.count) campuses" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        var line = Line(id: m.key, school: s, ids: m.campuses.map(\.id), name: m.name, sub: sub, result: result, said: result.map { AppsResults.label($0) } ?? "",
                        fact: "", day: "", tone: nil)
        if let result, !AppsResults.waitsForResult(m.decision) {
            let admitted = result == "admitted"
            if admitted { line.fact = AppsResults.offer(s.raw)?.net.map { "\(AppsResults.money($0)) a year" } ?? "offer not added yet" }
            if SchoolStretch.committed(s) != nil { line.day = "Going here" }
            else if admitted && !going { line.day = "Reply by \(Days.label(SchoolStretch.replyDay(s, today: today)))" }
            else { line.day = m.decision?.at.map { Days.label($0) } ?? "" }
            // the ones that said yes first
            return (.done, line, admitted ? "0" : "1")
        }
        if result != nil || s.applied != nil {
            line.fact = s.applied.map { "\(result == nil ? "Sent" : "sent") \(Days.label($0))" } ?? ""
            let day = AppsSeason.answerDay(s)
            line.day = day.flatMap { $0 >= today ? Days.label($0) : nil } ?? "no day yet"
            return (.wait, line, day ?? "9999")
        }
        line.fact = left(m, essays: essays, items: items)
        guard let due = s.deadline else {
            line.day = s.round == nil ? "pick a round" : "no deadline yet"
            return (.send, line, "9999")
        }
        let n = Days.between(today, due)
        line.day = Days.label(due)
        line.tone = n < 0 ? .late : n <= 7 ? .near : nil
        return (.send, line, due)
    }

    /// Only the schools with these words in a name; a group left with none goes.
    public static func find(_ groups: [Group], _ words: String, names: (String) -> String) -> [Group] {
        let want = words.trimmingCharacters(in: .whitespaces).lowercased()
        if want.isEmpty { return groups }
        return groups.compactMap { g in
            let lines = g.lines.filter { l in ([l.name] + l.ids.map(names)).joined(separator: " ").lowercased().contains(want) }
            return lines.isEmpty ? nil : Group(kind: g.kind, lines: lines)
        }
    }
}

extension AppsModel {
    public func schoolGroups(tier: (School) -> String = { _ in "" }) -> [SchoolGroups.Group] {
        SchoolGroups.groups(schools: schools, essays: essays, items: items, today: today, tier: tier)
    }
}

extension BoardRow {
    /// Only the prompts of a school, or with words, looked for (the laptop's `narrow`); nil when none is left.
    public func narrowed(_ words: String, school: (String) -> String) -> BoardRow? {
        let q = words.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return self }
        func has(_ e: Essay) -> Bool { "\(e.general ? e.generalName : school(e.school)) \(e.title)".lowercased().contains(q) }
        var r = self
        r.master = master.flatMap { has($0) ? $0 : nil }
        r.ladder = ladder.filter { has($0.essay) }
        r.folds = folds.filter { f in school(f.school).lowercased().contains(q) || f.essays.contains(where: has) }
        r.picks = picks.filter { "\($0.school.short) \($0.school.name)".lowercased().contains(q) }
        return r.master == nil && r.ladder.isEmpty && r.folds.isEmpty && r.picks.isEmpty ? nil : r
    }

    /// every prompt of it that is counted, and how many are written
    public var written: (got: Int, of: Int) {
        let all = [master].compactMap { $0 } + ladder.map(\.essay) + folds.flatMap(\.essays)
        return (all.filter(\.done).count, all.count)
    }
}
