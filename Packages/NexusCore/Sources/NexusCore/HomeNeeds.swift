import Foundation

/// Home's Needs you (the laptop's screens/NeedsYou.tsx, Dec 28 2026): one short list of everything waiting on him, one row per kind of
/// thing, the most pressing first, each with one button named for what it does. Nothing here is new data: it reads what the places
/// already show. The app draws a row and opens its list under it (Sources/Screens/HomeNeedsYou.swift).
public enum HomeNeeds {
    public struct Row: Equatable, Identifiable, Sendable {
        public var id: String
        /// an SF Symbol
        public var icon: String
        public var n: Int?
        public var text: String
        public var sub: String
        /// its one button
        public var does: String
        /// a client's row: whose, and the one build it is about
        public var client: String?
        public var build: String?

        init(_ id: String, _ icon: String, _ n: Int? = nil, _ text: String, _ sub: String, does: String, client: String? = nil, build: String? = nil) {
            self.id = id; self.icon = icon; self.n = n; self.text = text; self.sub = sub; self.does = does; self.client = client; self.build = build
        }
        /// "4 in the Inbox to file"
        public var title: String { n.map { "\($0) \(text)" } ?? text }
    }

    public struct Reply: Equatable, Sendable {
        public var mail: Bool
        public var from: String
        public init(mail: Bool, from: String) { self.mail = mail; self.from = from }
    }

    /// A dated thing that reached him and isn't a task yet (the homework radar).
    public struct Confirm: Equatable, Sendable {
        public var from: String
        public var title: String
        public var dated: Bool
        public init(from: String, title: String, dated: Bool) { self.from = from; self.title = title; self.dated = dated }
    }

    public enum Morning: Equatable, Sendable { case drafting, draft, kept(String?) }

    /// What the rows are made from.
    public struct Input {
        /// the backend's `home`, `sidebar` and `schoolDay`
        public var home: JSONValue?
        public var side: JSONValue?
        public var school: JSONValue?
        public var morning: Morning?
        /// the shutdown's time has come and the day isn't closed: what slipped has a row (by day it is a figure on the sky)
        public var night = false
        public var slipped: [String] = []
        public var changed: [WhatChanged.Group] = []
        public var replies: [Reply] = []
        public var confirm: [Confirm] = []
        /// deadlines the backend joined to a task he had, to be seen once
        public var linked = 0
        /// the questions Claudes left for him
        public var asks: [String] = []
        public var clients: [Client] = []
        public var inbox: [String] = []
        /// an exam is today: that leads the page, not a class
        public var paperToday = false
        public init() {}
    }

    /// how many rows stand before "n more"
    public static let stand = 6

    /// The rows that show: the first few, and the one that is open.
    public static func shown(_ rows: [Row], all: Bool, open: String?) -> [Row] {
        guard !all, rows.count > stand else { return rows }
        return rows.enumerated().filter { $0.offset < stand || $0.element.id == open }.map(\.element)
    }

    public static func rows(_ i: Input) -> [Row] {
        var out: [Row] = []
        let lesson: Row? = i.paperToday ? nil : lessonRow(i.school)
        let next: Bool = phase(i.school) == .next
        if i.night, !i.slipped.isEmpty {
            out.append(Row("slipped", "clock", i.slipped.count, "slipped from earlier days", names(i.slipped.map(clip)),
                           does: i.slipped.count == 1 ? "Give it a day" : "Give them a day"))
        }
        if let lesson, !next { out.append(lesson) }
        if let m = i.morning { out.append(morningRow(m)) }
        if let r = dueRow(i.home) { out.append(r) }
        if let r = changedRow(i.changed) { out.append(r) }
        if let r = replyRow(i.replies) { out.append(r) }
        if let r = confirmRow(i.confirm, linked: i.linked) { out.append(r) }
        if !i.asks.isEmpty {
            out.append(Row("projects", "questionmark.bubble", i.asks.count, i.asks.count == 1 ? "question for you" : "questions for you",
                           names(i.asks.map(clip), max: 1), does: "Answer"))
        }
        out += clientRows(i.clients)
        if let r = applicationRow(i.home) { out.append(r) }
        if !i.inbox.isEmpty {
            out.append(Row("inbox", "tray", i.inbox.count, "in the Inbox to file", names(i.inbox.map(clip)), does: i.inbox.count == 1 ? "File it" : "File them"))
        }
        if let r = cardsRow(i.side) { out.append(r) }
        let recs: Int = whole(i.side?["counts"]?["recordings"])
        if recs > 0 {
            out.append(Row("recordings", "mic", recs, recs == 1 ? "recording to review" : "recordings to review", "what Claude took from a class", does: "Review"))
        }
        if let lesson, next { out.append(lesson) }
        return out
    }

    // MARK: the class

