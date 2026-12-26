import Foundation

/// How someone gets on with a course he gave them, as their app told it last: `clients/<client>/<person>/progress.json`, `{<course>: {…}}`,
/// which the laptop writes (nexus `desktop/backend/src/clients/progress.rs`). Read as strictly as there: what makes no sense is left out.
public struct ClientCourse: Equatable, Sendable, Identifiable {
    public struct Test: Equatable, Sendable {
        public var title: String
        public var got: Int
        public var of: Int
        /// when it was handed in ("" from an older app)
        public var at = ""

        var name: String { title.isEmpty ? "Test" : title }
        var mark: String { "\(got) of \(of)" }
    }
    /// A lesson's own share of a day; none from an app of before Dec 26 2026.
    public struct Part: Equatable, Sendable {
        public var lesson: String
        public var seconds: Int
        public var times: [ClientActivity.Span]
        public var right: Int
        public var tried: Int
    }
    /// What they did in it on one day, on their clock.
    public struct Day: Equatable, Sendable {
        public var day: String
        public var seconds: Int
        public var right: Int
        public var tried: Int
        public var hints: Int
        public var videos: Int
        public var times: [ClientActivity.Span]
        public var lessons: [String]
        public var parts: [Part] = []
    }
    public struct Lesson: Equatable, Sendable {
        public var title: String
        /// nil: an extra one, outside the topics
        public var topic: Int?
        public var done: Bool
        public var seconds: Int
        public var right: Int
        public var tried: Int
        public var hints: Int
        /// its first and last moment and when it was marked done, on their clock ("2026-12-23T16:05"; `doneAt` may be the day alone)
        public var from: String?
        public var to: String?
        public var doneAt: String?

        /// "58m, 8 of 10 right first time, 1 hint" ("" when not begun)
        public var words: String {
            var parts: [String] = []
            if seconds > 0 { parts.append(ClientCourse.spent(seconds)) }
            if tried > 0 { parts.append("\(right) of \(tried) right first time") }
            if hints > 0 { parts.append(hints == 1 ? "1 hint" : "\(hints) hints") }
            return parts.joined(separator: ", ")
        }
    }
    public struct Fact: Equatable, Sendable, Identifiable {
        public var id: Int
        public var name: String
        public var value: String
        /// a test's moment
        public var more = ""
    }

    public var id: String
    public var at: String
    public var topicsDone: Int
    public var topicsTotal: Int
    public var seconds: Int
    public var right: Int
    public var tried: Int
    public var hints: Int
    public var videos: Int
    public var tests: [Test]
    public var lessons: [Lesson]
    /// oldest first, at most 60; none from an older app
    public var days: [Day] = []

    public var date: Date? { Clients.date(at) }
    /// what a course is called; its own screen in Nexus is called the same
    static let names = ["physics10": "10-hour intro to physics"]
    public var name: String { Self.names[id] ?? id }
    /// 0 to 1
    public var share: Double { topicsTotal > 0 ? Double(topicsDone) / Double(topicsTotal) : 0 }
    /// The numbers under the bar, then each test's mark.
    public var facts: [Fact] {
        var all: [(String, String)] = [
            ("Time spent", seconds > 0 ? Self.spent(seconds) : "none yet"),
            ("Right first time", tried > 0 ? "\(right) of \(tried)" : "none yet"),
            ("Hints used", "\(hints)"),
            ("Videos played", "\(videos)"),
        ]
        for t in tests { all.append((t.name, t.mark)) }
        return all.enumerated().map { Fact(id: $0.offset, name: $0.element.0, value: $0.element.1) }
    }

    /// "4h 22m", "58m", "under 1m"
    static func spent(_ seconds: Int) -> String {
        let all = Int((Double(seconds) / 60).rounded())
        let (h, m) = (all / 60, all % 60)
        if all == 0 { return "under 1m" }
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}

extension Clients {
    /// Someone's courses, the last heard from first.
    static func courses(of person: String, _ client: String, in data: URL) -> [ClientCourse] {
        guard isName(client), isName(person) else { return [] }
        let url = data.appendingPathComponent("\(folder)/\(client)/\(person)/progress.json")
        guard let text = try? String(contentsOf: url, encoding: .utf8), let all = try? JSONValue.parse(text).object else { return [] }
        let read: [ClientCourse] = all.compactMap { course($0.1) }
        return read.sorted { a, b in ms(a.at) == ms(b.at) ? a.id < b.id : ms(a.at) > ms(b.at) }
    }

