import UIKit
import PDFKit
import PencilKit
import NexusCore

/// A board seen from outside it, for a board on a board (the laptop's boardlook.ts): what is on it, small, made from its files away from
/// the screen. Words are laid out simply (headings, ticks, no maths), so it never waits for a web view; printouts, pictures and ink
/// are the real ones. It is made again only when one of that board's files changed, or for another size or look.
actor BoardLooks {
    static let shared = BoardLooks()

    enum Answer: Sendable {
        /// it is not where the card says
        case gone
        case bare
        case picture(UIImage)
        /// as `had` says
        case same
    }

    private struct Read {
        var stamp: String
        var content: BoardContent
        var notes: [String: CardNote]
    }
    /// The boards read last, the newest at the end.
    private var boards: [(path: String, read: Read)] = []
    private static let keepBoards = 6
    private let made: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 48 << 20
        return c
    }()

    /// `board` (from `root`) in a box `size`, `scale` pixels a point. `had`: the key of the picture shown now.
    func look(root: URL, board path: String, size: CGSize, scale: CGFloat, dark: Bool, had: String?) -> (key: String, answer: Answer) {
        let url = root.appendingPathComponent(path, isDirectory: true)
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("board.json").path) else { return ("gone", had == "gone" ? .same : .gone) }
        let stamp: String = BoardController.fileStamps(of: url).sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined(separator: "|")
        let key = "\(path)#\(stamp.hashValue)#\(Int(size.width))x\(Int(size.height))@\(Int(scale * 100))\(dark ? "d" : "")"
        if key == had { return (key, .same) }
        if let p = made.object(forKey: key as NSString) { return (key, .picture(p)) }
        guard let r = read(root, path, url, stamp) else { return (key, .bare) }
        let c: BoardContent = r.content
        var sizes: [String: CGRect] = [:]
        var all = CGRect.null
        for it in c.items where !BoardLinks.isLink(it) {
            let b: CGRect = LookDrawing.box(it, c, url: url, root: root)
            sizes[it.id] = b
            all = all.union(b)
        }
        for s in c.strokes { for p in s.points where p.count >= 2 { all = all.union(CGRect(x: p[0], y: p[1], width: 1, height: 1)) } }
        guard !all.isNull else { return (key, .bare) }
        let f = BoardOnBoard.framed(.init(Double(all.minX), Double(all.minY), Double(all.maxX), Double(all.maxY)))
        let fit = BoardOnBoard.fitted(f, w: Double(size.width), h: Double(size.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        var out: UIImage?
        // (words' own colours, and PencilKit's black that turns white, follow the look)
        UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
            out = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                let cg: CGContext = ctx.cgContext
                (dark ? BlockLook.rgb("#1C1C1E") : UIColor.white).setFill()
                cg.fill(CGRect(origin: .zero, size: size))
                let k = CGFloat(fit.k)
                let shows = CGRect(x: f.x0 - fit.x / fit.k, y: f.y0 - fit.y / fit.k, width: Double(size.width) / fit.k, height: Double(size.height) / fit.k)
                cg.saveGState()
                cg.translateBy(x: CGFloat(fit.x), y: CGFloat(fit.y))
                cg.scaleBy(x: k, y: k)
                cg.translateBy(x: -CGFloat(f.x0), y: -CGFloat(f.y0))
                let d = LookDrawing(cg: cg, content: c, notes: r.notes, sizes: sizes, shows: shows, dark: dark, url: url, root: root, pixels: k * scale)
                d.sections()
                d.things()
                cg.restoreGState()
                if let ink = LookDrawing.ink(c.strokes, on: shows, scale: k * scale) { ink.draw(in: CGRect(origin: .zero, size: size)) }
            }
        }
        guard let out else { return (key, .bare) }
        made.setObject(out, forKey: key as NSString, cost: Int(size.width * size.height * scale * scale) * 4)
        return (key, .picture(out))
    }

    private func read(_ root: URL, _ path: String, _ url: URL, _ stamp: String) -> Read? {
        if let i = boards.firstIndex(where: { $0.path == path }) {
            let b = boards.remove(at: i)
            if b.read.stamp == stamp { boards.append(b); return b.read }
        }
        guard let c = try? BoardFiles.load(url) else { return nil }
        let cards: [BoardItem] = c.items.filter { BoardCards.isCard($0) }
        var notes: [String: CardNote] = [:]
        if !cards.isEmpty, let n = try? SharedBackend.shared.cardNotes(cards, board: path, folder: root), n.count == cards.count {
            for (it, note) in zip(cards, n) { notes[it.id] = note }
        }
        let r = Read(stamp: stamp, content: c, notes: notes)
        boards.append((path, r))
        if boards.count > Self.keepBoards { boards.removeFirst() }
        return r
    }
}

