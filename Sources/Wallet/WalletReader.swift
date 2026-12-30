import SwiftUI
import PDFKit
import Vision
import NexusCore

/// Something that may be a pass, from wherever it came: a picture, a PDF, a .pkpass.
struct WalletThing: Sendable {
    var name: String
    /// a UTI, where it is known
    var type: String?
    var data: Data
}

/// What was read in it: a form for each pass, for him to check and save.
struct WalletPasses: Sendable {
    var kind = "pass"
    var forms: [WalletForm]
    /// the originals; `WalletShot.form` says which form each goes with
    var shots: [WalletShot]
    /// what was read and what is missing, in words
    var note: String?
}

/// Reads travel passes on this device, while the Wallet is locked too. It writes nothing and logs nothing.
enum WalletReader {
    /// nil: it isn't a pass.
    static func read(_ things: [WalletThing]) async -> WalletPasses? {
        let r = await Task.detached(priority: .userInitiated) { look(things.compactMap { WalletShot.of($0.data) }) }.value
        guard !r.forms.isEmpty else { return nil }
        return WalletPasses(forms: r.forms, shots: r.shots, note: WalletReading.note(r.forms))
    }

    struct Looked: Sendable {
        var forms: [WalletForm] = []
        /// those given, a PDF of several passes cut into theirs; `form` counts in `forms`
        var shots: [WalletShot] = []
        /// a code that says nothing by itself, to be kept with what he types
        var code: WalletCodeSeen?
        /// a PDF with a password on it
        var shut = false
    }

    /// Takes a moment: not on the main thread. `seen`: what the live camera made of the code, should its photo be too blurred for it.
    nonisolated static func look(_ shots: [WalletShot], seen: WalletCodeSeen? = nil) -> Looked {
        var out = Looked()
        var sheets: [WalletSheet] = []
        /// which shot and page each sheet is
        var from: [(shot: Int, page: Int)] = []
        var whole: [Int: [WalletForm]] = [:]
        for (i, s) in shots.enumerated() {
            autoreleasepool {
                switch s.type {
                case WalletShot.pkpass: whole[i] = WalletPassFile.forms(s.bytes)
                case "application/pdf":
                    guard let d = PDFDocument(data: s.bytes) else { return }
                    if d.isLocked { out.shut = true; return }
                    for p in 0..<min(d.pageCount, most) {
                        autoreleasepool {
                            guard let page = d.page(at: p) else { return }
                            sheets.append(sheet(page))
                            from.append((i, p))
                        }
                    }
                default:
                    guard let cg = UIImage(data: s.bytes)?.cgImage else { return }
                    sheets.append(sheet(cg))
                    from.append((i, 0))
                }
            }
        }
        if let seen, let last = sheets.indices.last, !sheets[last].codes.contains(where: { $0.text == seen.text }), sheets[last].codes.isEmpty { sheets[last].codes = [seen] }

        let read = WalletReading.passes(sheets)
        out.code = sheets.lazy.compactMap(\.codes.first).first
        // which forms each shot has, and on which pages
        var homes: [Int: [(form: Int, page: Int)]] = [:]
        for r in read {
            homes[from[r.sheet].shot, default: []].append((out.forms.count, from[r.sheet].page))
            out.forms.append(r.form)
        }
        for i in shots.indices {
            for f in whole[i] ?? [] {
                homes[i, default: []].append((out.forms.count, 0))
                out.forms.append(f)
            }
        }
        for (i, s) in shots.enumerated() {
            let mine = homes[i] ?? []
            if mine.count > 1, s.type == "application/pdf", let cut = cut(s, mine) { out.shots += cut; continue }
            var s = s
            s.form = mine.first?.form ?? 0
            out.shots.append(s)
        }
        return out
    }

    /// A booking's PDF may run on for pages of small print.
    private static let most = 12

