import Foundation

/// How a client's app is going for everyone on it (Clients, "How it's going"; the laptop's community/Health.tsx): the hub's answer about all of
/// them (`GET /v2/community`) as the page shows it. Four numbers, people each day, what they use, how far setup got, each one's last 14 days,
/// the rest, and at the side who needs a look, then everyone. Only the Community's people share this.
public struct ClientGoing: Equatable, Sendable {
    /// One of the numbers at the top; `bad` when it is one to look at.
    public struct Number: Equatable, Sendable, Identifiable {
        public var id: String
        public var value: String
        public var words: String
        public var bad = false
    }

    /// The most of something: its name, how long against the longest (0 to 1), the number.
    public struct Bar: Equatable, Sendable, Identifiable {
        public var name: String
        public var share: Double
        public var value: String
        public var id: String { name }
    }

    /// How many were there on a day.
    public struct EachDay: Equatable, Sendable, Identifiable {
        public var day: String
        public var people: Int
        public var share: Double
        public var isToday: Bool
        /// "Today: 6 people"
        public var words: String
        public var id: String { day }
    }

    /// A day of one person's last 14: `step` 0 to 4 (nothing, a few minutes, up to half an hour, up to an hour, more).
    public struct Cell: Equatable, Sendable, Identifiable {
        public var day: String
        public var step: Int
        public var id: String { day }
    }

    public struct Person: Equatable, Sendable, Identifiable {
        /// the hub's name for their Nexus
        public var id: String
        public var name: String
        /// "Planner and Today, 6 h in 30 days"
        public var uses: String
        /// "2 h ago"
        public var last: String
        public var errors: Int
        /// what is wrong, for who needs a look; nil when nothing is
        public var need: String?
        /// who they are among the client's people, when they are there: their chat
        public var chat: String?
        public var cells: [Cell]
        /// "Last here yesterday, 4:05 to 4:47 PM" and "2h 5m", over the 14 days
        public var lastHere: String
        public var total: String
        public var mostUsed: String?
    }

    public struct Fact: Equatable, Sendable, Identifiable {
        public var name: String
        public var value: String
        public var id: String { name }
    }

    public var numbers: [Number] = []
    public var days: [EachDay] = []
    public var screens: [Bar] = []
    public var actions: [Bar] = []
    public var setup: [Bar] = []
    public var versions: [Bar] = []
    public var errorsByVersion: [Bar] = []
    public var ai: [Bar] = []
    public var slow: [Bar] = []
    public var facts: [Fact] = []
    /// everyone, the one there last first
    public var people: [Person] = []
    /// the ones with errors, the most first, then the ones gone quiet, the longest first
    public var needs: [Person] = []
    /// the hub says each one's days (one from before Dec 25 2026 doesn't)
    public var hasCells = false

    /// Under the days: the first one, and the last with how many.
    public var ends: (first: String, last: String)? {
        guard let a = days.first, let b = days.last else { return nil }
        return (Days.label(a.day), b.isToday ? "today, \(b.people)" : Days.label(b.day))
    }
    /// The 14 days of everyone's squares.
    public var cellDays: [String] { people.first?.cells.map(\.day) ?? [] }

    // MARK: from the hub

