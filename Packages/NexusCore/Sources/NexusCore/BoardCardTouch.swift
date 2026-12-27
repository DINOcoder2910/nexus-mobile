import Foundation

/// What a finger does to a card on a board, without the screen: its corner dragged, one of its checkboxes ticked, made a text block.
/// The laptop's rules (board/cards.ts cardSize and tickMd, board/cardsui.tsx).
public extension BoardCards {
    /// The card with its corner dragged by (dx, dy) from the size it had: a width, and a height once it is dragged up or down from what
    /// its words take (dragged past its words, it is as tall as they are again). `words`: how tall it is at a width.
    static func resized(_ it: BoardItem, from size: (w: Double, h: Double), by dx: Double, _ dy: Double, words: (Double) -> Double) -> BoardItem {
        let w: Double = max(minWidth, (size.w + dx).rounded())
        let wide: BoardItem = it.with("w", .number(w))
        if isFolded(it) { return wide }
        if it.h == nil, abs(dy) < 10 { return wide }
        let h: Double = max(minHeight, (size.h + dy).rounded())
        return wide.with("h", h >= words(w) ? nil : .number(h))
    }

    /// The note's words with the checkbox drawn on line `line` of the card ticked, or cleared; nil when there is none.
    static func ticked(_ n: CardNote, line: Int) -> String? { TextLook.toggleTask(n.text, line: line + n.shownFrom) }

    /// How many of the words' checkboxes are ticked; nil when they have none.
    static func ticks(_ md: String) -> (done: Int, all: Int)? {
        var done = 0, all = 0
        for l in md.components(separatedBy: "\n") {
            guard let r = l.range(of: #"^\s*[-*+] \[[ xX]\] "#, options: .regularExpression) else { continue }
            all += 1
            if !l[r].contains("[ ]") { done += 1 }
        }
        return all == 0 ? nil : (done, all)
    }

    /// What a card is called until its note is read (or when it can't be): its file's name without the day it was made on.
    static func fileTitle(_ src: String?) -> String {
        let name: String = (((src ?? "") as NSString).lastPathComponent as NSString).deletingPathExtension
        let bare: String = name.replacingOccurrences(of: #"^\d{4}-\d{2}-\d{2} "#, with: "", options: .regularExpression)
        return bare.isEmpty ? "Untitled" : bare
    }

    /// The words of the text block a card becomes.
    static func blockWords(_ n: CardNote) -> String { (n.title.isEmpty ? "" : "## \(n.title)\n\n") + n.text + "\n" }

    /// Where a new card lands: at `x`, `y`, or a little further down when another card is just there.
    static func free(_ x: Double, _ y: Double, among items: [BoardItem]) -> (x: Double, y: Double) {
        var x = x, y = y
        while items.contains(where: { isCard($0) && abs($0.x - x) < 12 && abs($0.y - y) < 12 }) { x += gap; y += gap }
        return (x, y)
    }
}
