import Foundation

/// Planned for a week or a month, not a day (Dec 2026, from the Woday comparison): a task's `sometime:` is `week 2026-12-14`
/// (the week's Monday; weeks start on Monday) or `month 2026-12`. The laptop's core `sometime.rs` answers the same cases
/// (dev/shared/sometime/cases.json, SharedCasesTests): Today's This week fold, Tasks › Sometime and the task page's chips read it here.
public enum Sometime {
    public struct Span: Equatable {
        public var week: Bool
        public var from: String
        public var to: String
    }

    public struct Info: Equatable {
        public var value: String
        public var kind: String
        public var from: String
        public var to: String
        public var label: String
        /// ahead (not started), now (today is in it), passed (it ended)
        public var state: String
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    static let short = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func ym(_ iso: String) -> (Int, Int)? {
        let p = iso.split(separator: "-")
        guard p.count >= 2, let y = Int(p[0]), let m = Int(p[1]), (1...12).contains(m) else { return nil }
        return (y, m)
    }
    static func firstOf(_ y: Int, _ m: Int) -> String { String(format: "%04d-%02d-01", y, m) }
    static func shift(_ y: Int, _ m: Int, by n: Int) -> (Int, Int) { let k = y * 12 + (m - 1) + n; return (k / 12, k % 12 + 1) }

    /// `week 2026-12-16` (any day of it) or `month 2026-12`; anything else is nil
    public static func read(_ v: String) -> Span? {
        let v = v.trimmingCharacters(in: .whitespaces).lowercased()
        guard let sp = v.firstIndex(of: " ") else { return nil }
        let kind = v[..<sp], rest = v[v.index(after: sp)...].trimmingCharacters(in: .whitespaces)
        switch kind {
        case "week":
            let d = String(rest.prefix(10))
            guard Days.isIso(d), Days.date(d) != nil else { return nil }
            let m = Days.weekStart(d)
            return Span(week: true, from: m, to: Days.add(m, 6))
        case "month":
            guard rest.count >= 7, let (y, m) = ym(String(rest.prefix(7))), rest.prefix(7).count == 7 else { return nil }
            let f = firstOf(y, m)
            let (ny, nm) = shift(y, m, by: 1)
            return Span(week: false, from: f, to: Days.add(firstOf(ny, nm), -1))
        default: return nil
        }
    }

    /// what is written to the file: `week <Monday>` or `month YYYY-MM`
    public static func value(_ s: Span) -> String { s.week ? "week \(s.from)" : "month \(s.from.prefix(7))" }

    /// this week, next week, this month, next month, "sometime …", "in march", or a value, as the value written; nil when it isn't one
    public static func choice(_ word: String, today: String) -> String? {
        var w = word.trimmingCharacters(in: .whitespaces).lowercased()
        if w.hasPrefix("sometime ") { w = String(w.dropFirst(9)).trimmingCharacters(in: .whitespaces) }
        guard let (ty, tm) = ym(today) else { return nil }
        let span: Span?
        switch w {
        case "this week": span = read("week \(today)")
        case "next week": span = read("week \(Days.add(today, 7))")
        case "this month": span = read("month \(today)")
        case "next month": let (y, m) = shift(ty, tm, by: 1); span = read("month \(firstOf(y, m))")
        default:
            if w.hasPrefix("in "), let m = monthNamed(String(w.dropFirst(3))) {
                span = read(String(format: "month %04d-%02d", m + 1 < tm ? ty + 1 : ty, m + 1))
            } else { span = read(w) }
        }
        return span.map(value)
    }

    static func monthNamed(_ w: String) -> Int? {
        let w = w.trimmingCharacters(in: .whitespaces)
        guard w.count >= 3 else { return nil }
        return months.firstIndex { $0.lowercased().hasPrefix(w) }
    }

    public static func state(_ s: Span, today: String) -> String { today > s.to ? "passed" : today >= s.from ? "now" : "ahead" }

    /// This week, Next week, Last week, Week of 4 Jan; This month, Next month, Last month, March, March 2028
    public static func label(_ s: Span, today: String) -> String {
        if s.week {
            switch Days.between(Days.weekStart(today), s.from) {
            case 0: return "This week"
            case 7: return "Next week"
            case -7: return "Last week"
            default:
                let p = s.from.split(separator: "-")
                return "Week of \(Int(p[2]) ?? 1) \(short[(Int(p[1]) ?? 1) - 1])"
            }
        }
        guard let (ty, tm) = ym(today), let (y, m) = ym(s.from) else { return value(s) }
        switch (y * 12 + m) - (ty * 12 + tm) {
        case 0: return "This month"
        case 1: return "Next month"
        case -1: return "Last month"
        default: return y == ty ? months[m - 1] : "\(months[m - 1]) \(y)"
        }
    }

    public static func info(_ v: String, today: String) -> Info? {
        guard let s = read(v) else { return nil }
        return Info(value: value(s), kind: s.week ? "week" : "month", from: s.from, to: s.to, label: label(s, today: today), state: state(s, today: today))
    }

    /// the task page's chips: this week, next week, this month, next month
    public static func choices(today: String) -> [(value: String, label: String)] {
        ["this week", "next week", "this month", "next month"].compactMap { w in
            guard let v = choice(w, today: today), let s = read(v) else { return nil }
            return (v, label(s, today: today))
        }
    }

    /// shown under its span today: on or passed, and no day planned from today on (a planned day takes over)
    public static func due(_ v: String, today: String, plan: [String]) -> Bool {
        guard let s = read(v), state(s, today: today) != "ahead" else { return false }
        return !plan.contains { String($0.prefix(10)) >= today }
    }
}
