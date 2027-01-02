import Foundation

// The notices the iPhone and iPad schedule ahead, so iOS shows them while the app is closed. The same calm rules as the laptop's
// Windows notices (renderer/src/notifyrules.js): one digest a day for what is due today and tomorrow (not before 08:30), an
// earlier heads-up for key dates (★) a few days off in that digest, and a notice shortly before a task planned at a time.
// Done, repeating, Someday and parked tasks are never mentioned. Calendar events get a notice only when they have no alarm of
// their own (the Calendar app already tells about those) and aren't the laptop's
// study blocks (the planned task's notice is it). An event linked to a task gets one more when it begins, with Start timer for that
// task (the laptop's evlinks.rs `event_start_tasks`; it comes for an event with its own alarm too). A task's own reminders (`remind:`) come at their time.
// Never the same thing twice on this device (Dec 2026, his rule): a deadline is told once, in the first digest that has it (the
// keys `dl:<id>:<due>` and `dk:<id>:<due>`, as the laptop's), and `told` holds the keys of digests already shown here. A planned
// time before the day-start hour is the night after (00:30 is late that night), as on the laptop.

public struct ReminderSettings: Equatable, Codable {
    public var on = true
    public var deadlines = true
    /// "HH:mm": the daily digest's time.
    public var deadlineAt = "08:30"
    /// Days before a key date for the first heads-up; 0 or 1 turns it off.
    public var keyLead = 3
    public var plans = true
    /// Minutes before a planned time or an event.
    public var lead = 10
    public var events = true
    /// When an event linked to a task begins: a notice with Start timer.
    public var timers = true
    /// A web page he watches changed (PageAlerts).
    public var pages = true
    public init() {}

    /// A choice added later is on in settings saved before it (the rest are kept, not reset).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ReminderSettings()
        on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? d.on
        deadlines = try c.decodeIfPresent(Bool.self, forKey: .deadlines) ?? d.deadlines
        deadlineAt = try c.decodeIfPresent(String.self, forKey: .deadlineAt) ?? d.deadlineAt
        keyLead = try c.decodeIfPresent(Int.self, forKey: .keyLead) ?? d.keyLead
        plans = try c.decodeIfPresent(Bool.self, forKey: .plans) ?? d.plans
        lead = try c.decodeIfPresent(Int.self, forKey: .lead) ?? d.lead
        events = try c.decodeIfPresent(Bool.self, forKey: .events) ?? d.events
        timers = try c.decodeIfPresent(Bool.self, forKey: .timers) ?? d.timers
        pages = try c.decodeIfPresent(Bool.self, forKey: .pages) ?? d.pages
    }
}

/// A calendar event the app read, for its notice.
public struct ReminderEvent: Equatable {
    public var id: String
    public var title: String
    public var day: String
    public var minute: Int
    public var hasAlarm: Bool
    /// One of the laptop's study blocks (DayLayout.isStudyBlock): never told, the planned task's own notice already is.
    public var block: Bool
    /// The calendar's own id for it (its iCalendar UID), as a task's `event:` link keeps it.
    public var uid: String
    /// Who else is in it, by name.
    public var people: [String]
    public init(id: String, title: String, day: String, minute: Int, hasAlarm: Bool, block: Bool = false, uid: String = "", people: [String] = []) {
        self.id = id; self.title = title; self.day = day; self.minute = minute; self.hasAlarm = hasAlarm; self.block = block; self.uid = uid; self.people = people
    }

    /// Whether a task's link is to this very event: on its day, by its id (Google's `abc` on the laptop is `abc@google.com` here)
    /// or its title. The day counts because the events of a series share one id here.
    func isLinked(_ l: TaskEventLink) -> Bool {
        guard l.day == day else { return false }
        let bare = { (s: String) in s.hasSuffix("@google.com") ? String(s.dropLast("@google.com".count)) : s }
        if let i = l.id, !i.isEmpty, bare(i) == bare(uid) { return true }
        let name: String = title.trimmingCharacters(in: .whitespaces)
        return !name.isEmpty && l.title == name
    }
}

public struct Reminder: Equatable {
    public enum Kind: String { case deadline, plan, event, install, remind, paying, date }
    /// Stable for the same notice, so scheduling again replaces it instead of adding one.
    public var id: String
    public var kind: Kind
    public var day: String
    /// Minutes since the day began.
    public var minute: Int
    public var title: String
    public var body: String
    /// The tasks it is about (tapping it opens the first).
    public var taskIds: [String]
    /// What it tells, by the laptop's keys (a digest's `dl:`/`dk:` keys): once shown, pass them back as `told`.
    public var keys: [String] = []
    /// what tapping it opens, when that isn't a task (a person's page: PeopleDates)
    public var link: String?
}

public enum Reminders {
    /// iOS keeps at most 64 pending notices per app; leave room.
    public static let most = 60

