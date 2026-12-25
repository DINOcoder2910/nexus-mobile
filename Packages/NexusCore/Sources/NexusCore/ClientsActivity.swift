import Foundation

/// When someone uses the app and how much they do, for the Activity part of their page (nexus Clients › a person › Health): all of Nexus,
/// from what their own app shares through the hub (`GET /v2/community/person`), or one course, from the `days` in its progress.json.
public struct ClientActivity: Equatable, Sendable, Identifiable {
    /// Minutes into the day, start <= end.
    public struct Span: Equatable, Sendable {
        public var from: Int
        public var to: Int
        public init(from: Int, to: Int) { self.from = from; self.to = to }
        /// at least one: a look counts
        var minutes: Int { max(1, to - from) }
    }

    /// One line under an opened day: "Planner", "12 min, opened 3 times".
    public struct Line: Equatable, Sendable, Identifiable {
        public var id: Int
        public var name: String
        public var value: String
    }

    public struct Day: Equatable, Sendable {
        public var day: String
        /// what it says itself, for a day without times
        public var told: Int
        public var spans: [Span]
        public var right = 0
        public var tried = 0
        public var lines: [Line] = []

        public var minutes: Int { spans.isEmpty ? told : spans.reduce(0) { $0 + $1.minutes } }
        var used: Bool { minutes > 0 || !lines.isEmpty }
    }

    public static let everything = "all"
    /// `everything`, or the course's id
    public var id: String
    public var name: String
    /// oldest first
    public var days: [Day]
    /// their time zone, when their app says it
    public var zone: String?

    public var isCourse: Bool { id != Self.everything }

    // MARK: all of Nexus

    /// The hub's answer about one person, or what `kept` made of it. What makes no sense is left out.
    public init(hub: JSONValue) {
        id = Self.everything
        name = "All of Nexus"
        zone = Clients.some(hub["profile"], "tz")
        var all: [Day] = []
        for (day, v) in hub["days"]?.object ?? [] where Self.isDay(day) {
            let spans: [Span] = (v["times"]?.array ?? []).prefix(Self.mostSpans).compactMap(Self.span)
            var d = Day(day: day, told: Self.whole(v["mins"]), spans: spans.sorted { $0.from < $1.from })
            d.lines = Self.lines(v)
            all.append(d)
        }
        days = all.sorted { $0.day < $1.day }
    }

    /// Only what the page shows, to keep on the device: the hub's answer also has their messages, chats and errors.
    public static func kept(_ hub: JSONValue) -> JSONValue {
        var days: [(String, JSONValue)] = []
        for (day, v) in hub["days"]?.object ?? [] {
            var one: [(String, JSONValue)] = []
            for k in ["mins", "times", "screens", "actions"] { if let x = v[k] { one.append((k, x)) } }
            days.append((day, .object(one)))
        }
        let profile: JSONValue = .object([("tz", hub["profile"]?["tz"] ?? .null)])
        return .object([("profile", profile), ("days", .object(days))])
    }