    /// `client`: whose people have the chats. `today`: his today.
    public init(hub: JSONValue, client: Client?, today: String, now: Date = Date(), zone: TimeZone = .current) {
        let rows: [JSONValue] = (hub["people"]?.array ?? []).filter { !Clients.str($0, "install").isEmpty }
        guard !rows.isEmpty else { return }
        let clock = now.timeIntervalSince1970
        let totals: JSONValue = hub["totals"] ?? .null
        func total(_ k: String) -> Int { ClientActivity.whole(totals[k]) }

        days = Self.eachDay(hub["activeByDay"]?.array ?? [], today: today)
        numbers = Self.numbers(rows, totals, toldToday: days.last { $0.isToday }?.people, today: today, clock: clock, zone: zone)

        screens = Self.bars(Self.named(hub["screens"], ActivityWords.screen) { ClientActivity.number($0["mins"]) })
        actions = Self.bars(Self.named(hub["actions"], ActivityWords.action))
        setup = Self.bars(Self.named(hub["setup"], Self.step))
        let called = { (v: String) -> String in client?.versionName(v) ?? ClientVersions.short(v) }
        versions = Self.bars(Self.named(hub["versions"], called))
        errorsByVersion = Self.bars(Self.named(hub["errorsByVersion"], called))
        ai = Self.bars(Self.named(hub["ai"], ActivityWords.spaced))
        slow = Self.bars(Self.named(hub["slow"], ActivityWords.screen))
        let pulse = ClientActivity.number(totals["pulse"])
        facts = [Fact(name: "New this week", value: "\(total("new7"))"), Fact(name: "Gone quiet", value: "\(total("quiet"))"),
                 Fact(name: "Building their own", value: "\(total("builders"))"), Fact(name: "How it's going", value: pulse > 0 ? "\(JSONValue.format(pulse)) / 5" : "nobody said yet")]

        // each one's days; tomorrow is the last column when somebody is there already
        hasCells = rows.contains { $0["days14"]?.object != nil }
        let used: [[ClientActivity.Day]] = rows.map { r in
            ClientActivity(hub: .object([("days", r["days14"] ?? .null)])).days.filter(\.used)
        }
        let next = Days.add(today, 1)
        let end: String = used.contains { $0.contains { $0.day == next } } ? next : today

        var chats: [String: String] = [:]
        if let client {
            for p in client.people {
                if let who = ClientActivity.install(of: p.name, emails: client.emails(of: p.id), in: hub), chats[who] == nil { chats[who] = p.id }
            }
        }
        var all: [(person: Person, at: Double, quiet: Bool)] = []
        for (r, d) in zip(rows, used) {
            let at = Self.lastAt(r), id = Clients.str(r, "install"), quiet = r["quiet"]?.bool == true
            var p = Person(id: id, name: Self.name(r), uses: Self.uses(r), last: Self.ago(at, today: today, clock: clock, zone: zone),
                           errors: ClientActivity.whole(r["errors30"]), chat: chats[id], cells: [], lastHere: "", total: "")
            if p.errors > 0 {
                p.need = "\(p.errors) \(p.errors == 1 ? "error" : "errors") in 30 days"
            } else if quiet {
                let n = max(1, Self.sinceDays(at, clock))
                p.need = "Hasn't opened it for \(n == 1 ? "a day" : "\(n) days")"
            }
            Self.strip(&p, d, end: end)
            if let first = r["top"]?.array?.first?.string, !first.isEmpty { p.mostUsed = "Most used: \(ActivityWords.screen(first))" }
            all.append((p, at, quiet))
        }
        people = Self.sorted(all) { $0.at > $1.at }.map(\.person)
        needs = Self.sorted(all.filter { $0.person.errors > 0 }) { $0.person.errors > $1.person.errors }.map(\.person)
            + Self.sorted(all.filter { $0.quiet && $0.person.errors == 0 }) { $0.at < $1.at }.map(\.person)
    }

    /// Only what the page shows, to keep on the device while the G14 can't be reached.
    public static func kept(_ hub: JSONValue) -> JSONValue {
        func only(_ v: JSONValue, _ keys: [String]) -> JSONValue { .object(keys.compactMap { k in v[k].map { (k, $0) } }) }
        let people = (hub["people"]?.array ?? []).map {
            only($0, ["install", "name", "email", "first", "last", "lastActive", "quiet", "mins30", "errors30", "top", "days14"])
        }
        let rest = only(hub, ["totals", "screens", "actions", "ai", "slow", "versions", "setup", "errorsByVersion", "activeByDay"])
        return rest.setting("people", .array(people))
    }

    // MARK: its parts