    private static func count(_ v: JSONValue, _ key: String, most: Double = 100_000) -> Int? {
        guard let n = v[key]?.number, n >= 0, n <= most, n == n.rounded() else { return nil }
        return Int(n)
    }

    private static func part(_ v: JSONValue, _ key: String, _ whole: String, most: Double = 100_000) -> (Int, Int)? {
        guard let a = count(v, key, most: most), let b = count(v, whole, most: most), a <= b else { return nil }
        return (a, b)
    }

    private static func course(_ v: JSONValue) -> ClientCourse? {
        let id = str(v, "course"), at = str(v, "at")
        guard isName(id), id.utf8.count <= 40, at.utf8.count <= 40, ms(at) > 0,
              let topics = part(v, "topicsDone", "topicsTotal", most: 1000), let first = part(v, "right", "tried"),
              let seconds = count(v, "seconds", most: 10_000_000), let hints = count(v, "hints"), let videos = count(v, "videos") else { return nil }
        let tests: [ClientCourse.Test] = (v["tests"]?.array ?? []).prefix(60).compactMap { t in
            guard let mark = part(t, "got", "of") else { return nil }
            return ClientCourse.Test(title: clip(str(t, "title"), 120), got: mark.0, of: mark.1, at: clip(str(t, "at"), 40))
        }
        let lessons: [ClientCourse.Lesson] = (v["lessons"]?.array ?? []).prefix(60).compactMap { l in
            guard let first = part(l, "right", "tried"), let seconds = count(l, "seconds", most: 10_000_000), let hints = count(l, "hints") else { return nil }
            return ClientCourse.Lesson(title: clip(str(l, "title"), 120), topic: count(l, "topic", most: 1000), done: l["done"]?.bool == true,
                                       seconds: seconds, right: first.0, tried: first.1, hints: hints,
                                       from: moment(l, "from"), to: moment(l, "to"), doneAt: moment(l, "doneAt", day: true))
        }
        var seen: Set<String> = []
        let days: [ClientCourse.Day] = (v["days"]?.array ?? []).suffix(60).compactMap(day).steady { $0.day < $1.day }.filter { seen.insert($0.day).inserted }
        return ClientCourse(id: id, at: at, topicsDone: topics.0, topicsTotal: topics.1, seconds: seconds, right: first.0, tried: first.1,
                            hints: hints, videos: videos, tests: tests, lessons: lessons, days: days)
    }

    /// `2026-12-23T16:05`, or with `day` the day alone; anything else is not known
    private static func moment(_ v: JSONValue, _ key: String, day: Bool = false) -> String? {
        let s = str(v, key), n = s.utf8.count
        guard n == 16 || (day && n == 10), let m = ClientActivity.Moment(s, .gmt), n == 10 || (m.minute != nil && s.utf8.dropFirst(10).first == 84) else { return nil }
        return s
    }

    /// nil: one that makes no sense, which costs that day only (a part or a time that makes none, only itself)
    private static func day(_ v: JSONValue) -> ClientCourse.Day? {
        let day = str(v, "day")
        guard ClientActivity.isDay(day), let first = part(v, "right", "tried"), let seconds = count(v, "seconds", most: 86_400),
              let hints = count(v, "hints"), let videos = count(v, "videos") else { return nil }
        let lessons: [String] = (v["lessons"]?.array ?? []).prefix(60).compactMap(\.string).map { clip($0, 120) }.filter { !$0.isEmpty }
        let parts: [ClientCourse.Part] = (v["parts"]?.array ?? []).prefix(60).compactMap { x in
            let lesson = clip(str(x, "lesson"), 120)
            guard !lesson.isEmpty, let first = part(x, "right", "tried"), let seconds = count(x, "seconds", most: 86_400) else { return nil }
            return ClientCourse.Part(lesson: lesson, seconds: seconds, times: ClientActivity.spans(x["times"]), right: first.0, tried: first.1)
        }
        return ClientCourse.Day(day: day, seconds: seconds, right: first.0, tried: first.1, hints: hints, videos: videos, times: ClientActivity.spans(v["times"]), lessons: lessons, parts: parts)
    }
}
