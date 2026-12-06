import Foundation

/// When this install of Nexus stops working (Dec 7 2026). Nexus is sideloaded onto the iPad and iPhone with Sideloadly on a free
/// Apple ID, so each install runs for 7 days from when it was signed; then it won't open until it is reinstalled from the G14. The
/// app's bundle holds `embedded.mobileprovision`: a signed blob with an XML plist inside it whose `ExpirationDate` is the moment it
/// stops. No file (the simulator, CI, an App Store or TestFlight build) means no expiry and no warning.
///
/// The words: a card on Today and Home from 2 days left, "This install works until …" in Settings › About, and a notice at 9:00 two
/// days before and on the last morning (Sources/Common/ThisInstall.swift, Sources/Reminders/ReminderCenter.swift).
public enum InstallExpiry {
    /// The card shows from this many days left (and on the last day).
    public static let warnDays = 2
    /// The notices' time on the clock: 9:00.
    public static let noticeMinute = 9 * 60

    /// The profile's `ExpirationDate`, from the bytes of `embedded.mobileprovision` (nil when there is no plist or no date in it).
    public static func expiry(profile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)) else { return nil }
        guard let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let xml: Data = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil) else { return nil }
        guard let dict = plist as? [String: Any] else { return nil }
        return dict["ExpirationDate"] as? Date
    }

    /// Calendar days from `now` to the day it stops: 0 it stops today, 1 tomorrow; below 0 it already has.
    public static func daysLeft(until expiry: Date, now: Date, calendar: Calendar = .current) -> Int {
        let a: Date = calendar.startOfDay(for: now)
        let b: Date = calendar.startOfDay(for: expiry)
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    /// The card shows: 2 days or less left, and it hasn't stopped yet.
    public static func warns(until expiry: Date, now: Date, calendar: Calendar = .current) -> Bool {
        guard expiry > now else { return false }
        return daysLeft(until: expiry, now: now, calendar: calendar) <= warnDays
    }

    /// "on Wednesday", or "today at 14:20" on the last day.
    public static func stops(_ expiry: Date, now: Date, calendar: Calendar = .current) -> String {
        if daysLeft(until: expiry, now: now, calendar: calendar) <= 0 {
            return "today at " + format(expiry, "HH:mm", calendar: calendar)
        }
        return "on " + format(expiry, "EEEE", calendar: calendar)
    }

    /// The card: "Nexus on this iPad stops on Wednesday: reinstall it from the G14 with Sideloadly before then."
    public static func warning(device: String, expiry: Date, now: Date, calendar: Calendar = .current) -> String {
        let when: String = stops(expiry, now: now, calendar: calendar)
        return "Nexus on this \(device) stops \(when): reinstall it from the G14 with Sideloadly before then."
    }

    /// Settings › About: "This install works until Wed 9 Dec at 14:20".
    public static func until(_ expiry: Date, calendar: Calendar = .current) -> String {
        "This install works until " + format(expiry, "EEE d MMM 'at' HH:mm", calendar: calendar)
    }

    /// The two notices, at 9:00 two days before it stops and on its last morning (the day before, when it stops by 9:00). Only
    /// those still to come, and none at or after the moment it stops. `day` is "YYYY-MM-DD" in `calendar`'s time zone, as
    /// ReminderCenter schedules every notice.
    public static func notices(expiry: Date, now: Date, device: String, calendar: Calendar = .current) -> [Reminder] {
        let stopDay: Date = calendar.startOfDay(for: expiry)
        guard let atNine = calendar.date(byAdding: .minute, value: noticeMinute, to: stopDay) else { return [] }
        let lastMorningOffset: Int = atNine < expiry ? 0 : -1
        let plan: [(Int, Bool)] = [(-2, false), (lastMorningOffset, true)]
        var out: [Reminder] = []
        for (offset, last) in plan {
            guard let day = calendar.date(byAdding: .day, value: offset, to: stopDay) else { continue }
            guard let fire = calendar.date(byAdding: .minute, value: noticeMinute, to: day) else { continue }
            guard fire > now, fire < expiry else { continue }
            let iso: String = format(day, "yyyy-MM-dd", calendar: calendar)
            let when: String = stopsFrom(expiry, day: day, calendar: calendar)
            let title: String = last ? "Nexus stops \(when)" : "Reinstall Nexus before \(format(expiry, "EEEE", calendar: calendar))"
            let body: String = "Nexus on this \(device) stops \(when): reinstall it from the G14 with Sideloadly before then."
            out.append(Reminder(id: "in:\(iso)", kind: .install, day: iso, minute: noticeMinute, title: title, body: body, taskIds: []))
        }
        return out
    }

    /// As `stops`, said on `day`: "today at 14:20", "tomorrow at 08:00", "on Wednesday at 14:20".
    static func stopsFrom(_ expiry: Date, day: Date, calendar: Calendar) -> String {
        let n: Int = daysLeft(until: expiry, now: day, calendar: calendar)
        let time: String = format(expiry, "HH:mm", calendar: calendar)
        if n <= 0 { return "today at \(time)" }
        if n == 1 { return "tomorrow at \(time)" }
        return "on \(format(expiry, "EEEE", calendar: calendar)) at \(time)"
    }

    static func format(_ d: Date, _ pattern: String, calendar: Calendar) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = pattern
        return f.string(from: d)
    }
}
