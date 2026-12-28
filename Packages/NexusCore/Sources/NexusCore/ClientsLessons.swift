import Foundation

/// When each lesson of a course was begun, worked on and finished, in words, for the course's card, as nexus desktop/src/community/lessons.ts.
/// A lesson says its own `from`, `to` and `doneAt`; a letter from before those (Dec 26 2026) has only the days it was worked on, so days are
/// all that is said.
extension ClientCourse {
    /// An opened lesson's line: "Tue 23 Dec", "4:05 to 4:47 PM", "42m", "9 of 12".
    public struct SatLine: Equatable, Sendable {
        public var day: String
        public var when: String
        public var length: String
        public var first: String
        public var spoken: String
    }

    /// One time a lesson was worked on; no `span` when only the day is known.
    private struct Sat {
        var day: String
        var span: ClientActivity.Span?
        var minutes: Double
        var right = 0
        var tried = 0
    }

    typealias Moment = ClientActivity.Moment

    /// Each time a lesson was worked on, the first first; how it went that day stands at the day's last.
    private func sat(_ title: String) -> [Sat] {
        var all: [Sat] = []
        for d in days {
            guard let x = d.parts.first(where: { $0.lesson == title }) else {
                if d.lessons.contains(title) { all.append(Sat(day: d.day, minutes: 0)) }
                continue
            }
            let told = Double(x.seconds) / 60
            if x.times.isEmpty { all.append(Sat(day: d.day, minutes: told, right: x.right, tried: x.tried)) }
            for (i, s) in x.times.enumerated() {
                let last = i == x.times.count - 1
                all.append(Sat(day: d.day, span: s, minutes: x.times.count == 1 ? told : Double(s.minutes), right: last ? x.right : 0, tried: last ? x.tried : 0))
            }
        }
        return all.steady { a, b in a.day == b.day ? (a.span?.from ?? 0) < (b.span?.from ?? 0) : a.day < b.day }
    }

    public func satLines(_ title: String) -> [SatLine] {
        sat(title).map { s in
            let day = Days.label(s.day), when = s.span.map(ActivityWords.clock) ?? "", first = s.tried > 0 ? "\(s.right) of \(s.tried)" : ""
            let said = [ActivityWords.long(s.day), when, s.minutes > 0 ? ActivityWords.minutes(s.minutes) : "", first.isEmpty ? "" : first + " right first time"]
            return SatLine(day: day, when: when, length: s.minutes > 0 ? ActivityWords.time(s.minutes) : "", first: first, spoken: said.filter { !$0.isEmpty }.joined(separator: ", "))
        }
    }

    /// When it was begun and last worked on (its log's first line comes a little into it, so its first sitting may say it better).
    private func ends(_ l: Lesson, _ zone: TimeZone) -> (from: Moment?, to: Moment?) {
        let sat = sat(l.title)
        let from: [Moment?] = [Moment(l.from, zone)] + sat.map { Moment(day: $0.day, minute: $0.span?.from) }
        let to: [Moment?] = [Moment(l.to, zone)] + sat.map { Moment(day: $0.day, minute: $0.span?.to) }
        return (Moment.first(from), Moment.last(to))
    }

    /// "23 Dec, 4:05 PM", "24 Dec, 6 PM", "23 Dec"
    private static func said(_ m: Moment) -> String {
        ActivityWords.date(m.day) + (m.minute.map { ", " + ActivityWords.moment($0).replacingOccurrences(of: ":00", with: "") } ?? "")
    }
    /// "23 Dec, 4:05 to 5:10 PM", "23 Dec, 4:05 PM to 24 Dec, 5:10 PM", "23 Dec to 24 Dec"
    private static func range(_ from: Moment, _ to: Moment) -> String {
        if from.day != to.day { return "\(said(from)) to \(said(to))" }
        guard let a = from.minute, let b = to.minute else { return said(from.minute == nil ? to : from) }
        return "\(ActivityWords.date(from.day)), \(ActivityWords.clock(.init(from: a, to: b)))"
    }

