import Foundation

/// What is being tried on each money stream (nexus docs/data-format.md "What is being tried"; the backend's `moneyTried`): the pitch
/// emails as Claude's own tool worked them out, and the entries of what was made, tested, learned and talked about. Nothing is worked out
/// again here but what depends on today: which steps are late, which conversations wait. Every key may be missing: a missing one is
/// empty, and a list's broken item never takes the rest with it.
public struct MoneyTried: Equatable, Sendable {
    /// a moment on this device's clock: its day, and its time when one was written
    public struct Moment: Hashable, Comparable, Sendable {
        public var day = ""
        public var clock = ""

        public var isEmpty: Bool { day.isEmpty }
        public static func < (a: Moment, b: Moment) -> Bool { (a.day, a.clock) < (b.day, b.clock) }
        /// "Mon 7 Dec, 10:20"
        public var words: String { isEmpty ? "" : clock.isEmpty ? Days.label(day) : "\(Days.label(day)), \(clock)" }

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

    public enum Tone: String, Sendable { case none, out, good, no, bad }

    public struct Step: Equatable, Sendable {
        public var what: String
        public var due: String
    }

    public struct Promise: Equatable, Sendable {
        public var ours: Bool
        public var what: String
        public var due: String
        public var done: Bool
    }

    public struct Fact: Equatable, Sendable {
        public var name: String
        public var value: String
    }

    /// one message of a conversation, word for word
    public struct Said: Equatable, Sendable {
        public var ours: Bool
        public var at: Moment
        public var via: String
        public var said: String
        public var why: String
        public var words: String
        public var info: String
        public var learned: String
    }

    public struct Email: Equatable, Identifiable, Sendable {
        public var id: String
        public var company: String
        public var person: String
        public var to: String
        public var stream: String
        public var offer: String
        public var test: String
        public var price: Double?
        public var subject: String
        public var why: String
        public var link: String
        public var gmail: String
        public var state: String
        public var said: String
        public var tone: Tone
        public var planned: String
        public var sent: Moment
        public var took: String
        public var next: Step?
        public var outcome: [String]
        public var agreed: [Promise]
        public var about: [Fact]
        public var text: String
        public var talk: [Said]

        public var name: String { company.isEmpty ? (person.isEmpty ? to : person) : company }
        public var isSent: Bool { !sent.isEmpty || talk.contains(where: \.ours) }
        /// somebody wrote back: an automatic reply or one that came back undelivered isn't somebody
        public var wroteBack: Bool { tone == .good || tone == .no || (state != "auto" && state != "bounce" && talk.contains { !$0.ours }) }
        public var waiting: Bool { isSent && !wroteBack && state != "bounce" }
        /// the last thing that happened in it; empty for one that isn't sent
        public var last: Moment { talk.map(\.at).max().map { max($0, sent) } ?? sent }
        /// what happened, in a word or two
        public var stateWords: String { said.isEmpty ? (isSent ? "Sent" : "Not sent") : said }
        /// the unsent words: once it is sent they are the conversation's first message
        public var unsent: String { isSent ? "" : text }
        /// the words that left, when the conversation doesn't hold them
        public var sentText: String { isSent && !talk.contains(where: \.ours) ? text : "" }
    }

    public struct Version: Equatable, Sendable {
        public var name: String
        public var sent: Int
        public var planned: Int
        public var bounced: Int
        public var replied: Int
        public var good: Int
        public var won: Int
        public var emails: [String]