    public enum Phase: String, Sendable { case now, ended, next }

    public static func phase(_ s: JSONValue?) -> Phase? {
        if s?["current"]?["ws"]?["id"]?.string != nil { return .now }
        if s?["ended"]?["ws"]?["id"]?.string != nil { return .ended }
        return s?["next"]?["ws"]?["id"]?.string != nil ? .next : nil
    }

    /// The unit just taught isn't marked covered yet: the row's button does it.
    public static func toCover(_ s: JSONValue?) -> Bool {
        guard phase(s) == .ended, let u = s?["ended"]?["unit"], u["code"]?.string != nil else { return false }
        return u["status"]?.string != "done"
    }

    /// The class on now, just over or next (useHomeClass): "Chemistry HL ended at 10am", "Taught: Electron transfer reactions". The
    /// next one on another day has a row only when something is due for it.
    static func lessonRow(_ s: JSONValue?) -> Row? {
        guard let s, let p = phase(s) else { return nil }
        let l: JSONValue? = s[p == .now ? "current" : p.rawValue]
        guard let l, let name = l["ws"]?["name"]?.string else { return nil }
        let list: [JSONValue] = (p == .ended ? l["after"]?["added"]?.array : l["homework"]?.array) ?? []
        let today: String = s["today"]?.string ?? "", day: String = l["day"]?.string ?? today
        let later: Bool = day != today
        if p == .next, later, list.isEmpty { return nil }
        let start: String? = clock(l["start"]?.string), end: String = clock(l["end"]?.string) ?? ""
        let text: String
        switch p {
        case .ended: text = "\(name) ended at \(end)"
        case .now: text = "\(name) is on until \(end)"
        case .next:
            let when: String = !later ? "is next" : Days.between(today, day) == 1 ? "tomorrow" : "on \(ClaudeChat.weekdayName(day))"
            text = "\(name) \(when)" + (start.map { " at \($0)" } ?? "")
        }
        let unit: String? = l["unit"]?["title"]?.string
        var sub: String = unit ?? l["where"]?.string ?? "Notes and recording"
        if p == .ended, let unit {
            sub = "Taught: \(unit)"
        } else if let first = list.first?["title"]?.string {
            let more: String = list.count > 1 ? " and \(list.count - 1) more" : ""
            sub = first + more + (p == .ended ? " added today" : " due for it")
        }
        return Row("class", "graduationcap", nil, text, sub, does: toCover(s) ? "Mark covered" : "Open")
    }

    // MARK: the rest, one kind each

    static func morningRow(_ m: Morning) -> Row {
        switch m {
        case .drafting: return Row("morning", "sparkles", nil, "Claude is drafting your day", "the morning plan, in a moment", does: "Look")
        case .draft: return Row("morning", "sparkles", nil, "Claude’s plan for today", "nothing is on your day until you keep it", does: "Look")
        case .kept(let at): return Row("morning", "sun.horizon", nil, "Morning plan kept", at.map { "at \($0): it is on your day" } ?? "it is on your day", does: "Undo")
        }
    }

    static func dueRow(_ v: JSONValue?) -> Row? {
        let due: Int = whole(v?["dueToday"])
        guard due > 0 else { return nil }
        let list: [String] = (v?["dueNames"]?.array ?? []).compactMap { $0.string.map(clip) }
        return Row("due", "flag", due, "due today", names(list), does: "Open")
    }

    static func changedRow(_ groups: [WhatChanged.Group]) -> Row? {
        guard !groups.isEmpty else { return nil }
        let bits: [String] = groups.map { "\($0.kind.title) \($0.lines.count)" }
        return Row("changed", "clock.arrow.circlepath", nil, "What changed since you last looked", bits.joined(separator: ", "), does: "Look")
    }

    static func replyRow(_ all: [Reply]) -> Row? {
        guard !all.isEmpty else { return nil }
        let mail: Int = all.filter(\.mail).count, chats: Int = all.count - mail
        var what: [String] = []
        if mail > 0 { what.append(mail == 1 ? "1 email" : "\(mail) emails") }
        if chats > 0 { what.append(chats == 1 ? "1 chat" : "\(chats) chats") }
        return Row("reply", "bubble.left.and.bubble.right", all.count, all.count == 1 ? "needs a reply" : "need a reply",
                   what.joined(separator: " and ") + ": " + names(all.map(\.from)), does: "Reply")
    }

    static func confirmRow(_ all: [Confirm], linked: Int) -> Row? {
        if all.isEmpty {
            guard linked > 0 else { return nil }
            return Row("confirm", "flag", nil, "A deadline met a task you already had", "joined to it: see that it is right", does: "See it")
        }
        let one: Bool = all.count == 1
        let text: String = all.allSatisfy(\.dated) ? (one ? "deadline to confirm" : "deadlines to confirm") : (one ? "thing to confirm" : "things to confirm")
        let places: String = names(all.map { place($0.from) }, max: 3)
        return Row("confirm", "flag", all.count, text, "from \(places): " + names(all.map { clip($0.title) }), does: "Confirm")
    }

