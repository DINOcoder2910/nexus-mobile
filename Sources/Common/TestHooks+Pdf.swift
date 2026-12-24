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
        UserDefaults.standard.removeObject(forKey: "pdfMindMaps") // (PdfKeptMaps: a map kept by an earlier test starts with its own folds)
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
        if pdfEditCheck {
            let edit = store.folder.appendingPathComponent(pdfEditFile)
            try? FileManager.default.removeItem(at: PdfVersions.folder(for: edit))
            try? FolderAccess.writeData(edit, editSample())
            open = pdfEditFile
        }
        if pdfScanCheck {
            let scan = store.folder.appendingPathComponent(pdfScanFile)
            try? FileManager.default.removeItem(at: PdfVersions.folder(for: scan))
            try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("Drop/Scanned notes archive.pdf"))
            try? FolderAccess.writeData(scan, scanSample())
            open = pdfScanFile
        }
        if pdfLayersCheck {
            let plan = store.folder.appendingPathComponent(pdfLayersFile)
            try? FileManager.default.removeItem(at: PdfVersions.folder(for: plan))
            try? FolderAccess.writeData(plan, layersSample())
            open = pdfLayersFile
        }
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("Drop/Kinetics worksheet copy.pdf"))
        if pdfRequestCheck { pdfRequest(store) }
        store.didWrite(listChanged: true, touched: [pdfAppFile, pdfFormFile, pdfEditFile, pdfScanFile, pdfLayersFile])
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            NexusPdf.shared.open(path: open, root: store.folder)
        }
    }

    /// `-NexusTestPdfScan` with it (UITests/PdfSignedTests): two crooked scans on greyish paper, then a page with real words
    nonisolated static var pdfScanCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPdfScan") }
    nonisolated static let pdfScanFile = "Drop/Scanned notes.pdf"

    static func scanSample() -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842), fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 1240, height: 1754), format: fmt).jpegData(withCompressionQuality: 0.8) { c in
            let cg = c.cgContext
            cg.setFillColor(UIColor(red: 0.85, green: 0.82, blue: 0.74, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: 1240, height: 1754))
            cg.translateBy(x: 620, y: 877)
            cg.rotate(by: 3 * .pi / 180)
            cg.translateBy(x: -620, y: -877)
            for k in 0..<22 {
                ("The rate constant depends on temperature, line \(k + 1)" as NSString)
                    .draw(at: CGPoint(x: 150, y: 170 + 62 * CGFloat(k)), withAttributes: [.font: UIFont.systemFont(ofSize: 32), .foregroundColor: UIColor.darkGray])
            }
        }
        let scan = UIImage(data: photo)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { c in
            for _ in 0..<2 {
                c.beginPage()
                scan?.draw(in: page)
            }
            c.beginPage()
            ("An ordinary page with real words on it, which is no scan and stays as it is." as NSString)
                .draw(in: CGRect(x: 56, y: 60, width: 483, height: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: UIColor.black])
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

    /// `-NexusTestPdfLayers` with it (UITests/PdfSheetsTests): two pages with the layers Rooms (blue, shown) and Wiring (a big red
    /// block, hidden to start with) opened instead
    nonisolated static var pdfLayersCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPdfLayers") }
    nonisolated static let pdfLayersFile = "Drop/Floor plan.pdf"

    static func layersSample() -> Data {
        func page(_ title: String) -> String {
            "BT /F1 24 Tf 60 770 Td (\(title)) Tj ET\n/OC /Rooms BDC 0.1 0.3 0.9 rg 60 640 200 80 re f EMC\n/OC /Wires BDC 0.9 0.05 0.05 rg 60 400 475 220 re f EMC\n"
        }
        func stream(_ s: String) -> String { "<< /Length \(s.utf8.count) >>\nstream\n\(s)endstream" }
        let uses = "/Resources << /Font << /F1 7 0 R >> /Properties << /Rooms 8 0 R /Wires 9 0 R >> >>"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R /OCProperties << /OCGs [8 0 R 9 0 R] /D << /Order [8 0 R 9 0 R] /ON [8 0 R] /OFF [9 0 R] >> >> >>",
            "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] \(uses) /Contents 5 0 R >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] \(uses) /Contents 6 0 R >>",
            stream(page("Floor plan")),
            stream(page("Upstairs")),
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Type /OCG /Name (Rooms) >>",
            "<< /Type /OCG /Name (Wiring) >>",
        ]
        var text = "%PDF-1.5\n", at: [Int] = []
        for (k, o) in objects.enumerated() {
            at.append(text.utf8.count)
            text += "\(k + 1) 0 obj\n\(o)\nendobj\n"
        }
        let xref = text.utf8.count
        text += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for a in at { text += String(format: "%010d 00000 n \n", a) }
        text += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(text.utf8)
    }

    /// `-NexusTestPdfEdit` with it (UITests/PdfEditTests): a page with lines of words, a picture and a link opened instead, for Edit
    /// (change words, move the picture, the link), the Pages tools and Make a PDF
    nonisolated static var pdfEditCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPdfEdit") }
    nonisolated static let pdfEditFile = "Drop/Trip notes.pdf"

    /// everything in the page's top 420 points so it shows without scrolling: a heading at 50, lines at 100 and 140, a picture
    /// from 190 to 310 (x 56 to 256), a link on the words at 350
    static func editSample() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            c.beginPage()
            let body: [NSAttributedString.Key: Any] = [.font: UIFont(name: "Helvetica", size: 16) ?? UIFont.systemFont(ofSize: 16), .foregroundColor: UIColor.black]
            ("Field trip notes" as NSString).draw(at: CGPoint(x: 56, y: 50), withAttributes: [.font: UIFont(name: "Helvetica-Bold", size: 24) ?? UIFont.boldSystemFont(ofSize: 24), .foregroundColor: UIColor.black])
            ("Meet at the gate at 8:30" as NSString).draw(at: CGPoint(x: 56, y: 100), withAttributes: body)
            ("Bring water and a hat" as NSString).draw(at: CGPoint(x: 56, y: 140), withAttributes: body)
            let pic = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 120)).image { r in
                UIColor(red: 0.2, green: 0.55, blue: 0.85, alpha: 1).setFill()
                r.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
                UIColor(red: 0.98, green: 0.8, blue: 0.2, alpha: 1).setFill()
                r.cgContext.fillEllipse(in: CGRect(x: 130, y: 16, width: 44, height: 44))
                UIColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1).setFill()
                r.fill(CGRect(x: 0, y: 84, width: 200, height: 36))
            }
            pic.draw(in: CGRect(x: 56, y: 190, width: 200, height: 120))
            ("Open the trip page" as NSString).draw(at: CGPoint(x: 56, y: 350), withAttributes: [.font: UIFont(name: "Helvetica", size: 16) ?? UIFont.systemFont(ofSize: 16), .foregroundColor: UIColor.systemBlue])
            if let u = URL(string: "https://example.com/trip") { UIGraphicsSetPDFContextURLForRect(u, CGRect(x: 56, y: 350, width: 150, height: 20)) }
        }
    }
}
