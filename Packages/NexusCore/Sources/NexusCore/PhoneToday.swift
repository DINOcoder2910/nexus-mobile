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

    /// How many tasks look like another: "2 look like the same task", "3 pairs look the same"; nil for none.
    public static func alike(pairs: Int) -> String? { pairs == 0 ? nil : pairs == 1 ? "2 look like the same task" : "\(pairs) pairs look the same" }

    /// The one line over Tasks: its days, and the look-alikes behind them in short ("1 late, 2 today · 2 look the same").
    public static func line(days: String?, pairs: Int) -> String? {
        guard let days else { return alike(pairs: pairs) }
        return pairs == 0 ? days : "\(days) · \(pairs == 1 ? "2" : "\(pairs) pairs") look the same"
    }

    /// Whether a group of Tasks (its key, `TaskView.sections`) starts open: what is late, today's and the week's do; what is far off or has
    /// no day doesn't, but in a tab of its own, in what Find or a filter leaves, or as the only one there.
    public static func startsOpen(group key: String, all: Bool, alone: Bool) -> Bool {
        !all || alone || !["when-later", "when-none"].contains(key)
    }
}
