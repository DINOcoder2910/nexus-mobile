import UIKit
import PDFKit
import PencilKit
import NexusCore

/// Part of a board as a picture, made away from the screen (Dec 24 2026): the question bank's picture of a question on its paper's
/// board. It used to open the whole board on the main thread (every tile parsed, every stroke made) to draw one question, and again
/// after each visit to the board, so the bank stood still while he waited for a question.
///
/// Here a board's tiles are kept as read and only the ones that changed are read again; of the ink, only the strokes on the question
/// are made. Printouts and ink are drawn straight from the files. Pictures, shapes and typed text are drawn by the board's own views,
/// which need the main thread: a question with one of those on it says so (`needsViews`) and `BankClip` draws it the old way.
actor BoardPictures {
    static let shared = BoardPictures()

    enum Answer { case image(UIImage), needsViews, nothing }

    private struct Tile {
        var stamp: String
        var strokes: [BoardStroke]
        /// Where each stroke is, its width counted.
        var boxes: [CGRect]
        var items: [BoardItem]
    }
    private struct Kept {
        var tiles: [String: Tile] = [:]
        var docs: [String: PDFDocument] = [:]
    }
    /// The boards read last, the newest at the end.
    private var boards: [(path: String, kept: Kept)] = []
    private static let keepBoards = 3

    /// The parts `rects` (board units) under each other, the widest `width` points wide.
    func picture(root: URL, board path: String, rects: [CGRect], width: CGFloat) -> Answer {
        guard !Task.isCancelled, let widest = rects.map(\.width).max(), widest > 0 else { return .nothing }
        let url = root.appendingPathComponent(path, isDirectory: true)
        // an ink test board or one of a newer Nexus: the board itself knows how to read those
        guard let meta = try? Data(contentsOf: url.appendingPathComponent("board.json")) else { return .nothing }
        guard (try? JSONValue.parse(String(decoding: meta, as: UTF8.self)))?["format"]?.string == BoardFormat.format else { return .needsViews }
        var kept = take(path)
        defer { boards.append((path, kept)); if boards.count > Self.keepBoards { boards.removeFirst() } }
        read(url, &kept)
        let tiles = kept.tiles.sorted { $0.key < $1.key }.map(\.value)
        let items = tiles.flatMap(\.items)
        for it in items where rects.contains(where: { Self.needsView(it, $0) }) { return .needsViews }

        var pages: [(page: PDFPage, part: CGRect, whole: CGRect)] = []
        for it in items where it.type == "pdf" {
            guard let src = it.src, let file = BoardFiles.resolve(src, board: url, root: root) else { continue }
            guard let doc = kept.docs[file.path] ?? PDFDocument(url: file) else { continue }
            kept.docs[file.path] = doc
            let sizes = (0..<doc.pageCount).map { i -> (w: Double, h: Double) in
                let s = PdfPrintout.displaySize(doc.page(at: i))
                return (w: Double(s.width), h: Double(s.height))
            }
            for s in BoardFiles.pdfSegments(it, sizes: sizes) {
                let part = CGRect(x: s.x, y: s.y, width: s.w, height: s.h), w = s.wholePage
                guard rects.contains(where: { $0.intersects(part) }), let page = doc.page(at: s.page) else { continue }
                pages.append((page, part, CGRect(x: w.x, y: w.y, width: w.w, height: w.h)))
            }
        }

        let k = width / widest, gap: CGFloat = 10
        // whole points: a last row only part covered is dark in an opaque picture, and trimBottom took it for ink (Dec 24 2026)
        let total = (rects.reduce(0) { $0 + $1.height * k } + gap * CGFloat(max(0, rects.count - 1))).rounded(.up)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        var out: UIImage?
        // PencilKit draws ink for the current appearance (black turns white in dark): ask for light
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            out = UIGraphicsImageRenderer(size: CGSize(width: width, height: max(1, total)), format: format).image { ctx in
                let cg = ctx.cgContext
                UIColor.white.setFill()
                cg.fill(CGRect(x: 0, y: 0, width: width, height: max(1, total)))
                var y: CGFloat = 0
                for r in rects {
                    let place = CGRect(x: 0, y: y, width: r.width * k, height: r.height * k)
                    cg.saveGState()
                    cg.clip(to: place)
                    for p in pages where p.part.intersects(r) { Self.draw(p.page, part: p.part, whole: p.whole, of: r, at: place, k: k, in: cg) }
                    ink(tiles, on: r, k: k)?.draw(in: place)
                    cg.restoreGState()
                    y += place.height + gap
                }
            }
        }
        guard let out, !Task.isCancelled else { return .nothing }
        return .image(BankClip.trimBottom(out))
    }

    private func take(_ path: String) -> Kept {
        guard let i = boards.firstIndex(where: { $0.path == path }) else { return Kept() }
        return boards.remove(at: i).kept
    }

    /// The tiles brought up to date with the disk: only those whose size or time changed are read.
    private func read(_ board: URL, _ kept: inout Kept) {
        let stamps = BoardController.fileStamps(of: board).filter { $0.key.hasPrefix("tiles/") }
        kept.tiles = kept.tiles.filter { stamps[$0.key] != nil }
        let changed = stamps.filter { kept.tiles[$0.key]?.stamp != $0.value }.sorted { $0.key < $1.key }
        let read: [Tile?] = Parallel.map(changed) { (f: (key: String, value: String)) -> Tile? in
            guard let d = try? Data(contentsOf: board.appendingPathComponent(f.key)),
                  let t = try? BoardFiles.parseTile(String(decoding: d, as: UTF8.self)) else { return nil }
            return Tile(stamp: f.value, strokes: t.strokes, boxes: t.strokes.map(Self.box), items: t.items)
        }
        for (f, t) in zip(changed, read) { kept.tiles[f.key] = t }
    }

    private static func box(_ s: BoardStroke) -> CGRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity, wide = 2.0
        for p in s.points where p.count >= 2 {
            minX = min(minX, p[0]); maxX = max(maxX, p[0])
            minY = min(minY, p[1]); maxY = max(maxY, p[1])
            if p.count > 7 { wide = max(wide, p[6], p[7]) }
        }
        guard minX <= maxX, minY <= maxY else { return .null }
        return CGRect(x: minX - wide, y: minY - wide, width: maxX - minX + 2 * wide, height: maxY - minY + 2 * wide)
    }

    /// Something on `r` that only the board's views can draw. A typed block's height is known once it is laid out, so one that starts
    /// anywhere above in the same column counts.
    private static func needsView(_ it: BoardItem, _ r: CGRect) -> Bool {
        if it.type == "pdf" || it.type == "tape" || it.type == "mark" || (BoardLinks.isLink(it) && !BoardArrows.isArrow(it)) { return false }
        var b = boardBox(it)
        if it.type == "text" || it.type == BoardCards.type { b.size.height = 4000 }
        return b.insetBy(dx: -8, dy: -8).intersects(r)
    }

    /// A page's slice, at the page's own shape (as BoardExport.draw: a page Insert space opened is two slices).
    private static func draw(_ page: PDFPage, part: CGRect, whole: CGRect, of r: CGRect, at place: CGRect, k: CGFloat, in cg: CGContext) {
        let size = PdfPrintout.displaySize(page)
        func x(_ v: CGFloat) -> CGFloat { place.minX + (v - r.minX) * k }
        func y(_ v: CGFloat) -> CGFloat { place.minY + (v - r.minY) * k }
        cg.saveGState()
        cg.clip(to: CGRect(x: x(part.minX), y: y(part.minY), width: part.width * k, height: part.height * k))
        cg.translateBy(x: x(whole.minX), y: y(whole.maxY))
        cg.scaleBy(x: whole.width * k / size.width, y: -whole.height * k / size.height)
        page.transform(cg, for: .mediaBox)
        page.draw(with: .mediaBox, to: cg)
        cg.restoreGState()
    }

    /// The ink on `r`, nil when there is none.
    private func ink(_ tiles: [Tile], on r: CGRect, k: CGFloat) -> UIImage? {
        // (a drawing keeps to positive places, as on the canvas)
        let offset = CGPoint(x: 1200 - r.minX, y: 1200 - r.minY)
        var strokes: [PKStroke] = []
        var seen = Set<String>()
        for t in tiles {
            for (s, box) in zip(t.strokes, t.boxes) where box.intersects(r) && (s.id.isEmpty || seen.insert(s.id).inserted) {
                strokes += InkConvert.pkStrokes(s, offset: offset)
            }
        }
        guard !strokes.isEmpty else { return nil }
        return PKDrawing(strokes: strokes).image(from: CGRect(x: 1200, y: 1200, width: r.width, height: r.height), scale: min(4, max(1, 2 * k)))
    }
}
