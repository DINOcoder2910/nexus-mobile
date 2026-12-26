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

    /// One line under an opened day: "Planner", "12m, opened 3 times"; a lesson has no value.
    public struct Line: Equatable, Sendable, Identifiable {
        public var id: Int
        public var name: String
        public var value: String
    }
    /// A day's totals, for what its sittings don't hold.
    public struct Group: Equatable, Sendable {
        public var title: String
        public var lines: [Line]
    }
    /// A place, or a thing done, on one day: `last` nil when the time isn't known.
    struct Tally: Equatable, Sendable {
        var name: String
        var n: Double
        var last: Int?
    }

    public struct Day: Equatable, Sendable {
        public var day: String
        public var minutes: Double
        public var spans: [Span]
        public var right = 0
        public var tried = 0
        public var groups: [Group] = []
        public var sittings: [Sitting] = []
        var places: [Tally] = []
        var did: [Tally] = []

        var used: Bool { minutes > 0 || !groups.isEmpty || !sittings.isEmpty }
    }

    public static let everything = "all"
    /// `everything`, or the course's id
    public var id: String
    public var name: String
    /// the used ones, oldest first
    public var days: [Day]
    /// their time zone, when their app says it
    public var zone: String?
    /// their Nexus itself told of a day (not only of a course)
    public var told = false
    /// a day says what was open when
    public var visits = false

    public var isCourse: Bool { id != Self.everything }

    static func lasted(_ spans: [Span]) -> Double { Double(spans.reduce(0) { $0 + $1.minutes }) }

    // MARK: all of Nexus

    /// The hub's answer about one person, or what `kept` made of it, with the days of their courses in it. What makes no sense is left out.
    public init(hub: JSONValue?, courses: [ClientCourse] = [], device: TimeZone = .current) {
        id = Self.everything
        name = "All of Nexus"
        zone = Clients.some(hub?["profile"], "tz")
        let here = zone.flatMap { TimeZone(identifier: $0) } ?? device
        var from: [String: JSONValue] = [:]
        for (day, v) in hub?["days"]?.object ?? [] where Self.isDay(day) { from[day] = v }
        var learnt: [String: [Learnt]] = [:]
        for c in courses { for d in c.days { learnt[d.day, default: []].append(Learnt(course: c, day: d)) } }
        days = Set(from.keys).union(learnt.keys).sorted().map { Self.day($0, from[$0], learnt[$0] ?? [], here) }.filter(\.used)
        told = from.contains { Self.day($0.key, $0.value, [], here).used }
        visits = from.values.contains { !($0["visits"]?.array ?? []).isEmpty }
    }

    private struct Learnt {
        var course: ClientCourse
        var day: ClientCourse.Day
    }

    private static func day(_ day: String, _ v: JSONValue?, _ learnt: [Learnt], _ zone: TimeZone) -> Day {
        let visits = visits(v?["visits"])
        let worked: [Worked] = learnt.flatMap { Self.worked($0.course, $0.day, zone) }
        let times = spans(v?["times"])
        let spans = spans(times, with: visits.map(\.span) + learnt.flatMap(\.day.times))
        let studied: Double = learnt.reduce(0) { $0 + Double($1.day.seconds) / 60 }
        let minutes: Double = !times.isEmpty ? lasted(spans) : max(number(v?["mins"]), spans.isEmpty ? studied : lasted(spans))
        // (a version that came in the middle of the day has visits for the rest of it alone: the totals stay too)
        let whole = !visits.isEmpty && times.allSatisfy { s in visits.contains { $0.span.from <= s.to && $0.span.to >= s.from } }
        let timed = Set(worked.map(\.title))
        var d = Day(day: day, minutes: minutes, spans: spans)
        d.groups = learnt.compactMap { Self.lessons($0, timed, zone) } + (whole ? [] : totals(v))
        d.sittings = sittings(spans, visits, worked)
        (d.places, d.did) = tallies(v, visits, learnt)
        return d
    }

    /// The day's places and what was done, with the last time of each when the visits say it. A course is a place too: its own screen, or its
    /// lessons' time when that is more, never both.
    private static func tallies(_ v: JSONValue?, _ visits: [Visit], _ learnt: [Learnt]) -> (places: [Tally], did: [Tally]) {
        var places: [Tally] = [], did: [Tally] = []
        func at(_ name: String, _ all: inout [Tally]) -> Int {
            if let i = all.firstIndex(where: { $0.name == name }) { return i }
            all.append(Tally(name: name, n: 0))
            return all.count - 1
        }
        for (k, s) in v?["screens"]?.object ?? [] { places[at(ActivityWords.screen(k), &places)].n += number(s["mins"]) }
        for (k, n) in v?["actions"]?.object ?? [] where whole(n) > 0 { did[at(ActivityWords.action(k), &did)].n += Double(whole(n)) }
        for x in visits {
            let i = at(ActivityWords.screen(x.screen), &places)
            places[i].last = max(places[i].last ?? 0, x.span.to)
            for c in x.did {
                if let i = did.firstIndex(where: { $0.name == ActivityWords.action(c.key) }) { did[i].last = max(did[i].last ?? 0, x.span.to) }
            }
        }
        for x in learnt {
            let i = at(x.course.name, &places)
            places[i].n = max(places[i].n, Double(x.day.seconds) / 60)
            if let end = x.day.times.last?.to { places[i].last = max(places[i].last ?? 0, end) }
        }
        return (places, did)
    }

    /// A course's lessons and marks of a day that has no times for them.
    private static func lessons(_ x: Learnt, _ timed: Set<String>, _ zone: TimeZone) -> Group? {
        let marks = marks(x.course, x.day.day, zone).filter { !timed.contains($0.0) }
        let names = x.day.lessons.filter { n in !timed.contains(n) && !marks.contains { $0.0 == n } }
        return group(x.course.name, names.map { ($0, "") } + marks)
    }

    private static func marks(_ c: ClientCourse, _ day: String, _ zone: TimeZone) -> [(String, String)] {
        c.tests.filter { Moment($0.at, zone)?.day == day }.map { ($0.name, $0.mark) }
    }

    private static func group(_ title: String, _ all: [(String, String)]) -> Group? {
        all.isEmpty ? nil : Group(title: title, lines: all.enumerated().map { Line(id: $0.offset, name: $0.element.0, value: $0.element.1) })
    }

    /// Only what the page shows, to keep on the device: the hub's answer also has their messages, chats and errors.
    public static func kept(_ hub: JSONValue) -> JSONValue {
        var days: [(String, JSONValue)] = []
        for (day, v) in hub["days"]?.object ?? [] {
            var one: [(String, JSONValue)] = []
            for k in ["mins", "times", "screens", "actions", "visits"] { if let x = v[k] { one.append((k, x)) } }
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
        days = c.days.map { x in
            let worked = Self.worked(c, x, here), timed = Set(worked.map(\.title)), spans = Self.spans(x.times, with: worked.map(\.span))
            var did: [(String, String)] = []
            if x.tried > 0 { did.append(("Right first time", "\(x.right) of \(x.tried)")) }
            if x.hints > 0 { did.append(("Hints used", "\(x.hints)")) }
            if x.videos > 0 { did.append(("Videos played", "\(x.videos)")) }
            did += Self.marks(c, x.day, here).filter { !timed.contains($0.0) }
            let names = x.lessons.filter { !timed.contains($0) }
            var d = Day(day: x.day, minutes: spans.isEmpty ? Double(x.seconds) / 60 : Self.lasted(spans), spans: spans, right: x.right, tried: x.tried)
            d.groups = [Self.group(names.count == 1 ? "Lesson" : "Lessons", names.map { ($0, "") }), Self.group("What they did", did)].compactMap { $0 }
            d.sittings = Self.sittings(spans, [], worked, own: true)
            return d
        }
        .filter(\.used).steady { $0.day < $1.day }
    }

    /// A day's totals: its screens and what was done.
    private static func totals(_ v: JSONValue?) -> [Group] {
        // several keys can be one place ("subject/study/learn", "subject/study/cards")
        var places: [String: (mins: Double, opens: Int)] = [:]
        for (key, s) in v?["screens"]?.object ?? [] {
            let name = ActivityWords.screen(key)
            let had = places[name] ?? (0, 0)
            places[name] = (had.mins + number(s["mins"]), had.opens + whole(s["opens"]))
        }
        let order = places.sorted { a, b in a.value.mins == b.value.mins ? ActivityWords.before(a.key, b.key) : a.value.mins > b.value.mins }
        let screens: [(String, String)] = order.map { name, s in
            let time = s.mins >= 0.5 ? ActivityWords.time(s.mins) : "under 1m"
            return (name, time + (s.opens == 0 ? "" : s.opens == 1 ? ", opened once" : ", opened \(s.opens) times"))
        }
        var done: [String: Int] = [:]
        for (key, n) in v?["actions"]?.object ?? [] where whole(n) > 0 { done[ActivityWords.action(key), default: 0] += whole(n) }
        let most = done.sorted { a, b in a.value == b.value ? ActivityWords.before(a.key, b.key) : a.value > b.value }
        return [group("Screens", screens), group("What they did", most.map { ($0.key, "\($0.value)") })].compactMap { $0 }
    }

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

    /// Those that make sense, earliest first.
    static func spans(_ v: JSONValue?) -> [Span] {
        (v?.array ?? []).prefix(mostSpans).compactMap(span).steady { $0.from < $1.from }
    }

    static func clock(_ s: String?) -> Int? {
        let b = Array((s ?? "").utf8)
        guard b.count == 5, b[2] == 58, [0, 1, 3, 4].allSatisfy({ (48...57).contains(b[$0]) }) else { return nil }
        let h = Int(b[0] - 48) * 10 + Int(b[1] - 48), m = Int(b[3] - 48) * 10 + Int(b[4] - 48)
        return h < 24 && m < 60 ? h * 60 + m : nil
    }

    static func number(_ v: JSONValue?) -> Double {
        guard let n = v?.number, n.isFinite, n > 0 else { return 0 }
        return min(n, 1_000_000)
    }
    static func whole(_ v: JSONValue?) -> Int { Int(number(v).rounded()) }

    static func iso(_ d: Date, _ zone: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: d)
        return Days.text(p.year ?? 1970, p.month ?? 1, p.day ?? 1)
    }
}