    /// Which of the hub's people (`GET /v2/community`) someone at the client is: by email, else the only one without an email who has
    /// their name or first name. Someone with two computers is there twice: the one used last.
    public static func install(of name: String, emails: [String], in hub: JSONValue) -> String? {
        func plain(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let rows: [JSONValue] = (hub["people"]?.array ?? []).filter { !Clients.str($0, "install").isEmpty }
        let mails: Set<String> = Set(emails.map(plain).filter { !$0.isEmpty })
        let same: [JSONValue] = rows.filter { mails.contains(plain(Clients.str($0, "email"))) }
        let latest = same.max { ($0["lastActive"]?.number ?? 0) < ($1["lastActive"]?.number ?? 0) }
        if let latest { return Clients.str(latest, "install") }
        let whole = plain(name)
        guard !whole.isEmpty else { return nil }
        let first: String = whole.split(separator: " ").first.map { String($0) } ?? whole
        let named: [JSONValue] = rows.filter { r in
            let n = plain(Clients.str(r, "name"))
            return plain(Clients.str(r, "email")).isEmpty && (n == whole || n == first)
        }
        return named.count == 1 ? Clients.str(named[0], "install") : nil
    }

    // MARK: a course

    /// `zone`: theirs when known, for the day a test was taken.
    public init(course c: ClientCourse, zone: String? = nil, device: TimeZone = .current) {
        id = c.id
        name = c.name
        self.zone = zone
        let here = zone.flatMap { TimeZone(identifier: $0) } ?? device
        var tests: [String: [ClientCourse.Test]] = [:]
        for t in c.tests {
            guard let d = Clients.date(t.at) else { continue }
            tests[Self.iso(d, here), default: []].append(t)
        }
        var all: [Day] = c.days.map { x in
            let told = x.seconds > 0 ? max(1, Int((Double(x.seconds) / 60).rounded())) : 0
            var d = Day(day: x.day, told: told, spans: x.times.sorted { $0.from < $1.from }, right: x.right, tried: x.tried)
            d.lines = Self.lines(x, tests[x.day] ?? [])
            return d
        }
        all.sort { $0.day < $1.day }
        days = all
    }

    private static func lines(_ d: ClientCourse.Day, _ tests: [ClientCourse.Test]) -> [Line] {
        var all: [(String, String)] = []
        if !d.lessons.isEmpty { all.append((d.lessons.count == 1 ? "Lesson" : "Lessons", d.lessons.joined(separator: ", "))) }
        if d.tried > 0 { all.append(("Right first time", "\(d.right) of \(d.tried)")) }
        if d.hints > 0 { all.append(("Hints used", "\(d.hints)")) }
        if d.videos > 0 { all.append(("Videos played", "\(d.videos)")) }
        for t in tests { all.append((t.title.isEmpty ? "Test" : t.title, "\(t.got) of \(t.of)")) }
        return numbered(all)
    }

    // MARK: words for what the laptop counts

    private static func lines(_ v: JSONValue) -> [Line] {
        // several keys can be one place ("subject/study/learn", "subject/study/cards")
        var places: [String: (mins: Double, opens: Int)] = [:]
        for (key, s) in v["screens"]?.object ?? [] {
            let name = screen(key)
            let had = places[name] ?? (0, 0)
            places[name] = (had.mins + number(s["mins"]), had.opens + whole(s["opens"]))
        }
        let order = places.sorted { a, b in a.value.mins == b.value.mins ? a.key < b.key : a.value.mins > b.value.mins }
        var all: [(String, String)] = []
        for (name, s) in order {
            let time = s.mins >= 0.5 ? "\(Int(s.mins.rounded())) min" : "under 1 min"
            let opens = s.opens == 0 ? "" : s.opens == 1 ? ", opened once" : ", opened \(s.opens) times"
            all.append((name, time + opens))
        }
        var done: [String: Int] = [:]
        for (key, n) in v["actions"]?.object ?? [] {
            let many = whole(n)
            if many > 0 { done[action(key), default: 0] += many }
        }
        let most = done.sorted { a, b in a.value == b.value ? a.key < b.key : a.value > b.value }
        for (name, n) in most { all.append((name, "\(n)")) }
        return numbered(all)
    }

    /// "planner" -> "Planner", "settings/look" -> "Settings", "subject/study/learn" -> "A class, Study"
    static func screen(_ key: String) -> String {
        let parts = key.split(separator: "/").map { String($0) }
        guard let first = parts.first else { return "Nexus" }
        if first == "subject" { return parts.count > 1 ? "A class, " + spaced(parts[1]) : "A class" }
        return spaced(first)
    }

    private static let actions: [String: String] = [
        "tick": "Tasks ticked", "taskAdd": "Tasks added", "taskEdit": "Tasks changed", "capture": "Things captured", "parseLine": "Lines typed in a quick add",
        "newFile": "Files made", "claudeTurn": "Questions to Claude", "tutorTurn": "Questions to the tutor", "recordingBegin": "Recordings started",
    ]
    /// The laptop counts commands by their name: the common ones in words, the rest as they are, spaced ("cardGrade" -> "Card grade").
    static func action(_ key: String) -> String { actions[key] ?? spaced(key) }

    private static func spaced(_ key: String) -> String {
        var out = ""
        for c in key {
            if c == "-" || c == "_" || c == "." || c == ":" { out.append(" ") }
            else if c.isUppercase, let last = out.last, last != " ", !last.isUppercase { out.append(" " + c.lowercased()) }
            else { out.append(c) }
        }
        return out.prefix(1).uppercased() + out.dropFirst()
    }

    private static func numbered(_ all: [(String, String)]) -> [Line] { all.enumerated().map { Line(id: $0.offset, name: $0.element.0, value: $0.element.1) } }

    // MARK: reading

    static let mostSpans = 48

    static func isDay(_ s: String) -> Bool {
        guard Days.isIso(s), let (y, m, d) = Days.parts(s), (1...12).contains(m), d >= 1 else { return false }
        return d <= Days.length(y, m)
    }

    /// `["16:05", "16:48"]`
    static func span(_ v: JSONValue) -> Span? {
        guard let two = v.array, two.count == 2, let a = clock(two[0].string), let b = clock(two[1].string), a <= b else { return nil }
        return Span(from: a, to: b)
    }

    private static func clock(_ s: String?) -> Int? {
        let b = Array((s ?? "").utf8)
        guard b.count == 5, b[2] == 58, [0, 1, 3, 4].allSatisfy({ (48...57).contains(b[$0]) }) else { return nil }
        let h = Int(b[0] - 48) * 10 + Int(b[1] - 48), m = Int(b[3] - 48) * 10 + Int(b[4] - 48)
        return h < 24 && m < 60 ? h * 60 + m : nil
    }

    private static func number(_ v: JSONValue?) -> Double {
        guard let n = v?.number, n.isFinite, n > 0 else { return 0 }
        return min(n, 1_000_000)
    }
    private static func whole(_ v: JSONValue?) -> Int { Int(number(v).rounded()) }

    static func iso(_ d: Date, _ zone: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: d)
        return Days.text(p.year ?? 1970, p.month ?? 1, p.day ?? 1)
    }
}