    /// Everything to schedule from now (`today` at `nowMinute`) for `days` days, soonest first. `timing`: the tasks timed now, which
    /// need no Start timer. `asks`: who has something waiting for when you next meet, which their next meeting's notice says (`met`: every event
    /// from today, to know which is the next).
    public static func plan(_ s: Snapshot, today: String, nowMinute: Int, days: Int = 7, events: [ReminderEvent] = [],
                            settings: ReminderSettings, told: Set<String> = [], timing: Set<String> = [],
                            dayStartHour: Int = Days.dayStartHour, asks: [AskNext.Waits] = [],
                            met: [AskNext.Event] = []) -> [Reminder] {
        guard settings.on, Days.isIso(today) else { return [] }
        let tasks = Planning(s, today: today).open.filter { $0.every == nil && $0.everyRaw == nil && $0.hasId }
        let lastDay = Days.add(today, days - 1)
        var out: [Reminder] = []
        let isFuture = { (day: String, minute: Int) in day > today || (day == today && minute > nowMinute) }

        if settings.deadlines, let at = DayLayout.minutes(settings.deadlineAt) {
            var said = told
            for i in 0..<days {
                let d = Days.add(today, i)
                guard isFuture(d, at) else { continue }
                if let r = digest(tasks, day: d, at: at, keyLead: settings.keyLead, told: said) { out.append(r); said.formUnion(r.keys) }
            }
        }

        if settings.plans {
            var starts: [String: [(NexusTask, String)]] = [:]
            for t in tasks {
                for e in t.plan where e.day >= Days.add(today, -1) && e.day <= lastDay {
                    guard let time = e.time, let m = DayLayout.minutes(time) else { continue }
                    // before the day-start hour: the night after the planned day, on the clock's next day
                    let day = m < dayStartHour * 60 ? Days.add(e.day, 1) : e.day
                    guard day >= today else { continue }
                    starts["\(day) \(DayLayout.hhmm(m))", default: []].append((t, time))
                }
            }
            for (key, group) in starts {
                let day = String(key.prefix(10)), m = DayLayout.minutes(String(key.suffix(5))) ?? 0
                let fire = m - settings.lead
                guard fire >= 0, isFuture(day, fire) else { continue }
                let sorted = group.sorted { $0.0.order < $1.0.order }
                let one = sorted.count == 1
                out.append(Reminder(id: "pl:\(key)", kind: .plan, day: day, minute: fire,
                                    title: one ? short(sorted[0].0.text) : "\(sorted.count) things start at \(DayLayout.hhmm(m))",
                                    body: one ? "Starts at \(DayLayout.hhmm(m)) (in \(settings.lead) min)"
                                              : Self.list(sorted.map { Self.short($0.0.text, 50) }),
                                    taskIds: sorted.map(\.0.id)))
            }
        }

        if settings.events {
            for e in events where !e.hasAlarm && !e.block && e.day >= today && e.day <= lastDay {
                let fire = e.minute - settings.lead
                guard fire >= 0, isFuture(e.day, fire) else { continue }
                var body: String = "Starts at \(DayLayout.hhmm(e.minute)) (in \(settings.lead) min)"
                let here = AskNext.Event(title: e.title, people: e.people, day: e.day, minute: e.minute)
                if let line = AskNext.notice(AskNext.at(here, among: met, asks, today: today, nowMinute: nowMinute)) { body += "\n" + line }
                out.append(Reminder(id: "ev:\(e.id):\(e.day)", kind: .event, day: e.day, minute: fire, title: short(e.title), body: body, taskIds: []))
            }
        }

        // a linked event begins: Start timer for its task (the first of several; the others are named). Not for an exam, whose
        // linked tasks are its revision, nor for what is done before or after the event (its Prepare for and Follow up)
        if settings.timers {
            let linked: [NexusTask] = tasks.filter { $0.event != nil }
            for e in events where !linked.isEmpty && !e.block && e.day <= lastDay && isFuture(e.day, e.minute) {
                let all: [NexusTask] = linked.filter { t in t.event.map { e.isLinked($0) } ?? false }
                if all.contains(where: { $0.tags.contains("exam") }) { continue }
                let mine: [NexusTask] = all.filter { !$0.title.hasPrefix("Prepare for ") && !$0.title.hasPrefix("Follow up: ") }.sorted { $0.order < $1.order }
                guard let first = mine.first, !mine.contains(where: { timing.contains($0.id) }) else { continue }
                var body: String = "Started at \(DayLayout.hhmm(e.minute))\nTask: \(short(first.text, 60))"
                if mine.count > 1 { body += "\nAlso linked: " + list(mine.dropFirst().map { short($0.text, 50) }, max: 2) }
                out.append(Reminder(id: "ev:start:\(e.id):\(e.day)", kind: .event, day: e.day, minute: e.minute, title: short(e.title),
                                    body: body, taskIds: mine.map(\.id)))
            }
        }

        // a task's own reminders (`remind:`, Remind me in the laptop's task panel): at their time, however far off, with only the
        // main switch over them (the laptop's own switches are about deadlines and plans too). Someday tasks keep theirs, as on the
        // laptop; a done task's or a parked workstream's are never told. The laptop tells its own when it runs: each device its own.
        var seen = Set<String>()
        for id in s.order {
            guard let t = s.tasks[id], t.hasId, !t.done, !t.remind.isEmpty else { continue }
            if let w = s.workstream(of: t), w.parked { continue }
            for raw in t.remind {
                guard let at = remindAt(raw), isFuture(at.day, at.minute) else { continue }
                let rid = "rm:\(t.id):\(at.day) \(DayLayout.hhmm(at.minute))"
                guard seen.insert(rid).inserted else { continue }
                out.append(Reminder(id: rid, kind: .remind, day: at.day, minute: at.minute, title: short(t.text),
                                    body: remindBody(t, day: at.day), taskIds: [t.id], keys: [rid]))
            }
        }

        out.sort { ($0.day, $0.minute, $0.id) < ($1.day, $1.minute, $1.id) }
        return Array(out.prefix(most))
    }

