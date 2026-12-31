import Foundation

/// What is being tried for money (nexus `desktop/src/income/whatistried.ts`, backend `moneytried.rs`): samples, emails, bids, talks, tests and
/// lessons, for all of Money or one idea, with every message and bid as one kind of row. What a reply means and how sure a test is are
/// Claude's and come in the records.
public struct MoneyTried: Equatable, Sendable {
    public enum Tone: String, Sendable { case none, out, good, no, bad }
    public enum Back: String, CaseIterable, Sendable { case back, waiting, unsent, ended }

    /// something that happened on an idea; made with a title and a link or a picture, it is a sample
    public struct Entry: Equatable, Identifiable, Sendable {
        public var id = "", stream = "", day = "", kind = "", text = "", with = "", from = "", link = "", title = "", picture = ""
        public var isSample: Bool { kind == "made" && !title.isEmpty && !(link.isEmpty && picture.isEmpty) }
        public var word: String { ["made": "Made", "test": "Tested", "result": "Result", "learned": "Learned", "talk": "Talked", "decided": "Decided"][kind] ?? "" }
        /// its link opens in the browser
        public var web: URL? { MoneyTried.web(link) }
    }

    public struct Said: Equatable, Sendable {
        /// `at` is this device's own day and time
        public var from = "", at = "", said = "", words = ""
        /// how, when it wasn't by email; why they said no; what they told us and what it taught
        public var via = "", why = "", info = "", learned = ""
        public var ours: Bool { from == "us" }
    }

    public struct Promise: Equatable, Sendable { public var ours = true, what = "", due = "", done = false }
    public struct Fact: Equatable, Sendable { public var name = "", value = "" }

    public struct Email: Equatable, Sendable {
        public var id = "", company = "", person = "", to = "", stream = "", offer = "", subject = "", why = "", text = "", sent = "", planned = ""
        public var next = "", due = ""
        /// how long they took to answer, the test it is part of, its sample and its place in Gmail
        public var took = "", test = "", link = "", gmail = ""
        /// what came of it, what each side promised, and what the email is like
        public var outcome: [String] = []
        public var agreed: [Promise] = []
        public var about: [Fact] = []
        public var talk: [Said] = []
    }

    public struct Bid: Equatable, Sendable {
        public var id = "", stream = "", title = "", site = "", poster = "", link = "", budget = "", price = "", average = "", closes = "", sample = ""
        public var state = "ready", sent = "", text = "", attach = "", note = "", seen = ""
        public var others = 0
        public static let states = ["ready", "sent", "talking", "won", "lost", "closed"]
        public static func says(_ state: String) -> String {
            ["ready": "Not sent yet", "sent": "I sent it", "talking": "They answered", "won": "Won", "lost": "Lost", "closed": "The job closed"][state] ?? state
        }
        /// what can have happened next
        public var can: [String] { ["ready": ["sent"], "sent": ["talking", "won", "lost"], "talking": ["won", "lost"]][state] ?? [] }
        /// its job closed before the bid went in (`now`: the local clock, YYYY-MM-DDTHH:MM)
        public func missed(_ now: String) -> Bool { state == "ready" && !closes.isEmpty && (closes.count > 10 ? closes : closes + "T24:00") <= now }
    }

    public struct Test: Equatable, Identifiable, Sendable {
        public struct Arm: Equatable, Sendable {
            public var name = ""
            public var sent = 0, replied = 0, good = 0, planned = 0, bounced = 0, won = 0
            /// the ids of its emails
            public var emails: [String] = []
        }
        public var id = "", question = "", guess = "", decide = "", hold = "", closed = "", says = "", sure = ""
        public var arms: [Arm] = []
    }
    public struct Lesson: Equatable, Sendable { public var says = "", use = "", sure = "", day = "" }
    public struct Compare: Equatable, Sendable { public var name = ""; public var rows: [Test.Arm] = [] }

