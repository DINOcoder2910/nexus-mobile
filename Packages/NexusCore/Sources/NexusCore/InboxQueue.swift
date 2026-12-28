import Foundation

/// The Inbox's queue as one list of things, whatever their kind (the laptop's desktop/src/screens/inbox/queue.ts): what each says in
/// its row, what the main button does with what is chosen, and which one comes next. The screen is Sources/Inbox.
public enum InboxQueue {
    /// A task as the queue looks at it.
    public struct Row: Equatable, Sendable {
        public var title: String
        /// who it came from, when their email made it
        public var sender: String?
        /// "Mail", its link's label or site
        public var via: String?
        public var waitingOn: String?
        public var due: String?
        /// every planned day
        public var days: [String]
        /// minutes, 0 with no estimate
        public var est: Int
        /// how many days it has been here, when the file says
        public var age: Int?

        public init(title: String, sender: String? = nil, via: String? = nil, waitingOn: String? = nil, due: String? = nil, days: [String] = [], est: Int = 0, age: Int? = nil) {
            self.title = title; self.sender = sender; self.via = via; self.waitingOn = waitingOn; self.due = due
            self.days = days; self.est = est; self.age = age
        }

        /// the soonest day still to come, today too
        public func nextPlan(_ today: String) -> String? { days.filter { Days.isIso($0) && $0 >= today }.min() }
    }

    // MARK: words

    /// "Submit the essay — Schoology": the title, and who it came from
    public static func split(_ title: String) -> (main: String, from: String) {
        let parts = title.replacingOccurrences(of: " – ", with: " — ").components(separatedBy: " — ")
        return (parts[0], parts.dropFirst().joined(separator: " — "))
    }

