import Foundation

/// Times for Snooze and Send later (the laptop's src/mail/later.ts): the quick choices and a short label for a time.
public enum MailTimes {
    public struct Choice: Identifiable, Equatable {
        public let id: String
        public let label: String
        public let at: Date
        public init(id: String, label: String, at: Date) { self.id = id; self.label = label; self.at = at }
        /// ms since 1970, as the laptop takes it
        public var ms: Double { (at.timeIntervalSince1970 * 1000).rounded() }
    }

    static func day(_ base: Date, plus days: Int, hour: Int, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: base)
        let d = calendar.date(byAdding: .day, value: days, to: start) ?? start
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d) ?? d
    }

    /// the next day after `now` that is this weekday (1 Sunday … 7 Saturday), at the hour
    static func next(_ weekday: Int, after now: Date, hour: Int, calendar: Calendar) -> Date {
        var i = 1
        while i <= 7 {
            let d = day(now, plus: i, hour: hour, calendar: calendar)
            if calendar.component(.weekday, from: d) == weekday { return d }
            i += 1
        }
        return day(now, plus: 7, hour: hour, calendar: calendar)
    }

    /// Snooze: later today (until 8 pm), this evening (until 5 pm), tomorrow morning, the weekend (Mon-Thu), next week
    public static func snooze(now: Date, calendar: Calendar = .current) -> [Choice] {
        var out: [Choice] = []
        let hour = calendar.component(.hour, from: now)
        if hour < 20 {
            let later = now.addingTimeInterval(3 * 3600)
            let hourOnly = calendar.dateComponents([.year, .month, .day, .hour], from: later)
            let at = calendar.date(from: hourOnly) ?? later
            out.append(Choice(id: "later", label: "Later today", at: at))
        }
        if hour < 17 { out.append(Choice(id: "evening", label: "This evening", at: day(now, plus: 0, hour: 18, calendar: calendar))) }
        out.append(Choice(id: "tomorrow", label: "Tomorrow", at: day(now, plus: 1, hour: 8, calendar: calendar)))
        let wd = calendar.component(.weekday, from: now)
        if wd >= 2 && wd <= 5 { out.append(Choice(id: "weekend", label: "This weekend", at: next(7, after: now, hour: 9, calendar: calendar))) }
        out.append(Choice(id: "week", label: "Next week", at: next(2, after: now, hour: 8, calendar: calendar)))
        return out
    }

    /// Send later: tomorrow morning and afternoon, Monday morning
    public static func sendLater(now: Date, calendar: Calendar = .current) -> [Choice] {
        let afternoon = calendar.date(bySettingHour: 13, minute: 0, second: 0, of: day(now, plus: 1, hour: 8, calendar: calendar)) ?? now
        return [Choice(id: "morning", label: "Tomorrow morning", at: day(now, plus: 1, hour: 8, calendar: calendar)),
                Choice(id: "afternoon", label: "Tomorrow afternoon", at: afternoon),
                Choice(id: "monday", label: "Monday morning", at: next(2, after: now, hour: 8, calendar: calendar))]
    }

    /// Remind me if no reply: in 2 days, 4 days, a week, in the morning
    public static func remind(now: Date, calendar: Calendar = .current) -> [Choice] {
        [Choice(id: "2d", label: "In 2 days", at: day(now, plus: 2, hour: 8, calendar: calendar)),
         Choice(id: "4d", label: "In 4 days", at: day(now, plus: 4, hour: 8, calendar: calendar)),
         Choice(id: "week", label: "In a week", at: day(now, plus: 7, hour: 8, calendar: calendar))]
    }

    /// "Today 6pm", "Tomorrow 8am", "Sat 9am", "Tue 9 Dec 8am"
    public static func label(_ ms: Double, now: Date, calendar: Calendar = .current) -> String {
        let d = Date(timeIntervalSince1970: ms / 1000)
        let h = calendar.component(.hour, from: d)
        let m = calendar.component(.minute, from: d)
        let ap = h < 12 ? "am" : "pm"
        let h12 = h % 12 == 0 ? 12 : h % 12
        let time = m == 0 ? "\(h12)\(ap)" : "\(h12):" + String(format: "%02d", m) + ap
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day ?? 0
        if days == 0 { return "Today " + time }
        if days == 1 { return "Tomorrow " + time }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = days > 1 && days < 7 ? "EEE" : "EEE d MMM"
        return f.string(from: d) + " " + time
    }
}