    private static func numbers(_ rows: [JSONValue], _ totals: JSONValue, toldToday: Int?, today: String, clock: Double, zone: TimeZone) -> [Number] {
        func total(_ k: String) -> Int { ClientActivity.whole(totals[k]) }
        let count = total("people")
        let fresh = rows.filter { ClientActivity.seconds($0["first"]) > clock - 30 * 86_400 }.count
        let there = toldToday ?? rows.filter { r in
            let at = ClientActivity.seconds(r["lastActive"])
            return at > 0 && ClientActivity.iso(Date(timeIntervalSince1970: at), zone) >= today
        }.count
        let errors = total("errors30") + total("crashes30")
        let from = rows.filter { ClientActivity.whole($0["errors30"]) > 0 }.count
        var all = [
            Number(id: "people", value: "\(count)", words: (count == 1 ? "person" : "people") + (fresh > 0 ? ", \(fresh) new this month" : "")),
            Number(id: "today", value: "\(there)", words: "opened it today, \(total("active7")) this week"),
            Number(id: "errors", value: grouped(Double(errors)), words: (errors == 1 ? "error" : "errors") + " in 30 days" + (from == 0 ? "" : from == 1 ? ", from one person" : ", from \(from) people"), bad: errors > 0),
        ]
        let start = ClientActivity.number(totals["startMs"])
        if start > 0 { all.append(Number(id: "start", value: secondsWords(start), words: "to start, usually")) }
        return all
    }

    /// The hub leaves out a day nobody was there: here it is one with nobody, so the days keep their distance.
    private static func eachDay(_ told: [JSONValue], today: String) -> [EachDay] {
        var by: [String: Int] = [:]
        for d in told { if let day = d["day"]?.string, ClientActivity.isDay(day) { by[day] = ClientActivity.whole(d["people"]) } }
        guard let last = by.keys.max() else { return [] }
        let from = Days.add(last, -30)
        guard let first = by.keys.filter({ $0 >= from }).min() else { return [] }
        let most = Double(max(1, by.filter { $0.key >= from }.values.max() ?? 1))
        return (0...max(0, Days.between(first, last))).map { i in
            let day = Days.add(first, i), n = by[day] ?? 0
            let name = day == today ? "Today" : ActivityWords.long(day)
            return EachDay(day: day, people: n, share: Double(n) / most, isToday: day == today, words: "\(name): \(n) \(n == 1 ? "person" : "people")")
        }
    }

    private static func strip(_ p: inout Person, _ days: [ClientActivity.Day], end: String) {
        let first = Days.add(end, 1 - ClientActivityLook.days)
        let recent = days.filter { $0.day >= first && $0.day <= end }
        p.cells = (0..<ClientActivityLook.days).map { i in
            let day = Days.add(first, i)
            guard let d = recent.first(where: { $0.day == day }) else { return Cell(day: day, step: 0) }
            return Cell(day: day, step: d.minutes < 10 ? 1 : d.minutes < 30 ? 2 : d.minutes < 60 ? 3 : 4)
        }
        guard let newest = recent.last else { p.lastHere = "Not here in the last \(ClientActivityLook.days) days"; return }
        p.lastHere = ClientActivityLook.last(newest, end)
        p.total = ActivityWords.time(recent.reduce(0) { $0 + $1.minutes })
    }

    private static let steps = ["guide": "Guide opened", "task": "First task", "class": "First class", "cal": "Calendar joined", "build": "First change built"]
    private static func step(_ k: String) -> String { steps[k] ?? ActivityWords.spaced(k) }

    private static func name(_ r: JSONValue) -> String {
        let n = Clients.str(r, "name").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Someone" : n
    }
    private static func lastAt(_ r: JSONValue) -> Double {
        let active = ClientActivity.seconds(r["lastActive"])
        return active > 0 ? active : ClientActivity.seconds(r["last"])
    }
    private static func sinceDays(_ at: Double, _ clock: Double) -> Int { Int(max(0, (clock - at) / 86_400)) }

    /// When they were last there, short: "now", "2 h ago", "yesterday", "9 days ago".
    static func ago(_ at: Double, today: String, clock: Double, zone: TimeZone) -> String {
        guard at > 0 else { return "" }
        let s = clock - at, day = ClientActivity.iso(Date(timeIntervalSince1970: at), zone)
        if s < 600 { return "now" }
        if s < 3600 { return "\(Int((s / 60).rounded())) min ago" }
        // (after midnight his today is still the day before)
        if s < 72_000 && day >= today { return "\(Int((s / 3600).rounded())) h ago" }
        return day >= Days.add(today, -1) ? "yesterday" : "\(max(2, sinceDays(at, clock))) days ago"
    }

