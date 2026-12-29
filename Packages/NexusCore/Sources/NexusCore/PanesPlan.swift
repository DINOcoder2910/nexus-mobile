import Foundation

/// Normal and Compact (Dec 28 2026, the laptop's shell/layoutmode.ts): a redrawn screen has one layout in two spacings, chosen in
/// Settings › Look on each device. Only the numbers of LayoutSpace differ; what he reads and presses keeps its size in both.
public enum LayoutMode: String, CaseIterable, Sendable {
    case normal, compact

    public var name: String { self == .normal ? "Normal" : "Compact" }
    public var note: String { self == .normal ? "comfortable spacing" : "the same screens a little tighter" }

    public func space(phone: Bool) -> LayoutSpace {
        switch (self, phone) {
        case (.normal, false): return LayoutSpace(row: 48, row2: 62, colPad: 20, partGap: 22, tap: 32)
        case (.compact, false): return LayoutSpace(row: 42, row2: 54, colPad: 16, partGap: 17, tap: 32)
        case (.normal, true): return LayoutSpace(row: 50, row2: 64, colPad: 16, partGap: 20, tap: 44)
        case (.compact, true): return LayoutSpace(row: 44, row2: 56, colPad: 14, partGap: 16, tap: 44)
        }
    }
}

/// The spacing a redrawn screen writes instead of numbers (`@Environment(\.space)`), the laptop's --row, --row-2, --col-pad, --part-gap.
public struct LayoutSpace: Equatable, Sendable {
    /// a row's least height (`.frame(minHeight:)`, never `height:`, so large text still grows it), and one with a second line
    public let row: CGFloat
    public let row2: CGFloat
    /// the air at a column's sides
    public let colPad: CGFloat
    /// between two parts of a column
    public let partGap: CGFloat
    /// the least side of anything pressed; the same in both spacings
    public let tap: CGFloat
}

/// How a Panes screen stands in the width it has (the app's Sources/Kit/Panes.swift draws it).
public enum PanesPlan: Equatable, Sendable {
    /// side by side; `left` is nil when that column is folded away
    case columns(left: CGFloat?, side: CGFloat)
    /// a narrow iPad: the list keeps the width, what is picked comes over it from the right
    case over(CGFloat)
    /// an iPhone, and an iPad in a slim split: what is picked is a page of its own
    case pushed

    /// from this width the columns stand side by side
    public static let wide: CGFloat = 840
    static let leftWidth: CGFloat = 260
    /// the list is never squeezed under this by the left column: that one folds away first
    static let leastList: CGFloat = 320

    /// Which of the two gets the most room: the list, or what is picked where that is a page to read (Mail). `halves`: two halves that
    /// always stand together, about 40 and 60 (the Brain's list and its map); a narrow iPad has the first alone.
    public enum Shape: Sendable { case list, reading, halves }

    // reading (the laptop's mail/mailplace.css: 206px, clamp(320px, 31%, 420px), the rest)
    static let readingLeft: CGFloat = 206
    /// a page to read is never squeezed under this
    static let leastReading: CGFloat = 420

    /// `slim`: an iPhone, or a compact horizontal size class.
    public static func at(_ width: CGFloat, slim: Bool, shape: Shape = .list) -> PanesPlan {
        if slim { return .pushed }
        if shape == .reading { return reading(width) }
        if shape == .halves { return width >= wide ? .columns(left: nil, side: width - max(380, (width * 0.4).rounded())) : .over(width) }
        // (a sliver of list beside it would say nothing: then it takes the page)
        guard width >= wide else { return .over(width < 420 + 200 ? width : 420) }
        let side = min(440, max(360, (width * 0.31).rounded()))
        return .columns(left: width - side - leftWidth >= leastList ? leftWidth : nil, side: side)
    }

    /// The left column's width on a screen with nothing beside its list (a class's Notebooks and Files): no side to leave room for, so it
    /// stands wherever two columns do. Nil when it is folded away.
    public static func leftAlone(_ width: CGFloat, slim: Bool) -> CGFloat? { !slim && width >= wide ? leftWidth : nil }

    /// The list stays narrow and what he reads takes the rest; under the two together it takes the whole page over the list.
    private static func reading(_ width: CGFloat) -> PanesPlan {
        guard width >= leastList + leastReading else { return .over(width) }
        let list = min(420, max(leastList, (width * 0.31).rounded()))
        let left = width - list - readingLeft >= leastReading ? readingLeft : nil
        return .columns(left: left, side: width - list - (left ?? 0))
    }
}
