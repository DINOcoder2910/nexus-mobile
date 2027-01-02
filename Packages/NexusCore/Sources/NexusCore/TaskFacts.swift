import Foundation

/// The opened task's facts as quiet lines, one editor open at a time (the laptop's TaskPanel.tsx): which stand there, which wait
/// under "More about it", and the words each says.
public enum TaskFactLine: String, CaseIterable, Hashable, Sendable {
    case plan, due, est, every, wait, ask, sometime, remind, event, tags, from, email, someday

    public var name: String {
        switch self {
        case .plan: return "Planned"
        case .due: return "Due"
        case .est: return "Takes"
        case .every: return "Repeats"
        case .wait: return "Waiting on"
        case .ask: return "Ask next time"
        case .sometime: return "Sometime"
        case .remind: return "Reminder"
        case .event: return "Event"
        case .tags: return "Tags"
        case .from: return "From"
        case .email: return "Email"
        case .someday: return "Someday"
        }
    }

    /// on every task, said or not
    public static let usual: [TaskFactLine] = [.plan, .due, .est, .every]
    /// can be given here, so it waits under More about it while it is empty; the others show only once the file has them
    static let givable: Set<TaskFactLine> = [.wait, .ask, .sometime, .event, .tags, .someday]

    /// The rare ones: a line of its own for one that says something, or that he is emptying right now (`open`); the rest under More.
    public static func rare(has: Set<TaskFactLine>, open: TaskFactLine?, more: Bool) -> (said: [TaskFactLine], rest: [TaskFactLine]) {
        let all = allCases.filter { !usual.contains($0) && (has.contains($0) || givable.contains($0)) }
        let said = all.filter { has.contains($0) || (!more && $0 == open) }
        return (said, all.filter { !said.contains($0) })
    }
}

public enum TaskFactWords {
    private static let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// "Friday 27 November"
    public static func longDate(_ iso: String) -> String {
        guard Days.isIso(iso), let m = Int(iso.dropFirst(5).prefix(2)), let d = Int(iso.suffix(2)), (1...12).contains(m) else { return iso }
        return "\(days[Days.weekday(iso)]) \(d) \(months[m - 1])"
    }

    /// "in 6 days", "2 days late"
    public static func away(_ iso: String, today: String) -> String {
        let n = Days.between(today, iso)
        switch n {
        case 0: return "today"
        case 1: return "tomorrow"
        case 2...: return "in \(n) days"
        default: return "\(-n) day\(n == -1 ? "" : "s") late"
        }
    }
}
