import Foundation

/// What the Claude conversation on the iPhone and iPad can do besides reading files and proposing edits (Dec 23 2026; the laptop's panel:
/// nexus desktop/backend/src/paneldo.rs, claudebrain.rs, claudecal.rs). Claude writes one tag for every tool, with its input as JSON:
///
///     <do action="task_change">{"action": "done", "id": "ab12"}</do>
///
/// and the next message brings `<result of="do task_change">`. A change runs at once, through the same backend command a tap uses, and
/// shows on a card with Undo; only a change to the calendar waits for Accept first, as on the laptop. The backend is handed in as a
/// closure and only `commands` can be asked of it: nothing here sends anything (no mail, no message, no invitation).
public enum ClaudeDo {
    // MARK: the tools

    public static let reads: Set<String> = ["task_find", "task_read", "brain", "calendar_events", "web_tabs"]
    /// run at once, with Undo
    public static let changes: Set<String> = ["task_change", "capture", "brain_note", "web_tabs_do"]
    /// wait on a card for Accept, then have Undo
    public static let asks: Set<String> = ["calendar_add", "calendar_change", "calendar_delete"]

    /// Every backend command this may run. None of them sends anything; a test holds the list to that.
    public static let commands: Set<String> = ["search", "task", "duetDo", "duetUndo", "brainList", "brainItem", "brainTopics", "brainTopic",
                                               "brainCapture", "brainNote", "brainRemove"]
    /// What duetDo may be asked for.
    static let taskActions: Set<String> = ["add", "edit", "done", "move", "plan", "unplan", "order", "delete"]
    static let taskFields: Set<String> = ["title", "due", "note", "tags", "est", "key", "someday", "waiting"]
    /// The name its changes go under in What Claude did ("Claude here"), as the laptop's panel.
    public static let by = "panel"
    /// How many events one calendar_add takes.
    static let maxEvents = 60

    public struct Problem: Error, Equatable, CustomStringConvertible {
        public let description: String
        public init(_ words: String) { description = words }
    }

    /// The way into the app: a backend command (SharedBackend.call), a data-folder file's text (nil when there is none), and writing one
    /// (nil removes it).
    public struct Hands {
        var ask: (String, [(String, JSONValue)]) throws -> JSONValue
        public var read: (String) -> String?
        public var write: (String, String?) throws -> Void
        public init(call: @escaping (String, [(String, JSONValue)]) throws -> JSONValue, read: @escaping (String) -> String? = { _ in nil },
                    write: @escaping (String, String?) throws -> Void = { _, _ in }) {
            ask = call; self.read = read; self.write = write
        }
        func call(_ cmd: String, _ args: [(String, JSONValue)]) throws -> JSONValue {
            guard ClaudeDo.commands.contains(cmd) else { throw Problem("Claude may not run \(cmd) from here.") }
            return try ask(cmd, args)
        }
    }

    /// What takes a change back. A struct of optional parts (not an enum), so a conversation kept on the device still reads when a later
    /// version adds a kind.
    public struct Undo: Codable, Equatable, Sendable {
        /// a duetDo change's id
        public var duet: String?
        /// a second-brain item to remove
        public var brain: String?
        /// a file put back to `before` (nil: it was new), if it still holds `after`
        public var path: String?
        public var before: String?
        public var after: String?
        public var calendar: [CalendarStep]?
        /// the Browser's tabs: one to close, one to show again, pages to open again
        public var closeTab: String?
        public var showTab: String?
        public var openAgain: [String]?
        /// a change in the Wallet: only the name of what takes it back, which the app holds while the Wallet is open (WalletClaude.Back)
        public var wallet: String?
        public init(duet: String? = nil, brain: String? = nil, path: String? = nil, before: String? = nil, after: String? = nil,
                    calendar: [CalendarStep]? = nil, closeTab: String? = nil, showTab: String? = nil, openAgain: [String]? = nil, wallet: String? = nil) {
            self.duet = duet; self.brain = brain; self.path = path; self.before = before; self.after = after
            self.calendar = calendar; self.closeTab = closeTab; self.showTab = showTab; self.openAgain = openAgain; self.wallet = wallet
        }
    }

