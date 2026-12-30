import Foundation

/// An opened day of Activity as a timeline: each sitting (a stretch of time they were there) and under it, in time order, what was open and
/// the lessons worked on. From a day's `visits` and a course's `parts`, as nexus desktop/src/community/sittings.ts.
extension ClientActivity {
    struct Count: Equatable, Sendable {
        var key: String
        var n: Int
    }
    /// One screen open from when to when, and what was done there.
    struct Visit: Equatable, Sendable {
        var span: Span
        var screen: String
        var did: [Count]
        /// only gone through
        var passing: Bool { span.from == span.to && did.isEmpty }
    }
    /// A lesson worked on from when to when; `note` "9 of 12 right first time".
    struct Worked: Equatable, Sendable {
        var span: Span
        var minutes: Double
        var title: String
        /// the course's name
        var course: String
        var note: String
    }

    public struct SitLine: Equatable, Sendable {
        /// "4:20 PM"
        public var at: String
        public var name: String
        /// "12m", "" for a moment of a test
        public var length: String
        public var note: String
        /// a lesson under the visit to its course
        public var sub: Bool
        public var spoken: String
    }
    public struct Sitting: Equatable, Sendable {
        /// "4:05 to 4:47 PM"
        public var title: String
        public var length: String
        public var lines: [SitLine]
        /// places only gone through: "For a moment: Today, Inbox and Search"
        public var passed: String
    }

    /// quiet this many minutes is still the same sitting
    private static let join = 10
    /// with more passes than this in a sitting they are one line together
    private static let passes = 2
    /// things done, named on one line
    private static let named = 4

    static func visits(_ told: JSONValue?) -> [Visit] {
        let all: [Visit] = (told?.array ?? []).compactMap { v in
            guard let from = v["from"], let to = v["to"], let s = span(.array([from, to])), let screen = v["screen"]?.string, !screen.isEmpty else { return nil }
            return Visit(span: s, screen: screen, did: (v["did"]?.object ?? []).map { Count(key: $0.0, n: whole($0.1)) })
        }
        return all.steady { $0.span.from < $1.span.from }
    }

    /// The lessons of one day of a course, each time one: how it went stands at the last. A test's mark goes with it, or at its own time.
    static func worked(_ c: ClientCourse, _ d: ClientCourse.Day, _ zone: TimeZone) -> [Worked] {
        guard !d.parts.isEmpty else { return [] }
        var marks: [(minute: Int, title: String, words: String)] = []
        for t in c.tests {
            if let m = Moment(t.at, zone), m.day == d.day, let minute = m.minute { marks.append((minute, t.name, t.mark)) }
        }
        var taken: Set<String> = []
        var out: [Worked] = []
        for x in d.parts where !x.times.isEmpty {
            taken.insert(x.lesson)
            var notes: [String] = x.tried > 0 ? ["\(x.right) of \(x.tried) right first time"] : []
            for m in marks where m.title == x.lesson { notes.append(m.words) }
            for (i, s) in x.times.enumerated() {
                let long = x.times.count == 1 ? Double(x.seconds) / 60 : Double(s.minutes)
                out.append(Worked(span: s, minutes: long, title: x.lesson, course: c.name, note: i == x.times.count - 1 ? notes.joined(separator: ", ") : ""))
            }
        }
        for m in marks where !taken.contains(m.title) {
            out.append(Worked(span: Span(from: m.minute, to: m.minute), minutes: 0, title: m.title, course: c.name, note: m.words))
        }
        return out.steady { $0.span.from < $1.span.from }
    }

    /// The day's times, and what falls outside them all (a course told of it, or a visit) as times of its own.
    static func spans(_ told: [Span], with more: [Span]) -> [Span] {
        var extra: [Span] = []
        let outside = more.filter { x in !told.contains { x.from <= $0.to && x.to >= $0.from } }
        for s in outside.sorted(by: { $0.from < $1.from }) {
            if let last = extra.last, s.from <= last.to + join { extra[extra.count - 1].to = max(last.to, s.to) } else { extra.append(s) }
        }
        return extra.isEmpty ? told : (told + extra).steady { $0.from < $1.from }
    }