// MARK: what the page shows

/// The Activity part, ready to draw: one line in words, a few numbers, the last days with the newest on top, and what they use.
public struct ClientActivityLook: Equatable, Sendable {
    /// A share of the track, 0 to 1.
    public struct Bar: Equatable, Sendable {
        public var start: Double
        public var width: Double
    }
    public struct Row: Equatable, Sendable, Identifiable {
        /// the day
        public var id: String
        /// "Today", "Tue 23 Dec"
        public var name: String
        /// "43m"; "" for a day without use
        public var total: String
        public var bars: [Bar]
        /// used, but only the total is known
        public var noTimes: Bool
        /// "4:05 to 4:47 PM, 8:00 PM"
        public var times: String
        public var groups: [ClientActivity.Group]
        public var sittings: [ClientActivity.Sitting]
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

    /// A row of what they use, or of what they did, over the last 14 days.
    public struct Use: Equatable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String
        /// "1h 5m", or how many times
        public var amount: String
        /// of the longest, 0 to 1
        public var share: Double
        /// "3 days"
        public var days: String
        /// "Today, 7:45 PM", the day alone when the time isn't known
        public var last: String
        public var spoken: String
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
    /// the day that starts opened
    public var newest: String
    /// there are used days before the first row
    public var earlier: Bool
    /// not of a course: its lessons are its card
    public var places: [Use]
    public var did: [Use]

