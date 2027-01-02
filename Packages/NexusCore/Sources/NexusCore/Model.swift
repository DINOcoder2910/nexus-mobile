import Foundation
import NexusRust

/// One planned day, with an optional start time ("2026-10-29 14:00").
public struct PlanEntry: Hashable, Codable {
    public var day: String
    public var time: String?
    public init(day: String, time: String? = nil) { self.day = day; self.time = time }

    public init?(_ raw: String) {
        let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: " ", omittingEmptySubsequences: true)
        guard let first = parts.first, Days.isIso(String(first)) else { return nil }
        day = String(first)
        time = parts.count > 1 ? String(parts[1]) : nil
    }

    public var raw: String { time.map { "\(day) \($0)" } ?? day }
}

/// `every`: day, weekdays, or week (on some days), with an optional `until`.
public struct Repeat: Hashable {
    public var freq: String
    public var on: [String]
    public var until: String?

    public init(freq: String, on: [String] = [], until: String? = nil) {
        self.freq = freq; self.on = on; self.until = until
    }

    // The rule itself is the laptop's core repeat.rs (the shared cases in `Fixtures/shared/repeat` check it); these read its answers.

    /// The weekdays it falls on (0 = Sunday), nil for every day; `nil` result when the shape is unknown.
    public func days(anchor: String?) -> [Int]?? {
        guard let v = RustCore.json(repeatDays(freq: freq, on: on, until: until, anchor: anchor)), v != .null else { return nil }
        guard let ds = v["days"]?.array else { return .some(nil) }
        return .some(ds.compactMap { $0.number.map { Int($0) } })
    }

    /// The next day from `today` it falls on, or nil when the shape is unknown. `live` is false once that is after `until`.
    public func next(today: String, anchor: String?) -> (day: String, live: Bool)? {
        guard let v = RustCore.json(repeatNext(freq: freq, on: on, until: until, anchor: anchor, from: today)),
              let d = v["day"]?.string else { return nil }
        return (d, v["live"]?.bool ?? true)
    }

    /// Whether it falls on `day`: one of its weekdays and not after `until` (false for an unknown shape).
    public func falls(on day: String, anchor: String?) -> Bool {
        repeatFalls(freq: freq, on: on, until: until, anchor: anchor, day: day)
    }

    /// Days more than this before today drop off a repeat's `ticked:` list when it is written.
    public static let keepTickedDays = 14

    /// The `ticked:` list after a tick (`done`) or untick of `day`: sorted, each day once, days before `today` - 14 dropped.
    public static func ticked(_ list: [String], day: String, done: Bool, today: String) -> [String] {
        repeatTicked(list: list, day: day, done: done, today: today)
    }

    public var text: String {
        var s = freq == "weekdays" ? "Weekdays" : freq == "day" ? "Daily" : "Weekly"
        if !on.isEmpty { s += " on " + on.joined(separator: ", ") }
        if let u = until { s += " until \(u)" }
        return s
    }
}

/// A task at any depth. Its workstream is the file it is in.
/// A task's link to a calendar event (`event:` in its file): the calendar's own id for it (Google's on the laptop, the iCalendar UID
/// here; the backend's evlinks.rs takes either), its title and day, and its start when timed.
public struct TaskEventLink: Hashable, Sendable {
    public var id: String?
    public var title: String
    public var day: String
    public var start: String?
    public init(id: String?, title: String, day: String, start: String?) { self.id = id; self.title = title; self.day = day; self.start = start }
}

