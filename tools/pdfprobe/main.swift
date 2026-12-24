// Does PdfWhole put a PDF with layers together from what PDFKit gives? (temporary, Dec 24)
import Foundation
import PDFKit
let plan = Data(base64Encoded: "JVBERi0xLjUKJb/3ov4KMSAwIG9iago8PCAvVHlwZSAvT2JqU3RtIC9MZW5ndGggNTIzIC9GaWx0ZXIgL0ZsYXRlRGVjb2RlIC9OIDEyIC9GaXJzdCA3NSA+PgpzdHJlYW0KeJytU02Pm0AMvfdX+BguHYaPBKrVSgkVbdVtE7Hs7mHVwxSmdFRgEEyq9N/XYyAJVY6VEhLbz37m2fbABR88n0MAXsQhBJ97sAY/CGADfhxDBMGGQwxhFAN3YY0gziHyQkBgHKDTR7+7eXN3B2xb9DrVfQPWeL+FFfso698Wmf9ApspBb0bBVLeG/hBgjcEM7u/th6VK1uUAr5bHur+Rd58cet3J3ig5jOXpuU9TRIYTkO37UvboCMgRLvI/DLcDR1OrFotil9bLDqJCyx+N/E8ngSXCiFpXiKfXTPQRu/eAfVbUaETYeG5izBnLTBlfRSNhlWndDM4MwI6W4RfVq7a6Fd+JQZJiJJc0qhDAHo/fDQEtnM9ZBJvSziKn/CIx+0dHamrShWEL6A4v4xjH2rba0ERcipwHg0q0RrYY41OBL7JUYqdPCLbYMA4hCjwLPYgekbOumRz0sS+QbHMttBXtovJcO/zvtbf06o/AnrJP42P105hueMeYPImmq+XbQjcO6bXT01JZUqJLrBRk2pVLJr2QtzAYWbv2IMDDL/cJcp7Ug2p/ze2QqHM/t28lxbGwNMeME7Y/rdkVjaXw7K8XLGheVFlJXJYcVnaznCUle4aVrktnuc3cHl4/GHvPRPMgroxpI+dTWWS62L4cbEvjBWAdczWU+axyZWpc8qduMAKJiP4vF5srjgplbmRzdHJlYW0KZW5kb2JqCjE0IDAgb2JqCjw8IC9MZW5ndGggMTE4IC9GaWx0ZXIgL0ZsYXRlRGVjb2RlID4+CnN0cmVhbQp4nE3LsQrCMBRA0d2vuKMu5jWmjV0b200EeeAs2IpSjcT/ByNBcLh3O51ihgrr0IlG8F7QC8thjjHxms/PFXqn14U5BMwxxsebbheQdZXb5FrS9UsbJ1gRtkIamej3oaDTLY0/1OakLivMZeJ8jbV/7gPVbiNqCmVuZHN0cmVhbQplbmRvYmoKMTUgMCBvYmoKPDwgL0xlbmd0aCAxMTcgL0ZpbHRlciAvRmxhdGVEZWNvZGUgPj4Kc3RyZWFtCnicTcuxCsIwFEDR3a+4oy7mNaaNXRvrJoI8cRZspYJUEv8fI0FwuHc7nWL2FdahI43gvaA3ludXel+nmFbog14X5hgwp3l+JrpdQNZVbpNrifcvbJxgRdgKcWCkP4SCLlMcfqjNSV1WmMvE+Rpr/9wHkU0i+AplbmRzdHJlYW0KZW5kb2JqCjE2IDAgb2JqCjw8IC9UeXBlIC9YUmVmIC9MZW5ndGggMzcgL0ZpbHRlciAvRmxhdGVEZWNvZGUgL0RlY29kZVBhcm1zIDw8IC9Db2x1bW5zIDQgL1ByZWRpY3RvciAxMiA+PiAvVyBbIDEgMiAxIF0gL1Jvb3QgMiAwIFIgL1NpemUgMTcgL0lEIFs8ZjhkYWQ5NTQ1MWFkNmIwMDFjODdjZWZhMDViZGM3MjE+PGY4ZGFkOTU0NTFhZDZiMDAxYzg3Y2VmYTA1YmRjNzIxPl0gPj4Kc3RyZWFtCnicY2IAAiZGBn4Q8YmBCchjJIP4z1T/lYmBcT/IgH0MAHaCBSQKZW5kc3RyZWFtCmVuZG9iagpzdGFydHhyZWYKMTAyMQolJUVPRgo=")!
func out(_ name: String, _ d: Data?) { print("FILE", name, d?.base64EncodedString() ?? "nil") }
func home(_ d: PDFDocument, _ from: [PDFDocument]) {
    for i in 0..<d.pageCount { let r = d.page(at: i)?.pageRef; print("  page", i, "number", r?.pageNumber ?? -1, "of", from.firstIndex { $0.documentRef === r?.document } ?? -1) }
}
func note(_ d: PDFDocument, _ i: Int) {
    let a = PDFAnnotation(bounds: CGRect(x: 300, y: 300, width: 50, height: 40), forType: .square, withProperties: nil)
    a.color = .init(red: 0, green: 0.7, blue: 0, alpha: 1)
    d.page(at: i)!.addAnnotation(a)
}
let d = PDFDocument(data: plan)!, s = PdfSource(d, plan)!
print("same document each time:", d.documentRef === s.ref)
home(d, [d])
note(d, 1)
d.page(at: 0)!.annotations.first { $0.type == "Widget" }?.widgetStringValue = "new words"
let one = PdfLayerList.data(d, from: [s])
out("marks", one)
out("pdfkit", d.dataRepresentation())
// turned, moved, copied, a blank one, one taken out
d.page(at: 0)!.rotation = 90
let p = d.page(at: 0)!
d.removePage(at: 0); d.insert(p, at: 1)
print("moved"); home(d, [d]); print("still the same document:", d.documentRef === s.ref)
d.insert(d.page(at: 0)!.copy() as! PDFPage, at: 1)
d.insert(PDFPage(), at: 3)
print("copied, blank"); home(d, [d]); print("still the same document:", d.documentRef === s.ref)
out("moved", PdfLayerList.data(d, from: [s]))
d.removePage(at: 3); d.removePage(at: 2)
out("less", PdfLayerList.data(d, from: [s]))
// two put together
let a = PDFDocument(data: plan)!, b = PDFDocument(data: one ?? plan)!, j = PDFDocument()
for x in [a, b] { for i in 0..<x.pageCount { j.insert(x.page(at: i)!.copy() as! PDFPage, at: j.pageCount) } }
print("joined"); home(j, [a, b])
out("joined", PdfLayerList.data(j, from: [PdfSource(a, plan)!, PdfSource(b, one ?? plan)!], own: false))
// again from what was written, cleaned
let c = PDFDocument(data: one ?? plan)!
note(c, 0)
c.documentAttributes = [:]
out("clean", PdfLayerList.data(c, from: [PdfSource(c, one ?? plan)!], own: false, clean: true))
_ = (a, b)
