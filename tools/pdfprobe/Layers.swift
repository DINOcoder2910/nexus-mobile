import Foundation
import PDFKit
/// A PDF with layers that pages on screen, or on their way into a file, came from.
struct PdfSource {
    let ref: CGPDFDocument
    let data: Data

    /// nil when it has no layers (PDFKit's own writer does then) or a password (what is in it can't be taken over as it stands)
    init?(_ doc: PDFDocument, _ data: Data) {
        guard PdfLayerList.has(doc), !doc.isEncrypted, let ref = doc.documentRef else { return nil }
        self.ref = ref
        self.data = data
    }
}

/// PDFs with layers as files. PDFKit writes a PDF by drawing its pages anew, which loses the layers, and what is on a hidden one with
/// them, so these are put together from the PDFs their pages came from (NexusCore's PdfWhole).
enum PdfLayerList {
    static func has(_ d: PDFDocument?) -> Bool {
        guard let c = d?.documentRef?.catalog else { return false }
        var o: CGPDFDictionaryRef?
        return CGPDFDictionaryGetDictionary(c, "OCProperties", &o)
    }

    /// `doc` as a file, with the layers of the PDFs in `from`. `saved`: what PDFKit made of it, when that has been added to.
    /// `own`: it is the first of them, changed (its bookmarks and the like stay), not a new PDF. `clean`: see PdfWhole.
    static func data(_ doc: PDFDocument, from: [PdfSource], saved: Data? = nil, own: Bool = true, clean: Bool = false) -> Data? {
        guard let made = saved ?? doc.dataRepresentation() else { return nil }
        guard !from.isEmpty else { return made }
        let pages = (0..<doc.pageCount).map { i -> PdfWhole.Page in
            let p = doc.page(at: i), ref = p?.pageRef, home = ref?.document
            let file = home.flatMap { h in from.firstIndex { $0.ref === h } }
            return PdfWhole.Page(from: file.map { ($0, (ref?.pageNumber ?? 1) - 1) }, turn: p?.rotation ?? 0)
        }
        return PdfWhole.write([UInt8](made), pages: pages, files: from.map { [UInt8]($0.data) }, own: own ? 0 : nil, clean: clean).map { Data($0) } ?? made
    }
}

