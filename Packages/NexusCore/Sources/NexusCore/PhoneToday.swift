import Foundation

/// What the iPhone's Today and Tasks decide without drawing (Dec 30 2026, Sources/Screens/TodayPhone.swift and TasksPhone.swift).
public enum PhoneToday {
    /// Today's list with the task that is next first: the iPhone has no Next up card, that row has Start.
    public static func rows(_ list: [NexusTask], next: NexusTask?) -> [NexusTask] {
        guard let next, let at = list.firstIndex(where: { $0.id == next.id }), at > 0 else { return list }
        var out = list
        out.insert(out.remove(at: at), at: 0)
        return out
    }

    /// "8:30 – 9:45am", "11:30am – 1pm": am or pm once where both have the same.
    public static func hours(_ from: String, _ to: String?) -> String {
        guard let to else { return from }
        let same: Bool = from.suffix(2) == to.suffix(2) && ["am", "pm"].contains(String(to.suffix(2)))
        return "\(same ? String(from.dropLast(2)) : from) – \(to)"
    }

    /// "18 cards", "18 cards, 2 to practise", "1 to practise"; empty when nothing is due.
    public static func study(cards: Int, practice: Int) -> String {
        [cards > 0 ? "\(cards) card\(cards == 1 ? "" : "s")" : "", practice > 0 ? "\(practice) to practise" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "Wed, 3 things"
    public static func tomorrow(_ day: String, things: Int) -> String {
        "\(day), " + (things == 0 ? "nothing yet" : things == 1 ? "1 thing" : "\(things) things")
    }

    /// Tasks' one line for its days: "1 late, 2 today, 2 this week"; nil when there is nothing in any of them.
    public static func days(late: Int, today: Int, week: Int) -> String? {
        let parts: [String] = [late > 0 ? "\(late) late" : "", today > 0 ? "\(today) today" : "", week > 0 ? "\(week) this week" : ""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Whether a group of Tasks starts open: what is late, today's and this week's do, what is far off or has no date doesn't. Grouped
    /// by anything else, or in another tab, all do.
    public static func startsOpen(group key: String) -> Bool { !["later", "nodate"].contains(key) }
}
