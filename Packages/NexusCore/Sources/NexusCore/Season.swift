import Foundation

/// The Applications Tracker's season (Dec 23 2026; the laptop's desktop/src/apps/season.ts, on the shared cases in
/// Fixtures/shared/season): every application as a mark on one line, from the first one sent to the day he replies (1 May). What is on
/// the line, how much of each school's work is done, and where each date and its label go. No drawing here (SeasonView.swift).
public struct AppsSeason: Equatable {
    /// One application on the line: a school, or a system's campuses as one.
    public struct Mark: Identifiable, Equatable {
        public var key: String
        public var name: String
        public var school: School
        public var campuses: [School]
        public var done: Int
        public var total: Int
        public var id: String { key }
        public init(key: String, name: String, school: School, campuses: [School], done: Int, total: Int) {
            self.key = key; self.name = name; self.school = school; self.campuses = campuses; self.done = done; self.total = total
        }
        public var decision: AppsResults.Decision? { AppsResults.decision(school.raw) }
        /// How much of its work is done, 0 to 1.
        public var part: Double { total > 0 ? Double(done) / Double(total) : 0 }
    }

    /// `sent` and `result` are the past, gathered into one point each; `answer` a day results come out; `waiting` sent schools whose
    /// day is not set; `open` schools with no deadline yet; `reply` 1 May.
    public enum Kind: String, CaseIterable {
        case sent, result, today, gate, open, answer, waiting, reply
        /// The order on one day.
        var rank: Int {
            switch self {
            case .sent, .result: return 0
            case .today: return 1
            case .gate: return 2
            case .open: return 3
            case .answer: return 4
            case .waiting: return 5
            case .reply: return 6
            }
        }
    }

    /// A date on the line.
    public struct Point: Identifiable, Equatable {
        public var kind: Kind
        public var key: String
        public var day: String
        public var to: String
        public var marks: [Mark]
        public var gate: Gate?
        public var id: String { key }
        public init(kind: Kind, key: String, day: String, to: String, marks: [Mark] = [], gate: Gate? = nil) {
            self.kind = kind; self.key = key; self.day = day; self.to = to; self.marks = marks; self.gate = gate
        }
        /// Answers with no day yet are counted; their schools are named where they were sent.
        public var counted: Bool { kind == .waiting || (kind == .reply && !marks.isEmpty) }
    }

    public var points: [Point]
    public var gates: [Gate]
    public var undated: Gate?
    public var openHours: Double
    /// The next deadline still to come.
    public var next: Gate?

    /// Work due up to this many days before a deadline shows under that deadline, with its own day.
    static let join = 10

    // MARK: what is on it

    /// `essays`: the applying schools' (a system's once), as AppsModel has them.
    public init(schools: [School], essays: [Essay], items: [WorkItem], today: String) {
        // the steps after a result are the school page's own list
        let work = items.filter { $0.step == nil }
        let run = Apps.buildRunway(work, schools: schools, today: today)
        let gates = Self.seasonGates(run, schools: schools, today: today)
        let marks = Self.marks(schools: schools, essays: essays, items: work)
        self.points = Self.points(marks, gates: gates, today: today)
        self.gates = gates
        self.undated = run.undated
        self.openHours = run.openHours
        self.next = gates.first { $0.days >= 0 }
    }