// MARK: what the page shows

/// The Activity part, ready to draw: one line in words, a few numbers, and the last 14 days with the newest on top.
public struct ClientActivityLook: Equatable, Sendable {
    /// A share of the track, 0 to 1.
    public struct Bar: Equatable, Sendable {
        public var start: Double
        public var width: Double
    }
    public struct Row: Equatable, Sendable, Identifiable {
        /// the day
        public var id: String
        /// "Tue 23 Dec"
        public var name: String
        /// "43m"; "" for a day without use
        public var total: String
        public var bars: [Bar]
        /// used, but only the total is known
        public var noTimes: Bool
        public var lines: [ClientActivity.Line]
        /// "Tuesday 23 December, 43 minutes, 4:05 to 4:47 PM"
        public var spoken: String
        public var used: Bool
    }
    public struct Hour: Equatable, Sendable, Identifiable {
        public var id: Int
        /// "4 PM"
        public var name: String
        /// where it stands on the track, 0 to 1
        public var at: Double
    }

    /// nothing was ever used
    public var empty: Bool
    /// "Last here today, 4:05 to 4:47 PM"
    public var last: String
    public var facts: [ClientCourse.Fact]
    public var rows: [Row]
    /// none when no day says its times
    public var hours: [Hour]
    /// "Times are theirs (Asia/Dubai)", when their clock isn't this device's
    public var zone: String?

    static let shown = 14

    public init(_ a: ClientActivity, now: Date = Date(), device: TimeZone = .current) {
        let theirs = a.zone.flatMap { TimeZone(identifier: $0) }
        let used: [ClientActivity.Day] = a.days.filter(\.used)
        var today = ClientActivity.iso(now, theirs ?? device)
        // it may be tomorrow there already, when their zone isn't known
        if theirs == nil, used.contains(where: { $0.day == Days.add(today, 1) }) { today = Days.add(today, 1) }
        let past = used.filter { $0.day <= today }
        empty = past.isEmpty
        last = past.last.map { Self.last($0, today) } ?? ""
        zone = nil
        if let z = a.zone, let theirs, theirs.secondsFromGMT(for: now) != device.secondsFromGMT(for: now) { zone = "Times are theirs (\(z))" }

        let start = Days.add(today, 1 - Self.shown)
        let recent = past.filter { $0.day >= start }
        let monday = Days.weekStart(today)
        let week = past.filter { $0.day >= monday }
        let weekMinutes = week.reduce(0) { $0 + $1.minutes }
        let all = recent.reduce(0) { $0 + $1.minutes }
        let usual = recent.isEmpty ? 0 : Int((Double(all) / Double(recent.count)).rounded())
        var facts: [(String, String)] = [
            ("Time this week", weekMinutes > 0 ? Self.time(weekMinutes) : "None yet"),
            ("Days used", "\(recent.count) of the last \(Self.shown)"),
            ("A usual day", usual > 0 ? Self.time(usual) : "None yet"),
        ]
        if a.isCourse {
            let tried = week.reduce(0) { $0 + $1.tried }, right = week.reduce(0) { $0 + $1.right }
            facts.append(("Right first time this week", tried > 0 ? "\(right) of \(tried)" : "None yet"))
        }
        self.facts = facts.enumerated().map { ClientCourse.Fact(id: $0.offset, name: $0.element.0, value: $0.element.1) }

        let axis = Self.axis(recent.flatMap(\.spans))
        hours = axis.map(Self.hours) ?? []
        var byDay: [String: ClientActivity.Day] = [:]
        for d in recent { byDay[d.day] = d }
        rows = (0..<Self.shown).map { back in
            let day = Days.add(today, -back)
            return Self.row(day, byDay[day], axis)
        }
    }

