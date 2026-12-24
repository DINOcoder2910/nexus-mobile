import NexusCore
import PDFKit
import SwiftUI
import UIKit

// Nexus PDF's Edit tool on the iPad (round 3, the laptop's desktop/src/pdf/edit/EditLayer.tsx): the page's own words line by line
// to change in place, new words where he taps, pictures to move, size, swap or delete, a picture put in, and links to change, take
// out or make. Every change is the laptop's own code in PdfEngine (the old words taken out of the page's drawing, the new ones
// written in the nearest of Helvetica, Times or Courier), shown as new bytes for the PDF with Undo. Links are PDFKit's own.

enum PdfEditKind: String, CaseIterable, Identifiable {
    case content, links
    var id: String { rawValue }
    var title: String { self == .content ? "Words and pictures" : "Links" }
}

/// the three standard fonts new words are written in
enum PdfFontFamily: String, CaseIterable, Identifiable {
    case sans, serif, mono
    var id: String { rawValue }
    var title: String { self == .sans ? "Sans (Helvetica)" : self == .serif ? "Serif (Times)" : "Typewriter (Courier)" }
    func font(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        let base = self == .sans ? "Helvetica" : self == .serif ? "Times New Roman" : "Courier"
        var d = UIFontDescriptor(fontAttributes: [.family: base])
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if !traits.isEmpty, let t = d.withSymbolicTraits(traits) { d = t }
        return UIFont(descriptor: d, size: size)
    }
}

/// how new words look (Add words)
struct PdfEditLook: Equatable {
    var family: PdfFontFamily = .sans
    var size = 12.0
    var color = "#111111"
}

/// a line of the page's own words, as the engine found it (page space) with its words as PDFKit reads them
struct PdfEditLine: Identifiable, Equatable {
    let id: Int
    let at: [Double]
    let dir: [Double]
    let width: Double
    let height: Double
    let size: Double
    let box: CGRect
    let family: PdfFontFamily
    let bold: Bool
    let italic: Bool
    var text: String
}

struct PdfEditPicture: Equatable {
    let n: Int
    let box: CGRect
}

struct PdfEditPage {
    var lines: [PdfEditLine] = []
    var pictures: [PdfEditPicture] = []
}

struct PdfPicturePick: Equatable {
    let page: Int
    let n: Int
}

extension PdfTab {
    // MARK: reading a page

    /// the page's lines and pictures for the PDF as it is now (read once a revision)
    func editPage(_ i: Int) -> PdfEditPage? {
        if editRevision != revision { editInfo = [:]; editLoading = []; editRevision = revision }
        return editInfo[i]
    }