    public static let days = 14

    /// `shown`: how many days, 14 more a press of Earlier days.
    public init(_ a: ClientActivity, shown: Int = ClientActivityLook.days, now: Date = Date(), device: TimeZone = .current) {
        let theirs = a.zone.flatMap { TimeZone(identifier: $0) }
        let used = a.days
        var today = ClientActivity.iso(now, theirs ?? device)
        // it may be tomorrow there already, when their zone isn't known
        if theirs == nil, used.contains(where: { $0.day == Days.add(today, 1) }) { today = Days.add(today, 1) }
        let past = used.filter { $0.day <= today }
        empty = past.isEmpty
        last = past.last.map { Self.last($0, today) } ?? ""
        newest = past.last?.day ?? ""
        zone = nil
        if let z = a.zone, let theirs, theirs.secondsFromGMT(for: now) != device.secondsFromGMT(for: now) { zone = "Times are theirs (\(z))" }

        let start = Days.add(today, 1 - Self.days)
        let recent = past.filter { $0.day >= start }
        let monday = Days.weekStart(today)
        let week = past.filter { $0.day >= monday }
        let sum = { (l: [ClientActivity.Day]) -> Double in l.reduce(0) { $0 + $1.minutes } }
        var facts: [(String, String)] = [
            ("Time this week", week.isEmpty ? "none yet" : ActivityWords.time(sum(week))),
            ("Days used", "\(recent.count) of the last \(Self.days)"),
            ("A usual day", recent.isEmpty ? "none yet" : ActivityWords.time(sum(recent) / Double(recent.count))),
        ]
        if let usually = Self.usual(recent.map(\.spans)) { facts.append(("Usually on", usually)) }
        if a.isCourse {
            let tried = week.reduce(0) { $0 + $1.tried }, right = week.reduce(0) { $0 + $1.right }
            facts.append(("Right first time this week", tried > 0 ? "\(right) of \(tried)" : "none yet"))
        }
        self.facts = facts.enumerated().map { ClientCourse.Fact(id: $0.offset, name: $0.element.0, value: $0.element.1) }

        let begin = Days.add(today, 1 - shown), seen = past.filter { $0.day >= begin }
        earlier = past.count > seen.count
        let axis = Self.axis(seen.flatMap(\.spans))
        hours = axis.map(Self.hours) ?? []
        var byDay: [String: ClientActivity.Day] = [:]
        for d in seen { byDay[d.day] = d }
        rows = (0..<shown).map { back in
            let day = Days.add(today, -back)
            return Self.row(day, day == today ? "Today" : Days.label(day), byDay[day], axis)
        }
        places = a.isCourse ? [] : Self.uses(recent, today, \.places) { ActivityWords.time($0) }
        did = a.isCourse ? [] : Self.uses(recent, today, \.did) { "\(Int($0))" }
    }