    private static func row(_ day: String, _ d: ClientActivity.Day?, _ axis: ClosedRange<Int>?) -> Row {
        let name = Days.label(day), long = Self.long(day)
        guard let d else { return Row(id: day, name: name, total: "", bars: [], noTimes: false, lines: [], spoken: "\(long), nothing", used: false) }
        var bars: [Bar] = []
        if let axis {
            let whole = Double((axis.upperBound - axis.lowerBound) * 60)
            for s in d.spans { bars.append(Bar(start: Double(s.from - axis.lowerBound * 60) / whole, width: Double(s.minutes) / whole)) }
        }
        var said = [long]
        if d.minutes > 0 { said.append(minutes(d.minutes)) }
        let noTimes = d.spans.isEmpty && d.minutes > 0
        if noTimes { said.append("time of day not recorded") }
        said += d.spans.map(Self.clock)
        return Row(id: day, name: name, total: d.minutes > 0 ? time(d.minutes) : "", bars: bars, noTimes: noTimes, lines: d.lines, spoken: said.joined(separator: ", "), used: true)
    }

    // MARK: the hours

    /// The whole hours that hold every span, at least 6 of them.
    static func axis(_ spans: [ClientActivity.Span]) -> ClosedRange<Int>? {
        guard let first = spans.map(\.from).min(), let end = spans.map(\.to).max() else { return nil }
        var from = first / 60, to = max(first / 60 + 1, (end + 59) / 60)
        let short = 6 - (to - from)
        if short > 0 {
            from -= short / 2
            to += short - short / 2
            if from < 0 { to -= from; from = 0 }
            if to > 24 { from -= to - 24; to = 24 }
        }
        return from...to
    }

    /// Three to five of them, evenly apart.
    static func hours(_ axis: ClosedRange<Int>) -> [Hour] {
        let wide = axis.upperBound - axis.lowerBound
        let step = wide <= 8 ? 2 : wide <= 12 ? 3 : wide <= 16 ? 4 : 6
        return stride(from: axis.lowerBound, through: axis.upperBound, by: step).map { h in
            Hour(id: h, name: "\(h % 12 == 0 ? 12 : h % 12) \(half(h * 60))", at: Double(h - axis.lowerBound) / Double(wide))
        }
    }

    // MARK: words

    private static func half(_ minute: Int) -> String { (minute / 60) % 24 < 12 ? "AM" : "PM" }

    /// "4:05 to 4:47 PM", "11:50 AM to 12:20 PM", "4:05 PM" for a moment
    static func clock(_ s: ClientActivity.Span) -> String {
        func at(_ m: Int) -> String {
            let h = (m / 60) % 12, rest = m % 60
            return "\(h == 0 ? 12 : h):\(rest < 10 ? "0" : "")\(rest)"
        }
        let end = "\(at(s.to)) \(half(s.to))"
        if s.from == s.to { return end }
        return half(s.from) == half(s.to) ? "\(at(s.from)) to \(end)" : "\(at(s.from)) \(half(s.from)) to \(end)"
    }

    private static func last(_ d: ClientActivity.Day, _ today: String) -> String {
        let when = d.day == today ? "today" : d.day == Days.add(today, -1) ? "yesterday" : Days.label(d.day)
        guard let s = d.spans.last else { return "Last here \(when)" }
        return "Last here \(when), \(clock(s))"
    }

    private static func time(_ minutes: Int) -> String { ClientCourse.spent(minutes * 60) }

    /// "1 hour 5 minutes"
    private static func minutes(_ n: Int) -> String {
        let h = n / 60, m = n % 60
        var parts: [String] = []
        if h > 0 { parts.append(h == 1 ? "1 hour" : "\(h) hours") }
        if m > 0 { parts.append(m == 1 ? "1 minute" : "\(m) minutes") }
        return parts.joined(separator: " ")
    }

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// "Tuesday 23 December"
    private static func long(_ day: String) -> String {
        guard let (_, m, d) = Days.parts(day), (1...12).contains(m) else { return day }
        return "\(weekdays[Days.weekday(day)]) \(d) \(months[m - 1])"
    }
}

extension ClientPersonPage {
    /// Whether what they do in all of Nexus is known: only the Community's people share it.
    public var sharesUse: Bool { client.id == Clients.community }
    /// Whether there is an Activity part at all.
    public var hasActivity: Bool { sharesUse || !courses.isEmpty }
    /// Every address they signed in with.
    public var emails: [String] {
        guard let who = client.access.people.first(where: { $0.id == person.id }) else { return [] }
        return [who.email].compactMap { $0 } + who.accounts.compactMap(\.email)
    }
}

extension Clients {
    /// The client that is everyone on Nexus itself.
    public static let community = "community"
}