public struct NexusTask: Identifiable, Hashable {
    /// The task's id from the file. A task without one gets "?<file>#<n>" here and can't be edited until the laptop gives it one.
    public var id: String
    public var hasId: Bool
    public var title: String
    public var done: Bool = false
    public var doneOn: String?
    public var due: String?
    public var key = false
    public var plan: [PlanEntry] = []
    public var est: String?
    public var waitingOn: String?
    public var waitingSince: String?
    public var every: Repeat?
    public var everyRaw: String?
    /// A repeat's ticked days (`ticked:`): a tick on a live repeat records its day here instead of setting `done`.
    public var tickedDays: [String] = []
    /// Its own flag or a parked parent's.
    public var someday = false
    public var ownSomeday = false
    /// Planned for a week or a month instead of a day (`sometime: week 2026-12-14` / `month 2026-12`; Sometime.swift).
    public var sometime: String?
    /// The other workstreams it shows in besides its own (`also: [robotics, theo-fenwick]`, Dec 2026: one task, several
    /// places; the laptop's core `Task::also`). Its home stays the file it is in.
    public var also: [String] = []
    /// Whether it belongs on a workstream's lists: it lives there, or its `also:` names it.
    public func shows(in workstream: String?) -> Bool { self.workstream == workstream || (workstream.map { also.contains($0) } ?? false) }
    public var tags: [String] = []
    /// a question a project's Claude asked him (tag `question`): not a thing to do, so no task list shows it (Dec 20 2026; the
    /// laptop's core index.rs `is_question`)
    public var isQuestion: Bool { tags.contains("question") }
    public var note: String?
    public var email: String?
    /// Where it came from (`source: {url, label}`): a web page, a mail, or a place in Nexus (`nexus://board/…`, NexusLinkTarget).
    public var sourceURL: String?
    public var sourceLabel: String?
    /// A decision step's key (`step:` on a school's next steps, the laptop's appdecide.rs): loci, tell, midyear, waitlist,
    /// deposit, withdraw or result.
    public var step: String?
    /// The task's own reminders (`remind: ['2026-12-04 18:00']`, the laptop's task panel "Remind me"): told at their time on every device.
    public var remind: [String] = []
    /// The calendar event it is linked to (`event: {id, title, day, start}`, the laptop's evlinks.rs): an exam, a meeting. Both stay;
    /// the event's sheet lists the task.
    public var event: TaskEventLink?
    /// Its notes board (`board: notebooks/<Subject>/Task notes/<title>.board`, the laptop's tasks.rs taskBoard, Dec 17): a task's
    /// notes are a board; a text `note` goes onto it the next time the laptop opens the task.
    public var board: String?
    public var added: String?
    /// The Claude that added it, as it signs (`by: college_essays Claude`, the laptop's claudeasks.rs); nil on his own.
    public var by: String?
    public var children: [String] = []
    public var parent: String?
    public var depth = 0
    /// The task file, relative to the data folder ("classes/physics-hl/tasks.yaml", "inbox.yaml").
    public var file: String
    /// nil for the Inbox.
    public var workstream: String?
    /// Place in the folder's reading order, to keep file order wherever the screens list tasks.
    public var order = 0

    public init(id: String, hasId: Bool = true, title: String, file: String, workstream: String?) {
        self.id = id; self.hasId = hasId; self.title = title; self.file = file; self.workstream = workstream
    }

    public var estHours: Double? { hoursOf(est) }
    public var plannedDays: [String] { plan.map(\.day) }

    // MARK: repeats (the laptop's core repeat.rs)

    /// The day a weekly repeat with no day keeps the weekday of: its added day, else its first planned day.
    public var repeatAnchor: String? {
        if let a = added, a.count >= 10, Days.isIso(String(a.prefix(10))) { return String(a.prefix(10)) }
        return plannedDays.first(where: Days.isIso)
    }
    /// An open repeat that falls on `day`.
    public func repeats(on day: String) -> Bool { !done && (every?.falls(on: day, anchor: repeatAnchor) ?? false) }
    /// A repeat whose `day` is ticked.
    public func ticked(on day: String) -> Bool { every != nil && tickedDays.contains(day) }
    /// The day a tick on `day` records in `ticked:`: the repeat's next day from `day` (`day` itself when it falls then) while it is
    /// live; nil for a task that is not an open repeat, or a repeat that is over (the tick then sets `done`).
    public func tickDay(_ day: String) -> String? {
        guard !done, let n = every?.next(today: day, anchor: repeatAnchor), n.live else { return nil }
        return n.day
    }
    /// The ticked day an untick on `day` takes out (`day`, else the day a tick on `day` records), or nil for an ordinary untick.
    public func untickDay(_ day: String) -> String? {
        guard !done, every != nil else { return nil }
        if tickedDays.contains(day) { return day }
        return tickDay(day).flatMap { tickedDays.contains($0) ? $0 : nil }
    }
    /// Done as far as `day` goes: a repeat whose day is ticked, any other task when done.
    public func isDone(on day: String) -> Bool { done || untickDay(day) != nil }
    public func time(on day: String) -> String? { plan.first { $0.day == day }?.time }
    /// Title with `[[links]]` shown as their text.
    public var text: String {
        // (most titles have none, and every row and list asks)
        guard title.utf8.contains(91) else { return title }
        var s = title
        while let r = s.range(of: #"\[\[([^\]|]+)\|([^\]]+)\]\]"#, options: .regularExpression) {
            let inner = s[r].dropFirst(2).dropLast(2); s.replaceSubrange(r, with: inner.split(separator: "|").last.map(String.init) ?? "")
        }
        while let r = s.range(of: #"\[\[([^\]]+)\]\]"#, options: .regularExpression) {
            s.replaceSubrange(r, with: String(s[r].dropFirst(2).dropLast(2)))
        }
        return s
    }
}