        /// "1 of 3 good replies"
        public var score: String { sent == 0 ? "Nothing sent yet" : "\(good) of \(sent) good \(sent == 1 ? "reply" : "replies")" }
        /// what the score leaves out
        public var rest: String {
            [won > 0 ? "\(won) won" : "", planned > 0 ? "\(planned) still to send" : "", bounced > 0 ? "\(bounced) didn't arrive" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    public struct Test: Equatable, Identifiable, Sendable {
        public var id: String
        public var stream: String
        public var question: String
        public var by: String
        public var guess: String
        public var decide: String
        public var hold: String
        public var opened: Moment
        public var closed: Moment
        public var verdict: String
        public var sure: String
        public var says: String
        public var versions: [Version]

        public var isClosed: Bool { !closed.isEmpty || !verdict.isEmpty }
    }

    public struct Kind: Equatable, Sendable {
        public var kind: String
        public var sent: Int
        public var replied: Int
        public var good: Int
        public var won: Int

        /// how much of the bar is full: the good replies out of what was sent
        public var share: Double { sent > 0 ? min(1, max(0, Double(good) / Double(sent))) : 0 }
        public var words: String { "\(good) of \(sent) good" + (replied > 0 ? ", \(replied) wrote back" : "") + (won > 0 ? ", \(won) won" : "") }
    }

    public struct Compare: Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        public var rows: [Kind]
    }

    public struct Lesson: Equatable, Identifiable, Sendable {
        public var id: String
        public var says: String
        public var use: String
        public var sure: String
        public var at: Moment
        public var stream: String
    }

    public struct Idea: Equatable, Identifiable, Sendable {
        public var id: String
        public var what: String
        public var why: String
    }

    /// something that happened on a stream (`tried.yaml`)
    public struct Entry: Equatable, Identifiable, Sendable {
        public var id: String
        public var stream: String
        public var day: String
        public var kind: String
        public var text: String
        public var with: String
        public var from: String
        public var link: String

        public var kindWord: String {
            switch kind {
            case "made": return "Made"
            case "test": return "Test"
            case "result": return "Result"
            case "learned": return "Learned"
            case "talk": return from == "them" ? "They said" : "Talked"
            case "decided": return "Decided"
            default: return "Note"
            }
        }
    }

    public var emails: [Email] = []
    public var tests: [Test] = []
    public var compare: [Compare] = []
    public var lessons: [Lesson] = []
    public var ideas: [Idea] = []
    public var entries: [Entry] = []
    public var total: [String: Double] = [:]
    public var checked = Moment()
    /// what couldn't be read, in words
    public var broken: [String] = []

    public init() {}

    // MARK: reading

    public init(_ v: JSONValue, zone: TimeZone = .current) {
        func text(_ x: JSONValue?, _ k: String) -> String {
            guard let y = x?[k] else { return "" }
            return y.string ?? y.number.map(Self.plain) ?? ""
        }
        func whole(_ x: JSONValue?, _ k: String) -> Int { max(0, Int(exactly: (x?[k]?.number ?? 0).rounded()) ?? 0) }
        func list(_ x: JSONValue?, _ k: String) -> [JSONValue] { (x?[k]?.array ?? []).filter { $0.object != nil } }
        func at(_ x: JSONValue?, _ k: String) -> Moment { Moment(text(x, k), zone: zone) }
        /// an id of its own for one without, so two of them never share a row
        func named(_ x: JSONValue, _ i: Int, _ kind: String) -> String { text(x, "id").isEmpty ? "\(kind)-\(i)" : text(x, "id") }

        let e = v["emails"]
        emails = Self.once(list(e, "emails").enumerated().map { i, m in
            let next = Step(what: text(m["next"], "what"), due: String(text(m["next"], "due").prefix(10)))
            let paid = m["outcome"]?["paid"]
            var outcome = [text(m["outcome"], "said")]
            if let n = paid?.number, n > 0 { outcome.append("Paid \(MoneyMap.rupees(Int(exactly: n.rounded()) ?? 0))") } else if let t = paid?.string, !t.isEmpty { outcome.append("Paid \(t)") }
            outcome.append(text(m["outcome"], "note"))
            return Email(id: named(m, i, "email"), company: text(m, "company"), person: text(m, "person"), to: text(m, "to"), stream: text(m, "stream"), offer: text(m, "offer"),
                         test: text(m, "test"), price: m["price"]?.number, subject: text(m, "subject"), why: text(m, "why"), link: text(m, "link"), gmail: text(m, "gmail"),
                         state: text(m, "state"), said: text(m, "said"), tone: Tone(rawValue: text(m, "tone")) ?? .none, planned: String(text(m, "planned").prefix(10)),
                         sent: at(m, "sent"), took: text(m, "took"), next: next.what.isEmpty ? nil : next, outcome: outcome.filter { !$0.isEmpty },
                         agreed: list(m, "agreed").map { a in
                             Promise(ours: text(a, "by") != "them", what: text(a, "what"), due: String(text(a, "due").prefix(10)), done: a["done"]?.bool ?? !text(a, "done").isEmpty)
                         }.filter { !$0.what.isEmpty },
                         about: list(m, "about").map { Fact(name: text($0, "name"), value: text($0, "value")) }.filter { !$0.value.isEmpty },
                         text: text(m, "text"),
                         talk: list(m, "talk").map { t in
                             Said(ours: text(t, "from") != "them", at: at(t, "at"), via: text(t, "via"), said: text(t, "said"), why: text(t, "why"), words: text(t, "words"),
                                  info: text(t, "info"), learned: text(t, "learned"))
                         })
        })
        tests = Self.once(list(e, "tests").enumerated().map { i, t in
            Test(id: named(t, i, "test"), stream: text(t, "stream"), question: text(t, "question"), by: text(t, "by"), guess: text(t, "guess"), decide: text(t, "decide"),
                 hold: text(t, "hold"), opened: at(t, "opened"), closed: at(t, "closed"), verdict: text(t, "verdict"), sure: text(t, "sure"), says: text(t, "says"),
                 versions: list(t, "arms").map { a in
                     Version(name: text(a, "name"), sent: whole(a, "sent"), planned: whole(a, "planned"), bounced: whole(a, "bounced"), replied: whole(a, "replied"),
                             good: whole(a, "good"), won: whole(a, "won"), emails: (a["emails"]?.array ?? []).compactMap(\.string))
                 })
        })
        compare = Self.once(list(e, "compare").enumerated().map { i, c in
            Compare(id: text(c, "by").isEmpty ? "by-\(i)" : text(c, "by"), name: text(c, "name").isEmpty ? text(c, "by") : text(c, "name"), rows: list(c, "rows").map {
                Kind(kind: text($0, "kind"), sent: whole($0, "sent"), replied: whole($0, "replied"), good: whole($0, "good"), won: whole($0, "won"))
            })
        }).filter { !$0.rows.isEmpty }
        lessons = Self.once(list(e, "lessons").enumerated().map { i, l in
            Lesson(id: named(l, i, "lesson"), says: text(l, "says"), use: text(l, "use"), sure: text(l, "sure"), at: at(l, "at"), stream: text(l, "stream"))
        })
        ideas = Self.once(list(e, "next").enumerated().map { i, n in Idea(id: named(n, i, "next"), what: text(n, "try"), why: text(n, "why")) })
        entries = Self.once(list(v, "tried").enumerated().map { i, t in
            Entry(id: named(t, i, "tried"), stream: text(t, "stream"), day: String(text(t, "day").prefix(10)), kind: text(t, "kind"), text: text(t, "text"),
                  with: text(t, "with"), from: text(t, "from"), link: text(t, "link"))
        })
        for (k, n) in e?["total"]?.object ?? [] { if let n = n.number { total[k] = n } }
        checked = at(e, "checked")
        if !text(v["broken"], "emails").isEmpty { broken.append("The emails could not be read: \(text(v["broken"], "emails"))") }
        if !text(v["broken"], "tried").isEmpty { broken.append("What was tried could not be read: \(text(v["broken"], "tried"))") }
    }

    private static func plain(_ n: Double) -> String { Int(exactly: n).map(String.init) ?? String(n) }

    /// each id once, the first of it
    private static func once<T: Identifiable>(_ list: [T]) -> [T] where T.ID == String {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }

    // MARK: what the screens show

    public var isEmpty: Bool { emails.isEmpty && tests.isEmpty && lessons.isEmpty && ideas.isEmpty && entries.isEmpty && compare.isEmpty }

    /// only what belongs to one stream
    public func of(_ stream: String) -> MoneyTried {
        var t = self
        t.emails = emails.filter { $0.stream == stream }
        t.tests = tests.filter { $0.stream == stream }
        t.lessons = lessons.filter { $0.stream == stream }
        t.entries = entries.filter { $0.stream == stream }
        t.compare = []
        t.ideas = []
        t.total = [:]
        return t
    }

    public func email(_ id: String) -> Email? { emails.first { $0.id == id } }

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

    private static func good(_ n: Int) -> String { "\(n) good \(n == 1 ? "reply" : "replies")" }

    /// one thing to do on one day, and whose email it is about
    public struct NextStep: Equatable, Sendable {
        public var what: String
        public var emails: [Email]
    }

    public struct NextDay: Equatable, Identifiable, Sendable {
        /// "Late", "Today", "Tomorrow", "Tue 15 Dec", "Any time"
        public var id: String
        public var late: Bool
        public var steps: [NextStep]
    }

    /// the next steps by day (everything late together, first), the same words once with every company they are for
    public func nextSteps(today: String) -> [NextDay] {
        func rank(_ e: Email) -> String { let d = e.next?.due ?? ""; return Days.isIso(d) ? d : "9999" }
        let list = emails.enumerated().filter { $0.element.next != nil }.sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        var out: [NextDay] = []
        for e in list {
            guard let step = e.next else { continue }
            let word = Self.dayWord(step.due, today: today)
            if out.last?.id != word { out.append(NextDay(id: word, late: word == "Late", steps: [])) }
            let d = out.count - 1
            if let i = out[d].steps.firstIndex(where: { $0.what == step.what }) { out[d].steps[i].emails.append(e) } else { out[d].steps.append(NextStep(what: step.what, emails: [e])) }
        }
        return out
    }

    public static func dayWord(_ due: String, today: String) -> String {
        guard Days.isIso(due) else { return "Any time" }
        if due < today { return "Late" }
        return due == today ? "Today" : due == Days.add(today, 1) ? "Tomorrow" : Days.label(due)
    }

    /// a stream in What we're trying
    public struct Trying: Equatable, Identifiable, Sendable {
        public var stream: MoneyMap.Stream
        /// "5 sent, 1 good reply", else the newest entry's words
        public var line: String
        public var last: Moment
        public var id: String { stream.id }
    }

    /// every open Go or Check stream and every one with anything tried, the last touched first
    public func trying(_ streams: [MoneyMap.Stream]) -> [Trying] {
        let all: [(Trying, Bool)] = streams.compactMap { s in
            let t = of(s.id)
            let active = !t.isEmpty
            guard active || (s.open && (s.verdict == .go || s.verdict == .check)) else { return nil }
            let last = (t.emails.map(\.last) + t.entries.map { Moment(day: $0.day) }).max() ?? Moment()
            return (Trying(stream: s, line: t.line, last: last), active)
        }
        return all.enumerated().sorted { a, b in
            if a.element.1 != b.element.1 { return a.element.1 }
            if a.element.0.last != b.element.0.last { return a.element.0.last > b.element.0.last }
            return a.offset < b.offset
        }.map(\.element.0)
    }

    private var line: String {
        let sent = emails.filter(\.isSent).count
        if sent > 0 { return "\(sent) sent, \(Self.good(emails.filter { $0.tone == .good }.count))" }
        if let new = newest.first(where: { !$0.text.isEmpty }) { return new.text }
        return emails.isEmpty ? "Nothing tried yet" : "\(emails.count) written, not sent yet"
    }

    /// the entries, the newest first
    public var newest: [Entry] { entries.enumerated().sorted { ($1.element.day, $0.offset) < ($0.element.day, $1.offset) }.map(\.element) }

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

    /// everything learned: the lessons from the emails and the entries that say one, the newest first
    public var learned: [Lesson] {
        let own = entries.filter { $0.kind == "learned" && !$0.text.isEmpty }.map { Lesson(id: "tried-\($0.id)", says: $0.text, use: "", sure: "", at: Moment(day: $0.day), stream: $0.stream) }
        return (lessons.filter { !$0.says.isEmpty } + own).enumerated().sorted { ($1.element.at.day, $0.offset) < ($0.element.at.day, $1.offset) }.map(\.element)
    }

    // MARK: messages

    public enum Which: String, CaseIterable, Sendable {
        case all, back, waiting, unsent

        public var word: String {
            switch self {
            case .all: return "All"
            case .back: return "Wrote back"
            case .waiting: return "Waiting"
            case .unsent: return "Not sent"
            }
        }
    }

    /// a row of Messages: an email's conversation, or a call or message kept as an entry
    public enum Message: Equatable, Identifiable, Sendable {
        case email(Email)
        case talk(Entry)

        public var id: String {
            switch self {
            case .email(let e): return "email-\(e.id)"
            case .talk(let t): return "talk-\(t.id)"
            }
        }
        public var last: Moment {
            switch self {
            case .email(let e): return e.last
            case .talk(let t): return Moment(day: t.day)
            }
        }
    }

    /// the newest activity first; what isn't sent comes last, by the day it is planned for
    public func messages(_ which: Which = .all, find: String = "") -> [Message] {
        let words = find.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        func has(_ parts: [String]) -> Bool {
            let all = parts.joined(separator: "\n").lowercased()
            return words.allSatisfy { all.contains($0) }
        }
        let mails = emails.filter { e in
            switch which {
            case .all: return true
            case .back: return e.wroteBack
            case .waiting: return e.waiting
            case .unsent: return !e.isSent
            }
        }.filter { e in has([e.company, e.person, e.to, e.offer, e.subject, e.text, e.said, e.why] + e.talk.flatMap { [$0.words, $0.said, $0.info, $0.learned] }) }
        let talks = entries.filter { $0.kind == "talk" && (which == .all || (which == .back && $0.from == "them")) }.filter { has([$0.with, $0.text]) }
        let rows: [(Message, String)] = mails.map { (.email($0), $0.planned) } + talks.map { (.talk($0), "") }
        return rows.enumerated().sorted { a, b in
            let x = a.element.0.last, y = b.element.0.last
            if x != y { return x > y }
            if a.element.1 != b.element.1 { return a.element.1 < b.element.1 }
            return a.offset < b.offset
        }.map(\.element.0)
    }

    /// an address to open: https and a real host, nothing else
    public static func https(_ text: String) -> URL? {
        guard let u = URL(string: text), u.scheme?.lowercased() == "https", u.host?.isEmpty == false else { return nil }
        return u
    }
}