    /// what lies in an idea's folder: `count` files in a folder, `size` of a file
    public struct File: Equatable, Identifiable, Sendable {
        public var name = "", path = "", day = ""
        public var count: Int?, size: Int?
        public var id: String { path }
        public var isFolder: Bool { count != nil }
        public var words: String {
            if let count { return MoneyIdeas.count(count, "file") }
            let b = Double(size ?? 0)
            return b >= 1e6 ? String(format: "%.1f MB", b / 1e6) : "\(max(1, Int((b / 1e3).rounded()))) KB"
        }
    }

    /// a message of ours or theirs, a talk noted by hand or a bid, as one row
    public struct Row: Equatable, Identifiable, Sendable {
        public var id: String
        public var who: String
        /// the idea's id and name
        public var stream: String
        public var idea: String
        public var price = "", subject = "", said = "", words = "", at = ""
        /// a day or time it is planned for or closes
        public var planned = ""
        public var tone = Tone.none
        public var back = Back.unsent
        public var email: Email?
        public var bid: Bid?
        public var find = ""
    }

    public var entries: [Entry] = []
    public var emails: [Email] = []
    public var rows: [Row] = []
    public var tests: [Test] = []
    public var lessons: [Lesson] = []
    public var compare: [Compare] = []
    /// how many are written, sent, answered, good, won and paid, and when the mail was last read
    public var total: [String: Double] = [:]
    public var checked = Moment()
    public var toTry: [(what: String, why: String)] = []
    public var folder = ""
    public var files: [File] = []
    /// a record that could not be read, in words
    public var broken: [String] = []

    public var samples: [Entry] { entries.filter(\.isSample) }

    public static func == (a: MoneyTried, b: MoneyTried) -> Bool {
        a.entries == b.entries && a.rows == b.rows && a.tests == b.tests && a.lessons == b.lessons && a.compare == b.compare && a.folder == b.folder
            && a.files == b.files && a.broken == b.broken && a.total == b.total && a.checked == b.checked && a.toTry.map(\.what) == b.toTry.map(\.what)
    }

    public static func web(_ link: String) -> URL? { link.lowercased().hasPrefix("https://") ? URL(string: link) : nil }

    /// `now`: the local clock, YYYY-MM-DDTHH:MM, for whether a job is still open
    public init(_ v: JSONValue?, streams: [MoneyMap.Stream], now: String, zone: TimeZone = .current) {
        let mail = v?["emails"]
        entries = (v?["tried"]?.array ?? []).map(Self.entry)
        emails = (mail?["emails"]?.array ?? []).map { Self.email($0, zone) }
        tests = (mail?["tests"]?.array ?? []).map(Self.test)
        lessons = (mail?["lessons"]?.array ?? []).map { Lesson(says: Self.s($0, "says"), use: Self.s($0, "use"), sure: Self.s($0, "sure"), day: Moment(Self.s($0, "at"), zone: zone).day) }
        compare = (mail?["compare"]?.array ?? []).map { c in
            Compare(name: Self.s(c, "name"), rows: (c["rows"]?.array ?? []).map { Self.arm($0, name: "kind") })
        }
        toTry = (mail?["next"]?.array ?? []).map { (Self.s($0, "try"), Self.s($0, "why")) }
        for (k, n) in mail?["total"]?.object ?? [] { if let n = n.number { total[k] = n } }
        checked = Moment(mail.map { Self.s($0, "checked") } ?? "", zone: zone)
        folder = v.map { Self.s($0, "folder") } ?? ""
        files = (v?["files"]?.array ?? []).map { f in
            File(name: Self.s(f, "name"), path: Self.s(f, "path"), day: Self.s(f, "day"), count: f["count"]?.number.map { Int($0) }, size: f["size"]?.number.map { Int($0) })
        }
        broken = (v?["broken"]?.object ?? []).compactMap { k, why in why.string.map { "The \(k == "tried" ? "log of what was tried" : k) could not be read: \($0)" } }

        let names = Dictionary(streams.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let raw = mail?["emails"]?.array ?? []
        var all = zip(emails, raw).map { Self.row($0, raw: $1, names) }
        all += entries.filter { $0.kind == "talk" }.map { Self.row($0, names) }
        all += (v?["bids"]?.array ?? []).map { Self.row(Self.bid($0), names, now) }
        // what isn't sent has had nothing happen yet: after everything else, the soonest first
        rows = all.enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if x.at.isEmpty != y.at.isEmpty { return y.at.isEmpty }
            if x.at != y.at { return x.at > y.at }
            let p = x.planned.isEmpty ? "9" : x.planned, q = y.planned.isEmpty ? "9" : y.planned
            return p == q ? a.offset < b.offset : p < q
        }.map(\.element)
    }