public struct Workstream: Identifiable, Hashable {
    public var id: String
    public var name: String
    public var kind: String?
    public var color: String?
    public var status: String
    public var aliases: [String]
    /// "classes/physics-hl"
    public var folder: String
    public var group: String
    /// minutes a week the user means to give it (workstream.yaml `week_goal`, set on the laptop's Time screen); nil when none
    public var weekGoal: Int? = nil
    /// the client it is the project of (workstream.yaml `client`, a folder in clients/; ClientProject); nil when none
    public var client: String? = nil
    public var tasksFile: String { folder + "/tasks.yaml" }
    public var parked: Bool { status == "parked" }
    public var finished: Bool { status == "done" }
}

public struct WorkGroup: Identifiable, Hashable {
    /// The folder name.
    public var id: String
    public var label: String
    public var order: Double
    public var color: String?
    public var kind: String?
    public var defaultWorkstream: String?
    public var workstreams: [String]
}

public struct Problem: Hashable, Identifiable {
    public var file: String
    public var message: String
    public var id: String { file + ":" + message }
}

/// The workstream colours of the laptop's themes.js (light and dark), with the old names mapped as it maps them.
public enum WorkstreamColor {
    public static let names = ["blue", "amber", "green", "rose", "violet", "olive", "teal", "coral", "pink", "slate"]
    public static let hex: [String: (light: String, dark: String)] = [
        "blue": ("#2769B7", "#82BAFF"), "amber": ("#9A5600", "#E8A95C"), "green": ("#007F43", "#73CE95"),
        "rose": ("#A14174", "#F197C2"), "violet": ("#6A57B3", "#B6AAFF"), "olive": ("#6F6E00", "#BCBE5E"),
        "teal": ("#007F88", "#3ACED6"), "coral": ("#AA442B", "#FA9B82"), "pink": ("#94468F", "#E39BDC"), "slate": ("#556B82", "#A2BAD4"),
    ]
    static let old = ["red": "rose", "orange": "coral", "yellow": "amber", "purple": "violet", "indigo": "violet", "gray": "slate", "grey": "slate"]

    /// A stored colour to one of the names (a hex goes to the nearest), nil for none.
    public static func name(_ v: String?) -> String? {
        guard let s = v?.trimmingCharacters(in: .whitespaces).lowercased(), !s.isEmpty else { return nil }
        if hex[s] != nil { return s }
        if let o = old[s] { return o }
        guard let rgb = rgb(s) else { return nil }
        var best = "slate", bestD = Double.infinity
        for (n, pair) in hex {
            guard let c = Self.rgb(pair.light) else { continue }
            let d = zip(rgb, c).map { ($0 - $1) * ($0 - $1) }.reduce(0, +)
            if d < bestD { bestD = d; best = n }
        }
        return best
    }

    /// The order new courses and projects take the colours in; slate is last, as the Inbox is drawn in it.
    static let forNew = ["blue", "green", "violet", "amber", "teal", "rose", "coral", "pink", "olive", "slate"]

    /// The colour a new one in `group` gets when none was chosen (the laptop's core/src/disk.rs new_colour): the one fewest of those
    /// not parked use, the first in `forNew` on a tie, slate counting as used once by the Inbox. None when its group has a colour.
    public static func forNew(in group: String, of s: Snapshot) -> String? {
        if s.groups.first(where: { $0.id == group })?.color != nil { return nil }
        var used = ["slate": 1]
        for w in s.workstreams.values where !w.parked {
            let own = w.color ?? s.groups.first { $0.id == w.group }?.color
            used[name(own) ?? "slate", default: 0] += 1
        }
        return forNew.min { used[$0, default: 0] < used[$1, default: 0] }
    }

    public static func rgb(_ h: String) -> [Double]? {
        var s = h.hasPrefix("#") ? String(h.dropFirst()) : h
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return [Double((v >> 16) & 255), Double((v >> 8) & 255), Double(v & 255)]
    }
}