    static func place(_ from: String) -> String {
        switch from {
        case "mail": return "Mail"
        case "whatsapp": return "WhatsApp"
        case "recording": return "Recordings"
        case "sweep": return "Claude’s sweep"
        default: return "Schoology"
        }
    }

    static func clientRows(_ clients: [Client]) -> [Row] {
        var out: [Row] = []
        for c in clients {
            let ready: Int = c.requests.ready, stuck: Int = c.requests.stuck
            guard ready + stuck > 0 else { continue }
            let fixes: String = ready == 1 ? "fix to look at" : "fixes to look at"
            let stopped: String = stuck == 1 ? "fix is stuck" : "fixes are stuck"
            out.append(Row("clients-\(c.id)", "briefcase", ready + stuck, stuck == 0 ? fixes : ready == 0 ? stopped : "requests to look at", "for \(c.name)", does: "Look", client: c.id))
        }
        // what co-developers sent, not looked at yet
        for c in clients where c.newBuilds > 0 {
            let from: [ClientPerson] = c.people.filter { $0.builds.new > 0 }
            let one: ClientBuildCounts.Newest? = c.newBuilds == 1 ? from.first?.builds.newest : nil
            let sub: String = one.map { "\(from.first?.name ?? "") \($0.text)" } ?? "from \(names(from.map(\.name), max: 3))"
            out.append(Row("clients-builds-\(c.id)", "terminal", c.newBuilds, c.newBuilds == 1 ? "build to look at" : "builds to look at", sub, does: "Look", client: c.id, build: one?.key))
        }
        return out
    }

    /// The next application, once it is a week off or nearer; before that it stands under the key dates (HomeComing.later).
    static func applicationRow(_ v: JSONValue?) -> Row? {
        guard let next = v?["apps"]?["next"], let days = next["days"]?.number.map({ Int($0) }), days <= 7 else { return nil }
        let count: Int = whole(v?["apps"]?["count"])
        let name: String = next["name"]?.string ?? ""
        return Row("apps", "building.columns", nil, "Application due " + HomeComing.inDays(days), count > 1 ? "\(name), and \(count - 1) more open" : name, does: "Open")
    }

    static func cardsRow(_ side: JSONValue?) -> Row? {
        var decks: [(name: String, due: Int)] = []
        for g in side?["groups"]?.array ?? [] {
            for s in g["subjects"]?.array ?? [] {
                let n: Int = whole(s["studyDue"])
                if n > 0 { decks.append((s["name"]?.string ?? "", n)) }
            }
        }
        guard !decks.isEmpty else { return nil }
        decks.sort { $0.due > $1.due }
        let cards: Int = decks.reduce(0) { $0 + $1.due }
        let list: [String] = decks.map { "\($0.name) \($0.due)" }
        return Row("cards", "rectangle.stack", cards, cards == 1 ? "card to review" : "cards to review", decks.count == 1 ? decks[0].name : names(list, max: 3), does: "Review")
    }

    /// The subject with the most cards due, which the cards' row opens.
    public static func mostCards(_ side: JSONValue?) -> String? {
        var best: (id: String, due: Int)?
        for g in side?["groups"]?.array ?? [] {
            for s in g["subjects"]?.array ?? [] {
                let n: Int = whole(s["studyDue"])
                if n > (best?.due ?? 0), let id = s["id"]?.string { best = (id, n) }
            }
        }
        return best?.id
    }

    // MARK: words

    private static func whole(_ v: JSONValue?) -> Int { v?.number.map { Int($0) } ?? 0 }

    /// "09:30" as "9:30am"
    static func clock(_ hm: String?) -> String? {
        guard let hm, let m = TodayPlan.clock(hm) else { return nil }
        return HomeSky.clock(m)
    }

    /// "Mail, WhatsApp and 2 more"
    public static func names(_ xs: [String], max: Int = 2) -> String {
        var seen: [String] = []
        for x in xs where !x.isEmpty && !seen.contains(x) { seen.append(x) }
        let first: String = seen.prefix(max).joined(separator: ", ")
        return seen.count > max ? "\(first) and \(seen.count - max) more" : first
    }

    /// A title's first part, cut at a word past 40 letters.
    public static func clip(_ t: String) -> String {
        let part: String = t.components(separatedBy: " — ")[0].components(separatedBy: " – ")[0]
        let s: String = part.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard s.count > 40 else { return s }
        let cut = s.prefix(39)
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return String(cut[..<end]) + "…"
    }
}
