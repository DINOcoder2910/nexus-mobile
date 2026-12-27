import Foundation

/// A board on a board (docs/data-format.md; the laptop's boardcard.ts, boardcardbar.tsx and nearest.ts): an item that shows another
/// board's name over a small picture of what is on it. Its `src` is the other board's path from this one.
public enum BoardOnBoard {
    public static let type = "board"
    public static let usual: (w: Double, h: Double) = (380, 280)
    public static let minW: Double = 180, minH: Double = 130

    public static func isBoard(_ it: BoardItem) -> Bool { it.type == type }
    public static func color(_ it: BoardItem) -> CardColor? { it.string("color").flatMap { CardColor(rawValue: $0) } }

    /// A board's name from its path.
    public static func name(_ src: String?) -> String {
        var s = src ?? ""
        while s.hasSuffix("/") { s.removeLast() }
        s = s.components(separatedBy: "/").last ?? ""
        if s.lowercased().hasSuffix(".board") { s = String(s.dropLast(6)) }
        return s.isEmpty ? "Board" : s
    }

    /// The board an item on `board` stands for, as a path in the data folder; nil when it leads out of it.
    public static func target(_ it: BoardItem, on board: String) -> String? {
        guard let src = it.src, !src.isEmpty else { return nil }
        return BoardLinks.resolve(board, src)
    }

    public static func item(id: String, to: String, on board: String, x: Double, y: Double, w: Double = usual.w, h: Double = usual.h) -> BoardItem {
        BoardItem(id: id, type: type, x: x.rounded(), y: y.rounded(), fields: [
            ("w", .number(w.rounded())), ("h", .number(h.rounded())), ("src", .string(BoardLinks.rel(from: board, to: to))),
        ])
    }

    public static func resized(_ it: BoardItem, from size: (w: Double, h: Double), by dx: Double, _ dy: Double) -> BoardItem {
        it.with("w", .number(max(minW, (size.w + dx).rounded()))).with("h", .number(max(minH, (size.h + dy).rounded())))
    }

    /// A name typed for a new board, without what a file name can't have.
    public static func fileName(_ typed: String) -> String {
        let s = typed.replacingOccurrences(of: #"[\\/:*?"<>|\n]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? "Untitled" : String(s.prefix(120))
    }

    public static func goneWords(_ name: String) -> String { "“\(name)” isn’t there any more. It was moved, renamed or deleted." }

    // MARK: its picture

    /// The part of a board to show: all that is on it with room round it, never so little that one word fills the box.
    public static func framed(_ b: BoardSections.Box?, least: Double = 520) -> BoardSections.Box {
        guard let b else { return .init(0, 0, least, least * 0.7) }
        let pad = 28.0, x0 = b.x0 - pad, x1 = b.x1 + pad
        return .init(x0, b.y0 - pad, x1 + max(0, least - (x1 - x0)), b.y1 + pad)
    }

    /// Where that part goes in a box `w` by `h`: all of it in the middle; one much taller than the box from its top (`cut`).
    public static func fitted(_ f: BoardSections.Box, w: Double, h: Double) -> (k: Double, x: Double, y: Double, cut: Bool) {
        let fw = max(1, f.w), fh = max(1, f.h)
        let deep = min(fh, (fw * h / max(w, 1)) * 2.2), cut = deep < fh - 1
        let k = min(w / fw, h / deep, 1)
        return (k, (w - fw * k) / 2, cut ? 0 : (h - fh * k) / 2, cut)
    }

    // MARK: the way back

    /// Which board each was opened from. One opened from itself, or back up the way it came, keeps the way it has.
    public struct Trail: Equatable, Sendable {
        public private(set) var from: [String: String] = [:]
        public init() {}
        public mutating func opened(_ to: String, from here: String) {
            if to != here, from[here] != to { from[to] = here }
        }
    }
}
