import Foundation

/// Habits as the laptop's backend answers them (nexus desktop/backend/src/habits.rs `habits`), read for the iPad's and iPhone's
/// Habits page, with the laptop's words (desktop/src/habits/Habits.tsx `valueWords`, `streakWords`) and what a press on a habit's
/// ring sends (`press`). The writes (`habitLog`, `habitSkip`, `sleepLog`) go through SharedBackend with this device's name, so
/// what is ticked here lands in `habits/ipad/…` or `habits/iphone/…` and adds up with the laptop's.
public enum HabitBoard {
    public struct Habit: Identifiable, Equatable {
        public var id: String
        public var name: String
        /// check, count, minutes, sleep or study
        public var kind: String
        public var goal: Double
        public var unit: String
        /// a habit to stay off: a day counts when nothing was logged
        public var avoid: Bool
        /// morning, anytime or evening
        public var when: String
        /// "N a week" (its streak counts weeks)
        public var perWeek: Bool
        public var weekDone: Int
        public var weekPer: Int
        /// the days this week it was due so far (the laptop's thisWeek.due)
        public var weekDue: Int
        /// today's value, and whether it is met, due and a rest day
        public var value: Double
        public var met: Bool
        public var due: Bool
        public var skipped: Bool
        public var streak: Int
        public var best: Int
        /// how steady it is lately, 0 to 100: a missed day dents it
        public var strength: Int
        /// its first day ("" when the file has none)
        public var since: String
        /// the days it is due on ("mon,wed", "" for every day)
        public var days: String
        /// the last weeks, oldest first (HabitWeeks draws them)
        public var grid: [Day]
        public init(id: String, name: String, kind: String = "check", goal: Double = 1, unit: String = "", avoid: Bool = false, when: String = "anytime",
                    perWeek: Bool = false, weekDone: Int = 0, weekPer: Int = 0, weekDue: Int = 0, value: Double = 0, met: Bool = false, due: Bool = true,
                    skipped: Bool = false, streak: Int = 0, best: Int = 0, strength: Int = 0, since: String = "", days: String = "", grid: [Day] = []) {
            self.id = id; self.name = name; self.kind = kind; self.goal = goal; self.unit = unit; self.avoid = avoid; self.when = when
            self.perWeek = perWeek; self.weekDone = weekDone; self.weekPer = weekPer; self.weekDue = weekDue; self.value = value; self.met = met; self.due = due
            self.skipped = skipped; self.streak = streak; self.best = best
            self.strength = strength; self.since = since; self.days = days; self.grid = grid
        }
        /// sleep and study fill themselves (from last night, from the timers)
        public var auto: Bool { kind == "sleep" || kind == "study" }
        /// kept today (a habit to stay off: nothing logged)
        public var kept: Bool { avoid ? value <= 0 : met }
    }

    /// one day of a habit: what it came to, and whether that was enough
    public struct Day: Equatable {
        public var date: String
        public var value: Double
        public var done: Bool
        public var due: Bool
        public var skipped: Bool
        public init(date: String, value: Double = 0, done: Bool = false, due: Bool = true, skipped: Bool = false) {
            self.date = date; self.value = value; self.done = done; self.due = due; self.skipped = skipped
        }
    }

    /// a habit put away: its days are kept, and it can come back
    public struct Away: Identifiable, Equatable {
        public var id: String
        public var name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    /// one day of the last two weeks: the night that ended that morning, and the minutes the timers tracked
    public struct Night: Equatable {
        public var date: String
        public var sleepMin: Double?
        public var bed: String?
        public var wake: String?
        public var fromHealth: Bool
        public var studyMin: Double
        public init(date: String, sleepMin: Double? = nil, bed: String? = nil, wake: String? = nil, fromHealth: Bool = false, studyMin: Double = 0) {
            self.date = date; self.sleepMin = sleepMin; self.bed = bed; self.wake = wake; self.fromHealth = fromHealth; self.studyMin = studyMin
        }
    }

    public struct Week: Equatable {
        public var studyMin: Double
        public var lastStudyMin: Double
        public var sleepAvg: Double?
        public var kept: Int
        public var due: Int
        public init(studyMin: Double = 0, lastStudyMin: Double = 0, sleepAvg: Double? = nil, kept: Int = 0, due: Int = 0) {
            self.studyMin = studyMin; self.lastStudyMin = lastStudyMin; self.sleepAvg = sleepAvg; self.kept = kept; self.due = due
        }
    }