    /// Several passes in one PDF: each keeps its own page. nil: they all stand on one, which stays with the first.
    private nonisolated static func cut(_ s: WalletShot, _ mine: [(form: Int, page: Int)]) -> [WalletShot]? {
        guard Set(mine.map(\.page)).count == mine.count, let d = PDFDocument(data: s.bytes) else { return nil }
        var out: [WalletShot] = []
        for m in mine {
            guard let p = d.page(at: m.page)?.copy() as? PDFPage else { return nil }
            let one = PDFDocument()
            one.insert(p, at: 0)
            guard let bytes = one.dataRepresentation() else { return nil }
            out.append(WalletShot(form: m.form, type: s.type, bytes: bytes, small: nil))
        }
        return out
    }

    // MARK: a page

    private nonisolated static func sheet(_ page: PDFPage) -> WalletSheet {
        let words = written(page)
        guard let cg = drawn(page) else { return WalletSheet(words: words) }
        return WalletSheet(words: words.count < 4 ? seen(cg) : words, codes: WalletBarcode.all(cg))
    }
    private nonisolated static func sheet(_ cg: CGImage) -> WalletSheet { WalletSheet(words: seen(cg), codes: WalletBarcode.all(cg)) }

    /// The PDF's own words with where they stand; none for a scan, or for a page that is turned.
    private nonisolated static func written(_ page: PDFPage) -> [WalletWord] {
        guard page.rotation == 0, let text = page.string, !text.isEmpty else { return [] }
        let box = page.bounds(for: .cropBox)
        guard box.width > 0, box.height > 0 else { return [] }
        var out: [WalletWord] = []
        let ns = text as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines]) { line, range, _, stop in
            guard let line else { return }
            var at = range.location
            for part in line.split(separator: " ", omittingEmptySubsequences: false) {
                let n = (String(part) as NSString).length
                defer { at += n + 1 }
                guard n > 0, let b = page.selection(for: NSRange(location: at, length: n))?.bounds(for: page), b.width > 0, b.height > 0 else { continue }
                out.append(WalletWord(text: String(part), x: Double((b.minX - box.minX) / box.width), y: Double((box.maxY - b.maxY) / box.height),
                                      width: Double(b.width / box.width), height: Double(b.height / box.height)))
            }
            if out.count > 4000 { stop.pointee = true }
        }
        return WalletSheet.runs(out, aspect: Double(box.width / box.height))
    }

    /// Big enough for the bars of a small code on a whole A4. Drawn here, since a thumbnail comes at the screen's own scale on top.
    private nonisolated static func drawn(_ page: PDFPage) -> CGImage? {
        let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
        guard box.width > 0, box.height > 0 else { return nil }
        let k = 3000 / max(box.width, box.height)
        let size = CGSize(width: ((turned ? box.height : box.width) * k).rounded(), height: ((turned ? box.width : box.height) * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            c.cgContext.translateBy(x: 0, y: size.height)
            c.cgContext.scaleBy(x: k, y: -k)
            page.draw(with: .cropBox, to: c.cgContext)
        }.cgImage
    }

    /// The words in a picture. Japanese only where the first look finds no pass: it reads Latin letters a little worse.
    private nonisolated static func seen(_ cg: CGImage) -> [WalletWord] {
        let first = words(cg, ["en-US"])
        if !WalletReading.passes([WalletSheet(words: first)]).isEmpty { return first }
        let second = words(cg, ["ja-JP", "en-US"])
        return WalletReading.passes([WalletSheet(words: second)]).isEmpty ? first : second
    }
    private nonisolated static func words(_ cg: CGImage, _ languages: [String]) -> [WalletWord] {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        // (it would make words of a seat or a booking code)
        r.usesLanguageCorrection = false
        r.recognitionLanguages = languages
        try? VNImageRequestHandler(cgImage: cg, orientation: .up).perform([r])
        return (r.results ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return WalletWord(text: t, x: Double(b.minX), y: Double(1 - b.maxY), width: Double(b.width), height: Double(b.height))
        }
    }
}
