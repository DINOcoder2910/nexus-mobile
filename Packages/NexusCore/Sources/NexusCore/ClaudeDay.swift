import Foundation

/// Claude's day as one thread (Dec 23 2026, the Claude place's Today; the laptop's desktop/src/claude/Day.tsx): what comes next by
/// the clock, and what Claude did with the brief as a knot at the time it ran. Only what the data says is on it: a job without a clock
/// time ("as mail arrives", "15th at 11:23 AM") is never given one.
public enum ClaudeDay {
    /// one of the user's own automations (the backend's `autoList`)
    public struct Auto: Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let on: Bool
        /// "every Sunday at 6:00 PM", in the backend's words
        public let when: String
        /// "2026-12-23 18:00" on this device's clock; nil for one that waits for a mail, a chat or a file
        public let next: String?
        /// "File it, flashcards, a task"
        public let steps: String
        /// when it last ran, in ms
        public let last: Double?
        public init(id: String, name: String, on: Bool, when: String, next: String?, steps: String, last: Double? = nil) {
            self.id = id
            self.name = name
            self.on = on
            self.when = when
            self.next = next
            self.steps = steps
            self.last = last
        }
    }

    static let stepWords = ["save": "file it", "flashcards": "flashcards", "task": "a task", "date": "its date", "note": "a note",
                            "idea": "an idea", "reply": "a draft reply", "tell": "tell you"]

    /// `autoList`'s answer; none when the core has no automations
    public static func autos(_ v: JSONValue?) -> [Auto] {
        var out: [Auto] = []
        for a in v?["items"]?.array ?? [] {
            guard let id = a["id"]?.string, let name = a["name"]?.string, !name.isEmpty else { continue }
            var steps: [String] = []
            for s in a["steps"]?.array ?? [] {
                guard let what = s["do"]?.string else { continue }
                steps.append(stepWords[what] ?? what)
            }
            let words = steps.joined(separator: ", ")
            let last = (a["runs"]?.array ?? []).compactMap { $0["at"]?.number }.max()
            out.append(Auto(id: id, name: name, on: a["on"]?.bool == true, when: a["whenWords"]?.string ?? "", next: a["next"]?.string,
                            steps: words.prefix(1).uppercased() + words.dropFirst(), last: last))
        }
        return out
    }

    /// one thing that comes up by the clock
    public struct Next: Equatable, Identifiable, Sendable {
        public enum Kind: String, Sendable { case brief, auto, cloud }
        public let id: String
        public let kind: Kind
        public let name: String
        public let sub: String
        public let at: Date
        public let day: String
    }

    /// "6:44 PM, 11:14 PM", "every day, 7:30 AM" or "daily at 21:00" as 24-hour times. Words that say more than a clock time every day
    /// give none, so nothing is guessed.
    public static func clockTimes(_ when: String) -> [String] {
        var words = when.lowercased()
        for space in ["\u{202F}", "\u{00A0}"] { words = words.replacingOccurrences(of: space, with: " ") }
        words = words.trimmingCharacters(in: .whitespaces)
        for start in ["every day", "daily"] where words.hasPrefix(start) {
            words = String(words.dropFirst(start.count)).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
            if words.hasPrefix("at ") { words = String(words.dropFirst(3)) }
            break
        }
        var out: [String] = []
        for part in words.components(separatedBy: ",") {
            guard let t = clock(part) else { return [] }
            out.append(t)
        }
        return out
    }

    /// "6:44 pm" or "21:00" → "18:44", "21:00"
    private static func clock(_ part: String) -> String? {
        var p = part.trimmingCharacters(in: .whitespaces)
        var half: String?
        for h in ["am", "pm"] where p.hasSuffix(h) {
            half = h
            p = String(p.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        guard let t = hourMinute(p) else { return nil }
        var hour = t.hour
        if let half {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (half == "pm" ? 12 : 0)
        }
        return String(format: "%02d:%02d", hour, t.minute)
    }

    private static func hourMinute(_ p: String) -> (hour: Int, minute: Int)? {
        let bits = p.components(separatedBy: ":")
        guard bits.count == 2, (1...2).contains(bits[0].count), bits[1].count == 2,
              let h = Int(bits[0]), let m = Int(bits[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return (h, m)
    }

    /// What runs next by the clock, soonest first: the briefs, the user's timed automations that are on, and the cloud's jobs that are
    /// on and have a clock time. A time already past today is tomorrow's.
    public static func next(briefs: [String], autos: [Auto], cloud: [ClaudeJobs.CloudJob], now: Date, calendar: Calendar = .current) -> [Next] {
        var out: [Next] = []
        func add(_ id: String, _ kind: Next.Kind, _ name: String, _ sub: String, _ at: Date) {
            out.append(Next(id: id, kind: kind, name: name, sub: sub, at: at, day: day(of: at, calendar: calendar)))
        }
        for t in briefs {
            guard let hm = hourMinute(t), let at = nextTime(hm, after: now, calendar) else { continue }
            let name = hm.hour >= 15 ? "Evening brief" : hm.hour < 12 ? "Morning brief" : "Midday brief"
            add("brief-\(t)", .brief, name, "What came in and what needs you", at)
        }
        for a in autos where a.on {
            guard let n = a.next, let at = moment(n, calendar), at > now else { continue }
            add("auto-\(a.id)", .auto, a.name, a.steps, at)
        }
        for j in cloud where j.on {
            for t in clockTimes(j.when) {
                guard let hm = hourMinute(t), let at = nextTime(hm, after: now, calendar) else { continue }
                add("cloud-\(j.name)-\(t)", .cloud, j.name, "In the cloud, on your plan", at)
            }
        }
        // (two at the same minute keep the order above)
        return out.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    private static func nextTime(_ t: (hour: Int, minute: Int), after now: Date, _ calendar: Calendar) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: t.hour, minute: t.minute, second: 0), matchingPolicy: .nextTime)
    }

    /// "2026-12-23 18:00" on the calendar's clock
    private static func moment(_ words: String, _ calendar: Calendar) -> Date? {
        let halves = words.replacingOccurrences(of: "T", with: " ").components(separatedBy: " ")
        guard halves.count >= 2, let t = hourMinute(String(halves[1].prefix(5))) else { return nil }
        let d = halves[0].components(separatedBy: "-").compactMap { Int($0) }
        guard d.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: d[0], month: d[1], day: d[2], hour: t.hour, minute: t.minute))
    }

    /// The soonest `limit` as the thread draws them, the latest at the top and the soonest just above now, each with the day to name:
    /// once where it changes, and "Today" only under another day's.
    public static func above(_ next: [Next], today: String, limit: Int) -> [(next: Next, day: String)] {
        var before: String?
        return next.prefix(limit).reversed().map { n in
            let name = before == n.day ? "" : n.day == today ? (before == nil ? "" : "Today") : dayName(n.day, today: today)
            before = n.day
            return (n, name)
        }
    }

    /// one knot under now: a thing Claude did (its id), or the brief (nil)
    public struct Knot: Equatable, Identifiable, Sendable {
        public let did: String?
        public let at: Double
        /// the day to name above its time: "" for today and for the same day as the knot above
        public let day: String
        public var id: String { did ?? "the-brief" }
    }

    /// What Claude did, newest first, with the brief at the time it ran. A thing undone keeps its place: the thread says what happened.
    public static func below(did: [(id: String, at: Double, day: String)], brief: (at: Double, day: String)?, today: String, limit: Int) -> [Knot] {
        var all: [(id: String?, at: Double, day: String)] = did.sorted { $0.at > $1.at }.prefix(limit).map { ($0.id, $0.at, $0.day) }
        if let brief { all.insert((nil, brief.at, brief.day), at: all.firstIndex { $0.at < brief.at } ?? all.count) }
        var before = today
        return all.map { k in
            let name = k.day == before ? "" : dayName(k.day, today: today)
            before = k.day
            return Knot(did: k.id, at: k.at, day: name)
        }
    }

    /// "Today", "Tomorrow", "Yesterday", else "Sun 27 Dec"; words that are no date stay as they are
    public static func dayName(_ day: String, today: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = TimeZone(identifier: "UTC")
        f.isLenient = false
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day), let t = f.date(from: today) else { return day }
        switch Int((d.timeIntervalSince(t) / 86400).rounded()) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default:
            f.dateFormat = "EEE d MMM"
            return f.string(from: d)
        }
    }

    static func day(of at: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: at)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
