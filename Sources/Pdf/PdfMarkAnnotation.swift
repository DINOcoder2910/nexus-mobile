import CoreText
import NexusCore
import PDFKit
import UIKit

/// One of Nexus's marks (NexusCore PdfMark) on a PDF page: drawn by its `look`, the same as the laptop draws it, and written into
/// the PDF on Save as the annotation kind other apps list (a note, an underline, a square, a line, ink, a stamp…) with that drawing
/// as its appearance, `/NM` "nexus:<id>" and the mark itself as JSON in `/NexusMark`. When a PDF opens (here or on the laptop) these
/// come off the pages and become marks again (`PdfMarkAnnotation.takeMarks`), so they can be moved, changed and answered.
final class PdfMarkAnnotation: PDFAnnotation {
    private(set) var mark: PdfMark
    private var picture: CGImage?

    init(_ mark: PdfMark) {
        self.mark = mark
        super.init(bounds: PdfMarkAnnotation.cg(mark.look.bbox), forType: PdfMarkAnnotation.subtype(mark.kind), withProperties: nil)
        fill()
    }

    /// PDFKit's own way in (a page copied): the mark from its JSON when it has one, else nothing drawn
    override init(bounds: CGRect, forType annotationType: PDFAnnotationSubtype, withProperties properties: [AnyHashable: Any]?) {
        mark = PdfMark(page: 0, kind: .reply, color: "#000000")
        super.init(bounds: bounds, forType: annotationType, withProperties: properties)
        if let raw = value(forAnnotationKey: PDFAnnotationKey(rawValue: PdfMark.marker)) as? String, let m = PdfMark.from(json: raw) { mark = m }
    }

    required init?(coder: NSCoder) { nil }

    /// a copy (a page copied in Pages) is the same mark, drawn the same way
    override func copy(with zone: NSZone? = nil) -> Any { PdfMarkAnnotation(mark) }

    /// the mark changed (moved, sized, recoloured, written in): its bounds, properties and JSON follow
    func update(_ m: PdfMark) {
        let pic = m.img != mark.img
        mark = m
        if pic { picture = nil }
        bounds = Self.cg(m.look.bbox)
        fill()
    }