    /// reads page i's lines and pictures through the editor; true once they are in (or the page couldn't be read, which it says)
    @discardableResult
    func loadEdit(_ i: Int) async -> Bool {
        _ = editPage(i)
        guard editInfo[i] == nil, !editLoading.contains(i) else { return false }
        let rev = revision
        guard let data = bytes(), let page = doc?.page(at: i) else {
            notice = "Couldn't read this page."
            editInfo[i] = PdfEditPage()
            return true
        }
        editLoading.insert(i)
        let b64 = data.base64EncodedString()
        var out = PdfEditPage()
        // the first page read starts the editor, which takes a moment: say so
        let first = editInfo.isEmpty && busy == nil && notice == nil
        if first { busy = "Reading the page…" }
        defer { if first, busy == "Reading the page…" { busy = nil } }
        // the lines as the viewer reads them (as the laptop takes pdf.js's): any PDF, whoever made it
        let shown = Self.viewerLines(page)
        // the editor's own reading of the page's drawing, where it can: the exact start, size and font, so words change in place
        var drawn: [[String: Any]] = []
        do {
            drawn = try await PdfEngine.shared.call("lines", [b64, i], within: 25)["list"] as? [[String: Any]] ?? []
        } catch {
            if shown.isEmpty { notice = "Couldn't read this page's words: \(error.localizedDescription)" }
        }
        var used = Set<Int>()
        for (k, v) in shown.enumerated() {
            let hit = drawn.indices.first { j in
                !used.contains(j) && Self.engineRect(drawn[j]["box"]).insetBy(dx: -1, dy: -1).intersects(v.box)
                    && abs(Self.engineRect(drawn[j]["box"]).midY - v.box.midY) < v.box.height * 0.5
            }
            if let j = hit {
                used.insert(j)
                let l = drawn[j]
                // the width as it shows (the editor's can be off where it misreads a font's widths)
                out.lines.append(PdfEditLine(id: k, at: Self.engineNums(l["at"]), dir: Self.engineNums(l["dir"]), width: v.width,
                                             height: l["height"] as? Double ?? v.height, size: l["size"] as? Double ?? v.size,
                                             box: Self.engineRect(l["box"]).union(v.box),
                                             family: PdfFontFamily(rawValue: l["family"] as? String ?? "") ?? v.family,
                                             bold: l["bold"] as? Bool ?? v.bold, italic: l["italic"] as? Bool ?? v.italic, text: v.text))
            } else {
                out.lines.append(PdfEditLine(id: k, at: v.at, dir: v.dir, width: v.width, height: v.height, size: v.size, box: v.box,
                                             family: v.family, bold: v.bold, italic: v.italic, text: v.text))
            }
        }
        if let r = try? await PdfEngine.shared.call("pictures", [b64, i]), let list = r["list"] as? [[String: Any]] {
            for (k, p) in list.enumerated() { out.pictures.append(PdfEditPicture(n: k, box: Self.engineRect(p["box"]))) }
        }
        editLoading.remove(i)
        // the PDF changed meanwhile: the next draw reads it again
        guard rev == revision else { return true }
        editInfo[i] = out
        editTick += 1
        return true
    }

