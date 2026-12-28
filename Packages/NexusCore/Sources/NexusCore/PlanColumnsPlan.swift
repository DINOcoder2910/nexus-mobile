import Foundation

/// How the Planner and the Calendar stand in the width they have (Dec 28 2026; the app's Sources/Calendar/PlanColumns.swift draws it):
/// the days in the middle, a list he drags from at the right, and at the Calendar the month and calendars at the left. A column with no
/// room beside the days comes over them, and the days under it still take what is dropped.
public struct PlanColumnsPlan: Equatable, Sendable {
    public static let leftWidth: CGFloat = 248
    public static let sideWidth: CGFloat = 320
    /// the days beside a column never get less than this
    public static let leastDays: CGFloat = 540
    /// from this width the list starts open: a week beside it keeps cards wide enough for their names
    public static let roomy: CGFloat = 1180

    /// that column stands beside the days (else over them)
    public let leftBeside: Bool
    public let sideBeside: Bool

    /// `left` and `side`: which of the two are open. The list keeps its place first; the left column gives way to it.
    public static func at(_ width: CGFloat, left: Bool, side: Bool) -> PlanColumnsPlan {
        let sideBeside = width - sideWidth >= leastDays
        let taken = side && sideBeside ? sideWidth : 0
        return PlanColumnsPlan(leftBeside: width - taken - leftWidth >= leastDays, sideBeside: sideBeside)
    }
}
