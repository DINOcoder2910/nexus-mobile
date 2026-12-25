import Foundation

/// Tasks' line of days (Dec 23 2026; the laptop's twin is nexus `desktop/src/screens/TaskDays.tsx`): where a task's block stands, and
/// what pressing a part or a day keeps. `late`, `today` and `none` are parts and places at once; `ahead` (the week) and `later` are
/// parts made of days and stretches.
public enum TaskSpot: Hashable, Sendable {
    case late, today, ahead, later, none
    /// one of the seven days after today
    case day(String)
    /// a week of Later, 0 to 2, or 3 for all that comes after them
    case stretch(Int)

    /// Later's stretches, in days from today: three weeks, then the rest.
    public static let stretches: [(from: Int, to: Int?)] = [(8, 14), (15, 21), (22, 28), (29, nil)]

    /// Where a task stands: the By day rule (`TaskWhen`), its next days one by one.
    public static func of(_ f: TaskWhen.Facts, today: String) -> TaskSpot {
        switch TaskWhen.of(f, today: today) {
        case .late: return .late
        case .today: return .today
        case .none: return TaskSpot.none
        case .tomorrow, .week, .later:
            guard let d = f.next(today) else { return TaskSpot.none }
            let n = Days.between(today, d)
            if n <= 7 { return .day(d) }
            return .stretch(stretches.firstIndex { n <= $0.to ?? Int.max } ?? stretches.count - 1)
        }
    }

    public static func of(_ t: NexusTask, today: String) -> TaskSpot { of(TaskWhen.Facts(t), today: today) }

    /// Whether a task standing at `place` is kept while this is pressed.
    public func holds(_ place: TaskSpot) -> Bool {
        if self == place { return true }
        switch (self, place) {
        case (.ahead, .day), (.later, .stretch): return true
        default: return false
        }
    }

    /// Its words, for the heading and the chip that takes it off.
    public func name(today: String) -> String {
        switch self {
        case .late: return "Late"
        case .today: return "Today"
        case .ahead: return "The week ahead" // tomorrow too, so not By day's "Next 7 days"
        case .later: return "Later"
        case .none: return "No day"
        case .day(let d): return Days.between(today, d) == 1 ? "Tomorrow" : "\(Days.shortDay(d)) \(Self.dayMonth(d))"
        case .stretch(let i):
            let s = Self.stretches[i]
            guard let to = s.to else { return "After \(Self.dayMonth(Days.add(today, s.from - 1)))" }
            return "\(Self.dayMonth(Days.add(today, s.from))) to \(Self.dayMonth(Days.add(today, to)))"
        }
    }

    /// "31 Dec"
    public static func dayMonth(_ iso: String) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return iso }
        return "\(p[2]) \(months[p[1] - 1])"
    }

    /// Kept over midnight: a day that is today by now no longer stands on the line.
    public func onLine(today: String) -> TaskSpot? {
        if case .day(let d) = self, !(1...7).contains(Days.between(today, d)) { return nil }
        return self
    }
}

/// How the blocks are drawn: one size for the whole line, so two days can be compared. By estimate while they all fit, then one small
/// size, then a smaller one, and what is still over is counted.
public enum TaskBlocks: CaseIterable, Sendable {
    case big, even, small

    public var width: Double { self == .small ? 8 : 14 }
    public var gap: Double { self == .small ? 2 : 3 }

    /// `minutes`: the task's estimate, nil for none
    public func height(_ minutes: Int?) -> Double {
        switch self {
        case .small: return 6
        case .even: return 10
        case .big:
            let m = minutes ?? 0
            return m <= 30 ? 10 : m <= 60 ? 15 : m <= 120 ? 22 : 32
        }
    }

    /// How many piles stand side by side in `width`.
    public func piles(in width: Double) -> Int { max(1, Int((width + gap) / (self.width + gap))) }

    /// The blocks (by their place in `minutes`) in piles from the ground up, at most `most` piles, and how many had no room.
    public func pack(_ minutes: [Int?], high: Double, most: Int) -> (piles: [[Int]], over: Int) {
        var piles: [[Int]] = [[]], left = high
        for (i, m) in minutes.enumerated() {
            let h = height(m) + gap
            if h > left + gap {
                if piles.count >= most { return (piles, minutes.count - i) }
                piles.append([])
                left = high
            }
            piles[piles.count - 1].append(i)
            left -= h
        }
        return (piles, 0)
    }

    /// The first size every column has room at; `columns`: each one's estimates and the width it has.
    public static func fit(_ columns: [(minutes: [Int?], width: Double)], high: Double) -> TaskBlocks {
        allCases.first { k in columns.allSatisfy { k.pack($0.minutes, high: high, most: k.piles(in: $0.width)).over == 0 } } ?? .small
    }
}
