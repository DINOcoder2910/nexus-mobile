import Foundation

/// The screens a window showed before this one (Dec 29 2026, his "swiping from the corner should take me to the screen I was on
/// before"). `Base` is where a stack of pages starts (the iPhone's tab; the iPad's tab and place), `Page` a page opened on it. A
/// page opened on top of the last one goes back with the system's own swipe; every other way of getting somewhere (another tab, a
/// tile on Go, a link, a search result, a place in the sidebar) is remembered here, with the pages that were open there.
public struct PlaceTrail<Base: Equatable, Page: Equatable>: Equatable {
    public struct Spot: Equatable {
        public var base: Base
        public var path: [Page]
        public init(base: Base, path: [Page]) { self.base = base; self.path = path }
    }

    public static var most: Int { 50 }
    public private(set) var now: Spot?
    public private(set) var past: [Spot] = []

    public init() {}

    public var before: Spot? { past.last }

    /// What shows now. Going back over pages (the Back button, the system's swipe) takes them off the trail; anything else adds to it.
    public mutating func moved(to new: Spot) {
        guard let was = now, was != new else { now = new; return }
        now = new
        if was.base == new.base, was.path.count > new.path.count, was.path.starts(with: new.path) {
            while let last = past.last, last.base == new.base, last.path.starts(with: new.path) {
                past.removeLast()
                if last == new { break }
            }
            return
        }
        past.append(was)
        if past.count > Self.most { past.removeFirst() }
    }

    /// The screen before isn't the page under this one, so the system's swipe would go somewhere else (or nowhere).
    public var jumped: Bool {
        guard let now, let before else { return false }
        return now.path.isEmpty || before != Spot(base: now.base, path: Array(now.path.dropLast()))
    }

    /// One step back: the screen before, which is the one showing from now on.
    public mutating func back() -> Spot? {
        guard let to = past.popLast() else { return nil }
        now = to
        return to
    }

    /// Drops the screens that are gone (a closed tab's), and one that would lead to where he already is.
    public mutating func keep(_ there: (Base) -> Bool) {
        past.removeAll { !there($0.base) }
        while let last = past.last, last == now { past.removeLast() }
    }
}
