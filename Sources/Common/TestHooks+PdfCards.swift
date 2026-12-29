import NexusCore
import PDFKit
import UIKit

/// `-NexusTestPdfCards` (UITests/PdfCardsPadTests, PdfCardsPhoneTests): sample data, "Redox notes" in Drop/ (three pages, a yellow
/// highlight on the first, a green one over two lines on the second, a pink one on the third) opened in Nexus PDF, and an empty board
/// "Redox map". No cards from it to begin with.
extension TestHooks {
    nonisolated static var pdfCardsCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPdfCards") }
    nonisolated static let pdfCardsFile = "Drop/Redox notes.pdf"

    static func pdfCards(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let fm = FileManager.default, root = store.folder
        let url = root.appendingPathComponent(pdfCardsFile)
        try? fm.removeItem(at: PdfVersions.folder(for: url))
        let brain = root.appendingPathComponent(Brain.dir)
        for n in (try? fm.contentsOfDirectory(atPath: brain.path)) ?? [] where n.hasSuffix(".md") {
            let f = brain.appendingPathComponent(n)
            if let t = try? String(contentsOf: f, encoding: .utf8), t.contains("Redox notes.pdf") { try? fm.removeItem(at: f) }
        }
        let book = Notebook.list(root).first?.path ?? BoardFormat.notebooks + "/Chemistry"
        let board = root.appendingPathComponent(book).appendingPathComponent("Redox map.board")
        try? fm.removeItem(at: board)
        try? FolderAccess.write(board.appendingPathComponent("board.json"), BoardFormat.boardJSON())
        try? FolderAccess.writeData(url, redoxNotes())
        SharedBackend.shared.changed(["brain/", book + "/Redox map.board/", pdfCardsFile])
        store.didWrite(listChanged: true, touched: [pdfCardsFile, book + "/Redox map.board/board.json"])
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            NexusPdf.shared.open(path: pdfCardsFile, root: root)
        }
    }

    private static func redoxNotes() -> Data {
        let pages: [[String]] = [
            ["Redox notes", "Oxidation is the loss of electrons.", "Reduction is the gain of electrons, so the two always happen together."],
            ["Electrochemical cells", "The anode is where oxidation happens, and the electrons it gives up", "travel through the wire to the cathode.", "A salt bridge keeps both solutions neutral."],
            ["Oxidation states", "The oxidation states in a neutral compound add up to zero.", "Oxygen is nearly always -2; in peroxides it is -1."],
        ]
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            for page in pages {
                c.beginPage()
                var y: CGFloat = 60
                for (k, l) in page.enumerated() {
                    let font: UIFont = k == 0 ? UIFont.boldSystemFont(ofSize: 22) : UIFont.systemFont(ofSize: 14)
                    (l as NSString).draw(at: CGPoint(x: 56, y: y), withAttributes: [.font: font, .foregroundColor: UIColor.black])
                    y += k == 0 ? 44 : 22
                }
            }
        }
        guard let doc = PDFDocument(data: data) else { return data }
        let marks: [(page: Int, lines: [String], color: String, day: Double)] = [
            (0, ["Oxidation is the loss of electrons."], "#ffd54f", 1_766_000_000),
            (1, ["The anode is where oxidation happens, and the electrons it gives up", "travel through the wire to the cathode."], "#81c784", 1_766_000_060),
            (2, ["The oxidation states in a neutral compound add up to zero."], "#f48fb1", 1_766_000_120),
        ]
        for m in marks {
            guard let p = doc.page(at: m.page), let text = p.string else { continue }
            for l in m.lines {
                guard let r = PdfHighlight.range(of: l, in: text), let sel = p.selection(for: r) else { continue }
                let a = PDFAnnotation(bounds: sel.bounds(for: p), forType: .highlight, withProperties: nil)
                a.color = PdfMarkAnnotation.ui(m.color).withAlphaComponent(0.5)
                a.modificationDate = Date(timeIntervalSince1970: m.day)
                p.addAnnotation(a)
            }
        }
        return doc.dataRepresentation() ?? data
    }
}