    public struct Board: Equatable {
        public var today: String
        public var habits: [Habit]
        public var nights: [Night]
        public var week: Week
        public var away: [Away]
        public init(today: String, habits: [Habit], nights: [Night], week: Week, away: [Away] = []) {
            self.today = today; self.habits = habits; self.nights = nights; self.week = week; self.away = away
        }
    }

    private static func int(_ v: JSONValue?) -> Int {
        let d: Double = v?.number ?? 0
        return d.isFinite ? Int(d) : 0
    }
    private static func text(_ v: JSONValue?) -> String? {
        guard let s = v?.string, !s.isEmpty else { return nil }
        return s
    }

    /// What `habits` answered.
    public static func read(_ v: JSONValue) -> Board {
        var habits: [Habit] = []
        for h in v["habits"]?.array ?? [] {
            guard let id = h["id"]?.string, !id.isEmpty else { continue }
            let t = h["today"]
            let wk = h["thisWeek"]
            var grid: [Day] = []
            for g in h["grid"]?.array ?? [] {
                guard let d = g["date"]?.string else { continue }
                grid.append(Day(date: d, value: g["value"]?.number ?? 0, done: g["done"]?.bool == true, due: g["due"]?.bool == true,
                                skipped: g["skipped"]?.bool == true))
            }
            habits.append(Habit(id: id, name: h["name"]?.string ?? id, kind: h["kind"]?.string ?? "check", goal: h["goal"]?.number ?? 1,
                                unit: h["unit"]?.string ?? "", avoid: h["avoid"]?.bool == true, when: text(h["when"]) ?? "anytime",
                                perWeek: h["per"]?.string == "week", weekDone: int(wk?["done"]), weekPer: int(wk?["per"]), weekDue: int(wk?["due"]),
                                value: t?["value"]?.number ?? 0, met: t?["met"]?.bool == true, due: t?["due"]?.bool != false,
                                skipped: t?["skipped"]?.bool == true, streak: int(h["streak"]), best: int(h["best"]),
                                strength: int(h["strength"]), since: text(h["since"]) ?? "", days: text(h["days"]) ?? "", grid: grid))
        }
        var nights: [Night] = []
        for n in v["nights"]?.array ?? [] {
            guard let d = n["date"]?.string else { continue }
            nights.append(Night(date: d, sleepMin: n["sleepMin"]?.number, bed: text(n["bed"]), wake: text(n["wake"]),
                                fromHealth: n["from"]?.string == "health", studyMin: n["studyMin"]?.number ?? 0))
        }
        let w = v["week"]
        let week = Week(studyMin: w?["studyMin"]?.number ?? 0, lastStudyMin: w?["lastStudyMin"]?.number ?? 0, sleepAvg: w?["sleepAvg"]?.number,
                        kept: int(w?["kept"]), due: int(w?["due"]))
        var away: [Away] = []
        for a in v["away"]?.array ?? [] {
            guard let id = a["id"]?.string, !id.isEmpty else { continue }
            away.append(Away(id: id, name: a["name"]?.string ?? id))
        }
        return Board(today: v["today"]?.string ?? "", habits: habits, nights: nights, week: week, away: away)
    }