    /// a title short enough for the undo bar
    public static func short(_ title: String) -> String {
        let s = split(title).main.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard s.count > 42 else { return s }
        let cut = String(s.prefix(41))
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? cut) + "…"
    }

    /// "Email · Ms Rao: Lab report": Ms Rao
    public static func sender(_ label: String?) -> String? {
        guard let label, label.hasPrefix("Email · "), let colon = label.firstIndex(of: ":") else { return nil }
        let who = label[label.index(label.startIndex, offsetBy: 8)..<max(colon, label.index(label.startIndex, offsetBy: 8))].trimmingCharacters(in: .whitespaces)
        return who.isEmpty ? nil : who
    }

    /// "Email from Ms Rao: Lab report (school mail)" says "Ms Rao's school mail"; anything else as it is
    static func viaWords(_ via: String) -> String {
        let v = via.trimmingCharacters(in: .whitespaces)
        guard v.hasPrefix("Email from ") else { return via }
        let school = v.hasSuffix("(school mail)")
        var who = String(v.dropFirst(11).prefix { $0 != ":" })
        if who.hasSuffix("(school mail)") { who = String(who.dropLast(13)) }
        who = who.trimmingCharacters(in: .whitespaces)
        return who.isEmpty ? via : "\(who)'s \(school ? "school mail" : "email")"
    }

    /// where a task came from; nil: added by hand or by voice
    public static func cameFrom(_ r: Row) -> String? {
        if let s = r.sender { return "From \(s)'s mail" }
        if let v = r.via, !v.isEmpty { return "From \(viaWords(v))" }
        let from = split(r.title).from
        return from.isEmpty ? nil : "From \(from)"
    }

    private static let long = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    public static func longDay(_ iso: String) -> String { long[Days.weekday(iso)] }

    /// "today", "tomorrow", "Tue", "Tue 12 Jan"
    public static func dayName(_ iso: String, today: String) -> String {
        guard Days.isIso(iso) else { return iso }
        switch Days.between(today, iso) {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        case 2...6: return Days.shortDay(iso)
        default: return Days.label(iso)
        }
    }

    /// how long it has been here: "today", "yesterday", "on Friday", "9 days here"
    public static func since(_ age: Int?, today: String) -> String {
        guard let age else { return "" }
        if age <= 0 { return "today" }
        if age == 1 { return "yesterday" }
        return age <= 7 ? "on \(longDay(Days.add(today, -age)))" : "\(age) days here"
    }

    /// a task's quiet line: where it came from, and the one fact that matters most now
    public static func quietLine(_ r: Row, today: String) -> (from: String?, fact: String, old: Bool) {
        let from = cameFrom(r)
        if let who = r.waitingOn, !who.isEmpty { return (from, "waiting on \(who)", false) }
        if let next = r.nextPlan(today), next > today { return (from, "back \(dayName(next, today: today))", false) }
        if let due = r.due, !due.isEmpty { return (from, due < today ? "past its deadline" : "due \(dayName(due, today: today))", false) }
        return (from, since(r.age, today: today), (r.age ?? 0) > 7)
    }

    /// the quiet line as one phrase: "From Ms Rao's mail, due Tue", "Added yesterday", "9 days here" (one with no date says nothing)
    public static func quietWords(_ r: Row, today: String) -> String {
        let q = quietLine(r, today: today)
        if let from = q.from { return q.fact.isEmpty ? from : "\(from), \(q.fact)" }
        guard let first = q.fact.first else { return "" }
        let as_is = q.old || !(r.waitingOn ?? "").isEmpty || ["due", "back", "past"].contains { q.fact.hasPrefix($0) }
        return as_is ? first.uppercased() + q.fact.dropFirst() : "Added \(q.fact)"
    }

    /// where a date came from: "Email · Mr Shah: Museum" says "from Mr Shah's mail", anything else as it is
    public static func dateFrom(_ label: String) -> String { sender(label).map { "from \($0)'s mail" } ?? label }

    /// when a date is: "Fri 10am", "In 9 days", "3 days late", "No day"
    public static func dateWhen(_ due: String, time: String?, today: String) -> String {
        guard Days.isIso(due) else { return "No day" }
        let n = Days.between(today, due)
        if n < 0 { return n == -1 ? "Yesterday" : "\(-n) days late" }
        let name = dayName(due, today: today)
        let day = n < 7 ? name.prefix(1).uppercased() + name.dropFirst() : "In \(n) days"
        return time.map { "\(day) \(clock($0))" } ?? day
    }

    /// "10:00" as "10am", "14:30" as "2:30pm"
    public static func clock(_ hm: String) -> String {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return hm }
        return "\(p[0] % 12 == 0 ? 12 : p[0] % 12)" + (p[1] == 0 ? "" : String(format: ":%02d", p[1])) + (p[0] < 12 ? "am" : "pm")
    }

    public static func plural(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

    // MARK: what is chosen, and what the main button does with it

    public struct Draft: Equatable, Sendable {
        /// a subject's or project's id
        public var place: String?
        /// "" for no day
        public var day: String
        /// minutes, 0 for none
        public var est: Int
        public var someday: Bool
        public init(place: String? = nil, day: String = "", est: Int = 0, someday: Bool = false) {
            self.place = place; self.day = day; self.est = est; self.someday = someday
        }
    }

    public enum Does: Equatable, Sendable {
        case file, park, plan, save
        public var button: String {
            switch self {
            case .file: return "File it"
            case .park: return "Park it"
            case .plan: return "Plan it"
            case .save: return "Save it"
            }
        }
    }

    /// how it starts: on its best guess, with the day and length it has
    public static func draft(_ r: Row, guess: String?, today: String) -> Draft {
        Draft(place: guess, day: r.nextPlan(today) ?? "", est: r.est)
    }

    /// nil while there is nothing to do yet
    public static func does(_ r: Row, _ d: Draft, today: String) -> Does? {
        let was = draft(r, guess: nil, today: today)
        if d.place != nil { return .file }
        if d.someday { return .park }
        if !d.day.isEmpty && d.day != was.day { return .plan }
        return d.day != was.day || d.est != was.est ? .save : nil
    }

    /// after only a length (or its day taken off) it still waits for its place; anything else is dealt with
    public static func moves(on does: Does) -> Bool { does != .save }

    /// its planned days once `d` is written: the next one moves, the others stay. nil: they don't change
    public static func plan(_ plan: [PlanEntry], _ r: Row, _ d: Draft, today: String) -> [PlanEntry]? {
        let was = r.nextPlan(today) ?? ""
        guard !d.someday, d.day != was else { return nil }
        let keep = plan.filter { $0.day != was && $0.day != d.day }
        return d.day.isEmpty ? keep : (keep + [PlanEntry(day: d.day, time: nil)]).sorted { $0.raw < $1.raw }
    }

    /// what the undo bar says of it
    public static func said(_ r: Row, _ d: Draft, place: String?, today: String) -> String {
        let was = draft(r, guess: nil, today: today), name = short(r.title)
        let on = !d.someday && !d.day.isEmpty && d.day != was.day ? " for \(dayName(d.day, today: today))" : ""
        switch does(r, d, today: today) {
        case .file: return "Filed in \(place ?? "")" + (d.someday ? ", parked for someday" : on.isEmpty ? "" : ", planned\(on)")
        case .park: return "Parked for someday: \(name)"
        case .plan: return "Planned\(on): \(name)"
        case .save, nil: return d.est > 0 && d.est != was.est ? "About \(length(d.est)): \(name)" : "Saved: \(name)"
        }
    }

    // MARK: the choices

    /// today, tomorrow and the first weekday after tomorrow
    public static func near(_ today: String) -> [String] {
        var d = Days.add(today, 2)
        while [0, 6].contains(Days.weekday(d)) { d = Days.add(d, 1) }
        return [today, Days.add(today, 1), d]
    }

    /// 15 min to 2 hours, and its own length among them
    public static func lengths(_ est: Int) -> [Int] { Array(Set([15, 30, 60, 120] + (est > 0 ? [est] : []))).sorted() }

    /// "45 min", "1 hour", "1h 30m"
    public static func length(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? plural(h, "hour") : "\(h)h \(m)m"
    }

    /// the numbered places: its guess first, then what the rest of the queue points at most, then the ones with the most open tasks
    public static func places(guess: String?, others: [String], open: [(id: String, n: Int)], most: Int = 3) -> [String] {
        var count: [String: Int] = [:]
        for o in others { count[o, default: 0] += 1 }
        var seen = Set<String>()
        let first = others.filter { seen.insert($0).inserted }
        // (sorted by position too: Swift's own sort may swap equal ones)
        let pointed = first.enumerated().sorted { (-(count[$0.element] ?? 0), $0.offset) < (-(count[$1.element] ?? 0), $1.offset) }.map(\.element)
        let busy = open.enumerated().sorted { (-$0.element.n, $0.offset) < (-$1.element.n, $1.offset) }.map(\.element.id)
        var out: [String] = []
        for id in [guess].compactMap({ $0 }) + pointed + busy where !out.contains(id) { out.append(id) }
        return Array(out.prefix(most))
    }

    /// places by name: the ones that start with the words first
    public static func find(_ words: String, in names: [(id: String, name: String)]) -> [String] {
        let w = words.trimmingCharacters(in: .whitespaces).lowercased()
        guard !w.isEmpty else { return names.map(\.id) }
        let hits = names.filter { $0.name.lowercased().contains(w) }
        return (hits.filter { $0.name.lowercased().hasPrefix(w) } + hits.filter { !$0.name.lowercased().hasPrefix(w) }).map(\.id)
    }

    // MARK: what comes next

    /// the first one from `at` on that still waits, round to the start again; `but` is the one just dealt with
    public static func next(_ keys: [String], from at: Int, but: String? = nil, passed: Set<String> = []) -> String? {
        guard !keys.isEmpty else { return nil }
        let i = min(max(at, 0), keys.count)
        return (keys[i...] + keys[..<i]).first { $0 != but && !passed.contains($0) }
    }

    /// `key` is dealt with: the one after it
    public static func after(_ key: String, in keys: [String], passed: Set<String> = []) -> String? {
        next(keys, from: (keys.firstIndex(of: key) ?? -1) + 1, but: key, passed: passed)
    }
}
