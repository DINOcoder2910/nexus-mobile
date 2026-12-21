import NexusCore
import PDFKit
import UIKit

/// `-NexusTestPdfApp` (UITests/PdfAppTests): sample data, then a three-page worksheet in Drop/ with a comment the laptop made on it
/// (a Text annotation carrying /NM nexus:… and /NexusMark, as nexus desktop/src/pdf/markpdf.ts writes it, with one reply), opened
/// in Nexus PDF. Written fresh each launch, and Nexus PDF's lately list and earlier copies of it cleared.
extension TestHooks {
    nonisolated static var pdfAppCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPdfApp") }
    nonisolated static let pdfAppFile = "Drop/Kinetics worksheet.pdf"

    static func pdfApp(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let url = store.folder.appendingPathComponent(pdfAppFile)
        try? FileManager.default.removeItem(at: PdfVersions.folder(for: url))
        UserDefaults.standard.removeObject(forKey: PdfRecents.key)
        let lines = [
            ["Kinetics worksheet", "1. Define the rate constant k and give its units for a second-order reaction.",
             "2. Sketch a Maxwell-Boltzmann distribution at two temperatures.", "3. Explain why a catalyst increases the rate.",
             "4. The rate doubles when [A] doubles: what is the order in A?"],
            ["Page two", "5. Calculate the activation energy from the Arrhenius plot.", "6. State the rate-determining step.",
             "7. Draw the energy profile for a two-step mechanism."],
            ["Page three", "8. Suggest how to follow the rate of this reaction.", "9. Units of the rate constant for a first-order reaction."],
        ]
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            for page in lines {
                c.beginPage()
                var y: CGFloat = 60
                for (k, l) in page.enumerated() {
                    let font = k == 0 ? UIFont.boldSystemFont(ofSize: 22) : UIFont.systemFont(ofSize: 14)
                    (l as NSString).draw(in: CGRect(x: 56, y: y, width: 483, height: 60), withAttributes: [.font: font, .foregroundColor: UIColor.black])
                    y += k == 0 ? 44 : 38
                }
            }
        }
        var out = data
        if let doc = PDFDocument(data: data), let first = doc.page(at: 0) {
            let laptop = ##"{"id":"lap00001","page":0,"kind":"note","color":"#ffd54a","fill":null,"width":1,"opacity":1,"rect":[500,740,522,762],"text":"Check the units here","author":"Ali","at":1766263000000,"mod":1766263000000,"replies":[{"id":"r1","author":"Ali","at":1766263001000,"text":"Fixed on the laptop"}]}"##
            let a = PDFAnnotation(bounds: CGRect(x: 500, y: 740, width: 22, height: 22), forType: .text, withProperties: nil)
            a.contents = "Check the units here"
            a.setValue("nexus:lap00001", forAnnotationKey: .name)
            a.setValue(laptop, forAnnotationKey: PDFAnnotationKey(rawValue: PdfMark.marker))
            first.addAnnotation(a)
            out = doc.dataRepresentation() ?? data
            // PDFKit doesn't write an annotation's own keys: put them in as the laptop's pdf-lib does
            let b = a.bounds
            if let stamped = PdfAnnots.stamp([UInt8](out), marks: [PdfAnnots.Mark(page: 0, rect: [b.minX, b.minY, b.maxX, b.maxY], nm: "nexus:lap00001", json: laptop)]) {
                out = Data(stamped)
            }
        }
        try? FolderAccess.writeData(url, out)
        var open = pdfAppFile
        if pdfFormCheck {
            let form = store.folder.appendingPathComponent(pdfFormFile)
            try? FileManager.default.removeItem(at: PdfVersions.folder(for: form))
            try? FolderAccess.writeData(form, tripForm())
            open = pdfFormFile
        }
        store.didWrite(listChanged: true, touched: [pdfAppFile, pdfFormFile])
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            NexusPdf.shared.open(path: open, root: store.folder)
        }
    }

    /// `-NexusTestPdfForm` with it: a paper form with no fields in it yet (lines to write on, boxes, a square to tick) opened instead,
    /// for Prepare form's Find fields, a sum, filling it in and its data
    nonisolated static var pdfFormCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPdfForm") }
    nonisolated static let pdfFormFile = "Drop/Trip form.pdf"

    /// the form's page, everything in its top 330 points so it shows without scrolling
    static func tripForm() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            c.beginPage()
            let cx = c.cgContext
            let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: UIColor.black]
            ("School trip form" as NSString).draw(at: CGPoint(x: 56, y: 40), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22), .foregroundColor: UIColor.black])
            cx.setStrokeColor(UIColor.black.cgColor)
            cx.setLineWidth(1)
            func line(_ x1: CGFloat, _ x2: CGFloat, _ y: CGFloat) { cx.move(to: CGPoint(x: x1, y: y)); cx.addLine(to: CGPoint(x: x2, y: y)); cx.strokePath() }
            ("Name:" as NSString).draw(at: CGPoint(x: 56, y: 96), withAttributes: body)
            line(110, 330, 112)
            ("Date of the trip:" as NSString).draw(at: CGPoint(x: 56, y: 136), withAttributes: body)
            line(170, 330, 152)
            for (k, label) in ["Cost 1:", "Cost 2:", "Total:"].enumerated() {
                let y = CGFloat(180 + k * 40)
                (label as NSString).draw(at: CGPoint(x: 56, y: y + 4), withAttributes: body)
                cx.stroke(CGRect(x: 180, y: y, width: 150, height: 26))
            }
            cx.stroke(CGRect(x: 56, y: 304, width: 12, height: 12))
            ("I have permission" as NSString).draw(at: CGPoint(x: 76, y: 301), withAttributes: body)
        }
    }
}