    /// The applications: a system whose campuses all stand the same is one mark, a campus with its own result stands alone.
    static func marks(schools: [School], essays: [Essay], items: [WorkItem]) -> [Mark] {
        func work(_ list: [School]) -> (done: Int, total: Int) {
            let ids = Set(list.map(\.id))
            let es = essays.filter { !$0.general && ids.contains($0.school) && !$0.opt }
            let reqs = (list.first?.requirements ?? []).filter { !$0.na }
            let open = items.filter { i in i.school.map { ids.contains($0) } ?? false }.count
            return (es.filter(\.done).count + reqs.filter(\.done).count, es.count + reqs.count + open)
        }
        var out: [Mark] = [], seen = Set<String>()
        for s in schools where s.applying {
            if let sys = s.system {
                let group = schools.filter { $0.applying && $0.system == sys }
                if group.count > 1 && !group.contains(where: { AppsResults.decision($0.raw) != nil }) {
                    if !seen.insert(sys).inserted { continue }
                    let lead = Apps.systemLead(schools, sys) ?? s
                    let w = work(group)
                    out.append(Mark(key: sys, name: Apps.system(sys)?.short ?? s.short, school: group.contains { $0.id == lead.id } ? lead : s, campuses: group, done: w.done, total: w.total))
                    continue
                }
            }
            let w = work([s])
            out.append(Mark(key: s.id, name: s.short, school: s, campuses: [s], done: w.done, total: w.total))
        }
        return out
    }

    static func isSent(_ s: School) -> Bool { s.applied != nil || AppsResults.decision(s.raw) != nil }

    /// The day its answer comes: the results day he set, else the one its file says (`decides`).
    public static func answerDay(_ s: School) -> String? { AppsResults.resultsDay(s.raw)?.on ?? s.raw["decides"]?.iso }

    /// The 1 May ahead (today included).
    static func mayAfter(_ today: String) -> String {
        let y = Int(today.prefix(4)) ?? 0
        let may = "\(y)-05-01"
        return today <= may ? may : "\(y + 1)-05-01"
    }

