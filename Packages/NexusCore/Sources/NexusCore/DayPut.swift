import Foundation

/// Where an open task goes when the day closes (the laptop's `Put` in SlipRow.tsx, Dec 28 2026), and the days Pick offers.
public enum DayPut: Hashable, Sendable {
    case day(String)
    /// off the plan, still in its list
    case none
    /// left on the earlier day it missed
    case stay

    public enum Choice: Hashable, Sendable { case today, tomorrow, pick }

    /// which of Today, Tomorrow and Pick holds it
    public func choice(today: String) -> Choice {
        if self == .day(today) { return .today }
        return self == .day(Days.add(today, 1)) ? .tomorrow : .pick
    }

    /// Pick's own words: "Pick" while Today or Tomorrow holds the choice, else what was picked ("Thu", "14 Jan", "No day", "Waits")
    public func pickWords(today: String) -> String {
        switch self {
        case .none: return "No day"
        case .stay: return "Waits"
        case .day(let d):
            guard choice(today: today) == .pick else { return "Pick" }
            return d > Days.add(today, 6) ? TaskSpot.dayMonth(d) : Days.shortDay(d)
        }
    }

    /// Pick's days by name: from `from` days on up to a week from today
    public static func days(today: String, from: Int = 2) -> [(day: String, words: String)] {
        (from...7).map { n in
            let d = Days.add(today, n)
            return (d, n == 0 ? "Today" : n == 1 ? "Tomorrow" : "\(Days.shortDay(d)) \(Int(d.suffix(2)) ?? 0)")
        }
    }
}
