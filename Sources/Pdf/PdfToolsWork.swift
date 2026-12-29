import CoreText
import Foundation
import PDFKit
import UIKit
import Vision

/// The work behind Nexus PDF's All tools on the iPad and iPhone (the laptop's backend pdftools.rs and pdfexport.rs): recognising
/// text on scanned pages with Vision, real redaction, making smaller, passwords, removing hidden information, and the text the
/// exports, Claude and the reading tools use. Nothing here touches the screen: each call takes and gives a PDF's bytes, so it runs
/// off the main thread.
enum PdfTWork {
    // MARK: text

    /// a line of a page's text, with its biggest letter size (headings are bigger than the body)
    struct Line {
        var text: String
        var size: CGFloat
    }

    /// The page's lines as PDFKit reads them, each with its biggest font size.
    static func lines(_ page: PDFPage) -> [Line] {
        guard let a = page.attributedString else {
            return (page.string ?? "").components(separatedBy: .newlines).map { Line(text: $0, size: 12) }
        }
        let s = a.string as NSString
        var out: [Line] = []
        var start = 0
        while start < s.length {
            let r = s.lineRange(for: NSRange(location: start, length: 0))
            var size: CGFloat = 0
            a.enumerateAttribute(.font, in: r, options: []) { v, _, _ in
                if let f = v as? UIFont { size = max(size, f.pointSize) }
            }
            let text = s.substring(with: r).trimmingCharacters(in: .newlines)
            out.append(Line(text: text, size: size == 0 ? 12 : size))
            start = r.location + max(r.length, 1)
        }
        return out
    }

    /// Every page's text, "[Page N]" before each (what Claude reads).
    static func pagesText(_ doc: PDFDocument, limit: Int = 180_000) -> String {
        var out = ""
        for i in 0..<doc.pageCount {
            guard let p = doc.page(at: i) else { continue }
            out += "[Page \(i + 1)]\n" + (p.string ?? "") + "\n\n"
            if out.count > limit { return String(out.prefix(limit)) + "\n[the rest is cut]" }
        }
        return out
    }

    static func plainText(_ doc: PDFDocument) -> String {
        (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n\n")
    }

    /// pages with almost no letters: scans, photos of pages
    static func needsOcr(_ page: PDFPage) -> Bool {
        (page.string ?? "").filter { $0.isLetter }.count < 24
    }

    // MARK: drawing a page

    /// The page as a picture the way its file has it (not turned), black boxes (page space) drawn over it.
    static func image(_ page: PDFPage, dpi: CGFloat, black: [CGRect] = []) -> CGImage? {
        guard let ref = page.pageRef else { return nil }
        let b = page.bounds(for: .cropBox)
        let most: CGFloat = 4200
        let s = min(dpi / 72, most / max(b.width, b.height, 1))
        let size = CGSize(width: (b.width * s).rounded(), height: (b.height * s).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { c in
            let cg = c.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: s, y: -s)
            cg.translateBy(x: -b.minX, y: -b.minY)
            cg.drawPDFPage(ref)
            cg.setFillColor(UIColor.black.cgColor)
            for r in black { cg.fill(r) }
        }
        return img.cgImage
    }

    /// a line Vision read: its words and its box as parts of the picture (from the bottom left)
    struct Seen {
        var text: String
        var box: CGRect
    }

    static func ocr(_ img: CGImage) -> [Seen] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        let h = VNImageRequestHandler(cgImage: img, options: [:])
        try? h.perform([req])
        return (req.results ?? []).compactMap { o in
            guard let c = o.topCandidates(1).first else { return nil }
            return Seen(text: c.string, box: o.boundingBox)
        }
    }