    /// A lesson's When: begun to finished, "Started 24 Dec, 6 PM" while it isn't, "Done 23 Dec" when only the day it was finished is known, ""
    /// when nothing is.
    func when(_ l: Lesson, _ zone: TimeZone) -> String {
        let (from, to) = ends(l, zone)
        guard l.done else { return from.map { "Started " + Self.said($0) } ?? "" }
        guard var end = Moment(l.doneAt, zone) else {
            if let from, let to { return Self.range(from, to) }
            return ""
        }
        // (finished that day: the end of what was worked on then is when)
        if end.minute == nil {
            let day = end.day
            var all: [Moment?] = [end] + sat(l.title).filter { $0.day == day }.map { Moment(day: day, minute: $0.span?.to) }
            if to?.day == day { all.append(to) }
            end = Moment.last(all) ?? end
        }
        guard let from, from.day <= end.day else { return "Done " + Self.said(end) }
        if from.day == end.day {
            if let a = from.minute, let b = end.minute, a > b { return "Done " + Self.said(end) }
            if from.minute == nil, end.minute == nil { return "Done " + Self.said(end) }
        }
        return Self.range(from, end)
    }

    /// When the course was begun and last worked on: "Sat 20 Dec, 10:20 AM", "yesterday, 5:10 PM"; "" when not known.
    func ends(today: String, _ zone: TimeZone) -> (started: String, last: String) {
        var from: [Moment?] = [], to: [Moment?] = []
        for l in lessons {
            let e = ends(l, zone), done = Moment(l.doneAt, zone)
            from += [e.from, done]
            to += [e.to, done]
        }
        for t in tests {
            let m = Moment(t.at, zone)
            from.append(m)
            to.append(m)
        }
        for d in days {
            from.append(Moment(day: d.day, minute: d.times.first?.from))
            to.append(Moment(day: d.day, minute: d.times.last?.to))
        }
        let a = Moment.first(from), b = Moment.last(to)
        return (a.map { ActivityWords.when($0, today) } ?? "", b.map { ActivityWords.when($0, today) } ?? "")
    }

    /// "22 Dec, 6:20 PM": when a test was handed in.
    static func testWhen(_ at: String, _ zone: TimeZone) -> String { Moment(at, zone).map(said) ?? "" }
}

/// A course's card, ready to draw.
public struct ClientCourseLook: Equatable, Sendable {
    public struct Lesson: Equatable, Sendable, Identifiable {
        public var id: Int
        public var title: String
        public var extra: Bool
        public var done: Bool
        /// "23 Dec, 4:05 to 5:10 PM", "" when not known
        public var when: String
        /// "58m, 8 of 10 right first time, 1 hint"
        public var words: String
        /// each time it was worked on
        public var sat: [ClientCourse.SatLine]
        public var spoken: String
    }

    /// when it was begun and last worked on, the numbers, then each test's mark with its moment
    public var facts: [ClientCourse.Fact]
    public var lessons: [Lesson]
    /// what isn't known yet and why
    public var missing: String?

    public init(_ c: ClientCourse, _ them: ClientActivity.Them) {
        let ends = c.ends(today: them.today, them.zone)
        var all: [ClientCourse.Fact] = []
        if !ends.started.isEmpty { all.append(.init(id: 0, name: "Started", value: ActivityWords.upper(ends.started))) }
        if !ends.last.isEmpty { all.append(.init(id: 0, name: "Last worked on", value: ActivityWords.upper(ends.last))) }
        all += c.facts
        let first = all.count - c.tests.count
        for (i, t) in c.tests.enumerated() { all[first + i].more = ClientCourse.testWhen(t.at, them.zone) }
        for i in all.indices { all[i].id = i }
        facts = all
        lessons = c.lessons.enumerated().map { i, l in
            let when = c.when(l, them.zone)
            let spoken = [l.title, l.topic == nil ? "extra" : "", l.done ? "done" : "not done yet", when, l.words].filter { !$0.isEmpty }.joined(separator: ", ")
            return Lesson(id: i, title: l.title, extra: l.topic == nil, done: l.done, when: when, words: l.words, sat: c.satLines(l.title), spoken: spoken)
        }
        missing = them.line(c)
    }
}
