import Foundation

/// Which parts of a PDF's pages a question's picture draws (the bank's cards, a question's page, Physics Paper 1, a markscheme's
/// part): from a place on one page to a place on the same or a later page, each page's part under the last.
///
/// Capped (Dec 15 2026, his iPad physics bank crashed every time Source was set to Textbook, and on Collapse all / Show all in
/// full): one textbook PDF ("B_full textbook") was sorted with a few questions whose part runs over most of the book (583 marks
/// for one multiple-choice question). The card drew all of it as one picture, 900 points wide at twice the scale, so hundreds of
/// pages became one image of several gigabytes and iOS ended the app. A picture now stops after `maxPages` pages or `maxHeight`
/// widths of height, whichever comes first, and says it was cut; the whole question is one tap away on its board.
public enum PdfSpan {
    public struct Part: Equatable {
        public let page: Int
        /// the part's top and foot, 0 (the page's top) to 1 (its foot)
        public let top: Double
        public let bottom: Double
        public init(page: Int, top: Double, bottom: Double) { self.page = page; self.top = top; self.bottom = bottom }
    }

    /// at most this many pages in one picture
    public static let maxPages = 3
    /// at most this many times the picture's width in height (about two and a half A4 pages)
    public static let maxHeight: Double = 3.0
    /// the gap drawn between two pages' parts, in points
    public static let gap: Double = 10

    /// The parts to draw, and whether the span was cut. `aspect(i)` is page i's height over its width (nil or 0 for a page that
    /// can't be read); `width` is the picture's width in points, which the height cap is measured in.
    public static func parts(pageCount: Int, aspect: (Int) -> Double?, from: (page: Int, y: Double), to: (page: Int, y: Double),
                             width: Double) -> (parts: [Part], cut: Bool) {
        guard pageCount > 0, width > 0 else { return ([], false) }
        // a part ending at a page's very top ends on the page before
        let endsAtTop: Bool = to.y <= 0.002 && to.page > from.page
        let last: Int = min(pageCount - 1, endsAtTop ? to.page - 1 : to.page)
        let first: Int = max(0, from.page)
        guard first < pageCount, first <= last else { return ([], false) }
        let room: Double = maxHeight * width
        var out: [Part] = []
        var used: Double = 0
        var i: Int = first
        while i <= last {
            guard let r = aspect(i), r > 0 else { i += 1; continue }
            let a: Double = i == from.page ? max(0, from.y - 0.01) : 0
            let b: Double = i == to.page ? min(1, to.y) : 1
            if b - a > 0.003 {
                if out.count == maxPages { return (out, true) }
                let gapHere: Double = out.isEmpty ? 0 : gap
                let h: Double = (b - a) * r * width
                if used + gapHere + h > room {
                    // the part that still fits on this page, when it is worth drawing
                    let fits: Double = (room - used - gapHere) / (r * width)
                    if fits > 0.05 { out.append(Part(page: i, top: a, bottom: a + fits)) }
                    return (out, true)
                }
                out.append(Part(page: i, top: a, bottom: b))
                used += gapHere + h
            }
            i += 1
        }
        return (out, false)
    }
}