    private static func row(_ day: String, _ name: String, _ d: ClientActivity.Day?, _ axis: ClosedRange<Int>?) -> Row {
        let spoken = ActivityWords.spoken(day, d)
        guard let d else { return Row(id: day, name: name, total: "", bars: [], noTimes: false, times: "", groups: [], sittings: [], spoken: spoken, used: false) }
        var bars: [Bar] = []
        if let axis {
            let whole = Double((axis.upperBound - axis.lowerBound) * 60)
            for s in d.spans { bars.append(Bar(start: Double(s.from - axis.lowerBound * 60) / whole, width: Double(s.minutes) / whole)) }
        }
        return Row(id: day, name: name, total: ActivityWords.time(d.minutes), bars: bars, noTimes: d.spans.isEmpty,
                   times: d.spans.map(ActivityWords.clock).joined(separator: ", "), groups: d.groups, sittings: d.sittings, spoken: spoken, used: true)
    }

    /// A row a place (time, days, last used) or a thing done (times, last time), the most first.
    private static func uses(_ days: [ClientActivity.Day], _ today: String, _ of: KeyPath<ClientActivity.Day, [ClientActivity.Tally]>, _ words: (Double) -> String) -> [Use] {
        var all: [String: (n: Double, days: Int, last: String)] = [:]
        // (oldest first: the newest day's time is what stays)
        for d in days {
            for x in d[keyPath: of] {
                let had = all[x.name] ?? (0, 0, "")
                all[x.name] = (had.n + x.n, had.days + 1, ActivityWords.upper(ActivityWords.when(.init(day: d.day, minute: x.last), today)))
            }
        }
        let order = all.sorted { a, b in a.value.n == b.value.n ? ActivityWords.before(a.key, b.key) : a.value.n > b.value.n }
        let most = max(1, order.first?.value.n ?? 0)
        return order.map { name, x in
            let on = x.days == 1 ? "1 day" : "\(x.days) days", amount = words(x.n)
            return Use(name: name, amount: amount, share: x.n / most, days: on, last: x.last, spoken: "\(name), \(amount), \(on), last \(x.last)")
        }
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
            Hour(id: h, name: ActivityWords.hour(h), at: Double(h - axis.lowerBound) / Double(wide))
        }
    }

    /// the days that say anything of when they were there, at least
    private static let enough = 3
    /// how much of their time the usual stretch holds
    private static let mostly = 0.8

    /// "4 to 9 PM": the shortest run of whole hours, over midnight too, that holds most of their time; nil with too few days, or no such run.
    static func usual(_ days: [[ClientActivity.Span]]) -> String? {
        let timed = days.filter { !$0.isEmpty }
        guard timed.count >= enough else { return nil }
        var hours = [Int](repeating: 0, count: 24)
        for s in timed.joined() { for m in s.from..<max(s.to, s.from + 1) { hours[(m / 60) % 24] += 1 } }
        let all = Double(hours.reduce(0, +)) * mostly
        for long in 1...12 {
            var best = (at: 0, sum: -1)
            for h in 0..<24 {
                let sum = (0..<long).reduce(0) { $0 + hours[(h + $1) % 24] }
                if sum > best.sum { best = (h, sum) }
            }
            guard Double(best.sum) >= all else { continue }
            let h = best.at, end = (h + long) % 24
            let same = ActivityWords.half(h * 60) == ActivityWords.half(end * 60)
            return "\(same ? "\(h % 12 == 0 ? 12 : h % 12)" : ActivityWords.hour(h)) to \(ActivityWords.hour(end))"
        }
        return nil
    }

    private static func last(_ d: ClientActivity.Day, _ today: String) -> String {
        "Last here \(ActivityWords.day(d.day, today))" + (d.spans.last.map { ", " + ActivityWords.clock($0) } ?? "")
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
