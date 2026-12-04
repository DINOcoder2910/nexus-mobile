import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A paper's board opening its markscheme at the answer to the question in view, as the laptop's board does (nexus
/// desktop/src/board/pdfview.tsx `MsButtons`, Board.tsx `paperSpot`): the place on the paper a third of the way down the view,
/// the question there (the last one starting above it, from the backend's `sheetMap`), and where its answer is in the markscheme.
public enum MarkschemeAt {
    /// Where the view is on the paper: the page and how far down it (0 to 1), at the view's middle a third of the way down; the
    /// piece of a page under that point (a page opened in two is two pieces), else the last one above it, else the first.
    public static func spot(_ segments: [BoardFiles.PdfSegment], visible v: CGRect) -> (page: Int, y: Double)? {
        guard !segments.isEmpty else { return nil }
        let bx = Double(v.midX), by = Double(v.minY + v.height / 3)
        let on = segments.first { by >= $0.y && by <= $0.y + $0.h && bx >= $0.x - 40 && bx <= $0.x + $0.w + 40 }
            ?? segments.filter { $0.y <= by }.max { $0.y < $1.y } ?? segments[0]
        let f = max(0, min(1, (by - on.y) / max(1, on.h)))
        return (on.page, on.top + f * (on.bottom - on.top))
    }

    /// The answer's place: the markscheme's path, its page and y, and the question it answers ("3(a)"); nil when the paper's
    /// questions, or that question's answer, weren't found (then the markscheme opens at its start).
    public struct Answer: Equatable {
        public var path: String
        public var page: Int
        public var y: Double
        public var q: String
    }

    /// `map` is `sheetMap`'s answer: `{"path", "paper": [{"q", "from": {"page", "y"}, "ms": {"q", "page", "y"}?}], "ms": {"path", ...}?}`.
    public static func answer(_ map: JSONValue?, page: Int, y: Double) -> Answer? {
        guard let map, let path = map["ms"]?["path"]?.string, let qs = map["paper"]?.array, !qs.isEmpty else { return nil }
        // the last question starting above the place (deepest first among equals, as the list is in reading order), else the first
        var best: JSONValue?
        for q in qs {
            guard let p = q["from"]?["page"]?.number, let qy = q["from"]?["y"]?.number else { continue }
            if Int(p) < page || (Int(p) == page && qy <= y + 0.01) { best = q }
        }
        guard let q = best ?? qs.first, let m = q["ms"], let mp = m["page"]?.number, let my = m["y"]?.number else { return nil }
        return Answer(path: path, page: Int(mp), y: my, q: m["q"]?.string ?? q["q"]?.string ?? "")
    }
}