/// The things on a board drawn simply, in board units.
private struct LookDrawing {
    let cg: CGContext
    let content: BoardContent
    let notes: [String: CardNote]
    let sizes: [String: CGRect]
    let shows: CGRect
    let dark: Bool
    let url: URL
    let root: URL
    /// pixels to a board unit
    let pixels: CGFloat

    // MARK: sizes

    static func box(_ it: BoardItem, _ c: BoardContent, url: URL, root: URL) -> CGRect {
        let at = CGPoint(x: it.x, y: it.y)
        switch it.type {
        case "text":
            let w: CGFloat = min(CGFloat(it.w ?? 640), 4000)
            let r: CGRect = words(c.texts[it.id] ?? "", it).boundingRect(with: CGSize(width: w, height: 20_000), options: [.usesLineFragmentOrigin], context: nil)
            return CGRect(origin: at, size: CGSize(width: it.w == nil ? r.width.rounded(.up) + 8 : w, height: r.height.rounded(.up) + 4))
        case "pdf":
            guard let doc = document(it, url, root) else { return CGRect(origin: at, size: CGSize(width: it.w ?? BoardFormat.pdfWidth, height: 200)) }
            return segments(it, doc).reduce(CGRect.null) { $0.union(CGRect(x: $1.x, y: $1.y, width: $1.w, height: $1.h)) }
        case MindMap.type:
            return map(it).map { l in CGRect(x: it.x + l.box.left, y: it.y + l.box.top, width: l.box.right - l.box.left, height: l.box.bottom - l.box.top) } ?? boardBox(it)
        case BoardSections.type:
            return CGRect(origin: at, size: CGSize(width: it.w ?? 0, height: BoardSections.isFolded(it) ? 0 : it.h ?? 0)).union(CGRect(x: it.x, y: it.y - 32, width: 40, height: 32))
        case "mark":
            return CGRect(origin: at, size: CGSize(width: 20, height: 20))
        default:
            return boardBox(it)
        }
    }

    private static func document(_ it: BoardItem, _ url: URL, _ root: URL) -> PDFDocument? {
        it.src.flatMap { BoardFiles.resolve($0, board: url, root: root) }.flatMap { PDFDocument(url: $0) }
    }
    private static func segments(_ it: BoardItem, _ doc: PDFDocument) -> [BoardFiles.PdfSegment] {
        BoardFiles.pdfSegments(it, sizes: (0..<doc.pageCount).map { i in
            let s: CGSize = PdfPrintout.displaySize(doc.page(at: i))
            return (w: Double(s.width), h: Double(s.height))
        })
    }

    // MARK: words