    /// The deadlines still to meet, each with the work due by it: a sent school's own deadline is over, and a day that only has work
    /// joins the deadline it leads up to when that is close.
    static func seasonGates(_ run: Runway, schools: [School], today: String) -> [Gate] {
        let byId = Dictionary(schools.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func toSend(_ id: String) -> Bool { byId[id].map { !isSent($0) } ?? false }
        func real(_ g: Gate) -> Bool { !g.deadlineOf.isEmpty || !g.internalOf.isEmpty }
        var all = run.gates
        for i in all.indices {
            all[i].deadlineOf = all[i].deadlineOf.filter(toSend)
            all[i].internalOf = all[i].internalOf.filter(toSend)
        }
        var out: [Gate] = []
        for i in all.indices {
            var g = all[i]
            if !real(g) {
                if g.items.isEmpty { continue }
                if let to = all.indices.first(where: { $0 > i && real(all[$0]) && all[$0].days >= 0 }), all[to].days - max(g.days, 0) <= join {
                    all[to].items += g.items
                    all[to].hours += g.hours
                    continue
                }
            }
            let dls = g.deadlineOf.compactMap { byId[$0] }
            g.label = label(g, byId)
            g.soft = dls.isEmpty && !g.internalOf.isEmpty
            g.binding = dls.contains { Apps.binding.contains($0.round ?? "") }
            g.items.sort { a, b in
                let x = a.due ?? "", y = b.due ?? ""
                if x != y { return x < y }
                return a.hours != b.hours ? a.hours > b.hours : a.title < b.title
            }
            out.append(g)
        }
        return out
    }

    /// Two school names, then "and N more".
    static func names(_ xs: [String]) -> String {
        xs.count <= 2 ? xs.joined(separator: " and ") : "\(xs.prefix(2).joined(separator: ", ")) and \(xs.count - 2) more"
    }

    /// "Aldermoor RD", "School deadline for Brindle", "Common App work due".
    static func label(_ g: Gate, _ byId: [String: School]) -> String {
        let dls = g.deadlineOf.compactMap { byId[$0] }
        if !dls.isEmpty { return dls.map { s in "\(s.short) \(Apps.roundNames[s.round ?? ""] ?? "")" }.joined(separator: ", ") }
        if !g.internalOf.isEmpty { return "School deadline for \(names(g.internalOf.compactMap { byId[$0]?.short }))" }
        var seen = Set<String>()
        let whose = g.items.map(\.schoolName).filter { seen.insert($0).inserted }
        return whose.isEmpty || whose.count > 2 || whose.contains("General") ? "Work due" : "\(whose.joined(separator: " and ")) work due"
    }

    static func points(_ marks: [Mark], gates: [Gate], today: String) -> [Point] {
        func span(_ kind: Kind, _ ms: [Mark], _ day: (Mark) -> String?) -> [Point] {
            if ms.isEmpty { return [] }
            let ds = ms.compactMap(day).sorted()
            let order = ms.enumerated().sorted { a, b in
                let x = day(a.element) ?? "", y = day(b.element) ?? ""
                return x != y ? x < y : a.offset < b.offset
            }
            return [Point(kind: kind, key: kind.rawValue, day: ds.first ?? today, to: ds.last ?? today, marks: order.map(\.element))]
        }
        let toSend = marks.filter { !isSent($0.school) }
        let decided = marks.filter { $0.decision != nil }
        let sent = marks.filter { $0.school.applied != nil && $0.decision == nil }

        // an answer still to come: no result yet, or deferred and waitlisted with a new day
        let waits = marks.filter { isSent($0.school) && AppsResults.waitsForResult($0.decision) }
        func ahead(_ m: Mark) -> String? { answerDay(m.school).flatMap { $0 >= today ? $0 : nil } }
        let unset = waits.filter { ahead($0) == nil }
        var days: [String] = [], onDay: [String: [Mark]] = [:]
        for m in marks where AppsResults.waitsForResult(m.decision) {
            guard let d = ahead(m) else { continue }
            if onDay[d] == nil { days.append(d) }
            onDay[d, default: []].append(m)
        }

        let reply = mayAfter(today)
        var timed: [Point] = gates.compactMap { g in
            guard let d = g.date else { return nil }
            return Point(kind: .gate, key: "gate-\(d)", day: d, to: d, marks: toSend.filter { $0.school.deadline == d }, gate: g)
        }
        let dueToday = timed.contains { $0.day == today }
        timed += days.map { d in Point(kind: .answer, key: "answer-\(d)", day: d, to: d, marks: onDay[d] ?? []) }
        timed.append(Point(kind: .reply, key: "reply", day: reply, to: reply))
        if !dueToday { timed.append(Point(kind: .today, key: "today", day: today, to: today)) }
        timed.sort { a, b in a.day != b.day ? a.day < b.day : a.kind.rank < b.kind.rank }

        // the two with no day of their own: after the last deadline, and just before the reply day
        let open = toSend.filter { $0.school.deadline == nil }
        if !open.isEmpty {
            let at = timed.lastIndex { $0.kind == .gate || $0.kind == .today }
            let d = at.map { timed[$0].day } ?? today
            timed.insert(Point(kind: .open, key: "open", day: d, to: d, marks: open), at: at.map { $0 + 1 } ?? 0)
        }
        if !unset.isEmpty, let at = timed.firstIndex(where: { $0.kind == .reply }) {
            timed.insert(Point(kind: .waiting, key: "waiting", day: reply, to: reply, marks: unset), at: at)
        }
        return span(.sent, sent) { $0.school.applied } + span(.result, decided) { $0.decision?.at } + timed
    }

    // MARK: a narrow line

    /// Answers on days close together become one point when the line has no room for each ("26 Mar to 1 Apr").
    public static func foldAnswers(_ points: [Point], most: Int) -> [Point] {
        var out = points
        for near in [2, 5, 10, 21, 60] {
            if out.count <= most { break }
            var next: [Point] = []
            for p in points {
                if p.kind == .answer, let last = next.last, last.kind == .answer, Days.between(last.to, p.day) <= near {
                    next[next.count - 1].to = p.to
                    next[next.count - 1].marks += p.marks
                } else {
                    next.append(p)
                }
            }
            out = next
        }
        return out
    }

    /// The past as one point, and the answers with no day yet at the reply day.
    public static func tighten(_ points: [Point]) -> [Point] {
        let past = points.filter { $0.kind == .sent || $0.kind == .result }
        let wait = points.first { $0.kind == .waiting }
        var rest = points.filter { $0.kind != .sent && $0.kind != .result && $0.kind != .waiting }
        if let wait, let i = rest.firstIndex(where: { $0.kind == .reply }) { rest[i].marks = wait.marks }
        guard var first = past.first else { return rest }
        first.kind = .sent
        first.key = "sent"
        first.marks = past.flatMap(\.marks)
        return [first] + rest
    }

    // MARK: where each goes

    public struct Placed: Identifiable, Equatable {
        public var p: Point
        public var x: Double
        /// How many rows above the line its names begin.
        public var level: Int
        public var id: String { p.key }
    }

    public struct Layout: Equatable {
        public var at: [Placed]
        /// The rows of names the line needs above it.
        public var rows: Int
        /// The line's width: wider than was asked when the dates don't fit.
        public var w: Double
    }

    /// A name's width: its mark, the name and what follows it, by its letters (measured against the interface font at 14 pt).
    public static func labelW(_ name: String, _ extra: String) -> Double {
        let more: Double = extra.isEmpty ? 0 : 6 + Double(extra.count) * 7.4
        return 24 + Double(name.count) * 7.4 + more + 14
    }

    /// A date's label under the line, by its letters: the date over a smaller line.
    public static func dayW(_ date: String, _ sub: String) -> Double { max(Double(date.count) * 7.4, Double(sub.count) * 6.2) + 17 }

    /// Where each point goes on a line `w` wide: first every date gets the room its own label needs, then what is left goes by the days
    /// between, slowly, so a week of five deadlines keeps most of the room and the months after it little. Names stand to the right of
    /// their stem; one that would run into a later one stands above it, so no stem crosses a name.
    public static func place(_ points: [Point], w: Double, width: (Point) -> Double, rows: (Point) -> Int, day: (Point) -> Double) -> Layout {
        let n = points.count
        if n == 0 { return Layout(at: [], rows: 0, w: w) }
        var mins = points.map(day)
        // the last one's room also holds any name that reaches past it
        var left = 0.0
        for i in stride(from: n - 1, through: 0, by: -1) {
            mins[n - 1] = max(mins[n - 1], width(points[i]) - left)
            if i > 0 { left += mins[i - 1] }
        }
        let need = mins.reduce(0, +)
        let full = max(w, need)
        var parts: [Double] = []
        for i in points.indices.dropFirst() {
            let was = points[i - 1]
            if was.kind == .sent || was.kind == .result { parts.append(0.6); continue }
            let days = Double(max(0, Days.between(was.to, points[i].day)))
            parts.append(1 + log2(1 + days) / 5)
        }
        let sum = parts.reduce(0, +)
        let total = sum > 0 ? sum : 1
        var xs = [0.0]
        for (i, g) in parts.enumerated() {
            let spare: Double = g / total * (full - need)
            xs.append(xs[i] + mins[i] + spare)
        }
        var boxes: [(x0: Double, x1: Double, top: Int)] = []
        var at: [Placed] = []
        var top = 0
        for i in stride(from: n - 1, through: 0, by: -1) {
            let p = points[i], r = rows(p), x = xs[i], x1 = x + width(p)
            var level = 0
            if r > 0 {
                for b in boxes where b.x0 < x1 && b.x1 > x { level = max(level, b.top) }
                boxes.append((x, x1, level + r))
                top = max(top, level + r)
            }
            at.append(Placed(p: p, x: x, level: level))
        }
        return Layout(at: at.reversed(), rows: top, w: full)
    }

    /// The opened deadlines under the line: each as close under its own date as the others leave room for, in order, `col` wide.
    public static func placeColumns(_ xs: [Double], w: Double, col: Double) -> [Double] {
        var out = xs
        for i in out.indices.dropFirst() { out[i] = max(out[i], out[i - 1] + col) }
        var right = w
        for i in out.indices.reversed() {
            out[i] = max(0, min(out[i], right - col))
            right = out[i]
        }
        return out
    }

    // MARK: its words

    /// "today", "tomorrow", "in 5 days", "2 days ago".
    public static func inDays(_ n: Int) -> String {
        if n < 0 { return "\(-n) day\(n == -1 ? "" : "s") ago" }
        return n == 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days"
    }

    /// "1 Nov to 30 Nov", "1 Nov".
    public static func spanWords(_ p: Point) -> String { p.day == p.to ? Apps.short(p.day) : "\(Apps.short(p.day)) to \(Apps.short(p.to))" }

    /// What follows a name: its result, its campuses, or its round.
    public static func extra(_ p: Point, _ m: Mark) -> String {
        if p.kind == .answer { return "" }
        if m.decision != nil { return resultText(m.school).lowercased() }
        if m.campuses.count > 1 { return "\(m.campuses.count) campuses" }
        return m.school.round.map { Apps.roundNames[$0] ?? $0.uppercased() } ?? "no round"
    }

    /// "Admitted", or "Going" once he said so on the laptop.
    public static func resultText(_ s: School) -> String {
        guard let d = AppsResults.decision(s.raw) else { return "" }
        return s.raw["committed"]?.iso != nil ? "Going" : AppsResults.label(d.result)
    }

    /// A date's label: the date (or what the point is) over how long until it. `short` for a narrow line: no weekday.
    public static func dayWords(_ p: Point, today: String, short: Bool) -> (day: String, sub: String) {
        let n = Days.between(today, p.day)
        switch p.kind {
        case .sent: return ("Sent", short ? "since \(Apps.short(p.day))" : spanWords(p))
        case .result: return ("Answered", spanWords(p))
        case .today: return ("Today", Apps.short(p.day))
        case .open: return ("No deadline", "pick a round")
        case .waiting: return ("Answers", "no day yet")
        case .reply: return (Apps.short(p.day), "reply by")
        case .answer: return (spanWords(p), "answers")
        case .gate: return short ? (Apps.short(p.day), n > 1 ? "\(n) days" : inDays(n)) : (Days.label(p.day), inDays(n))
        }
    }

    /// What a school's mark says, a fact a line: its round, where it stands, how much is done, when its answer comes.
    public static func about(_ m: Mark) -> [String] {
        let s = m.school
        var out = [m.name + (s.round.map { ", " + (Apps.roundNames[$0] ?? $0.uppercased()) } ?? "")]
        if let d = m.decision {
            out.append(resultText(s) + (d.at.map { " " + Days.label($0) } ?? ""))
        } else if let a = s.applied {
            out.append("applied \(Days.label(a))")
        } else {
            out.append(s.deadline.map { "due \(Days.label($0))" } ?? "no deadline yet")
            if m.total > 0 { out.append("\(m.done) of \(m.total) done") }
        }
        if let day = answerDay(s), m.decision?.result != "admitted" {
            let at = AppsResults.resultsDay(s.raw)?.at.map { " at " + AppsResults.clockAp($0) } ?? ""
            out.append("results \(Days.label(day))\(at)")
        }
        return out
    }

    /// The Tracker's line under its title: "10 applications, 25h of work open; next: the school deadline for Brindle in 5 days."
    public func sentence(applications n: Int) -> String {
        var s = "\(n) application\(n == 1 ? "" : "s")"
        if openHours > 0 { s += ", \(Apps.dur(openHours)) of work open" }
        if let g = next {
            var what = g.label
            if what.hasPrefix("School deadline") { what = "the s" + what.dropFirst() } else if what.hasPrefix("Work due") { what = "w" + what.dropFirst() }
            s += "; next: \(what) \(Self.inDays(g.days))"
        }
        return s + "."
    }

    /// The school's tag on a piece of work, left out when its title already starts with the name.
    public static func tag(_ name: String, _ title: String) -> String { title.lowercased().hasPrefix(name.lowercased()) ? "" : name }
}

extension AppsModel {
    /// The Tracker's season.
    public var season: AppsSeason { AppsSeason(schools: schools, essays: essays, items: items, today: today) }
}
