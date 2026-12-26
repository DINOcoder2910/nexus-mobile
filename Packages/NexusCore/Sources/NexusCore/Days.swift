import Foundation

/// Days are plain `YYYY-MM-DD` strings, as in the files. The app day starts at 04:00 like the laptop's ("your day lasts until
/// that hour"), so a task ticked at 1 am still lands on the evening's day.
public enum Days {
    public static var dayStartHour = 4
    /// Settings › About › Day starts at (midnight to 8 am), kept in the app's own settings like the laptop's Day & planning one.
    public static let dayStartKey = "dayStartHour"
    public static let dayStartHours = Array(0...8)

    /// The hour saved in Settings, if any, as the app's day start (at launch).
    public static func loadDayStart(_ d: UserDefaults = .standard) {
        if d.object(forKey: dayStartKey) != nil, dayStartHours.contains(d.integer(forKey: dayStartKey)) { dayStartHour = d.integer(forKey: dayStartKey) }
    }

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.firstWeekday = 2
        return c
    }()

    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    // Days are worked out with whole-day numbers, not a DateFormatter: making one costs a lot, and Today, the Planner, reminders
    // and the Live Activity ask Days thousands of times a redraw (his iPad's freeze reports, Dec 17-18 2026: `between`, `iso` and
    // `date` making formatters on the main thread for 2-5 s). The answers are the formatter's own (DaysFastTests).

    public static func iso(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return text(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    public static func date(_ iso: String) -> Date? {
        guard let (y, m, d) = parts(iso) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    /// Year, month and day of a real day ("2026-02-30" is none, as the formatter's).
    static func parts(_ iso: String) -> (Int, Int, Int)? {
        guard isIso(iso) else { return nil }
        let b = Array(iso.utf8)
        func n(_ from: Int, _ to: Int) -> Int { var v = 0; for i in from..<to { v = v * 10 + Int(b[i]) - 48 }; return v }
        let y = n(0, 4), m = n(5, 7), d = n(8, 10)
        guard y >= 1, m >= 1, m <= 12, d >= 1, d <= length(y, m) else { return nil }
        return (y, m, d)
    }

    static func length(_ y: Int, _ m: Int) -> Int {
        switch m {
        case 2: return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    /// Days since 1970-01-01 (the proleptic Gregorian calendar's day count, as Howard Hinnant's days_from_civil).
    static func number(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * ((m + 9) % 12) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    /// The day `n` days after 1970-01-01 (civil_from_days).
    static func civil(_ n: Int) -> (Int, Int, Int) {
        let z = n + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    static func text(_ y: Int, _ m: Int, _ d: Int) -> String {
        func pad(_ v: Int, _ w: Int) -> String { let s = String(v); return s.count >= w ? s : String(repeating: "0", count: w - s.count) + s }
        return pad(y, 4) + "-" + pad(m, 2) + "-" + pad(d, 2)
    }

    /// A new page's name on a day, as the laptop names one (nexus board.rs page_day_name): "Thu 5 Dec".
    public static func pageName(_ iso: String) -> String {
        guard let d = date(iso) else { return "Untitled" }
        let f = formatter()
        f.dateFormat = "EEE d MMM"
        return f.string(from: d)
    }

    /// Today as the app sees it (before `dayStartHour` it is still yesterday).
    public static func today(now: Date = Date()) -> String {
        iso(now.addingTimeInterval(-Double(dayStartHour) * 3600))
    }

    public static func isIso(_ s: String) -> Bool {
        let b = Array(s.utf8)
        guard b.count == 10, b[4] == 45, b[7] == 45 else { return false }
        for (i, c) in b.enumerated() where i != 4 && i != 7 { if c < 48 || c > 57 { return false } }
        return true
    }

    public static func add(_ iso: String, _ n: Int) -> String {
        guard let (y, m, d) = parts(iso) else { return iso }
        let (y2, m2, d2) = civil(number(y, m, d) + n)
        return text(y2, m2, d2)
    }

    /// b - a in days.
    public static func between(_ a: String, _ b: String) -> Int {
        guard let x = parts(a), let y = parts(b) else { return 0 }
        return number(y.0, y.1, y.2) - number(x.0, x.1, x.2)
    }

    /// 0 = Sunday ... 6 = Saturday, as the laptop's planner counts them.
    public static func weekday(_ iso: String) -> Int {
        guard let (y, m, d) = parts(iso) else { return 0 }
        // 1970-01-01 was a Thursday
        return ((number(y, m, d) % 7) + 7 + 4) % 7
    }

    /// The Monday on or before `iso`.
    public static func weekStart(_ iso: String) -> String {
        let w = weekday(iso)
        return add(iso, -((w + 6) % 7))
    }

    /// "Mon" for a day.
    public static func shortDay(_ iso: String) -> String { shortDays[weekday(iso)] }

    static let shortDays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// "Wed 12 Nov"
    public static func label(_ iso: String) -> String {
        guard isIso(iso), let m = Int(iso.dropFirst(5).prefix(2)), let d = Int(iso.suffix(2)) else { return iso }
        return "\(shortDays[weekday(iso)]) \(d) \(months[max(0, min(11, m - 1))])"
    }

    /// A day that went by, for "was ...": "Thu" within the last six days, "10 Dec" before that (a weekday alone would read as this week's).
    public static func past(_ iso: String, today: String) -> String {
        guard isIso(iso) else { return iso }
        if between(iso, today) < 7 { return shortDay(iso) }
        return String(label(iso).dropFirst(4))
    }

    /// How a deadline reads next to a task: "Today", "Tomorrow", "Fri", "3 days late", "12 Nov".
    public static func relative(_ iso: String, today: String) -> String {
        guard isIso(iso) else { return iso }
        let n = between(today, iso)
        switch n {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case ..<(-1): return "\(-n) days late"
        case 2...6: return shortDays[weekday(iso)]
        default:
            let m = Int(iso.dropFirst(5).prefix(2)) ?? 1, d = Int(iso.suffix(2)) ?? 1
            return "\(d) \(months[max(0, min(11, m - 1))])"
        }
    }
}

/// An estimate as the files write it ("2h", "45m", "1h30", "0.5h", "90 min") in hours, or nil.
public func hoursOf(_ est: String?) -> Double? {
    guard var s = est?.trimmingCharacters(in: .whitespaces).lowercased(), !s.isEmpty else { return nil }
    s = s.replacingOccurrences(of: " ", with: "")
    if let n = Double(s) { return n }
    var hours = 0.0, num = "", found = false
    var i = s.startIndex
    while i < s.endIndex {
        let c = s[i]
        if c.isNumber || c == "." { num.append(c); i = s.index(after: i); continue }
        let rest = s[i...]
        let v = Double(num) ?? 0
        if rest.hasPrefix("hours") || rest.hasPrefix("hour") || rest.hasPrefix("hrs") || rest.hasPrefix("hr") || rest.hasPrefix("h") {
            hours += v; found = true
            for p in ["hours", "hour", "hrs", "hr", "h"] where rest.hasPrefix(p) { i = s.index(i, offsetBy: p.count); break }
        } else if rest.hasPrefix("minutes") || rest.hasPrefix("mins") || rest.hasPrefix("min") || rest.hasPrefix("m") {
            hours += v / 60; found = true
            for p in ["minutes", "mins", "min", "m"] where rest.hasPrefix(p) { i = s.index(i, offsetBy: p.count); break }
        } else { return nil }
        num = ""
    }
    if !num.isEmpty, let v = Double(num) { hours += found ? v / 60 : v; found = true } // "1h30"
    return found ? hours : nil
}

/// "1h 30m", "45m", "2h"
public func hoursText(_ h: Double) -> String {
    let mins = Int((h * 60).rounded())
    if mins < 60 { return "\(mins)m" }
    return mins % 60 == 0 ? "\(mins / 60)h" : "\(mins / 60)h \(mins % 60)m"
}