    /// The sittings of a day, each with what falls in it (by when it began); `own`: a course's page, where its lessons need no name of it.
    /// None when nothing falls in any.
    static func sittings(_ spans: [Span], _ visits: [Visit], _ worked: [Worked], own: Bool = false) -> [Sitting] {
        func place(_ x: Span) -> Int? {
            spans.firstIndex { x.from >= $0.from && x.from <= $0.to } ?? spans.firstIndex { x.from <= $0.to && x.to >= $0.from }
        }
        let all: [Sitting] = spans.enumerated().map { i, s in
            let (lines, passed) = lines(visits.filter { place($0.span) == i }, worked.filter { place($0.span) == i }, own)
            return Sitting(title: ActivityWords.clock(s), length: ActivityWords.time(Double(s.minutes)), lines: lines, passed: passed)
        }
        return all.contains { !$0.lines.isEmpty || !$0.passed.isEmpty } ? all : []
    }

    private struct Stay {
        var from: Int
        var to: Int
        var name: String
        var minutes = 0
        var did: [Count] = []
        var subs: [Worked] = []
    }

    private static func lines(_ visits: [Visit], _ worked: [Worked], _ own: Bool) -> ([SitLine], String) {
        let fold = visits.filter(\.passing).count > passes
        var stays: [Stay] = []
        for v in visits where !(fold && v.passing) {
            let name = ActivityWords.screen(v.screen)
            if stays.last?.name != name { stays.append(Stay(from: v.span.from, to: v.span.to, name: name)) }
            let i = stays.count - 1
            stays[i].to = max(stays[i].to, v.span.to)
            stays[i].minutes += v.span.to - v.span.from
            for d in v.did where d.n > 0 && !ActivityWords.itself.contains(d.key) {
                if let had = stays[i].did.firstIndex(where: { $0.key == d.key }) { stays[i].did[had].n += d.n } else { stays[i].did.append(d) }
            }
        }
        // a lesson stands under the visit to its course; without one it says which course
        var alone: [Worked] = []
        for w in worked {
            if let i = stays.lastIndex(where: { $0.name == w.course && w.span.from >= $0.from - 1 && w.span.from <= $0.to }) { stays[i].subs.append(w) } else { alone.append(w) }
        }
        var groups: [(from: Int, lines: [SitLine])] = stays.map { s in
            (s.from, [line(s.from, s.name, Double(s.minutes), did(s.did))] + s.subs.map { lesson($0, sub: true, own) })
        }
        groups += alone.map { ($0.span.from, [lesson($0, sub: false, own)]) }
        var passed: [String] = []
        if fold {
            for v in visits where v.passing {
                let name = ActivityWords.screen(v.screen)
                if !passed.contains(name), !stays.contains(where: { $0.name == name }) { passed.append(name) }
            }
        }
        return (groups.steady { $0.from < $1.from }.flatMap(\.lines), passed.isEmpty ? "" : "For a moment: \(ActivityWords.listed(passed))")
    }

    private static func line(_ from: Int, _ name: String, _ minutes: Double?, _ note: String, sub: Bool = false) -> SitLine {
        let at = ActivityWords.moment(from)
        let spoken = [at, name, minutes.map(ActivityWords.minutes) ?? "", note].filter { !$0.isEmpty }.joined(separator: ", ")
        return SitLine(at: at, name: name, length: minutes.map(ActivityWords.time) ?? "", note: note, sub: sub, spoken: spoken)
    }
    private static func lesson(_ w: Worked, sub: Bool, _ own: Bool) -> SitLine {
        line(w.span.from, sub || own ? w.title : "\(w.course): \(w.title)", w.minutes > 0 ? w.minutes : nil, w.note, sub: sub)
    }
    private static func did(_ all: [Count]) -> String {
        let l: [String] = all.steady { $0.n > $1.n }.map { ActivityWords.did($0.key, $0.n) }
        return l.count > named ? l.prefix(named).joined(separator: ", ") + " and \(l.count - named) more" : l.joined(separator: ", ")
    }
}
