import Foundation

/// How Time's Timer tab stands in the width it has (Dec 28 2026, the laptop's desktop/src/time/time.css).
public struct TimeLayout: Equatable, Sendable {
    /// the study watch beside the timer, this wide; nil: under it
    public var watch: CGFloat?
    /// the dial beside its words, not over them
    public var beside: Bool
    /// the dial's side
    public var dial: CGFloat
    /// how many of the parts under the day stand side by side
    public var columns: Int

    public static func at(_ width: CGFloat, phone: Bool) -> TimeLayout {
        if phone {
            // (an iPhone on its side is 650 to 830 wide and 300 tall: the dial over its words would fill it and leave both sides empty)
            let side: Bool = width >= 640
            return TimeLayout(watch: nil, beside: side, dial: side ? 200 : 204, columns: side ? 2 : 1)
        }
        let watch: CGFloat? = width >= PanesPlan.wide ? min(width * 0.46, max(320, width - 640)) : nil
        let stage: CGFloat = width - (watch ?? 0)
        return TimeLayout(watch: watch, beside: stage >= 500, dial: stage >= 600 ? 250 : 204, columns: width >= 960 ? 3 : width >= 640 ? 2 : 1)
    }
}
