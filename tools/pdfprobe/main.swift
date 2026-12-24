// What PDFKit writes of a PDF with layers (temporary, Dec 24)
import Foundation
import PDFKit

func layersSample() -> Data {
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

/// the file without its streams' bytes
func skeleton(_ d: Data) -> String {
    var s = String(decoding: d, as: Unicode.ASCII.self)
    while let a = s.range(of: "stream\n"), let b = s.range(of: "endstream", range: a.upperBound..<s.endIndex) { s.replaceSubrange(a.lowerBound..<b.upperBound, with: "<STREAM>") }
    return s
}
func contents(_ d: Data) {
    guard let doc = PDFDocument(data: d) else { print("unreadable"); return }
    for i in 0..<doc.pageCount {
        guard let p = doc.page(at: i)?.pageRef, let dict = p.dictionary else { continue }
        var st: CGPDFStreamRef?
        var arr: CGPDFArrayRef?
        if CGPDFDictionaryGetStream(dict, "Contents", &st), let st {
            var f = CGPDFDataFormat.raw
            if let c = CGPDFStreamCopyData(st, &f) { print("page \(i):", String(decoding: c as Data, as: UTF8.self)) }
        } else if CGPDFDictionaryGetArray(dict, "Contents", &arr), let arr {
            for k in 0..<CGPDFArrayGetCount(arr) where CGPDFArrayGetStream(arr, k, &st) {
                var f = CGPDFDataFormat.raw
                if let st, let c = CGPDFStreamCopyData(st, &f) { print("page \(i) part \(k):", String(decoding: c as Data, as: UTF8.self)) }
            }
        }
    }
}
func show(_ title: String, _ d: Data?) {
    print("=== \(title)")
    guard let d else { print("nil"); return }
    print(skeleton(d))
    contents(d)
}
let src = layersSample()
show("as opened", PDFDocument(data: src)?.dataRepresentation())
let d = PDFDocument(data: src)!
let a = PDFAnnotation(bounds: CGRect(x: 100, y: 100, width: 80, height: 40), forType: .square, withProperties: nil)
d.page(at: 0)!.addAnnotation(a)
show("with a mark", d.dataRepresentation())
let once = PDFDocument(data: d.dataRepresentation()!)!
show("a second time", once.dataRepresentation())
