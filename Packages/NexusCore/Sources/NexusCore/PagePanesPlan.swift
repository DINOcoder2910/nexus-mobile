import Foundation

/// How a screen of "list, page, side" stands in the width it has (the app's Sources/Kit/PagePanes.swift draws it): the list at the left is
/// the way in, the page in the middle is what he picked there, and the side says more about that page. As it gets narrower the side goes
/// first, behind a button, then the list, behind a back arrow. (PanesPlan is the other order: the list in the middle, what he picked at the side.)
public enum PagePanesPlan: Equatable, Sendable {
    /// all three side by side
    case columns(list: CGFloat, side: CGFloat)
    /// the list and the page; the side comes over the page, `over` wide
    case list(CGFloat, over: CGFloat)
    /// a narrow iPad: the page alone, or the list while nothing is picked
    case page(over: CGFloat)
    /// an iPhone, and an iPad in a slim split: the page is one of its own, with its side's content under it
    case pushed

    /// the page is never squeezed under this by the side, nor under the other by the list
    static let leastBesideSide: CGFloat = 440
    static let leastBesideList: CGFloat = 420

    /// `slim`: an iPhone, or a compact horizontal size class. `side`: the page he is on has one.
    public static func at(_ width: CGFloat, slim: Bool, side: Bool) -> PagePanesPlan {
        if slim { return .pushed }
        let list = min(320, max(270, (width * 0.24).rounded()))
        let beside = min(360, max(290, (width * 0.26).rounded()))
        // (a sliver of the page beside it would say nothing: then it takes the page)
        func over(_ room: CGFloat) -> CGFloat { room < 380 + 120 ? room : 380 }
        if side, width - list - beside >= leastBesideSide { return .columns(list: list, side: beside) }
        if width - list >= leastBesideList { return .list(list, over: over(width - list)) }
        return .page(over: over(width))
    }
}