    /// A change that ran, as its card shows it.
    public struct Card: Equatable, Sendable {
        public var area: String
        public var words: String
        public var undo: Undo?
        public init(area: String, words: String, undo: Undo?) { self.area = area; self.words = words; self.undo = undo }
    }

    /// What a tool answers: the words Claude gets, and the card for a change that ran.
    public struct Done: Equatable, Sendable {
        public var text: String
        public var card: Card?
        public init(_ text: String, card: Card? = nil) { self.text = text; self.card = card }
    }

    /// A tag's JSON as an object (inside a ``` fence or not), or what to tell Claude.
    public static func input(_ json: String) throws -> JSONValue {
        let t = json.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return .object([]) }
        guard let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b, let v = try? JSONValue.parse(String(t[a...b])), v.object != nil else {
            throw Problem("What is inside the do tag is not one whole JSON object, so nothing was done. Write it again, complete, with </do> after it.")
        }
        return v
    }

    public static func result(_ tool: String, _ text: String) -> String { "<result of=\"do \(tool)\">\n\(text)\n</result>" }

    static func s(_ v: JSONValue, _ k: String) -> String { (v[k]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    static func strings(_ v: JSONValue?) -> [String] {
        (v?.array ?? []).compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    static func given(_ v: JSONValue?) -> JSONValue? { v == .null ? nil : v }

    /// What the conversation shows while a tool runs, and for one that only reads.
    public static func line(_ tool: String, _ json: String) -> String {
        if let l = WalletClaude.line(tool) { return l }
        let i = (try? input(json)) ?? .object([])
        switch tool {
        case "task_find": return "Finding the tasks"
        case "task_read": return "Reading the task"
        case "task_change":
            switch s(i, "action") {
            case "add": return "Adding the task"
            case "done": return "Ticking the task"
            case "undone": return "Unticking the task"
            case "move": return "Moving the task"
            case "plan": return "Planning the task"
            case "unplan": return "Taking the task off the day"
            case "order": return "Ordering the day"
            case "delete": return "Throwing tasks away"
            default: return "Changing the task"
            }
        case "brain": return s(i, "topic").isEmpty ? "Looking in your second brain" : "Reading \(s(i, "topic")) in your second brain"
        case "capture": return "Keeping it in your second brain"
        case "brain_note": return "Writing on \(s(i, "topic"))"
        case "calendar_events": return "Reading your calendar"
        case "calendar_add": return "Proposing \((i["events"]?.array?.count ?? 1) == 1 ? "an event" : "events")"
        case "calendar_change": return "Proposing a change to an event"
        case "calendar_delete": return "Proposing to delete an event"
        case "web_tabs": return "Looking at the open web pages"
        case "web_tabs_do": return "Arranging the web tabs"
        default: return "Working"
        }
    }

    // MARK: tasks and the second brain (through the backend)

    /// duetDo's action and args for a task_change (paneldo.rs `duet_args`).
    public static func duetArgs(_ i: JSONValue) throws -> (action: String, args: [(String, JSONValue)]) {
        func id() throws -> JSONValue {
            let v = s(i, "id")
            if v.isEmpty { throw Problem("Say which task: its `id` (task_find finds it).") }
            return .string(v)
        }
        func day() throws -> JSONValue {
            let d = s(i, "day")
            if Days.date(d) == nil { throw Problem("Say the `day` (YYYY-MM-DD).") }
            return .string(d)
        }
        let action = s(i, "action")
        switch action {
        case "add":
            if s(i, "title").isEmpty { throw Problem("A task needs a `title`.") }
            var a: [(String, JSONValue)] = []
            for k in ["title", "subject", "due", "day", "time", "est", "note", "parent"] where !s(i, k).isEmpty { a.append((k, .string(s(i, k)))) }
            for k in ["tags", "key"] { if let v = given(i[k]) { a.append((k, v)) } }
            if i["new"]?.bool == true { a.append(("new", .bool(true))) }
            return (action, a)
        case "edit":
            let fields = i["set"]?.object ?? []
            if fields.isEmpty { throw Problem("Say what to change in `set` (title, due, note, tags, est, key, someday, waiting).") }
            if let odd = fields.first(where: { !taskFields.contains($0.0) }) { throw Problem("`set` takes title, due, note, tags, est, key, someday and waiting, not \(odd.0).") }
            return (action, [("id", try id()), ("set", .object(fields))])
        case "done", "undone":
            return ("done", [("id", try id()), ("done", .bool(action == "done"))])
        case "move":
            return (action, [("id", try id()), ("subject", .string(s(i, "subject")))])
        case "plan":
            return (action, [("id", try id()), ("day", try day()), ("time", .string(s(i, "time")))])
        case "unplan":
            return (action, [("id", try id()), ("day", .string(s(i, "day")))])
        case "order":
            let ids = strings(i["ids"])
            if ids.isEmpty { throw Problem("Give the day's tasks in order (`ids`).") }
            return (action, [("day", try day()), ("ids", .array(ids.map(JSONValue.string)))])
        case "delete":
            var ids = strings(i["ids"])
            if ids.isEmpty, !s(i, "id").isEmpty { ids = [s(i, "id")] }
            if ids.isEmpty { throw Problem("Say which tasks (`ids`).") }
            return (action, [("ids", .array(ids.map(JSONValue.string)))])
        default:
            throw Problem("No such task change: \(action.isEmpty ? "say the `action`" : action).")
        }
    }

    static func cut(_ t: String, _ n: Int = 20_000) -> String { t.count > n ? String(t.prefix(n)) + "\n… (cut here; ask for something narrower)" : t }

    /// A task or second-brain tool's work: reading, or a change with its card. Called off the main thread.
    public static func run(_ tool: String, _ i: JSONValue, _ h: Hands) throws -> Done {
        switch tool {
        case "task_find": return Done(try find(i, h))
        case "task_read":
            if s(i, "id").isEmpty { throw Problem("Say which task: its `id` (task_find finds it).") }
            let t = try h.call("task", [("id", .string(s(i, "id")))])
            guard let o = t.object else { throw Problem("There is no task \(s(i, "id")).") }
            return Done(cut(JSONValue.object(o.filter { $0.0 != "color" && $0.0 != "files" }).text))
        case "task_change": return try change(i, h)
        case "brain":
            let v: JSONValue
            if !s(i, "id").isEmpty { v = try h.call("brainItem", [("id", .string(s(i, "id")))]) }
            else if !s(i, "topic").isEmpty { v = try h.call("brainTopic", [("name", .string(s(i, "topic")))]) }
            else if !s(i, "q").isEmpty { v = try h.call("brainList", [("q", .string(s(i, "q"))), ("limit", .number(30))]) }
            else {
                let topics = try h.call("brainTopics", [])
                let newest = try h.call("brainList", [("limit", .number(20))])
                v = .object([("topics", topics["topics"] ?? topics), ("newest", newest["items"] ?? newest)])
            }
            return Done(cut(v.text))
        case "capture":
            if s(i, "text").isEmpty && s(i, "url").isEmpty { throw Problem("Give the words (`text`) or a link (`url`) to keep.") }
            var a: [(String, JSONValue)] = []
            for k in ["text", "url", "title", "place"] where !s(i, k).isEmpty { a.append((k, .string(s(i, k)))) }
            let topics = strings(i["topics"])
            if !topics.isEmpty { a.append(("topics", .array(topics.map(JSONValue.string)))) }
            a.append(("from", .string("Claude")))
            let v = try h.call("brainCapture", a)
            let words = "Kept “\(v["title"]?.string ?? s(i, "title"))” in the second brain"
            let id = v["id"]?.string
            return Done(words + "." + (id.map { " (id \($0))" } ?? ""), card: Card(area: "Second brain", words: words, undo: id.map { Undo(brain: $0) }))
        case "brain_note": return try note(i, h)
        default: throw Problem("There is no tool called \(tool) here.")
        }
    }

    static func find(_ i: JSONValue, _ h: Hands) throws -> String {
        let q = s(i, "q")
        if q.isEmpty { throw Problem("Give words to look for (`q`).") }
        let r = try h.call("search", [("q", .string(q)), ("kinds", .array([.string("task")])), ("limit", .number(25))])
        let withDone = i["done"]?.bool == true
        var lines: [String] = []
        for it in r["items"]?.array ?? [] where it["kind"]?.string == "task" {
            guard let id = it["key"]?.string, !id.isEmpty else { continue }
            let done = it["done"]?.bool == true
            if done && !withDone { continue }
            let t = (try? h.call("task", [("id", .string(id))])) ?? .null
            var about = [t["ws"]?["name"]?.string ?? "Inbox"]
            if let d = t["due"]?.string { about.append("due " + d) }
            let plan = strings(t["plan"])
            if !plan.isEmpty { about.append("planned " + plan.joined(separator: ", ")) }
            lines.append("\(id): \(it["title"]?.string ?? "")\(done ? " [done]" : "") (\(about.joined(separator: ", ")))")
        }
        return lines.isEmpty ? "No \(withDone ? "" : "open ")task holds “\(q)”." : lines.joined(separator: "\n")
    }

    static func change(_ i: JSONValue, _ h: Hands) throws -> Done {
        let (action, args) = try duetArgs(i)
        guard taskActions.contains(action) else { throw Problem("No such task change: \(action).") }
        let r = try h.call("duetDo", [("action", .string(action)), ("args", .object(args)), ("by", .string(by))])
        if let m = r["maybe"], m.object != nil {
            let id = m["id"]?.string ?? ""
            let day = m["day"]?.string.map { ", " + $0 } ?? ""
            return Done("Not added: “\(m["title"]?.string ?? "a task")” (\(id)\(day)) looks like the same thing. Change that one with task_change, or add this again with \"new\": true if it is something else.")
        }
        let words = r["words"]?.string ?? "Done"
        let linked = r["linked"]?.object != nil ? " (It was already there, so it was linked instead of added twice.)" : ""
        return Done(words + "." + linked, card: r["change"]?.string.map { Card(area: "Tasks", words: words, undo: Undo(duet: $0)) })
    }

    static func note(_ i: JSONValue, _ h: Hands) throws -> Done {
        let asked = s(i, "topic")
        if asked.isEmpty { throw Problem("Say whose page (`topic`).") }
        if s(i, "line").isEmpty && given(i["notes"]) == nil && given(i["aliases"]) == nil && given(i["tags"]) == nil && s(i, "kind").isEmpty {
            throw Problem("Give the `line` to write (or the page's `notes`).")
        }
        // the page as it is named there ("Ms. Chen" is the page "Ms Chen"), and its file as it was, for Undo
        let name = (try h.call("brainTopic", [("name", .string(asked))]))["name"]?.string ?? asked
        let path = "brain/topics/\(name).md"
        let before = h.read(path)
        var a: [(String, JSONValue)] = [("topic", .string(name))]
        for k in ["line", "kind"] where !s(i, k).isEmpty { a.append((k, .string(s(i, k)))) }
        for k in ["notes", "aliases", "tags"] { if let v = given(i[k]) { a.append((k, v)) } }
        let v = try h.call("brainNote", a)
        let words = s(i, "line").isEmpty ? "Wrote \(name)’s notes" : "Wrote on \(name): \(String(s(i, "line").prefix(80)))"
        var undo: Undo?
        if v["path"]?.string == path, let after = h.read(path), after != before { undo = Undo(path: path, before: before, after: after) }
        return Done(words + ".", card: Card(area: "Second brain", words: words, undo: undo))
    }

    /// Takes a task or second-brain change back. The answer is what was kept because it changed since, or nil. Throws why it can't.
    public static func undo(_ u: Undo, device: String, _ h: Hands) throws -> String? {
        if let id = u.duet {
            let r = try h.call("duetUndo", [("id", .string(id)), ("by", .string(device))])
            let kept = strings(r["kept"])
            return kept.isEmpty ? nil : "Kept what changed since: " + kept.joined(separator: ", ")
        }
        if let id = u.brain { _ = try h.call("brainRemove", [("id", .string(id))]); return nil }
        if let p = u.path {
            guard h.read(p) == u.after else { throw Problem("That page changed since, so it was left as it is.") }
            try h.write(p, u.before)
            return nil
        }
        throw Problem("This change can’t be undone from here.")
    }

    // MARK: calendar events (claudecal.rs), checked here and made by the app's CalendarStore

    /// An event as Claude gives it and the card shows it: local days and times.
    public struct Event: Codable, Equatable, Sendable {
        public var title: String
        public var day: String
        public var start: String?
        public var end: String?
        /// the last day, when it is a later one
        public var endDay: String?
        public var place: String?
        public var notes: String?
        /// daily | weekdays | weekly | monthly | yearly
        public var repeats: String?
        public var url: String?
        /// its alerts, in seconds from its start (kept so Undo brings them back)
        public var alarms: [Double]?
        public var allDay: Bool { start == nil }
        public init(title: String, day: String, start: String? = nil, end: String? = nil, endDay: String? = nil, place: String? = nil, notes: String? = nil,
                    repeats: String? = nil, url: String? = nil, alarms: [Double]? = nil) {
            self.title = title; self.day = day; self.start = start; self.end = end; self.endDay = endDay; self.place = place; self.notes = notes
            self.repeats = repeats; self.url = url; self.alarms = alarms
        }
    }

    /// One step of a calendar change's Undo: `remove` an event it added, `set` one back as it was, `add` one it deleted.
    public struct CalendarStep: Codable, Equatable, Sendable {
        public var op: String
        public var id: String?
        /// what Undo leaves (`set`, `add`)
        public var event: Event?
        /// what the change left: Undo does nothing when the event is something else by now
        public var now: Event?
        public var all: Bool?
        /// the calendar's identifier (`add`)
        public var calendar: String?
        public init(op: String, id: String? = nil, event: Event? = nil, now: Event? = nil, all: Bool? = nil, calendar: String? = nil) {
            self.op = op; self.id = id; self.event = event; self.now = now; self.all = all; self.calendar = calendar
        }
    }

    static let repeatKinds: Set<String> = ["daily", "weekdays", "weekly", "monthly", "yearly"]

    /// calendar_add's events, checked and filled in (an hour long without an end, all day without a start).
    public static func newEvents(_ i: JSONValue) throws -> [Event] {
        let list = i["events"]?.array ?? []
        if list.isEmpty { throw Problem("Give the `events` to add.") }
        if list.count > maxEvents { throw Problem("At most \(maxEvents) events in one go.") }
        return try list.map { e in
            let title = s(e, "title")
            if title.isEmpty { throw Problem("Every event needs a title.") }
            var ev = Event(title: title, day: s(e, "day"))
            if e["allDay"]?.bool != true, !s(e, "start").isEmpty { ev.start = s(e, "start"); ev.end = s(e, "end").isEmpty ? nil : s(e, "end") }
            ev.endDay = s(e, "endDay").isEmpty ? nil : s(e, "endDay")
            ev.place = s(e, "where").isEmpty ? nil : s(e, "where")
            ev.notes = s(e, "notes").isEmpty ? nil : s(e, "notes")
            let rep = s(e, "repeat")
            if !rep.isEmpty {
                if !repeatKinds.contains(rep) { throw Problem("“\(title)”: repeat is daily, weekdays, weekly, monthly or yearly.") }
                ev.repeats = rep
            }
            return try checked(ev)
        }
    }

    /// The event a calendar_change leaves: only what is given changes; a new day or start alone keeps the event's length.
    public static func changed(_ old: Event, _ i: JSONValue) throws -> Event {
        let keys = ["title", "day", "start", "end", "endDay", "allDay", "where", "notes"]
        if !keys.contains(where: { given(i[$0]) != nil }) { throw Problem("Say what changes (title, day, start, end, endDay, allDay, where or notes).") }
        var ev = old
        if !s(i, "title").isEmpty { ev.title = s(i, "title") }
        if let v = i["where"]?.string { ev.place = v.isEmpty ? nil : v }
        if let v = i["notes"]?.string { ev.notes = v.isEmpty ? nil : v }
        let day = s(i, "day"), start = s(i, "start"), end = s(i, "end"), endDay = s(i, "endDay")
        if !day.isEmpty {
            guard Days.date(day) != nil else { throw Problem("day is YYYY-MM-DD.") }
            if let last = old.endDay { ev.endDay = Days.add(last, dayNumber(day) - dayNumber(old.day)) }
            ev.day = day
        }
        if i["allDay"]?.bool == true { ev.start = nil; ev.end = nil }
        else if !start.isEmpty {
            guard let a = DayLayout.minutes(start) else { throw Problem("start is HH:MM (24 hours).") }
            ev.start = start
            if let a0 = DayLayout.minutes(old.start), let b0 = DayLayout.minutes(old.end) {
                let length = b0 - a0 + 1440 * (dayNumber(old.endDay ?? old.day) - dayNumber(old.day))
                let to = a + max(length, 0)
                ev.end = hm(to % 1440)
                ev.endDay = to >= 1440 ? Days.add(ev.day, to / 1440) : nil
            } else { ev.end = nil; ev.endDay = nil }
        }
        if !end.isEmpty {
            if ev.start == nil { throw Problem("Give its start too: it is an all-day event.") }
            ev.end = end
            if endDay.isEmpty { ev.endDay = nil }
        }
        if !endDay.isEmpty { ev.endDay = endDay }
        return try checked(ev)
    }

    static func dayNumber(_ iso: String) -> Int {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Days.number(p[0], p[1], p[2]) : 0
    }

    static func hm(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }

    static func checked(_ e: Event) throws -> Event {
        var ev = e
        let name = "“\(e.title)”"
        if Days.date(e.day) == nil { throw Problem("\(name): give its day as YYYY-MM-DD.") }
        if let d = e.endDay {
            if Days.date(d) == nil || d < e.day { throw Problem("\(name): its endDay is YYYY-MM-DD, on or after its day.") }
            if d == e.day { ev.endDay = nil }
        }
        guard let start = e.start else { ev.end = nil; return ev }
        guard let a = DayLayout.minutes(start) else { throw Problem("\(name): give its start as HH:MM (24 hours).") }
        if let end = e.end {
            guard let b = DayLayout.minutes(end) else { throw Problem("\(name): give its end as HH:MM (24 hours).") }
            if b < a, ev.endDay == nil { throw Problem("\(name): it ends at \(end), before it starts at \(start). Give an endDay if it runs past midnight.") }
        } else {
            ev.end = hm((a + 60) % 1440)
            if a + 60 >= 1440, ev.endDay == nil { ev.endDay = Days.add(e.day, 1) }
        }
        return ev
    }

    /// "Mon 4 May", with the year when it is not `year`'s.
    static func dayWords(_ iso: String, year: String) -> String {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return iso }
        let m = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][p[1] - 1]
        return "\(ClaudeChat.weekdayName(iso).prefix(3)) \(p[2]) \(m)" + (iso.hasPrefix(year) ? "" : " \(p[0])")
    }

    /// "Mon 4 May 09:00–10:30", "Mon 4 May, all day", "Mon 4 May 23:30 – Tue 5 May 00:30", with how it repeats.
    public static func when(_ e: Event, year: String) -> String {
        let d = dayWords(e.day, year: year)
        var out: String
        if let a = e.start {
            if let last = e.endDay { out = "\(d) \(a) – \(dayWords(last, year: year)) \(e.end ?? "")" }
            else { out = "\(d) \(a)" + (e.end.map { "–" + $0 } ?? "") }
        } else {
            out = e.endDay.map { "\(d) – \(dayWords($0, year: year)), all day" } ?? "\(d), all day"
        }
        if let r = e.repeats { out += r == "weekdays" ? ", every weekday" : ", \(r)" }
        return out
    }

    /// An event's line on the card: "Dentist · Mon 4 May 09:00–10:00 · High Street".
    public static func eventLine(_ e: Event, year: String) -> String {
        ([e.title, when(e, year: year)] + (e.place.map { [$0] } ?? [])).joined(separator: " · ")
    }

    /// calendar_events' days, checked: at most a year.
    public static func range(_ i: JSONValue) throws -> (from: String, to: String, query: String) {
        let a = s(i, "from"), b = s(i, "to").isEmpty ? s(i, "from") : s(i, "to")
        guard Days.date(a) != nil, Days.date(b) != nil, a <= b else { throw Problem("Give `from` and `to` as YYYY-MM-DD, from the earlier day to the later.") }
        if dayNumber(b) - dayNumber(a) > 366 { throw Problem("At most a year at a time.") }
        return (a, b, s(i, "query").lowercased())
    }

    // MARK: the Browser's tabs

    public enum TabAct: Equatable, Sendable { case open(URL), show(Int), close([Int]) }

    public static func tabAct(_ i: JSONValue) throws -> TabAct {
        func numbers() -> [Int] { (i["tabs"]?.array ?? []).compactMap(\.number).map { Int($0) } + (i["tab"]?.number.map { [Int($0)] } ?? []) }
        switch s(i, "action") {
        case "open":
            let t = s(i, "url")
            guard let u = URL(string: t.contains("://") ? t : "https://" + t), let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http", u.host?.isEmpty == false else {
                throw Problem("Give the page's address (`url`).")
            }
            return .open(u)
        case "show":
            guard let n = numbers().first else { throw Problem("Say which `tab` (its number from web_tabs).") }
            return .show(n)
        case "close":
            let n = numbers()
            if n.isEmpty { throw Problem("Say which `tabs` (their numbers from web_tabs).") }
            return .close(n)
        case let a: throw Problem("web_tabs_do is open, show or close\(a.isEmpty ? "" : ", not " + a).")
        }
    }

    // MARK: what Claude is told

    /// The prompt's part about doing things. `tabs`: this window has web tabs to arrange (the iPad). `wallet`: there is a Wallet on this device.
    public static func prompt(tabs: Bool, wallet: Bool = false) -> String {
        let web = tabs
            ? #"- web_tabs {}: the web pages open in his tabs, by number. web_tabs_do {"action": "open" ("url"), "show" ("tab") or "close" ("tabs": [numbers])}."#
            : "- web_tabs {}: the web page open in the Browser."
        return """
        Doing things in Nexus. Besides files, you can act the way a tap in Nexus does, with a do tag holding one JSON object:
        <do action="task_change">{"action": "done", "id": "ab12"}</do>
        After do tags, stop writing and wait: the next message brings each one's <result of="do …">. If one says it didn't work, put it right and try again. Several do tags in one reply run in order.
        - task_find {"q": words, "done"?: true to see ticked ones too}: his tasks by words in their title, note or subject, each with its id. Find a task's id before you change it; never guess one.
        - task_read {"id"}: one task in full.
        - task_change {"action", …}: add ("title", and any of "subject" (a workstream's id or name), "due", "day", "time", "est" like "30m", "note", "tags", "key", "parent"), edit ("id", "set": {title, due, note, tags, est, key, someday, waiting}), done / undone ("id"), move ("id", "subject": "" for the Inbox), plan ("id", "day", "time"?), unplan ("id", "day"?), order ("day", "ids" in order), delete ("ids": junk or copies only). Days are YYYY-MM-DD, times HH:MM.
        - brain {} for the topics and newest items of his second brain, or {"topic"}, {"id"} or {"q"}: what he kept, and his people and topics pages.
        - capture {"text"?, "url"?, "title"?, "topics"?: [names]}: keeps something in the second brain. brain_note {"topic", "line"?: one dated line for its log, "notes"?: the page's own notes, whole}: writes on a person's or topic's page.
        - calendar_events {"from", "to", "query"?}: his calendar's events with their ids. calendar_add {"events": [{"title", "day", "start"?, "end"?, "endDay"?, "where"?, "notes"?, "repeat"?: daily, weekdays, weekly, monthly or yearly}], "calendar"?: its name}, calendar_change {"id", and only what changes}, calendar_delete {"id"}. These three wait on a card for his Accept, so say what you propose, not that it is done.
        \(web)
        Changes to tasks go through task_change, never through an edit of a tasks.yaml or inbox.yaml. The one exception: when his message asks you to propose task changes for him to look over (as the commands do), use edits, which wait for his Accept. Notes and other files still change with <edit> and <write>.
        Apart from the calendar, a do change runs at once and shows under your answer with Undo. So don't ask first for something he asked for: do it, then say in a few words what you changed. Don't make changes he didn't ask for.
        You can't send anything from here: no email, no WhatsApp or other message, no invitation. When he wants one, write its words in your reply for him to copy and send.
        """ + (wallet ? "\n" + WalletClaude.prompt : "")
    }
}
