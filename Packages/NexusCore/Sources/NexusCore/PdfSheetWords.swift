import Foundation

/// Print or save's Booklet and Poster (the laptop's Print.tsx): which sides of the sheets are printed now, and what the sheets come
/// to in words.
public enum PdfSheetSides: String, CaseIterable, Sendable {
    case both, fronts, backs

    public func pick(_ all: [PdfBooklet.Side]) -> [PdfBooklet.Side] { all.filter { self == .both || $0.back == (self == .backs) } }
}

public enum PdfSheetWords {
    static func many(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

    public static func booklet(pages: Int, sheets: Int, sides: PdfSheetSides, fold: Int) -> String {
        let much = "\(many(pages, "page")) on \(many(sheets, "sheet"))"
        switch sides {
        case .fronts: return much + ". Print these, put them back in the tray, then print the backs"
        case .backs: return much + ". For the sheets that have their fronts already"
        case .both: return much + (fold > 0 && sheets > fold ? ", in \((sheets + fold - 1) / fold) folds put one after another" : ", folded in the middle and stapled")
        }
    }

    /// `page` from 0
    public static func poster(page: Int, cols: Int, rows: Int) -> String {
        "Page \(page + 1) over \(many(cols * rows, "sheet")), \(cols) across and \(rows) down. Neighbours share a strip: cut along the dashed marks and glue"
    }
}
