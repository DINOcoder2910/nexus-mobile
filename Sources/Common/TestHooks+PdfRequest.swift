import NexusCore
import PDFKit
import UIKit

/// `-NexusTestPdfRequest` with `-NexusTestPdfApp` and `-NexusTestMail` (UITests/PdfRequestTests): no requests to begin with, and in
/// the pretend mailbox whoever is sent a PDF to sign sends it back with a squiggle in each of their boxes.
extension TestHooks {
    nonisolated static var pdfRequestCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPdfRequest") }

    static func pdfRequest(_ store: NexusStore) {
        let fm = FileManager.default, root = store.folder
        try? fm.removeItem(at: root.appendingPathComponent(PdfRequest.folder))
        let drop = root.appendingPathComponent("Drop")
        for n in (try? fm.contentsOfDirectory(atPath: drop.path)) ?? [] where n.hasPrefix("Kinetics worksheet ") { try? fm.removeItem(at: drop.appendingPathComponent(n)) }
        MailFake.signs = { to, f in
            let theirs = PdfRequest.all(root: root).flatMap(\.people).first { $0.email == to.lowercased() && $0.signs }
            guard let p = theirs, let data = Data(base64Encoded: f.data), let doc = PDFDocument(data: data) else { return nil }
            for b in p.boxes {
                let r = b.rect
                let on = CGRect(x: r[0], y: r[1], width: r[2] - r[0], height: r[3] - r[1]).insetBy(dx: 4, dy: 3)
                let ink = PDFAnnotation(bounds: on, forType: .ink, withProperties: nil)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 2, y: 2))
                for k in 1...6 { path.addLine(to: CGPoint(x: on.width * CGFloat(k) / 6 - 2, y: k % 2 == 0 ? 2 : on.height - 2)) }
                path.lineWidth = 2
                ink.color = .blue
                ink.add(path)
                doc.page(at: b.page)?.addAnnotation(ink)
            }
            return doc.dataRepresentation().map { MailBox.File(name: f.name, type: f.type, data: $0) }
        }
    }
}