    public func rows(_ back: Back?, _ typed: String = "") -> [Row] {
        rows.filter { (back == nil || $0.back == back) && MoneyIdeas.has($0.find, typed) }
    }

    // MARK: reading

    private static func s(_ v: JSONValue, _ k: String) -> String { v[k]?.string ?? "" }
    private static func n(_ v: JSONValue, _ k: String) -> Int { Int(v[k]?.number ?? 0) }
    private static func flat(_ t: String) -> String { t.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private static func entry(_ v: JSONValue) -> Entry {
        var e = Entry()
        e.id = s(v, "id")
        e.stream = s(v, "stream")
        e.day = s(v, "day")
        e.kind = s(v, "kind")
        e.text = s(v, "text")
        e.with = s(v, "with")
        e.from = s(v, "from")
        e.link = s(v, "link")
        e.title = s(v, "title")
        e.picture = s(v, "picture")
        return e
    }

    /// a written time as this device's own day and time; one that can't be read stays as it is
    private static func at(_ v: JSONValue, _ k: String, _ zone: TimeZone) -> String {
        let m = Moment(s(v, k), zone: zone)
        return m.isEmpty ? s(v, k) : m.stamp
    }

    private static func email(_ v: JSONValue, _ zone: TimeZone) -> Email {
        var e = Email()
        e.id = s(v, "id")
        e.company = s(v, "company")
        e.person = s(v, "person")
        e.to = s(v, "to")
        e.stream = s(v, "stream")
        e.offer = s(v, "offer")
        e.subject = s(v, "subject")
        e.why = s(v, "why")
        e.text = s(v, "text")
        e.sent = at(v, "sent", zone)
        e.planned = s(v, "planned")
        e.next = v["next"].map { s($0, "what") } ?? ""
        e.due = v["next"].map { s($0, "due") } ?? ""
        e.took = s(v, "took")
        e.test = s(v, "test")
        e.link = s(v, "link")
        e.gmail = s(v, "gmail")
        if let o = v["outcome"] {
            // (what it says again of how it stands is said once)
            let said = s(o, "said") == s(v, "said") ? "" : s(o, "said")
            let paid = o["paid"]?.number.map { $0 > 0 ? "\(MoneyMap.rupees(Int($0))) paid" : "" } ?? ""
            e.outcome = [said, paid, s(o, "note")].filter { !$0.isEmpty }
        }
        e.agreed = (v["agreed"]?.array ?? []).map { a in
            Promise(ours: s(a, "by") != "them", what: s(a, "what"), due: s(a, "due"), done: a["done"]?.bool ?? !s(a, "done").isEmpty)
        }.filter { !$0.what.isEmpty }
        e.about = (v["about"]?.array ?? []).map { Fact(name: s($0, "name"), value: s($0, "value")) }.filter { !$0.value.isEmpty }
        e.talk = (v["talk"]?.array ?? []).map { t in
            Said(from: s(t, "from"), at: at(t, "at", zone), said: s(t, "said"), words: s(t, "words"),
                 via: s(t, "via") == "email" ? "" : s(t, "via"), why: s(t, "why"), info: s(t, "info"), learned: s(t, "learned"))
        }
        return e
    }

    private static func bid(_ v: JSONValue) -> Bid {
        var b = Bid()
        b.id = s(v, "id")
        b.stream = s(v, "stream")
        b.title = s(v, "title")
        b.site = s(v, "site")
        b.poster = s(v, "poster")
        b.link = s(v, "link")
        b.budget = s(v, "budget")
        b.price = s(v, "price")
        b.average = s(v, "average")
        b.closes = s(v, "closes")
        b.sample = s(v, "sample")
        b.state = v["state"]?.string ?? "ready"
        b.sent = s(v, "sent")
        b.text = s(v, "text")
        b.attach = s(v, "attach")
        b.note = s(v, "note")
        b.seen = s(v, "seen")
        b.others = n(v, "bids")
        return b
    }

    private static func arm(_ v: JSONValue, name: String) -> Test.Arm {
        Test.Arm(name: s(v, name), sent: n(v, "sent"), replied: n(v, "replied"), good: n(v, "good"), planned: n(v, "planned"), bounced: n(v, "bounced"),
                 won: n(v, "won"), emails: (v["emails"]?.array ?? []).compactMap(\.string))
    }

    private static func test(_ v: JSONValue) -> Test {
        var t = Test()
        t.id = s(v, "id")
        t.question = s(v, "question")
        t.guess = s(v, "guess")
        t.decide = s(v, "decide")
        t.hold = s(v, "hold")
        t.closed = s(v, "closed")
        t.says = t.closed.isEmpty || s(v, "verdict").isEmpty ? s(v, "says") : s(v, "verdict")
        t.sure = s(v, "sure")
        t.arms = (v["arms"]?.array ?? []).map { arm($0, name: "name") }
        return t
    }

    // MARK: rows

    private static func row(_ e: Email, raw: JSONValue, _ names: [String: String]) -> Row {
        let state = s(raw, "state")
        let theirs = e.talk.last { !$0.ours }
        let tone = Tone(rawValue: s(raw, "tone")) ?? .none
        // (a machine's answer and a failed delivery are not somebody writing back)
        let wrote = theirs != nil && state != "auto" && state != "bounce"
        var r = Row(id: e.id, who: e.company, stream: e.stream, idea: names[e.stream] ?? e.offer)
        r.price = raw["price"]?.number.map { MoneyMap.rupees(Int($0)) } ?? ""
        r.subject = e.subject
        r.said = raw["said"]?.string ?? (e.sent.isEmpty ? "Not sent" : "Sent")
        r.words = flat(theirs?.words ?? "")
        r.at = e.talk.last?.at ?? e.sent
        r.planned = e.sent.isEmpty ? e.planned : ""
        r.tone = tone
        r.back = e.sent.isEmpty ? .unsent : wrote ? .back : tone == .bad || tone == .no ? .ended : .waiting
        r.email = e
        r.find = ([e.company, e.person, e.to, e.subject, e.offer, r.idea, r.said, r.price, e.text] + e.talk.map(\.words)).joined(separator: " ")
        return r
    }

    private static func row(_ x: Entry, _ names: [String: String]) -> Row {
        let ours = x.from == "us"
        var r = Row(id: "note-\(x.id)", who: x.with.isEmpty ? "Somebody" : x.with, stream: x.stream, idea: names[x.stream] ?? "")
        r.said = ours ? "You told them" : "They said"
        r.words = flat(x.text)
        r.at = x.day
        r.tone = ours ? .out : .good
        r.back = ours ? .waiting : .back
        r.find = [r.who, r.idea, x.text].joined(separator: " ")
        return r
    }

    private static func row(_ b: Bid, _ names: [String: String], _ now: String) -> Row {
        let known: [String: (Tone, String, Back)] = [
            "ready": (.none, "Bid ready", .unsent), "sent": (.out, "Bid sent", .waiting), "talking": (.good, "They answered", .back),
            "won": (.good, "Won", .back), "lost": (.no, "Lost", .ended), "closed": (.no, "Closed", .ended),
        ]
        let at: (Tone, String, Back) = b.missed(now) ? (.no, "Closed before it went", .ended) : known[b.state] ?? (.none, "Bid ready", .unsent)
        var r = Row(id: "bid-\(b.id)", who: b.title, stream: b.stream, idea: names[b.stream] ?? "")
        r.price = b.price
        r.subject = [b.site.isEmpty ? "A job" : "Job on \(b.site)", b.others > 0 ? "\(MoneyIdeas.count(b.others, "bid")) so far" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        r.tone = at.0
        r.said = at.1
        r.back = at.2
        r.at = b.sent
        r.planned = b.sent.isEmpty ? b.closes : ""
        r.bid = b
        r.find = [b.title, b.site, b.poster, r.idea, b.text, b.price, b.note, r.said].joined(separator: " ")
        return r
    }
}
