import Foundation

/// A habit being made or changed at the side of Habits (the laptop's HabitForm.tsx): its fields, what `habitSave` is sent, and
/// whether there is anything to save.
public struct HabitDraft: Equatable {
    public enum Often: String, CaseIterable, Hashable { case every, days, week }

    public var name: String
    /// check, count, minutes, sleep or study
    public private(set) var kind: String
    /// in the kind's own measure: glasses, minutes; sleep and study in minutes too. 0 is the kind's usual one
    public var goal: Double
    public var unit: String
    public var often: Often
    public var days: Set<String>
    public var week: Int
    public var when: String
    public var avoid: Bool

    private let id: String?
    private let was: HabitBoard.Habit?

    public static let weekdays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    public init(_ habit: HabitBoard.Habit? = nil) {
        let on: [String] = (habit?.days ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let perWeek: Bool = habit?.perWeek == true
        id = habit?.id
        was = habit
        name = habit?.name ?? ""
        kind = habit?.kind ?? "check"
        goal = habit?.goal ?? 1
        unit = habit?.unit ?? ""
        often = perWeek ? .week : on.isEmpty ? .every : .days
        days = on.isEmpty ? ["mon", "tue", "wed", "thu", "fri"] : Set(on)
        week = perWeek ? max(1, habit?.weekPer ?? 3) : 3
        when = habit?.when ?? "anytime"
        avoid = habit?.avoid ?? false
    }

    /// Counted another way: with that way's usual goal, or its own when it is the way it was.
    public mutating func count(as kind: String) {
        guard kind != self.kind else { return }
        self.kind = kind
        if let was, was.kind == kind { goal = was.goal } else { goal = Self.usual(kind) }
    }

    /// what a kind usually asks
    public static func usual(_ kind: String) -> Double {
        switch kind {
        case "count": return 8
        case "minutes": return 20
        case "sleep": return 480
        case "study": return 120
        default: return 1
        }
    }

    /// it has all it needs, and says something the habit doesn't yet
    public var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, !(often == .days && days.isEmpty) else { return false }
        guard let was else { return true }
        return JSONValue.object(args) != JSONValue.object(HabitDraft(was).args)
    }

    /// `habitSave`'s habit
    public var args: [(String, JSONValue)] {
        let picked: String = Self.weekdays.filter { days.contains($0) }.joined(separator: ",")
        var a: [(String, JSONValue)] = []
        if let id { a.append(("id", .string(id))) }
        a.append(("name", .string(name.trimmingCharacters(in: .whitespaces))))
        a.append(("kind", .string(kind)))
        a.append(("goal", .number(goal > 0 ? goal : Self.usual(kind))))
        a.append(("unit", .string(kind == "count" ? unit.trimmingCharacters(in: .whitespaces) : "")))
        a.append(("days", .string(often == .days ? picked : "")))
        a.append(("week", .number(often == .week ? Double(week) : 0)))
        a.append(("when", .string(when)))
        a.append(("avoid", .bool(kind == "check" && avoid)))
        return a
    }
}