    /// One `remind:` entry as the laptop writes it ("2026-12-04 18:00"; a "T" between is read too) as its day and minute of the
    /// day, or nil when it isn't one.
    public static func remindAt(_ raw: String) -> (day: String, minute: Int)? {
        let s: String = raw.trimmingCharacters(in: .whitespaces)
        let c: [Character] = Array(s)
        guard c.count == 16, c[10] == " " || c[10] == "T", c[13] == ":" else { return nil }
        let day = String(c[0..<10])
        guard Days.isIso(day), let m = DayLayout.minutes(String(c[11..<16])) else { return nil }
        return (day, m)
    }

    /// A task reminder's words under its title, as the laptop's: "Reminder · due tomorrow · planned 14:00".
    static func remindBody(_ t: NexusTask, day: String) -> String {
        var bits: [String] = ["Reminder"]
        if let due = t.due {
            let n: Int = Days.between(day, due)
            if n == 0 { bits.append("due today") }
            else if n == 1 { bits.append("due tomorrow") }
            else if n == -1 { bits.append("1 day late") }
            else if n < 0 { bits.append("\(-n) days late") }
            else { bits.append("due in \(n) days") }
        }
        if let time = t.time(on: day) { bits.append("planned \(time)") }
        return bits.joined(separator: " · ")
    }

    /// One day's deadline notice: due that day, due the next, and key dates a few days off.
    static func digest(_ tasks: [NexusTask], day: String, at: Int, keyLead: Int, told: Set<String> = []) -> Reminder? {
        let tomorrow = Days.add(day, 1)
        var today: [NexusTask] = [], next: [NexusTask] = [], early: [(NexusTask, Int)] = []
        for t in tasks {
            guard let due = t.due, Days.isIso(due) else { continue }
            if due == day || due == tomorrow {
                if told.contains("dl:\(t.id):\(due)") { continue }
                if due == day { today.append(t) } else { next.append(t) }
            } else if t.key && keyLead >= 2 {
                let n = Days.between(day, due)
                if n >= 2 && n <= keyLead && !told.contains("dk:\(t.id):\(due)") { early.append((t, n)) }
            }
        }
        early.sort { $0.1 < $1.1 }
        let all = today + next + early.map(\.0)
        guard let first = all.first else { return nil }
        let star = { (t: NexusTask) in t.key ? "★ " : "" }
        let body: String
        let title: String
        if all.count == 1 {
            title = short(first.text)
            body = early.first.map { "★ Key date, due in \($0.1) days" } ?? "\(star(first))Due \(today.isEmpty ? "tomorrow" : "today")"
        } else {
            let counts = [today.isEmpty ? "" : "\(today.count) today", next.isEmpty ? "" : "\(next.count) tomorrow",
                          early.isEmpty ? "" : "\(early.count) key \(early.count == 1 ? "date" : "dates") ahead"].filter { !$0.isEmpty }
            title = "\(all.count) deadlines: " + counts.joined(separator: ", ")
            body = [today.isEmpty ? "" : "Today: " + list(today.map { star($0) + short($0.text, 60) }),
                    next.isEmpty ? "" : "Tomorrow: " + list(next.map { star($0) + short($0.text, 60) }),
                    early.isEmpty ? "" : "Key dates: " + list(early.map { "\(short($0.0.text, 50)) in \($0.1) days" })]
                .filter { !$0.isEmpty }.joined(separator: "\n")
        }
        var keys: [String] = []
        for t in today + next { keys.append("dl:\(t.id):\(t.due ?? "")") }
        for e in early { keys.append("dk:\(e.0.id):\(e.0.due ?? "")") }
        return Reminder(id: "dl:\(day)", kind: .deadline, day: day, minute: at, title: title, body: body, taskIds: all.map(\.id), keys: keys)
    }

    static func short(_ s: String, _ n: Int = 70) -> String {
        let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard t.count > n else { return t }
        var cut = String(t.prefix(n - 1))
        if let sp = cut.lastIndex(of: " ") { cut = String(cut[..<sp]) }
        return cut + "…"
    }

    static func list(_ titles: [String], max: Int = 4) -> String {
        titles.prefix(max).joined(separator: ", ") + (titles.count > max ? " and \(titles.count - max) more" : "")
    }
}
