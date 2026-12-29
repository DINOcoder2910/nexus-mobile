import Foundation

/// The heading a day's Claude chats stand under (the laptop's claude/Chats.tsx `dayGroup`): Today, Yesterday, this week and last week
/// (from Monday), then the month, with its year when that isn't this one.
public enum ChatDays {
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    public static func group(_ day: String, today: String) -> String {
        let off = Days.between(day, today)
        if off <= 0 { return "Today" }
        if off == 1 { return "Yesterday" }
        let sinceMonday = Days.between(Days.weekStart(today), today)
        if off <= sinceMonday { return "Earlier this week" }
        if off <= sinceMonday + 7 { return "Last week" }
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return day }
        return months[p[1] - 1] + (day.prefix(4) == today.prefix(4) ? "" : " \(p[0])")
    }

    /// "1 question", "3 questions"
    public static func questions(_ n: Int) -> String { n == 1 ? "1 question" : "\(n) questions" }
}
