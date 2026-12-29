import Foundation

/// A class's Study tab (Dec 28 2026, the laptop's StudyHome.tsx): which unit is the page, which of its three cards is lit, and what
/// stands beside what.
public enum StudyUnitPlan {
    /// A unit's three cards, in the order they stand.
    public enum Way: String, CaseIterable, Sendable { case learn, practise, remember }

    /// The unit the page shows: the picked one, else the one being studied now, else the first not done, else the first.
    public static func unit(_ picked: String?, in units: [StudyUnits.Unit]) -> StudyUnits.Unit? {
        let now = StudyUnits.current(units)
        return units.first { $0.code == picked } ?? units.first { $0.code == now } ?? units.first { $0.status != "done" } ?? units.first
    }

    /// The card with the page's one main button: Learn, then Practise, then Remember, the first with something left to do; Practise
    /// first once the unit is done. nil when nothing is left in any.
    public static func lit(_ live: Set<Way>, done: Bool) -> Way? {
        let order: [Way] = done ? [.practise, .remember, .learn] : [.learn, .practise, .remember]
        return order.first { live.contains($0) }
    }

    /// The units column's width, nil where it is folded behind a button (a narrow iPad keeps the unit's page).
    public static func unitsColumn(_ width: Double) -> Double? {
        guard width >= Double(PanesPlan.wide) else { return nil }
        return min(330, max(260, (width * 0.27).rounded()))
    }

    /// Whether the unit's page, this wide, has room for the cards of the week beside its sheets.
    public static func besides(_ page: Double) -> Bool { page >= 680 }
}