    /// what other apps read: the PDF kind's own properties, the words, who and when, and the mark as Nexus keeps it
    private func fill() {
        let m = mark
        contents = m.kind == .stamp ? (m.label ?? m.name) : (m.text.isEmpty ? (m.kind == .distance || m.kind == .perimeter || m.kind == .area ? m.measureWords : nil) : m.text)
        userName = m.author
        modificationDate = Date(timeIntervalSince1970: m.mod / 1000)
        color = Self.ui(m.color).withAlphaComponent(m.kind == .stamp && m.img != nil ? 0 : 1)
        let b = PDFBorder()
        b.lineWidth = CGFloat(m.width)
        border = b
        setValue(m.pdfName, forAnnotationKey: .name)
        setValue(m.json, forAnnotationKey: PDFAnnotationKey(rawValue: PdfMark.marker))
        let o = bounds.origin
        switch m.kind {
        case .underline, .strike, .squiggly, .replace:
            var q: [NSValue] = []
            let v = m.quads ?? []
            var i = 0
            while i + 7 < v.count {
                // PDFKit's order: lower left, lower right, upper left, upper right, from the bounds' corner
                for k in [4, 6, 0, 2] { q.append(NSValue(cgPoint: CGPoint(x: v[i + k] - o.x, y: v[i + k + 1] - o.y))) }
                i += 8
            }
            quadrilateralPoints = q
        case .line, .arrow, .distance:
            let p = m.pts ?? []
            if p.count >= 4 {
                startPoint = CGPoint(x: p[0] - o.x, y: p[1] - o.y)
                endPoint = CGPoint(x: p[p.count - 2] - o.x, y: p[p.count - 1] - o.y)
                endLineStyle = m.kind == .arrow ? .closedArrow : .none
            }
        case .ink, .polyline, .polygon, .perimeter, .area:
            for path in paths ?? [] { remove(path) }
            let p = m.pts ?? []
            if p.count >= 2 {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: p[0] - o.x, y: p[1] - o.y))
                var i = 2
                while i + 1 < p.count { path.addLine(to: CGPoint(x: p[i] - o.x, y: p[i + 1] - o.y)); i += 2 }
                if m.kind == .polygon || m.kind == .area { path.close() }
                add(path)
            }
        case .stamp:
            if let n = m.stamp.flatMap({ PdfMark.stampPdfName[$0] }) { stampName = n }
        case .callout:
            font = UIFont(name: "Helvetica", size: m.size ?? 12)
            fontColor = .black
        default:
            break
        }
    }

    // MARK: drawing

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        let lk = mark.look
        context.saveGState()
        defer { context.restoreGState() }
        if mark.opacity < 1 { context.setAlpha(CGFloat(mark.opacity)) }
        for d in lk.draws { Self.draw(d, in: context) }
        for t in lk.texts { Self.draw(t, in: context) }
        if let pic = lk.pic, let img = image(pic.src) {
            context.interpolationQuality = .high
            context.draw(img, in: Self.cg(pic.rect))
        }
    }

    private func image(_ src: String) -> CGImage? {
        if let picture { return picture }
        picture = Self.decode(src)
        return picture
    }

    static func decode(_ src: String) -> CGImage? {
        guard let comma = src.firstIndex(of: ","), let data = Data(base64Encoded: String(src[src.index(after: comma)...]), options: .ignoreUnknownCharacters),
              let ui = UIImage(data: data) else { return nil }
        // drawn at 8 bits a colour: PDFKit writes deeper pictures half missing (Apple forums, iOS 27)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.preferredRange = .standard
        format.scale = 1
        return UIGraphicsImageRenderer(size: ui.size, format: format).image { _ in ui.draw(at: .zero) }.cgImage
    }

    static func path(_ segs: [PdfMark.Seg], map: (CGPoint) -> CGPoint = { $0 }) -> CGPath {
        let p = CGMutablePath()
        for s in segs {
            switch s {
            case .move(let x, let y): p.move(to: map(CGPoint(x: x, y: y)))
            case .line(let x, let y): p.addLine(to: map(CGPoint(x: x, y: y)))
            case .curve(let a, let b, let c, let d, let x, let y):
                p.addCurve(to: map(CGPoint(x: x, y: y)), control1: map(CGPoint(x: a, y: b)), control2: map(CGPoint(x: c, y: d)))
            case .close: p.closeSubpath()
            }
        }
        return p
    }

    static func draw(_ d: PdfMark.Draw, in c: CGContext) {
        let shape = Self.path(d.segs)
        c.saveGState()
        if let f = d.fill {
            c.addPath(shape)
            c.setFillColor(cgColor(f, alpha: d.fillAlpha ?? 1))
            c.fillPath()
        }
        if let s = d.stroke {
            c.addPath(shape)
            c.setStrokeColor(cgColor(s))
            c.setLineWidth(CGFloat(d.w))
            c.setLineCap(d.round ? .round : .butt)
            c.setLineJoin(d.round ? .round : .miter)
            if let dash = d.dash { c.setLineDash(phase: 0, lengths: dash.map { CGFloat($0) }) }
            c.strokePath()
        }
        c.restoreGState()
    }

    static func draw(_ t: PdfMark.Txt, in c: CGContext) {
        let font = UIFont(name: t.bold ? "Helvetica-Bold" : "Helvetica", size: CGFloat(t.size)) ?? .systemFont(ofSize: CGFloat(t.size), weight: t.bold ? .bold : .regular)
        let s = NSAttributedString(string: t.text, attributes: [.font: font, .foregroundColor: ui(t.color)])
        let line = CTLineCreateWithAttributedString(s as CFAttributedString)
        c.saveGState()
        c.textMatrix = .identity
        c.textPosition = CGPoint(x: t.x, y: t.y)
        CTLineDraw(line, c)
        c.restoreGState()
    }

    // MARK: kinds and colours

    static func subtype(_ k: PdfMark.Kind) -> PDFAnnotationSubtype {
        switch k {
        case .note, .insert, .reply, .file: return .text
        case .underline, .squiggly: return .underline
        case .strike, .replace: return .strikeOut
        case .rect, .cloud: return .square
        case .ellipse: return .circle
        case .line, .arrow, .distance: return .line
        case .polyline, .polygon, .ink, .perimeter, .area: return .ink
        case .callout: return .freeText
        case .stamp: return .stamp
        }
    }

    static func cg(_ r: [Double]) -> CGRect {
        guard r.count == 4 else { return .zero }
        return CGRect(x: r[0], y: r[1], width: max(1, r[2] - r[0]), height: max(1, r[3] - r[1]))
    }
    static func ui(_ hex: String) -> UIColor {
        let (r, g, b) = PdfMark.rgb(hex)
        return UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
    }
    static func cgColor(_ hex: String, alpha: Double = 1) -> CGColor {
        let (r, g, b) = PdfMark.rgb(hex)
        return CGColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(alpha))
    }
    static func hex(_ c: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    // MARK: in and out of the file

    /// The marks on a document's pages (the laptop's or this device's) taken off as annotations and put back as Nexus's own, to
    /// move, change and answer. A mark that can't be read, and an attached file (its file stays inside), stay as they are.
    /// `found`: the file's annotations read from its bytes (PdfAnnots.read), whose /NM and /NexusMark PDFKit doesn't keep
    static func takeMarks(_ doc: PDFDocument, found: [PdfAnnots.Found] = []) -> Int {
        var n = 0
        var taken = Set<Int>()
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for a in page.annotations where !(a is PdfMarkAnnotation) {
                let b = a.bounds
                let hit = found.isEmpty ? nil : PdfAnnots.match(i, [b.minX, b.minY, b.maxX, b.maxY], in: found, taken: taken)
                if let hit { taken.insert(hit.num) }
                guard let nm = (a.value(forAnnotationKey: .name) as? String) ?? hit?.nm, nm.hasPrefix("nexus:") else { continue }
                let raw = (a.value(forAnnotationKey: PDFAnnotationKey(rawValue: PdfMark.marker)) as? String) ?? hit?.json
                guard let raw, var m = PdfMark.from(json: raw) else {
                    // the laptop writes each reply as an answer to its comment as well: the comment's JSON holds them
                    if a.type == "Text" || a.type == "Popup" { page.removeAnnotation(a) }
                    continue
                }
                if m.kind == .file { continue }
                m.page = i
                if let p = a.popup { page.removeAnnotation(p) }
                page.removeAnnotation(a)
                page.addAnnotation(PdfMarkAnnotation(m))
                n += 1
            }
        }
        return n
    }

    /// the document as PDFKit writes it with each mark's keys written onto its annotation again
    static func stamped(_ doc: PDFDocument, _ data: Data) -> Data {
        var list: [PdfAnnots.Mark] = []
        for i in 0..<doc.pageCount {
            for case let a as PdfMarkAnnotation in doc.page(at: i)?.annotations ?? [] {
                let b = a.bounds
                list.append(PdfAnnots.Mark(page: i, rect: [b.minX, b.minY, b.maxX, b.maxY], nm: a.mark.pdfName, json: a.mark.json))
            }
        }
        guard !list.isEmpty, let out = PdfAnnots.stamp([UInt8](data), marks: list) else { return data }
        return Data(out)
    }

    /// every Nexus mark in the document, page by page
    static func marks(_ doc: PDFDocument) -> [PdfMarkAnnotation] {
        var out: [PdfMarkAnnotation] = []
        for i in 0..<doc.pageCount { out += (doc.page(at: i)?.annotations ?? []).compactMap { $0 as? PdfMarkAnnotation } }
        return out
    }
}