    /// page i's lines of words as PDFKit reads them: their words, box, a baseline start and the font's look
    static func viewerLines(_ page: PDFPage) -> [PdfEditLine] {
        guard let all = page.selection(for: page.bounds(for: .cropBox)) else { return [] }
        var out: [PdfEditLine] = []
        for sel in all.selectionsByLine() {
            let text = (sel.string ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            let box = sel.bounds(for: page)
            guard !text.isEmpty, box.width > 0.5, box.height > 0.5 else { continue }
            var family = PdfFontFamily.sans
            var bold = false, italic = false
            var size = Double(box.height) / 1.2
            if let a = sel.attributedString, a.length > 0, let f = a.attribute(.font, at: 0, effectiveRange: nil) as? UIFont {
                let name = (f.familyName + " " + f.fontName).lowercased()
                if name.contains("courier") || name.contains("mono") { family = .mono }
                else if name.contains("times") || name.contains("georgia") || (name.contains("serif") && !name.contains("sans")) { family = .serif }
                bold = f.fontDescriptor.symbolicTraits.contains(.traitBold) || name.contains("bold")
                italic = f.fontDescriptor.symbolicTraits.contains(.traitItalic) || name.contains("italic") || name.contains("oblique")
                if f.pointSize > 1 { size = Double(f.pointSize) }
            }
            // the baseline sits about a fifth of the line's height above its bottom
            let base = Double(box.minY) + max(0, Double(box.height) - size) * 0.5 + size * 0.21
            out.append(PdfEditLine(id: out.count, at: [Double(box.minX), base], dir: [1, 0], width: Double(box.width), height: size, size: size,
                                   box: box, family: family, bold: bold, italic: italic, text: text))
        }
        return out
    }

    static func engineNums(_ v: Any?) -> [Double] {
        var out: [Double] = []
        for x in (v as? [Any]) ?? [] {
            if let d = x as? Double { out.append(d) } else if let i = x as? Int { out.append(Double(i)) }
        }
        return out
    }
    static func engineRect(_ v: Any?) -> CGRect {
        let b = engineNums(v)
        guard b.count == 4 else { return .zero }
        return CGRect(x: min(b[0], b[2]), y: min(b[1], b[3]), width: abs(b[2] - b[0]), height: abs(b[3] - b[1]))
    }

    // MARK: changes through the engine

    /// The PDF as Save writes it, through `job`, shown as a change with Undo; `doing` shows while it works.
    func runEdit(_ doing: String, name: String, _ job: @escaping @MainActor (String) async throws -> (Data, String)) {
        guard busy == nil, !held({ $0.runEdit(doing, name: name, job) }), let data = bytes() else { return }
        let b64 = data.base64EncodedString()
        busy = doing
        Task { @MainActor in
            defer { busy = nil }
            do {
                let (out, msg) = try await job(b64)
                guard let d = PDFDocument(data: out) else { throw PdfEngine.Failure(message: "Nexus couldn't read the changed PDF.") }
                replace(with: d, from: out, name: name)
                notice = msg
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    func changeWords(page: Int, line l: PdfEditLine, to text: String, family: PdfFontFamily, bold: Bool, italic: Bool, color: String) {
        guard text != l.text || family != l.family || bold != l.bold || italic != l.italic || color != Self.editHex(PdfEditColour.of(line: l, page: doc?.page(at: page))) else { return }
        let e: [String: Any] = ["page": page, "at": l.at, "dir": l.dir, "width": l.width, "height": l.height, "size": l.size, "was": l.text, "text": text,
                                "family": family.rawValue, "bold": bold, "italic": italic, "color": Self.editRGB(color)]
        let gone = text.trimmingCharacters(in: .whitespaces).isEmpty
        runEdit("Changing the words…", name: gone ? "Take out words" : "Change words") { b in
            var r = try await PdfEngine.shared.call("words", [b, e])
            guard let s = r["pdf"] as? String, var d = Data(base64Encoded: s) else { throw PdfEngine.Failure(message: "Nexus couldn't change those words.") }
            var covered = r["covered"] as? Bool ?? false
            // changed in the page's drawing, the old words must be gone: where they still show (a drawing the editor misread),
            // they are written over instead
            if !covered, Self.stillShows(l, page: page, in: d, now: text) {
                var c = e
                c["cover"] = true
                r = try await PdfEngine.shared.call("words", [b, c])
                guard let s2 = r["pdf"] as? String, let d2 = Data(base64Encoded: s2) else { throw PdfEngine.Failure(message: "Nexus couldn't change those words.") }
                d = d2
                covered = true
            }
            let lost = r["lost"] as? Int ?? 0
            return (d, (gone ? "Words taken out" : "Words changed") + (covered ? " (written over the old ones)" : "")
                    + (lost > 0 ? " · \(lost) letter\(lost == 1 ? "" : "s") the font doesn't have became ?" : ""))
        }
    }

    /// whether `l`'s old words still show on page `page` of `data` (they don't count when the new words hold them)
    static func stillShows(_ l: PdfEditLine, page: Int, in data: Data, now: String) -> Bool {
        let was = l.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard was.count > 2, !now.contains(was), let d = PDFDocument(data: data), let pg = d.page(at: page) else { return false }
        let mid = l.box.insetBy(dx: -l.box.width, dy: l.box.height * 0.3)
        let seen = (pg.selection(for: mid)?.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return seen.contains(was)
    }

    /// new words at `at` (where he tapped), along `dir` (the page's right as he sees it, so they're upright on a turned page)
    func addWords(page: Int, at: CGPoint, dir: CGVector, text: String, look: PdfEditLook, bold: Bool = false, italic: Bool = false) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let n = max(1e-6, hypot(dir.dx, dir.dy)), ux = Double(dir.dx / n), uy = Double(dir.dy / n), s = look.size
        let base = [Double(at.x) + uy * s * 0.8, Double(at.y) - ux * s * 0.8]
        let e: [String: Any] = ["page": page, "at": base, "dir": [ux, uy], "width": 0, "height": s, "size": s, "was": "", "text": text,
                                "family": look.family.rawValue, "bold": bold, "italic": italic, "color": Self.editRGB(look.color), "fresh": true]
        runEdit("Adding the words…", name: "Add words") { b in (try await PdfEngine.shared.pdf("words", [b, e]), "Words added to the page") }
    }

    func movePicture(_ p: PdfPicturePick, to box: CGRect) {
        let to: [Double] = [Double(box.minX), Double(box.minY), Double(box.maxX), Double(box.maxY)]
        let ch: [String: Any] = ["kind": "move", "to": to]
        runEdit("Moving the picture…", name: "Move picture") { b in (try await PdfEngine.shared.pdf("picture", [b, p.page, p.n, ch]), "Picture moved") }
    }

    func deletePicture(_ p: PdfPicturePick) {
        pickedPicture = nil
        runEdit("Taking the picture out…", name: "Delete picture") { b in
            (try await PdfEngine.shared.pdf("picture", [b, p.page, p.n, ["kind": "delete"] as [String: Any]]), "Picture taken out")
        }
    }

    func swapPicture(_ p: PdfPicturePick, with data: Data) {
        guard let jpeg = PdfEditPics.jpeg(data) else { notice = "That isn't a picture Nexus can read"; return }
        pickedPicture = nil
        let ch: [String: Any] = ["kind": "swap", "data": jpeg.data.base64EncodedString(), "png": false]
        runEdit("Swapping the picture…", name: "Swap picture") { b in (try await PdfEngine.shared.pdf("picture", [b, p.page, p.n, ch]), "Picture swapped") }
    }

    /// a picture put into the page itself (not a mark), its middle at the page's middle as he sees it, 200 points across at most
    func addPicture(page i: Int, _ data: Data) {
        guard let jpeg = PdfEditPics.jpeg(data), let page = doc?.page(at: i) else { notice = "That isn't a picture Nexus can read"; return }
        let c = page.bounds(for: .cropBox)
        let turned = page.rotation % 180 != 0
        let w = min(200, (turned ? c.height : c.width) * 0.6), h = w * jpeg.size.height / max(1, jpeg.size.width)
        let bw = turned ? h : w, bh = turned ? w : h
        let box: [Double] = [Double(c.midX - bw / 2), Double(c.midY - bh / 2), Double(c.midX + bw / 2), Double(c.midY + bh / 2)]
        let img = jpeg.data.base64EncodedString()
        runEdit("Putting the picture in…", name: "Add picture") { b in (try await PdfEngine.shared.pdf("putPicture", [b, i, img, false, box]), "Picture added to the page") }
    }

    // MARK: links (PDFKit's own)

    static func isLink(_ a: PDFAnnotation) -> Bool { a.type == "Link" }

    /// a link made (old nil), changed, or taken out (to nil): to a web address or a page (from 0)
    func setLink(page i: Int, old: PDFAnnotation?, rect: CGRect, url: String?, toPage: Int?) {
        guard !held({ $0.setLink(page: i, old: old, rect: rect, url: url, toPage: toPage) }) else { return }
        let made = old == nil
        pages(made ? "Add link" : (url == nil && toPage == nil ? "Take out link" : "Change link")) { d in
            guard let p = d.page(at: i) else { return }
            // (`old` was pressed on the pages shown, which may be a copy with some layers hidden)
            if let old { p.removeAnnotation(self.standing(old)) }
            guard url != nil || toPage != nil else { return }
            let a = PDFAnnotation(bounds: rect, forType: .link, withProperties: nil)
            let b = PDFBorder()
            b.lineWidth = 0
            a.border = b
            if let url {
                let t = url.trimmingCharacters(in: .whitespaces)
                a.url = URL(string: t.range(of: #"^[a-zA-Z][\w+.-]*:"#, options: .regularExpression) != nil ? t : "https://" + t)
            } else if let k = toPage, let target = d.page(at: max(0, min(d.pageCount - 1, k))) {
                a.destination = PDFDestination(page: target, at: CGPoint(x: 0, y: target.bounds(for: .mediaBox).maxY))
            }
            p.addAnnotation(a)
        }
        notice = url == nil && toPage == nil ? "Link taken out" : made ? "Link made" : "Link changed"
    }

    // MARK: colours as the engine takes them

    static func editRGB(_ hex: String) -> [Double] {
        let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard h.count == 6, let v = Int(h, radix: 16) else { return [0, 0, 0] }
        return [Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255]
    }
    static func editHex(_ c: [Double]) -> String {
        guard c.count == 3 else { return "#000000" }
        return String(format: "#%02x%02x%02x", Int((c[0] * 255).rounded()), Int((c[1] * 255).rounded()), Int((c[2] * 255).rounded()))
    }
}

/// The colour a line of words is printed in: the page drawn small where the line is, and the pixel least like the paper.
enum PdfEditColour {
    static func of(line l: PdfEditLine, page: PDFPage?) -> [Double] {
        guard let page, let ref = page.pageRef else { return [0, 0, 0] }
        let r = l.box
        let k: CGFloat = 3
        let w = Int(r.width * k), h = Int(r.height * k)
        guard w > 0, h > 0, w * h < 4_000_000,
              let cx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [0, 0, 0] }
        cx.setFillColor(UIColor.white.cgColor)
        cx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        cx.scaleBy(x: k, y: k)
        cx.translateBy(x: -r.minX, y: -r.minY)
        cx.drawPDFPage(ref)
        guard let data = cx.data?.assumingMemoryBound(to: UInt8.self) else { return [0, 0, 0] }
        let bg = (Int(data[0]), Int(data[1]), Int(data[2]))
        var best = 0, at = 0
        var i = 0
        while i < w * h * 4 {
            let s = abs(Int(data[i]) - bg.0) + abs(Int(data[i + 1]) - bg.1) + abs(Int(data[i + 2]) - bg.2)
            if s > best { best = s; at = i }
            i += 4
        }
        if best < 60 { return [0, 0, 0] }
        return [Double(data[at]) / 255, Double(data[at + 1]) / 255, Double(data[at + 2]) / 255]
    }
}

/// A picture as a JPEG a PDF can hold, upright and at most 1600 points across (a phone photo stays light in the PDF).
enum PdfEditPics {
    static func jpeg(_ data: Data) -> (data: Data, size: CGSize)? {
        guard let ui = UIImage(data: data), ui.size.width > 0, ui.size.height > 0 else { return nil }
        return jpeg(ui)
    }
    static func jpeg(_ ui: UIImage) -> (data: Data, size: CGSize)? {
        let k = min(1, 1600 / max(ui.size.width, ui.size.height))
        let size = CGSize(width: (ui.size.width * k).rounded(), height: (ui.size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 1
        format.preferredRange = .standard
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            ui.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let d = small.jpegData(compressionQuality: 0.88) else { return nil }
        return (d, size)
    }
}

/// What Edit shows over the pages: each line of words and picture faintly framed, the picked picture with its corners, the links
/// (with Links). It takes only the touches that are its own (the picked picture, a link, and anywhere while Add words or New link
/// waits for its tap or drag), so the pages scroll as ever; a tap on a line or a picture comes from the canvas (`tap(at:)`).
final class PdfEditOverlay: UIView {
    weak var tab: PdfTab?
    weak var pdf: PDFView?
    var ask: ((PdfAsk) -> Void)?

    private lazy var ownTap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
    private lazy var ownPan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
    /// a drag in progress: the picked picture (moved, or sized by a corner) or a new link's box, in page space
    private var drag: (page: PDFPage, from: CGPoint, box: CGRect, corner: Int?, now: CGRect)?
    private var newLink: (page: PDFPage, from: CGPoint, now: CGPoint)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        ownPan.maximumNumberOfTouches = 1
        addGestureRecognizer(ownTap)
        addGestureRecognizer(ownPan)
        accessibilityIdentifier = "pdf-edit-layer"
    }

    required init?(coder: NSCoder) { nil }

    /// a line or picture VoiceOver (and the UI tests) can find and press: the press goes where a tap there would
    private final class Spot: UIAccessibilityElement {
        var press: (() -> Void)?
        override func accessibilityActivate() -> Bool {
            press?()
            return press != nil
        }
    }

    /// the elements handed out, kept (and reused) so they live as long as the accessibility tree reads them: made fresh on each
    /// read, they were gone before XCUITest asked their frame and words (run 5: four lines with no frame, no id)
    private var spots: [String: Spot] = [:]
    private func spot(_ key: String) -> Spot {
        if let s = spots[key] { return s }
        let s = Spot(accessibilityContainer: self)
        spots[key] = s
        return s
    }

    /// the visible pages' lines ("pdf-edit-line", their words) and pictures ("pdf-edit-picture") once read
    override var accessibilityElements: [Any]? {
        get {
            guard let t = tab, t.tool == .edit else { return [] }
            var out: [Any] = []
            if t.editKind == .links {
                for (page, i) in visible {
                    for (k, a) in page.annotations.enumerated() where PdfTab.isLink(a) {
                        let e = spot("\(t.revision)-\(i)-link-\(k)")
                        e.accessibilityLabel = a.url?.absoluteString ?? "Link"
                        e.accessibilityHint = "Change this link"
                        e.accessibilityIdentifier = "pdf-edit-link"
                        e.accessibilityTraits = .button
                        e.accessibilityFrameInContainerSpace = onScreen(a.bounds, page).insetBy(dx: -2, dy: -2)
                        e.press = { [weak self] in self?.ask?(.link(page: i, existing: a, rect: a.bounds)) }
                        out.append(e)
                    }
                }
                return out
            }
            for (page, i) in visible {
                guard let info = t.editPage(i) else { continue }
                for l in info.lines {
                    let e = spot("\(t.revision)-\(i)-line-\(l.id)")
                    e.accessibilityLabel = l.text.isEmpty ? "Line \(l.id + 1)" : l.text
                    e.accessibilityHint = "Change these words"
                    e.accessibilityIdentifier = "pdf-edit-line"
                    e.accessibilityTraits = .button
                    e.accessibilityFrameInContainerSpace = onScreen(l.box, page).insetBy(dx: -2, dy: -2)
                    e.press = { [weak self] in self?.ask?(.editWords(page: i, line: l)) }
                    out.append(e)
                }
                for p in info.pictures {
                    let e = spot("\(t.revision)-\(i)-picture-\(p.n)")
                    e.accessibilityLabel = "Picture \(p.n + 1)"
                    e.accessibilityIdentifier = "pdf-edit-picture"
                    e.accessibilityTraits = .button
                    e.accessibilityFrameInContainerSpace = onScreen(p.box, page)
                    e.press = { [weak self] in
                        t.pickedPicture = PdfPicturePick(page: i, n: p.n)
                        self?.setNeedsDisplay()
                    }
                    out.append(e)
                }
            }
            // only this revision's are kept
            let now = "\(t.revision)-"
            spots = spots.filter { $0.key.hasPrefix(now) }
            return out
        }
        set {}
    }

    private var visible: [(PDFPage, Int)] {
        guard let pdf, let d = tab?.doc else { return [] }
        return pdf.visiblePages.map { ($0, d.index(for: $0)) }
    }
    private func onScreen(_ r: CGRect, _ page: PDFPage) -> CGRect {
        guard let pdf else { return .zero }
        return convert(pdf.convert(r, from: page), from: pdf)
    }
    private func onPage(_ v: CGPoint, _ page: PDFPage) -> CGPoint {
        guard let pdf else { return .zero }
        return pdf.convert(convert(v, to: pdf), to: page)
    }
    private func pageAt(_ v: CGPoint) -> (PDFPage, Int)? {
        guard let pdf, let d = tab?.doc, let p = pdf.page(for: convert(v, to: pdf), nearest: true) else { return nil }
        return (p, d.index(for: p))
    }

    private func pickedBox() -> (PDFPage, CGRect)? {
        guard let t = tab, let pick = t.pickedPicture, let page = t.doc?.page(at: pick.page),
              let pic = t.editPage(pick.page)?.pictures.first(where: { $0.n == pick.n }) else { return nil }
        return (page, pic.box)
    }
    private func corners(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, let t = tab, t.tool == .edit, t.busy == nil else { return nil }
        if t.editAdding { return self }
        if t.editKind == .links {
            for (page, _) in visible {
                for a in page.annotations where PdfTab.isLink(a) && onScreen(a.bounds, page).insetBy(dx: -4, dy: -4).contains(point) { return self }
            }
            return nil
        }
        if let (page, box) = pickedBox() {
            let r = onScreen(box, page)
            if r.insetBy(dx: -18, dy: -18).contains(point) { return self }
        }
        return nil
    }

    /// a tap the canvas passed on (Edit, Words and pictures): a line opens to change, a picture is picked
    func tap(at v: CGPoint) {
        guard let t = tab, t.editKind == .content, let (page, i) = pageAt(v), let info = t.editPage(i) else { return }
        let pt = onPage(v, page)
        if let l = info.lines.first(where: { $0.box.insetBy(dx: -2, dy: -2).contains(pt) }) {
            t.pickedPicture = nil
            ask?(.editWords(page: i, line: l))
        } else if let p = info.pictures.last(where: { $0.box.contains(pt) }) {
            t.pickedPicture = PdfPicturePick(page: i, n: p.n)
        } else {
            t.pickedPicture = nil
        }
        setNeedsDisplay()
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let t = tab, let (page, i) = pageAt(g.location(in: self)) else { return }
        let v = g.location(in: self)
        let pt = onPage(v, page)
        if t.editAdding {
            if t.editKind == .content {
                // the page's right as he sees it, so the words are upright on a turned page
                let right = onPage(CGPoint(x: v.x + 10, y: v.y), page)
                t.editAdding = false
                ask?(.addWords(page: i, at: pt, dir: CGVector(dx: right.x - pt.x, dy: right.y - pt.y)))
            }
            return
        }
        if t.editKind == .links {
            if let a = page.annotations.last(where: { PdfTab.isLink($0) && $0.bounds.insetBy(dx: -4, dy: -4).contains(pt) }) {
                ask?(.link(page: i, existing: a, rect: a.bounds))
            }
            return
        }
        tap(at: v)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard let t = tab else { return }
        let v = g.location(in: self)
        switch g.state {
        case .began:
            if t.editKind == .links || t.editAdding {
                guard t.editKind == .links, let (page, _) = pageAt(v) else { return }
                let p = onPage(v, page)
                newLink = (page, p, p)
            } else if let (page, box) = pickedBox() {
                let r = onScreen(box, page)
                let corner = corners(r).firstIndex { hypot($0.x - v.x, $0.y - v.y) < 26 }
                drag = (page, onPage(v, page), box, corner, box)
            }
        case .changed:
            if var l = newLink { l.now = onPage(v, l.page); newLink = l }
            if var d = drag {
                let p = onPage(v, d.page)
                let dx = p.x - d.from.x, dy = p.y - d.from.y
                d.now = Self.moved(d.box, by: CGVector(dx: dx, dy: dy), corner: d.corner)
                drag = d
            }
            setNeedsDisplay()
        case .ended:
            if let l = newLink, let d = t.doc {
                let r = CGRect(x: min(l.from.x, l.now.x), y: min(l.from.y, l.now.y), width: abs(l.now.x - l.from.x), height: abs(l.now.y - l.from.y))
                newLink = nil
                t.editAdding = false
                if r.width > 6 && r.height > 6 { ask?(.link(page: d.index(for: l.page), existing: nil, rect: r)) }
            }
            if let d = drag, let pick = t.pickedPicture {
                drag = nil
                if d.now != d.box { t.movePicture(pick, to: d.now) }
            }
            setNeedsDisplay()
        default:
            newLink = nil
            drag = nil
            setNeedsDisplay()
        }
    }

    /// a box moved, or sized by one corner (the opposite one stays, the picture keeps its shape)
    static func moved(_ b: CGRect, by d: CGVector, corner: Int?) -> CGRect {
        guard let c = corner else { return b.offsetBy(dx: d.dx, dy: d.dy) }
        let cx = c % 2 == 1 ? b.maxX : b.minX, cy = c >= 2 ? b.maxY : b.minY
        let fx = c % 2 == 1 ? b.minX : b.maxX, fy = c >= 2 ? b.minY : b.maxY
        let kx: CGFloat = abs(cx + d.dx - fx) / max(1, abs(cx - fx))
        let ky: CGFloat = abs(cy + d.dy - fy) / max(1, abs(cy - fy))
        let k: CGFloat = max(0.05, max(kx, ky))
        let nx: CGFloat = fx + (cx - fx) * k
        let ny: CGFloat = fy + (cy - fy) * k
        return CGRect(x: min(nx, fx), y: min(ny, fy), width: abs(nx - fx), height: abs(ny - fy))
    }

    override func draw(_ rect: CGRect) {
        guard let t = tab, t.tool == .edit, let cx = UIGraphicsGetCurrentContext() else { return }
        let accent = Kit.ui.accent
        for (page, i) in visible {
            if t.editKind == .links {
                for a in page.annotations where PdfTab.isLink(a) {
                    let r = onScreen(a.bounds, page)
                    cx.setFillColor(accent.withAlphaComponent(0.12).cgColor)
                    cx.fill(r)
                    cx.setStrokeColor(accent.cgColor)
                    cx.setLineWidth(1.5)
                    cx.stroke(r)
                }
                continue
            }
            guard let info = t.editPage(i) else {
                // read once (a draw while it is being read asks nothing more), drawn again when it is in
                if !t.editLoading.contains(i) {
                    Task { @MainActor [weak self] in if await t.loadEdit(i) { self?.setNeedsDisplay() } }
                }
                continue
            }
            cx.setLineWidth(1)
            cx.setStrokeColor(accent.withAlphaComponent(0.35).cgColor)
            for l in info.lines { cx.stroke(onScreen(l.box, page).insetBy(dx: -1.5, dy: -1.5)) }
            cx.setLineDash(phase: 0, lengths: [4, 3])
            for p in info.pictures where !(t.pickedPicture == PdfPicturePick(page: i, n: p.n)) { cx.stroke(onScreen(p.box, page)) }
            cx.setLineDash(phase: 0, lengths: [])
        }
        if t.editKind == .content, let (page, box) = pickedBox() {
            let r = onScreen(drag?.now ?? box, page)
            cx.setStrokeColor(accent.cgColor)
            cx.setLineWidth(2)
            cx.stroke(r)
            cx.setFillColor(UIColor.white.cgColor)
            for c in corners(r) {
                let dot = CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)
                cx.fillEllipse(in: dot)
                cx.strokeEllipse(in: dot)
            }
        }
        if let l = newLink {
            let r = CGRect(x: min(l.from.x, l.now.x), y: min(l.from.y, l.now.y), width: abs(l.now.x - l.from.x), height: abs(l.now.y - l.from.y))
            let s = onScreen(r, l.page)
            cx.setFillColor(accent.withAlphaComponent(0.15).cgColor)
            cx.fill(s)
            cx.setStrokeColor(accent.cgColor)
            cx.setLineWidth(1.5)
            cx.stroke(s)
        }
    }
}
