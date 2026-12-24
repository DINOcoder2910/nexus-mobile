import Foundation

/// How the Writing view (Sources/Writing/WritingView.swift) uses its width: where the outline goes, the page's width and the margins
/// round the words. Wide, the outline sits beside the page, open or closed as he last left it. Narrower (portrait, split view, Stage
/// Manager, the iPhone) it is never beside the page and never open by itself: it floats over the page only once asked for.
public struct WritingLayout: Equatable {
    public enum Outline: Equatable { case beside, floating, hidden }

    /// From here on the outline and the comment cards fit beside the page.
    public static let wide: Double = 1000
    /// Below this the view is phone-sized: small margins, fewer words in the top bar.
    public static let compact: Double = 560
    /// The outline's width beside the page.
    public static let besideWidth: Double = 230

    public private(set) var width: Double
    /// His choice for a wide view, the one that is kept.
    public private(set) var savedOpen: Bool
    /// Open over the page, in a narrow view only.
    public private(set) var floatingOpen = false

    public init(width: Double = 0, savedOpen: Bool) {
        self.width = width
        self.savedOpen = savedOpen
    }

    public var isWide: Bool { width >= Self.wide }
    public var isCompact: Bool { width < Self.compact }

    public var outline: Outline {
        if isWide { return savedOpen ? .beside : .hidden }
        return floatingOpen ? .floating : .hidden
    }

    /// The window got another width. Going from wide to narrow or back closes a floating outline; the saved choice stays.
    public mutating func resize(to w: Double) {
        let was = isWide
        width = w
        if was != isWide { floatingOpen = false }
    }

    /// The sidebar button: wide it changes the saved choice, narrow only what floats now.
    public mutating func toggle() {
        if isWide { savedOpen.toggle() } else { floatingOpen.toggle() }
    }

    /// The outline's ×.
    public mutating func close() {
        if isWide { savedOpen = false } else { floatingOpen = false }
    }

    /// A row chosen or a tap outside: only a floating outline goes.
    public mutating func dismissFloating() { floatingOpen = false }

    public var panelWidth: Double { isWide ? Self.besideWidth : max(0, min(280, width - 56)) }

    /// The margin left and right of the words.
    public var margin: Double { isCompact ? 20 : isWide ? 64 : 40 }

    /// The page at its widest, comment cards aside: with the outline closed it takes some of its room.
    public var pageWidth: Double { outline == .beside ? 780 : 860 }
}