    private static func uses(_ r: JSONValue) -> String {
        let m = ClientActivity.whole(r["mins30"])
        guard m > 0 else { return "Not used in 30 days" }
        var most: [String] = []
        for k in (r["top"]?.array ?? []).compactMap(\.string) where most.count < 2 {
            let n = ActivityWords.screen(k)
            if !most.contains(n) { most.append(n) }
        }
        let time = m < 60 ? "\(m) min" : "\(Int((Double(m) / 60).rounded())) h"
        return (most.isEmpty ? "" : most.joined(separator: " and ") + ", ") + time + " in 30 days"
    }

    // MARK: bars

    /// Counts by name in words; two that read the same are one.
    static func named(_ v: JSONValue?, _ words: (String) -> String, _ count: (JSONValue) -> Double = { ClientActivity.number($0) }) -> [(String, Double)] {
        var order: [String] = [], by: [String: Double] = [:]
        for (k, n) in v?.object ?? [] where !ActivityWords.itself.contains(k) {
            let name = words(k)
            if by[name] == nil { order.append(name) }
            by[name, default: 0] += count(n)
        }
        return order.map { ($0, by[$0] ?? 0) }
    }

    static func bars(_ all: [(String, Double)], most: Int = 8) -> [Bar] {
        let top = sorted(all.filter { $0.1 > 0 }) { $0.1 > $1.1 }.prefix(most)
        guard let hi = top.first?.1 else { return [] }
        return top.map { Bar(name: $0.0, share: $0.1 / hi, value: grouped($0.1)) }
    }

    /// Sorted, those that are equal as they were.
    private static func sorted<T>(_ all: [T], _ before: (T, T) -> Bool) -> [T] {
        all.enumerated().sorted { a, b in before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset) }.map(\.element)
    }

    /// "1,204"
    static func grouped(_ n: Double) -> String {
        var out = ""
        let digits = String(Int(n.rounded()))
        for (i, c) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return out
    }

    /// "1.2 s"
    static func secondsWords(_ ms: Double) -> String {
        let tenths = Int((ms / 100).rounded())
        return "\(tenths / 10).\(tenths % 10) s"
    }
}

/// One of them in full (`GET /v2/community/person`), as their card at the side shows it. Their messages, build chats and check-ups stay on the laptop.
public struct ClientGoingPerson: Equatable, Sendable {
    public struct Minutes: Equatable, Sendable, Identifiable {
        public var day: String
        public var share: Double
        /// "Sat 28 Nov: 43 min"
        public var words: String
        public var id: String { day }
    }
    public struct Failure: Equatable, Sendable, Identifiable {
        public var id: Int
        public var at: String
        public var version: String
        /// where it was, and what it said
        public var words: String
    }

    public var name: String
    /// what the hub calls them, or that they build their own
    public var tag: String
    public var account: [ClientGoing.Fact]
    /// the days they used it, 30 at most
    public var days: [Minutes]
    /// minutes in those days
    public var screens: [ClientGoing.Bar]
    /// the newest first, 12 at most
    public var errors: [Failure]
    public var computer: [ClientGoing.Fact]

