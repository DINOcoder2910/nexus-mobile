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
        /// today's value, and whether it is met, due and a rest day
        public var value: Double
        public var met: Bool
        public var due: Bool
        public var skipped: Bool
        public var streak: Int
        public var best: Int
        public init(id: String, name: String, kind: String = "check", goal: Double = 1, unit: String = "", avoid: Bool = false, when: String = "anytime",
                    perWeek: Bool = false, weekDone: Int = 0, weekPer: Int = 0, value: Double = 0, met: Bool = false, due: Bool = true,
                    skipped: Bool = false, streak: Int = 0, best: Int = 0) {
            self.id = id; self.name = name; self.kind = kind; self.goal = goal; self.unit = unit; self.avoid = avoid; self.when = when
            self.perWeek = perWeek; self.weekDone = weekDone; self.weekPer = weekPer; self.value = value; self.met = met; self.due = due
            self.skipped = skipped; self.streak = streak; self.best = best
        }
        /// sleep and study fill themselves (from last night, from the timers)
        public var auto: Bool { kind == "sleep" || kind == "study" }
        /// kept today (a habit to stay off: nothing logged)
        public var kept: Bool { avoid ? value <= 0 : met }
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
        public init(today: String, habits: [Habit], nights: [Night], week: Week) {
            self.today = today; self.habits = habits; self.nights = nights; self.week = week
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
            habits.append(Habit(id: id, name: h["name"]?.string ?? id, kind: h["kind"]?.string ?? "check", goal: h["goal"]?.number ?? 1,
                                unit: h["unit"]?.string ?? "", avoid: h["avoid"]?.bool == true, when: text(h["when"]) ?? "anytime",
                                perWeek: h["per"]?.string == "week", weekDone: int(wk?["done"]), weekPer: int(wk?["per"]),
                                value: t?["value"]?.number ?? 0, met: t?["met"]?.bool == true, due: t?["due"]?.bool != false,
                                skipped: t?["skipped"]?.bool == true, streak: int(h["streak"]), best: int(h["best"])))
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
        return Board(today: v["today"]?.string ?? "", habits: habits, nights: nights, week: week)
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

    /// The line under a habit's name: not today, rest day, its value, or how the week stands.
    public static func meta(_ h: Habit) -> String {
        if !h.due { return "not today" }
        if h.skipped { return "rest day" }
        let words = valueWords(h)
        let week = "\(h.weekDone) of \(h.weekPer) this week"
        var out = words.isEmpty ? (h.perWeek ? week : "not yet") : words
        if h.perWeek && !words.isEmpty { out += " · " + week }
        if h.kind == "study" { out += " · from your timers" }
        if h.kind == "sleep" { out += " · from last night" }
        return out
    }

    /// "4 days", "2 weeks", "best 6 days", "new".
    public static func streakWords(_ h: Habit) -> String {
        func unit(_ k: Int) -> String { (h.perWeek ? "week" : "day") + (k == 1 ? "" : "s") }
        if h.streak == 0 { return h.best > 0 ? "best \(h.best) \(unit(h.best))" : "new" }
        return "\(h.streak) \(unit(h.streak))"
    }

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

    /// The page's lede: "2 of 5 today · 9 of 14 kept this week · sleep 7h 10m a night".
    public static func lede(_ b: Board) -> String {
        if b.habits.isEmpty { return "A few small things, every day or a few times a week. Nothing here nags you." }
        var due = 0
        var done = 0
        for h in b.habits where h.due && !h.skipped {
            due += 1
            if h.kept { done += 1 }
        }
        var out = "\(done) of \(due) today · \(b.week.kept) of \(b.week.due) kept this week"
        if let s = b.week.sleepAvg, s > 0 { out += " · sleep \(dur(s)) a night" }
        return out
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

    /// "Slept 7h 25m · studied 3h 10m this week (2h by this day last week)", the Sleep and study line.
    public static func sleepStudyLine(_ w: Week) -> String {
        let sleep = (w.sleepAvg ?? 0) > 0 ? "sleep \(dur(w.sleepAvg ?? 0)) a night" : "no sleep logged this week"
        let st = dur(w.studyMin)
        var out = "\(sleep) · studied \(st.isEmpty ? "0m" : st) this week"
        if w.lastStudyMin > 0 { out += " (\(dur(w.lastStudyMin)) by this day last week)" }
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