    static func words(_ md: String, _ it: BoardItem) -> NSAttributedString {
        let look = TextLook.look(it)
        let size = CGFloat(look.size ?? 17)
        let own: UIColor = look.color.map { BlockLook.hex($0) } ?? .label
        let out = NSMutableAttributedString()
        for raw in md.components(separatedBy: "\n").prefix(200) {
            let line: String = raw.trimmingCharacters(in: .whitespaces)
            let marks: Int = line.prefix { $0 == "#" }.count
            let head: Bool = (1...6).contains(marks) && line.dropFirst(marks).hasPrefix(" ")
            var said: String = BoardCards.plain(line)
            if line.hasPrefix("- ") || line.hasPrefix("* ") { said = "• " + said }
            let font = UIFont.nx(head ? size * [1.6, 1.35, 1.15, 1, 1, 1][marks - 1] : size, head ? .bold : .regular)
            out.append(NSAttributedString(string: (out.length > 0 ? "\n" : "") + said, attributes: [.font: font, .foregroundColor: own]))
        }
        return out
    }

    private func write(_ s: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, in r: CGRect, wraps: Bool = false) {
        guard r.width > 4, size * pixels > 1.5 else { return }
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        NSAttributedString(string: s, attributes: [.font: UIFont.nx(size, weight), .foregroundColor: color, .paragraphStyle: p])
            .draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    private func panel(_ r: CGRect, fill: UIColor, line: UIColor, corner: CGFloat = 12) {
        let p = UIBezierPath(roundedRect: r, cornerRadius: min(corner, r.width / 2, r.height / 2))
        fill.setFill()
        p.fill()
        line.setStroke()
        p.lineWidth = 1.5
        p.stroke()
    }

    // MARK: drawn

    func sections() {
        func area(_ it: BoardItem) -> Double { let b: BoardSections.Box = BoardSections.box(it); return b.area }
        let boxes: [BoardItem] = content.items.filter { BoardSections.isSection($0) }
        let all: [BoardItem] = boxes.sorted { area($0) > area($1) }
        for it in all {
            let c: String? = BoardSections.color(it)?.rawValue
            let box = CGRect(x: it.x, y: it.y, width: it.w ?? 0, height: BoardSections.isFolded(it) ? 0 : it.h ?? 0)
            if box.height > 0 { panel(box, fill: MindMapLook.hue(c).withAlphaComponent(dark ? 0.14 : 0.09), line: MindMapLook.line(c, dark: dark)) }
            let title: String = BoardSections.title(it)
            if !title.isEmpty {
                write(title, 19, .semibold, MindMapLook.ink(c, level: 1, dark: dark), in: CGRect(x: box.minX + 6, y: box.minY - 28, width: max(box.width, 200), height: 26))
            }
        }
    }

    /// Folded sections' things are not drawn: which they are.
    private var away: Set<String> {
        let all: [BoardItem] = content.items.filter { BoardSections.isSection($0) }
        let shut = Set(all.filter(BoardSections.isFolded).map(\.id))
        guard !shut.isEmpty else { return [] }
        let things: [BoardSections.Thing] = content.items.compactMap { it in
            guard let r = sizes[it.id] else { return nil }
            let section: Bool = BoardSections.isSection(it)
            return .init(id: it.id, box: section ? BoardSections.box(it) : .init(Double(r.minX), Double(r.minY), Double(r.maxX), Double(r.maxY)), section: section)
        }
        return BoardSections.inside(shut, homes: BoardSections.homes(things))
    }

    func things() {
        let hidden: Set<String> = away
        let order: [String: Int] = ["pdf": 0, "image": 1, "tool": 1, "shape": 2]
        let all: [BoardItem] = content.items.filter { !BoardLinks.isLink($0) && !BoardSections.isSection($0) && !hidden.contains($0.id) }
            .sorted { (order[$0.type] ?? 3, $0.id) < (order[$1.type] ?? 3, $1.id) }
        for it in all {
            guard let r = sizes[it.id], r.intersects(shows) else { continue }
            thing(it, r)
        }
    }

    private func thing(_ it: BoardItem, _ r: CGRect) {
        switch it.type {
        case "text":
            if let f = TextLook.look(it).fill { panel(r, fill: BlockLook.hex(f), line: .clear, corner: 8) }
            Self.words(content.texts[it.id] ?? "", it).draw(with: CGRect(x: r.minX + 4, y: r.minY + 2, width: r.width, height: r.height), options: [.usesLineFragmentOrigin], context: nil)
        case "pdf": printout(it)
        case "image": picture(it.src, in: r)
        case "shape": shape(it)
        case "tool":
            panel(r, fill: dark ? BlockLook.rgb("#2A2A2D") : .white, line: MindMapLook.line(nil, dark: dark))
            picture(it.string("image"), in: r)
        case BoardCards.type:
            let c: String? = it.string("color") ?? notes[it.id]?.color
            let ink: UIColor = MindMapLook.ink(c, level: 1, dark: dark)
            panel(r, fill: MindMapLook.solid(c, dark: dark), line: MindMapLook.line(c, dark: dark))
            let n: CardNote? = notes[it.id]
            let title: String = n.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? BoardOnBoard.name(it.src).replacingOccurrences(of: ".md", with: "")
            write(title, 16, .semibold, ink, in: CGRect(x: r.minX + 14, y: r.minY + 10, width: r.width - 28, height: 22))
            if let t = n?.text, r.height > 60 {
                write(BoardCards.plain(t), 14, .regular, ink, in: CGRect(x: r.minX + 14, y: r.minY + 36, width: r.width - 28, height: r.height - 44), wraps: true)
            }
        case BoardOnBoard.type:
            // (its name only: this is where a board that holds itself ends)
            let c: String? = it.string("color")
            panel(r, fill: MindMapLook.solid(c, dark: dark), line: MindMapLook.line(c, dark: dark))
            write(BoardOnBoard.name(it.src), 17, .semibold, MindMapLook.ink(c, level: 1, dark: dark), in: CGRect(x: r.minX + 12, y: r.minY + 9, width: r.width - 24, height: 24))
        case MindMap.type: mindMap(it)
        case "mark", "tape": break
        default: panel(r, fill: UIColor.gray.withAlphaComponent(0.12), line: UIColor.gray.withAlphaComponent(0.3))
        }
    }

    private func printout(_ it: BoardItem) {
        guard let doc = Self.document(it, url, root) else { return }
        for s in Self.segments(it, doc) {
            let part = CGRect(x: s.x, y: s.y, width: s.w, height: s.h), w = s.wholePage
            guard part.intersects(shows), let page = doc.page(at: s.page) else { continue }
            let size: CGSize = PdfPrintout.displaySize(page)
            cg.saveGState()
            cg.clip(to: part)
            UIColor.white.setFill()
            cg.fill(part)
            cg.translateBy(x: CGFloat(w.x), y: CGFloat(w.y + w.h))
            cg.scaleBy(x: CGFloat(w.w) / size.width, y: -CGFloat(w.h) / size.height)
            page.transform(cg, for: .mediaBox)
            page.draw(with: .mediaBox, to: cg)
            cg.restoreGState()
            if dark { UIColor.black.withAlphaComponent(0.12).setFill(); cg.fill(part) }
        }
    }

    private func picture(_ src: String?, in r: CGRect) {
        guard let src, let file = BoardFiles.resolve(src, board: url, root: root),
              let s = CGImageSourceCreateWithURL(file as CFURL, nil) else { return }
        let most: CGFloat = min(2048, max(16, max(r.width, r.height) * pixels))
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Int(most)]
        if let i = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) { UIImage(cgImage: i).draw(in: r) }
    }

    private func shape(_ it: BoardItem) {
        let r = CGRect(x: it.x, y: it.y, width: it.w ?? 100, height: it.h ?? 60)
        let p: UIBezierPath
        switch it.shape {
        case "ellipse": p = UIBezierPath(ovalIn: r.standardized)
        case "line", "arrow":
            p = UIBezierPath()
            let from = CGPoint(x: it.x, y: it.y), to = CGPoint(x: it.x + (it.w ?? 100), y: it.y + (it.h ?? 60))
            p.move(to: from)
            p.addLine(to: to)
            if it.shape == "arrow" {
                let a: CGFloat = atan2(to.y - from.y, to.x - from.x)
                for d in [a + 2.6, a - 2.6] { p.move(to: to); p.addLine(to: CGPoint(x: to.x + 14 * cos(d), y: to.y + 14 * sin(d))) }
            }
        default: p = UIBezierPath(rect: r.standardized)
        }
        if it.isBlank { UIColor.white.setFill(); p.fill(); return }
        if let f = it.string("fill"), f.hasPrefix("#") { BlockLook.hex(f).setFill(); p.fill() }
        (it.string("color").map { BlockLook.hex($0) } ?? UIColor.label).setStroke()
        p.lineWidth = CGFloat(it.number("width") ?? 2)
        p.stroke()
    }

    // MARK: mind maps

    private static func nodeWords(_ n: MapNode) -> String { MindMap.pieces(n.text).map(\.text).joined() }
    private static func nodeText(_ n: MapNode, _ level: Int, _ ink: UIColor) -> NSAttributedString {
        NSAttributedString(string: nodeWords(n), attributes: [.font: MindMapLook.level(level).font, .foregroundColor: ink])
    }
    static func map(_ it: BoardItem) -> MindMap.Laid? {
        guard let root = MindMap.root(it) else { return nil }
        return MindMap.layout(root, MindMap.way(it)) { n, level in
            let l: MindMapLook.Level = MindMapLook.level(level)
            let r: CGRect = nodeText(n, level, .black).boundingRect(with: CGSize(width: CGFloat(MindMap.textMax), height: 10_000), options: [.usesLineFragmentOrigin], context: nil)
            return (w: Double(max(12, r.width.rounded(.up)) + 2 * l.side), h: Double(max(l.line, r.height.rounded(.up)) + 2 * l.top))
        }
    }

    private func mindMap(_ it: BoardItem) {
        guard let l = Self.map(it) else { return }
        cg.saveGState()
        cg.translateBy(x: CGFloat(it.x), y: CGFloat(it.y))
        cg.setLineCap(.round)
        for line in l.lines {
            cg.addPath(MindMapView.path(line))
            cg.setStrokeColor(MindMapLook.line(line.color, dark: dark).cgColor)
            cg.setLineWidth(CGFloat(line.width))
            cg.strokePath()
        }
        for s in l.spots {
            let r = CGRect(x: s.x, y: s.y, width: s.w, height: s.h), v: MindMapLook.Level = MindMapLook.level(s.level)
            if let b = MindMapLook.back(s.color, level: s.level, card: s.node.card != nil, dark: dark) {
                b.setFill()
                UIBezierPath(roundedRect: r, cornerRadius: min(v.corner, r.height / 2)).fill()
            }
            Self.nodeText(s.node, s.level, MindMapLook.ink(s.color, level: s.level, dark: dark))
                .draw(with: r.insetBy(dx: v.side, dy: v.top), options: [.usesLineFragmentOrigin], context: nil)
        }
        cg.restoreGState()
    }

    // MARK: ink

    static func ink(_ strokes: [BoardStroke], on r: CGRect, scale: CGFloat) -> UIImage? {
        // (a drawing keeps to positive places, as on the canvas)
        let offset = CGPoint(x: 1200 - r.minX, y: 1200 - r.minY)
        var out: [PKStroke] = []
        for s in strokes {
            guard s.points.contains(where: { $0.count >= 2 && r.contains(CGPoint(x: $0[0], y: $0[1])) }) else { continue }
            out += InkConvert.pkStrokes(s, offset: offset)
        }
        guard !out.isEmpty else { return nil }
        return PKDrawing(strokes: out).image(from: CGRect(x: 1200, y: 1200, width: r.width, height: r.height), scale: min(4, max(0.05, scale)))
    }
}
