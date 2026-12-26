import Foundation

/// How much of a board's bar goes in its top row, by whether the board's name has room to be read. A width alone can't tell: the
/// number of buttons changes with the board, and the sidebar leaves an 11-inch iPad on its side about 900 points.
public enum BoardBarFit: Equatable, Sendable {
    /// everything in the top row
    case wide
    /// the page arrows and the page and zoom pills in the row under it
    case snug
    /// "Draw ▾" in place of the name and the Draw, Insert, View switch as well
    case tight

    /// Narrower than this is a board beside a second pane (about 700): always tight. An upright iPad is 820 or 834.
    public static let tightWidth = 780.0
    /// A long name is shortened in its middle: this much of it is enough to know it by.
    public static let nameRoom = 120.0
    /// Less than this and the name says nothing.
    public static let nameLeast = 60.0

    /// Widths in points.
    public struct Needs: Equatable, Sendable {
        /// what stays in the top row whatever fits: the buttons at both ends, the switch, the gaps
        public var fixed: Double
        /// the page arrows and the pills
        public var movable: Double
        /// the name in full
        public var name: Double
        /// a read-only board has no switch for "Draw ▾" to stand in for: its name always shows
        public var nameStays: Bool

        public init(fixed: Double, movable: Double, name: Double, nameStays: Bool = false) {
            self.fixed = fixed
            self.movable = movable
            self.name = name
            self.nameStays = nameStays
        }
    }

    /// `board`: the board's whole width; `row`: the top row's, inside the margins; `needs` nil: nothing measured (the folded bar).
    public static func pick(board: Double, row: Double, needs: Needs?) -> BoardBarFit {
        guard board > 0 else { return .wide }
        if board < tightWidth { return .tight }
        guard let n = needs else { return .wide }
        if row - n.fixed - n.movable >= min(n.name, nameRoom) { return .wide }
        return n.nameStays || row - n.fixed >= min(n.name, nameLeast) ? .snug : .tight
    }
}
