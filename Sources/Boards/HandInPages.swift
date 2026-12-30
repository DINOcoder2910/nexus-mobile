import UIKit
import PDFKit
import NexusCore

/// Hand in's pages drawn: small for the sheet, and the PDF itself. The board is read into a copy of its own, as Share as PDF does
/// (BoardExport), so a printout stays sharp and nothing on the open board moves. Which part of the board each page holds, and its place
/// on the paper, is NexusCore HandIn's (the laptop's `handInPlan`).
@MainActor final class HandInPages {
    private let board: BoardController

    init(root: URL, path: String) {
        board = BoardController(root: root, path: path, focus: nil)
        board.replay = true // read-only, nothing logged
        board.onWhitePaper = true
        board.view.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        board.view.layoutIfNeeded()
        board.poll?.invalidate()
    }

    /// `p` in the current context, its top left at the start, `k` points to a board unit.
    private func draw(_ p: HandIn.Page, in cg: CGContext, k: CGFloat) {
        let at = CGRect(x: 0, y: 0, width: p.width * k, height: p.height * k)
        cg.saveGState()
        cg.clip(to: at)
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            BoardExport.draw(board, CGRect(x: p.x0, y: p.y0, width: p.width, height: p.height), in: cg, k: k, page: at)
        }
        cg.restoreGState()
    }

    /// The page as it is on its paper, `width` points wide.
    func small(_ p: HandIn.Page, of h: HandIn, width: CGFloat) -> UIImage {
        let by = width / h.size.w, at = h.place(p)
        let size = CGSize(width: width, height: h.size.h * by)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.translateBy(x: at.x * by, y: 0)
            draw(p, in: ctx.cgContext, k: at.k * by)
        }
    }

    /// The PDF in the app's temporary files, under the board's name: the pages kept, and a bookmark for each question that has one.
    func pdf(_ h: HandIn, name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("handin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appendingPathComponent(BoardFormat.freeName(name, taken: []) + ".pdf")
        let page = CGRect(x: 0, y: 0, width: h.size.w, height: h.size.h)
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            for p in h.kept {
                autoreleasepool {
                    ctx.beginPage()
                    let at = h.place(p)
                    ctx.cgContext.saveGState()
                    ctx.cgContext.translateBy(x: at.x, y: 0)
                    draw(p, in: ctx.cgContext, k: at.k)
                    ctx.cgContext.restoreGState()
                }
            }
        }
        guard let doc = PDFDocument(data: data), doc.pageCount == h.kept.count else { throw CocoaError(.fileWriteUnknown) }
        let root = PDFOutline()
        for q in h.list {
            guard let first = q.pages.first, let at = doc.page(at: first - 1) else { continue }
            let mark = PDFOutline()
            mark.label = q.name
            mark.destination = PDFDestination(page: at, at: CGPoint(x: 0, y: h.size.h))
            root.insertChild(mark, at: root.numberOfChildren)
        }
        if root.numberOfChildren > 0 { doc.outlineRoot = root }
        doc.documentAttributes = [PDFDocumentAttribute.titleAttribute: name]
        guard doc.write(to: out) else { throw CocoaError(.fileWriteUnknown) }
        return out
    }
}