    /// Writes the words as invisible text over their place, so the page can be searched, picked and read aloud (the laptop's
    /// put_words). The context is in page space (from the bottom left), the page `size` big.
    static func putWords(_ seen: [Seen], size: CGSize, _ cg: CGContext) {
        for l in seen {
            let box = CGRect(x: l.box.minX * size.width, y: l.box.minY * size.height, width: l.box.width * size.width, height: l.box.height * size.height)
            guard box.width > 1, box.height > 1, !l.text.isEmpty else { continue }
            let fontSize = box.height * 0.85
            let font = UIFont(name: "Helvetica", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: l.text, attributes: [.font: font]))
            let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            guard w > 0 else { continue }
            cg.saveGState()
            cg.setTextDrawingMode(.invisible)
            cg.textMatrix = .identity
            cg.translateBy(x: box.minX, y: box.minY + box.height * 0.2)
            cg.scaleBy(x: box.width / w, y: 1)
            cg.textPosition = .zero
            CTLineDraw(line, cg)
            cg.restoreGState()
        }
    }

    /// A new one-page PDF the old page's size: `draw` paints it (page space, from the bottom left, the crop box's corner at 0,0),
    /// then the words go over it invisibly.
    static func newPage(_ old: PDFPage, seen: [Seen], draw: (CGContext, CGSize) -> Void) -> PDFDocument? {
        let b = old.bounds(for: .cropBox)
        let r = CGRect(origin: .zero, size: b.size)
        let data = UIGraphicsPDFRenderer(bounds: r).pdfData { c in
            c.beginPage()
            let cg = c.cgContext
            cg.saveGState()
            cg.translateBy(x: 0, y: r.height)
            cg.scaleBy(x: 1, y: -1)
            cg.saveGState()
            draw(cg, r.size)
            cg.restoreGState()
            putWords(seen, size: r.size, cg)
            cg.restoreGState()
        }
        return PDFDocument(data: data)
    }

    /// Puts `made`'s page in place of page `i`, turned as the old one was, the marks and comments moved over (but those under a
    /// black box, which go).
    static func swap(_ doc: PDFDocument, at i: Int, with made: PDFDocument, dropping black: [CGRect] = []) {
        guard let old = doc.page(at: i), let new = made.page(at: 0) else { return }
        let b = old.bounds(for: .cropBox)
        for a in old.annotations {
            old.removeAnnotation(a)
            if a.type == "Popup" { continue }
            if black.contains(where: { $0.intersects(a.bounds) }) { continue }
            a.bounds = a.bounds.offsetBy(dx: -b.minX, dy: -b.minY)
            new.addAnnotation(a)
        }
        new.rotation = old.rotation
        doc.removePage(at: i)
        doc.insert(new, at: i)
    }

    // MARK: the tools

    enum Failure: LocalizedError {
        case read, write, password, layers
        var errorDescription: String? {
            switch self {
            case .read: return "Nexus couldn't read this PDF."
            case .write: return "Nexus couldn't write the new PDF."
            case .password: return "That password doesn't open it."
            case .layers: return "This PDF has layers, and making it smaller would lose them. Flatten them first (Layers, at the side)."
            }
        }
    }

    /// Recognise text: scanned pages (almost no letters) get Vision's words over them, invisibly; the pages keep how they look.
    /// Pages turned sideways are left as they are. Gives the new PDF and how many pages were read.
    static func recognise(_ data: Data) throws -> (Data, Int) {
        let r = try readWords(data)
        return (r.data, r.pages)
    }

    /// The same for some pages (all when nil), saying how far it is: the new PDF, how many pages were read and how many words were
    /// found. A page at a time, each one's picture let go of before the next.
    static func readWords(_ data: Data, pages: [Int]? = nil, note: ((Int, Int) -> Void)? = nil) throws -> (data: Data, pages: Int, words: Int) {
        guard let doc = PDFDocument(data: data) else { throw Failure.read }
        let from = PdfSource(doc, data)
        var keep: [PDFDocument] = []
        var done = 0, words = 0
        let list = pages ?? Array(0..<doc.pageCount)
        for (k, i) in list.enumerated() {
            note?(k, list.count)
            autoreleasepool {
                guard let p = doc.page(at: i), needsOcr(p), p.rotation % 180 == 0, let ref = p.pageRef, let img = image(p, dpi: 300) else { return }
                let seen = ocr(img)
                guard !seen.isEmpty else { return }
                let b = p.bounds(for: .cropBox)
                guard let made = newPage(p, seen: seen, draw: { cg, _ in
                    cg.translateBy(x: -b.minX, y: -b.minY)
                    cg.drawPDFPage(ref)
                }) else { return }
                keep.append(made)
                swap(doc, at: i, with: made)
                done += 1
                words += seen.reduce(0) { $0 + $1.text.split(separator: " ").count }
            }
        }
        guard done > 0 else { return (data, 0, 0) }
        guard let out = PdfLayerList.data(doc, from: [from].compactMap { $0 }) else { throw Failure.write }
        _ = keep
        return (out, done, words)
    }

    /// Redact for good: each page with boxes becomes a picture of itself with the boxes black, and the words still showing are
    /// read back over it invisibly, so the hidden words are nowhere in the file (not just covered).
    static func redact(_ data: Data, boxes: [Int: [CGRect]]) throws -> Data {
        guard let doc = PDFDocument(data: data) else { throw Failure.read }
        var keep: [PDFDocument] = []
        for (i, black) in boxes where !black.isEmpty {
            guard let p = doc.page(at: i), let img = image(p, dpi: 200, black: black) else { continue }
            let seen = ocr(img)
            guard let made = newPage(p, seen: seen, draw: { cg, size in
                cg.interpolationQuality = .high
                cg.draw(img, in: CGRect(origin: .zero, size: size))
            }) else { continue }
            keep.append(made)
            swap(doc, at: i, with: made, dropping: black)
        }
        doc.documentAttributes = [:]
        guard let out = doc.dataRepresentation() else { throw Failure.write }
        _ = keep
        return out
    }

    /// Make smaller: pictures saved as JPEG and sized for screens. Never gives a bigger file than it was.
    static func compress(_ data: Data) throws -> Data {
        guard let doc = PDFDocument(data: data) else { throw Failure.read }
        if PdfLayerList.has(doc) { throw Failure.layers }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-pdf-small-\(UUID().uuidString.prefix(8)).pdf")
        defer { try? FileManager.default.removeItem(at: u) }
        let opts: [PDFDocumentWriteOption: Any] = [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true]
        guard doc.write(to: u, withOptions: opts), let out = try? Data(contentsOf: u) else { throw Failure.write }
        return out.count < data.count ? out : data
    }

    /// A copy that needs `open` to be opened (and `owner` to change it; made up when not given).
    static func protect(_ data: Data, open: String, owner: String) throws -> Data {
        guard let doc = PDFDocument(data: data) else { throw Failure.read }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-pdf-lock-\(UUID().uuidString.prefix(8)).pdf")
        defer { try? FileManager.default.removeItem(at: u) }
        let own = owner.isEmpty ? UUID().uuidString : owner
        let opts: [PDFDocumentWriteOption: Any] = [.userPasswordOption: open, .ownerPasswordOption: own]
        guard doc.write(to: u, withOptions: opts), let out = try? Data(contentsOf: u) else { throw Failure.write }
        return out
    }

    /// The PDF written again without its password (you typed it to open it).
    static func unlock(_ data: Data, password: String) throws -> Data {
        guard let doc = PDFDocument(data: data) else { throw Failure.read }
        if doc.isLocked, !doc.unlock(withPassword: password) { throw Failure.password }
        guard let out = doc.dataRepresentation() else { throw Failure.write }
        return out
    }

    /// Remove hidden information: the author, app and dates, attached files and file links.
    static func scrub(_ data: Data) throws -> (Data, Int) {
        guard let doc = PDFDocument(data: data) else { throw Failure.read }
        let from = PdfSource(doc, data)
        var gone = (doc.documentAttributes ?? [:]).count
        doc.documentAttributes = [:]
        for i in 0..<doc.pageCount {
            guard let p = doc.page(at: i) else { continue }
            for a in p.annotations where a.type == "FileAttachment" || a.type == "Movie" || a.type == "Sound" {
                p.removeAnnotation(a)
                gone += 1
            }
        }
        guard let out = PdfLayerList.data(doc, from: [from].compactMap { $0 }, own: false, clean: true) else { throw Failure.write }
        return (out, gone)
    }

    /// what Remove hidden information took out, in words; "" when nothing was hidden
    static func scrubbed(_ n: Int, layers: Bool) -> String {
        [layers ? "the hidden layers" : nil, n > 0 ? "\(n) hidden detail\(n == 1 ? "" : "s")" : nil].compactMap { $0 }.joined(separator: " and ")
    }

    // MARK: finding what to black out

    struct Pattern: Identifiable {
        let id: Int
        let label: String
        let regex: String
    }

    /// the laptop's PATTERNS (desktop/src/pdf/jobs.ts)
    static let patterns: [Pattern] = [
        Pattern(id: 0, label: "Email addresses", regex: #"[\w.+-]+@[\w-]+(?:\.[\w-]+)+"#),
        Pattern(id: 1, label: "Phone numbers", regex: #"(?:\+\d{1,3}[\s.-]?)?(?:\(\d{2,4}\)[\s.-]?)?\d{2,5}[\s.-]?\d{3,4}[\s.-]?\d{3,4}"#),
        Pattern(id: 2, label: "Card and account numbers", regex: #"\b(?:\d[ -]?){12,19}\b"#),
        Pattern(id: 3, label: "Dates", regex: #"\b\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}\b|\b\d{4}-\d{2}-\d{2}\b"#),
    ]

    /// Every place on every page that holds one of the words (each a line of their own: "word" or "two words") or matches a
    /// picked pattern, as boxes in page space.
    static func find(_ doc: PDFDocument, words: [String], patterns picked: [Pattern]) -> [Int: [CGRect]] {
        var res: [NSRegularExpression] = words.compactMap { w in
            let t = w.trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : try? NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: t), options: [.caseInsensitive])
        }
        res += picked.compactMap { try? NSRegularExpression(pattern: $0.regex) }
        var out: [Int: [CGRect]] = [:]
        for i in 0..<doc.pageCount {
            guard let p = doc.page(at: i), let s = p.string else { continue }
            let ns = s as NSString
            for re in res {
                for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) where m.range.length > 0 {
                    guard let sel = p.selection(for: m.range) else { continue }
                    for l in sel.selectionsByLine() {
                        let r = l.bounds(for: p)
                        if r.width > 0, r.height > 0 { out[i, default: []].append(r.insetBy(dx: -1, dy: -1)) }
                    }
                }
            }
        }
        return out
    }

    // MARK: comparing

    enum Diff: Equatable {
        case same(String), added(String), removed(String)
    }

    /// Word by word, the longest run in common (the laptop's diffWords): very long texts compare line by line instead.
    static func diff(_ a: String, _ b: String) -> [Diff] {
        let wa = a.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let wb = b.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if wa.count * wb.count > 9_000_000 {
            let la = a.components(separatedBy: .newlines), lb = b.components(separatedBy: .newlines)
            return lcs(la, lb)
        }
        return lcs(wa, wb)
    }

    private static func lcs(_ a: [String], _ b: [String]) -> [Diff] {
        let n = a.count, m = b.count
        var t = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1])
                }
            }
        }
        var out: [Diff] = []
        var i = 0, j = 0
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] {
                out.append(.same(a[i])); i += 1; j += 1
            } else if j < m, i == n || t[i][j + 1] >= t[i + 1][j] {
                out.append(.added(b[j])); j += 1
            } else {
                out.append(.removed(a[i])); i += 1
            }
        }
        return out
    }

    // MARK: accessibility

    struct Check: Identifiable {
        let id: String
        let ok: Bool
        let words: String
    }

    static func accessibility(_ doc: PDFDocument) -> [Check] {
        var out: [Check] = []
        var tagged = false, lang = false
        if let cat = doc.documentRef?.catalog {
            var d: CGPDFDictionaryRef?
            tagged = CGPDFDictionaryGetDictionary(cat, "StructTreeRoot", &d)
            var s: CGPDFStringRef?
            lang = CGPDFDictionaryGetString(cat, "Lang", &s)
        }
        out.append(Check(id: "tags", ok: tagged, words: tagged ? "Tagged: screen readers can follow its headings, lists and reading order." : "Not tagged: screen readers read it as loose text, in whatever order the file has."))
        out.append(Check(id: "lang", ok: lang, words: lang ? "It says what language it is in." : "It doesn't say what language it is in, so a screen reader may pronounce it wrongly."))
        let title = (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String) ?? ""
        out.append(Check(id: "title", ok: !title.isEmpty, words: title.isEmpty ? "It has no title of its own (the file name shows instead)." : "Its title is \"\(title)\"."))
        let blank = (0..<doc.pageCount).filter { i in doc.page(at: i).map(needsOcr) ?? false }
        out.append(Check(id: "text", ok: blank.isEmpty, words: blank.isEmpty ? "Every page has real text." : "\(blank.count) page\(blank.count == 1 ? "" : "s") (\(blank.prefix(6).map { String($0 + 1) }.joined(separator: ", "))) are pictures with no text: Recognise text fixes that."))
        var fields = 0, unnamed = 0
        for i in 0..<doc.pageCount {
            for a in doc.page(at: i)?.annotations ?? [] where a.type == "Widget" {
                fields += 1
                // the tooltip (/TU) is what a screen reader says; PDFAnnotation's alternateFieldName is macOS only
                let tip = a.value(forAnnotationKey: PDFAnnotationKey(rawValue: "/TU")) as? String ?? ""
                if tip.isEmpty && (a.fieldName ?? "").isEmpty { unnamed += 1 }
            }
        }
        if fields > 0 {
            out.append(Check(id: "fields", ok: unnamed == 0, words: unnamed == 0 ? "All \(fields) form fields have names." : "\(unnamed) of \(fields) form fields have no name for a screen reader to say."))
        }
        return out
    }
}
