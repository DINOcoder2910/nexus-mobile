import Foundation

/// Study with friends, read from a Messages group's lines (as the laptop's nexus desktop/backend/src/msg/study.rs): a study group is a
/// group with a kept `studycfg` ({on, goal} minutes a day); each person's newest kept `tally` ({day, ms, week, wms, month, mms}) gives
/// the leaderboard; an eph `studying` ({live: {what, since, until?, brk?} | null}) is who studies now (gone after 6 minutes unheard);
/// a kept `session` ({title, mins, until}) is a shared countdown that `rsvp` ({to, on}) joins.
public enum StudyFold {
    public static let staleMs: Double = 6 * 60_000

    public struct Live: Equatable {
        public var what: String
        public var since: Double
        public var until: Double?
        public var brk: Double?
        public var at: Double
        public init(what: String, since: Double, until: Double? = nil, brk: Double? = nil, at: Double) {
            self.what = what; self.since = since; self.until = until; self.brk = brk; self.at = at
        }
    }

    public struct Tally: Equatable {
        public var day = "", week = "", month = ""
        public var ms: Double = 0, wms: Double = 0, mms: Double = 0
        public var at: Double = 0
        public init() {}
    }

    public struct Session: Equatable {
        public var id: String, title: String, by: String
        public var mins: Int
        public var until: Double
        public var going: [String]
    }

    /// the group's study settings, when it is one (the newest `studycfg` with on)
    public static func goal(_ lines: [JSONValue]) -> Int? {
        guard let c = lines.last(where: { $0["m"]?["t"]?.string == "studycfg" })?["m"], c["on"]?.bool == true else { return nil }
        return Int(c["goal"]?.number ?? 0)
    }

    /// a `studying` body as live status (nil: they stopped)
    public static func live(_ body: JSONValue, at: Double) -> Live? {
        guard let l = body["live"], l.object != nil else { return nil }
        return Live(what: String((l["what"]?.string ?? "").prefix(120)), since: l["since"]?.number ?? at, until: l["until"]?.number, brk: l["brk"]?.number, at: at)
    }

    /// what to send as `studying` (nil: not studying)
    public static func liveBody(_ l: Live?) -> JSONValue {
        guard let l else { return .object([("t", .string("studying")), ("live", .null)]) }
        var o: [(String, JSONValue)] = [("what", .string(l.what)), ("since", .number(l.since))]
        if let u = l.until { o.append(("until", .number(u))) }
        if let b = l.brk { o.append(("brk", .number(b))) }
        return .object([("t", .string("studying")), ("live", .object(o))])
    }

    /// each person's newest tally
    public static func tallies(_ lines: [JSONValue]) -> [String: Tally] {
        var out: [String: Tally] = [:]
        for l in lines where l["m"]?["t"]?.string == "tally" {
            let m = l["m"]
            var t = Tally()
            t.day = m?["day"]?.string ?? ""; t.week = m?["week"]?.string ?? ""; t.month = m?["month"]?.string ?? ""
            t.ms = m?["ms"]?.number ?? 0; t.wms = m?["wms"]?.number ?? 0; t.mms = m?["mms"]?.number ?? 0
            t.at = l["at"]?.number ?? 0
            let from = l["from"]?.string ?? ""
            if (out[from]?.at ?? -1) <= t.at { out[from] = t }
        }
        return out
    }

    public static func tallyBody(_ t: Tally) -> JSONValue {
        .object([("t", .string("tally")), ("day", .string(t.day)), ("ms", .number(t.ms)), ("week", .string(t.week)), ("wms", .number(t.wms)),
                 ("month", .string(t.month)), ("mms", .number(t.mms)), ("quiet", .bool(true))])
    }

    /// the session still running (the newest whose end is ahead), with who joined it
    public static func session(_ lines: [JSONValue], now: Double) -> Session? {
        var found: Session?
        for l in lines {
            let m = l["m"], t = m?["t"]?.string ?? "", from = l["from"]?.string ?? ""
            if t == "session", (m?["until"]?.number ?? 0) > now {
                found = Session(id: l["id"]?.string ?? "", title: m?["title"]?.string ?? "", by: from, mins: Int(m?["mins"]?.number ?? 0),
                                until: m?["until"]?.number ?? 0, going: [from])
            } else if t == "rsvp", found?.id == m?["to"]?.string {
                found?.going.removeAll { $0 == from }
                if m?["on"]?.bool == true { found?.going.append(from) }
            }
        }
        return found
    }

    /// the Monday of a day's week (YYYY-MM-DD)
    public static func monday(_ iso: String) -> String {
        let f = DateFormatter()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return iso }
        let wd = cal.component(.weekday, from: d) // 1 = Sunday
        return f.string(from: d.addingTimeInterval(-Double((wd + 5) % 7) * 86_400))
    }

    /// a tally's time in a range ("day", "week" or "month") as of today: 0 when it is from an earlier one
    public static func spent(_ t: Tally?, range: String, today: String) -> Double {
        guard let t else { return 0 }
        switch range {
        case "week": return t.week == monday(today) ? t.wms : 0
        case "month": return t.month == String(today.prefix(7)) ? t.mms : 0
        default: return t.day == today ? t.ms : 0
        }
    }
}