    /// `about`: what each version is called. `when`: a moment in the page's words.
    public init(hub: JSONValue, about: ClientVersions = ClientVersions(), when: (Date) -> String) {
        let p: JSONValue = hub["profile"] ?? .null
        func said(_ v: JSONValue?, _ k: String) -> String? { v.flatMap { Clients.some($0, k) } }
        func moment(_ k: String) -> String? {
            let s = ClientActivity.seconds(p[k])
            return s > 0 ? when(Date(timeIntervalSince1970: s)) : nil
        }
        func facts(_ all: [(String, String?)]) -> [ClientGoing.Fact] {
            all.compactMap { name, value in value.flatMap { $0.isEmpty ? nil : ClientGoing.Fact(name: name, value: $0) } }
        }
        name = said(p, "name") ?? "Someone"
        tag = p["sharing"]?["building"]?.bool == true ? "building their own" : said(p, "sender") ?? ""

        let acct = p["account"]
        let mail = said(acct, "email").map { acct?["checked"]?.bool == true ? $0 : $0 + " (not checked yet)" }
        let score = ClientActivity.number(p["pulse"]?["score"])
        account = facts([("Google account", mail ?? "not signed in"), ("Username", said(acct, "username").map { "@" + $0 }), ("Last active", moment("lastActive")),
                         ("How it's going", score > 0 ? "\(JSONValue.format(score)) / 5" : nil)])

        let told = (hub["days"]?.object ?? []).filter { ClientActivity.isDay($0.0) }.sorted { $0.0 < $1.0 }.suffix(30)
        let most = max(1, told.map { ClientActivity.number($0.1["mins"]) }.max() ?? 1)
        days = told.map { day, v in
            let m = ClientActivity.number(v["mins"])
            return Minutes(day: day, share: m / most, words: "\(Days.label(day)): \(Int(m.rounded())) min")
        }
        let each = told.flatMap { ClientGoing.named($0.1["screens"], ActivityWords.screen) { ClientActivity.number($0["mins"]) } }
        var order: [String] = [], by: [String: Double] = [:]
        for (n, m) in each {
            if by[n] == nil { order.append(n) }
            by[n, default: 0] += m
        }
        screens = ClientGoing.bars(order.map { ($0, by[$0] ?? 0) })

        errors = (hub["errors"]?.array ?? []).suffix(12).reversed().enumerated().map { i, e in
            let at = String(Clients.str(e, "at").replacingOccurrences(of: "T", with: " ").prefix(16))
            let place = Clients.str(e, "where"), message = Clients.str(e, "message")
            return Failure(id: i, at: at, version: about.name(Clients.str(e, "version")), words: place.isEmpty ? message : "\(place): \(message)")
        }

        let device = p["device"]
        func size(_ k: String) -> String? {
            let n = ClientActivity.number(device?[k])
            return n > 0 ? "\(JSONValue.format(n)) GB" : nil
        }
        let system: String
        switch said(p, "os") {
        case "macos"?: system = "Mac"
        case "windows"?: system = "Windows"
        case let other: system = other ?? ""
        }
        var version = said(p, "version").map(about.name)
        if !system.isEmpty { version = version.map { "\($0) on \(system)" } ?? system }
        if let more = said(p, "osVersion") { version = version.map { "\($0) (\(more))" } }
        let start = ClientActivity.number(p["startMs"])
        let modules = (p["modules"]?.object ?? []).filter { $0.1.bool == true }.map(\.0).joined(separator: ", ")
        let update = hub["update"]
        let sent = said(update, "version").map { about.name($0) + (ClientActivity.number(update?["installed"]) > 0 || update?["installed"]?.bool == true ? ", installed" : ", not yet") }
        computer = facts([
            ("Installed", said(p, "installed")), ("Last seen", moment("last")), ("Version", version), ("Screen", said(device, "screen")),
            ("Memory", size("memGb")), ("Free disk", size("diskFreeGb")), ("Time zone", said(p, "tz")), ("AI", said(p, "ai")),
            ("Start time", start > 0 ? ClientGoing.secondsWords(start) : nil), ("Modules on", modules),
            ("Setup done", (p["setup"]?.array ?? []).compactMap(\.string).joined(separator: ", ")), ("Update failed", said(p, "updateFailed")), ("Update sent", sent),
        ])
    }
}

extension ClientActivity {
    /// A moment as the hub counts it, in seconds (`number` stops at a million).
    static func seconds(_ v: JSONValue?) -> Double {
        guard let n = v?.number, n.isFinite, n > 0, n < 1e11 else { return 0 }
        return n
    }
}

extension Client {
    /// Whether its app says how it is going for everyone: only the Community's does (the laptop's List.tsx).
    public var hasGoing: Bool { id == Clients.community }
    /// Every address one of its people signed in with.
    public func emails(of person: String) -> [String] {
        guard let who = access.people.first(where: { $0.id == person }) else { return [] }
        return [who.email].compactMap { $0 } + who.accounts.compactMap(\.email)
    }
}