    /// Minutes as the laptop says them: "7h 25m", "45m", "1h" ("" for none).
    public static func dur(_ min: Double) -> String {
        guard min > 0, min.isFinite else { return "" }
        let whole = Int(min)
        let h = whole / 60
        let m = Int((min - Double(h * 60)).rounded())
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// What today's value says: "3 of 8 glasses", "40m of 1h", "done", "kept" ("" for a yes/no not done yet).
    public static func valueWords(_ h: Habit) -> String {
        if h.avoid { return h.value > 0 ? "slipped" : "kept" }
        switch h.kind {
        case "check": return h.value >= 1 ? "done" : ""
        case "count":
            let n = Int(h.value.rounded())
            let g = Int(h.goal.rounded())
            return h.unit.isEmpty ? "\(n) of \(g)" : "\(n) of \(g) \(h.unit)"
        default:
            let v = dur(h.value)
            return "\(v.isEmpty ? "0m" : v) of \(dur(h.goal))"
        }
    }

    /// The line under a habit's name: "5 of 8 glasses", "done", "not yet", "rest day", "not today", "kept so far", "slipped today".
    public static func now(_ h: Habit) -> String {
        if !h.due { return "not today" }
        if h.skipped { return "rest day" }
        if h.avoid { return h.value > 0 ? "slipped today" : "kept so far" }
        let words = valueWords(h)
        return words.isEmpty ? "not yet" : words
    }

    /// The fainter line under that ("" for none): "1 of 3 this week", "one to avoid", "last night", "from your timers".
    public static func more(_ h: Habit) -> String {
        if !h.due || h.skipped { return "" }
        if h.perWeek { return "\(h.weekDone) of \(h.weekPer) this week" }
        if h.avoid { return "one to avoid" }
        switch h.kind {
        case "sleep": return "last night"
        case "study": return "from your timers"
        default: return ""
        }
    }

    /// "4 days", "1 week": a run of `k`, in the habit's own measure.
    public static func span(_ h: Habit, _ k: Int) -> String { "\(k) \(h.perWeek ? "week" : "day")\(k == 1 ? "" : "s")" }

    /// The Streak column: "4 days", "0 days" once it had one, "new" before.
    public static func streakWords(_ h: Habit) -> String { h.streak > 0 || h.best > 0 ? span(h, h.streak) : "new" }

    /// The Best column ("–" before the first).
    public static func bestWords(_ h: Habit) -> String { h.best > 0 ? span(h, h.best) : "–" }

    /// How full the ring is, 0 to 1.
    public static func fraction(_ h: Habit) -> Double {
        if h.avoid { return h.value > 0 ? 0 : 1 }
        let g: Double = Swift.max(1, h.goal)
        return Swift.min(1, Swift.max(0, h.value / g))
    }

    /// What a press on the ring does (the laptop's `press`): a yes/no (or a habit to stay off) flips, a count goes up one,
    /// minutes ask how many, sleep opens Log last night, study fills from the timers.
    public enum Press: Equatable {
        case setTo(Double)
        case add(Double)
        case minutes
        case sleep
        case timers
    }
    public static func press(_ h: Habit) -> Press {
        if h.kind == "sleep" { return .sleep }
        if h.kind == "study" { return .timers }
        if h.kind == "check" || h.avoid { return .setTo(h.value > 0 ? 0 : 1) }
        if h.kind == "count" { return .add(1) }
        return .minutes
    }

    /// The Study habit (kind study, filled by the timers), whose streak the Time screen shows; nil when there is none.
    public static func studyHabit(_ b: Board) -> Habit? {
        for h in b.habits where h.kind == "study" { return h }
        return nil
    }

    /// Today's habits strip (the laptop's TodayHabits.tsx): the habits due today and not rested, in the board's order. The strip
    /// shows nothing when this is empty.
    public static func dueToday(_ b: Board) -> [Habit] {
        var out: [Habit] = []
        for h in b.habits where h.due && !h.skipped { out.append(h) }
        return out
    }

    /// The strip's words after "Habits": "2 of 3 today".
    public static func todayWords(_ due: [Habit]) -> String {
        var kept = 0
        for h in due where h.kept { kept += 1 }
        return "\(kept) of \(due.count) today"
    }

    /// What a press on Today's small ring does: as on Habits, except a minutes habit is done or not (its goal, or none), and sleep
    /// and study (`.sleep`, `.timers`) open Habits.
    public static func todayPress(_ h: Habit) -> Press {
        let p: Press = press(h)
        if p == .minutes { return .setTo(h.met ? 0 : Swift.max(1, h.goal)) }
        return p
    }

    /// Where the habits stand, for the page's bar: "2 of 6 done today, 23 of 37 this week"; `week` false where there is no room for it.
    public static func stands(_ b: Board, week: Bool = true) -> String {
        let due = dueToday(b)
        let today = "\(due.filter(\.kept).count) of \(due.count) done today"
        return week && b.week.due > 0 ? "\(today), \(b.week.kept) of \(b.week.due) this week" : today
    }

    /// An open habit's week: "5 of 7", of the days it was due, or of the times a week it asks.
    public static func weekWords(_ h: Habit) -> String { "\(h.weekDone) of \(h.perWeek ? h.weekPer : h.weekDue)" }

    /// How much of today is kept, 0 to 1: the surface under the rings warms by it.
    public static func full(_ b: Board) -> Double {
        let due = dueToday(b)
        guard !due.isEmpty else { return 0 }
        return Double(due.filter(\.kept).count) / Double(due.count)
    }

    /// The board as a press leaves it, before the backend answers (whose own count follows and wins): `set` to a value, or `add`.
    public static func pressed(_ b: Board, id: String, set: Double? = nil, add: Double = 0) -> Board {
        var out = b
        guard let i = out.habits.firstIndex(where: { $0.id == id }) else { return b }
        var h = out.habits[i]
        h.value = Swift.max(0, set ?? (h.value + add))
        h.met = h.avoid ? h.value <= 0 : h.value >= Swift.max(1, h.goal)
        if let d = h.grid.firstIndex(where: { $0.date == b.today }) {
            h.grid[d].value = h.value
            h.grid[d].done = h.met && !h.avoid
        }
        out.habits[i] = h
        return out
    }

    /// What the bar says after a log: "Drink water: logged", "one less", "not yet"; one to avoid is kept or slipped.
    public static func logged(_ h: Habit, set: Double? = nil, add: Double = 0) -> String {
        let what: String
        if add < 0 { what = "one less" } else if set == 0 { what = h.avoid ? "kept" : "not yet" } else { what = h.avoid ? "slipped today" : "logged" }
        return "\(h.name): \(what)"
    }

    /// The minutes a press on a minutes habit offers; `all` is the goal when it is still ahead and not one of them.
    public static func minuteChoices(_ h: Habit) -> (add: [Int], all: Double?) {
        let add = [10, 15, 20, 30, 45, 60]
        let left = h.goal - h.value
        return (add, left > 0 && !add.contains(where: { Double($0) == left }) ? h.goal : nil)
    }

    /// A part of the day the page shows its habits under.
    public struct Part: Identifiable, Equatable {
        public var label: String
        public var habits: [Habit]
        public var id: String { label }
        public init(label: String, habits: [Habit]) { self.label = label; self.habits = habits }
    }

    /// The parts of the day, in the laptop's order (Morning, Any time, Evening), each with its habits; an empty one is left out.
    public static func groups(_ b: Board) -> [Part] {
        var out: [Part] = []
        let parts: [(String, String)] = [("morning", "Morning"), ("anytime", "Any time"), ("evening", "Evening")]
        for (id, label) in parts {
            var rows: [Habit] = []
            for h in b.habits {
                let when: String = h.when == "morning" || h.when == "evening" ? h.when : "anytime"
                if when == id { rows.append(h) }
            }
            if !rows.isEmpty { out.append(Part(label: label, habits: rows)) }
        }
        return out
    }

    /// `sleepLog`'s arguments for a night typed in (bed and wake as HH:MM), or nil when either isn't a time.
    public static func sleepArgs(bed: String, wake: String) -> [(String, JSONValue)]? {
        guard let b = hhmm(bed), let w = hhmm(wake), b != w else { return nil }
        return [("bed", .string(b)), ("wake", .string(w))]
    }

    /// The minutes slept from bed to wake (over midnight), for the sheet's "7h 25m".
    public static func slept(bed: String, wake: String) -> Double? {
        guard let b = hhmm(bed), let w = hhmm(wake) else { return nil }
        let bm = minutes(b)
        let wm = minutes(w)
        let d = ((wm - bm) % 1440 + 1440) % 1440
        return d == 0 ? nil : Double(d)
    }

    private static func minutes(_ hm: String) -> Int {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }

    /// "7:05" or "07:05" as "07:05", else nil.
    public static func hhmm(_ s: String) -> String? {
        let p = s.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 2, (1...2).contains(p[0].count), p[1].count == 2, let h = Int(p[0]), let m = Int(p[1]), h < 24, m < 60 else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    /// The habits' names straight from `habits/habits.yaml` (one JSON map a line), for a core too old to work them out: shown
    /// read-only, without today's rings.
    public static func names(habitsFile text: String) -> [String] {
        var out: [String] = []
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("- ") else { continue }
            guard let v = try? JSONValue.parse(String(t.dropFirst(2))), v["id"]?.string?.isEmpty == false else { continue }
            if let off = v["off"]?.string, !off.isEmpty { continue }
            out.append(v["name"]?.string ?? v["id"]?.string ?? "")
        }
        return out
    }
}
