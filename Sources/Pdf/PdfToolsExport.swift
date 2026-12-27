import Foundation
import PDFKit
import UIKit

/// Nexus PDF's Export on the iPad and iPhone (the laptop's backend pdfexport.rs): the PDF's text as Word, Excel, plain text,
/// Markdown or a web page, and its pages as pictures. Headings are the lines in letters well above the usual size.
enum PdfTExport: String, CaseIterable, Identifiable {
    case word, excel, text, markdown, web, pictures

    var id: String { rawValue }
    var title: String {
        switch self {
        case .word: return "Word"
        case .excel: return "Excel"
        case .text: return "Plain text"
        case .markdown: return "Markdown"
        case .web: return "Web page"
        case .pictures: return "Pictures of the pages"
        }
    }
    var ext: String {
        switch self {
        case .word: return "docx"
        case .excel: return "xlsx"
        case .text: return "txt"
        case .markdown: return "md"
        case .web: return "html"
        case .pictures: return ""
        }
    }
    var icon: String {
        switch self {
        case .word: return "doc.richtext"
        case .excel: return "tablecells"
        case .text: return "doc.plaintext"
        case .markdown: return "number"
        case .web: return "globe"
        case .pictures: return "photo.on.rectangle"
        }
    }

    /// the files it makes of a PDF called `name`
    func files(_ d: PDFDocument, name: String) -> [(String, Data)] {
        switch self {
        case .word: return [(name + ".docx", Self.word(d))]
        case .excel: return [(name + ".xlsx", Self.excel(d))]
        case .text: return [(name + ".txt", Self.text(d))]
        case .markdown: return [(name + ".md", Self.markdown(d))]
        case .web: return [(name + ".html", Self.web(d, title: name))]
        case .pictures: return Self.pictures(d)
        }
    }

    /// a block of the PDF's text: a heading, or a paragraph of lines run together
    enum Block {
        case heading(String), para(String), pageBreak
    }

    static func blocks(_ doc: PDFDocument) -> [Block] {
        var pages: [[PdfTWork.Line]] = []
        for i in 0..<doc.pageCount { if let p = doc.page(at: i) { pages.append(PdfTWork.lines(p)) } }
        let sizes = pages.flatMap { $0 }.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.size).sorted()
        let median = sizes.isEmpty ? 12 : sizes[sizes.count / 2]
        var out: [Block] = []
        for (k, lines) in pages.enumerated() {
            if k > 0 { out.append(.pageBreak) }
            var para = ""
            func flush() {
                let t = para.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { out.append(.para(t)) }
                para = ""
            }
            for l in lines {
                let t = l.text.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { flush(); continue }
                if l.size >= median * 1.3 && t.count < 120 {
                    flush()
                    out.append(.heading(t))
                } else if para.hasSuffix("-") {
                    para = String(para.dropLast()) + t
                } else {
                    para += para.isEmpty ? t : " " + t
                }
            }
            flush()
        }
        return out
    }

    // MARK: writers

    static func text(_ doc: PDFDocument) -> Data {
        Data(PdfTWork.plainText(doc).utf8)
    }

    static func markdown(_ doc: PDFDocument) -> Data {
        var out: [String] = []
        for b in blocks(doc) {
            switch b {
            case .heading(let t): out.append("## " + t)
            case .para(let t): out.append(t)
            case .pageBreak: out.append("---")
            }
        }
        return Data(out.joined(separator: "\n\n").utf8)
    }

    static func web(_ doc: PDFDocument, title: String) -> Data {
        var body = ""
        for b in blocks(doc) {
            switch b {
            case .heading(let t): body += "<h2>\(esc(t))</h2>\n"
            case .para(let t): body += "<p>\(esc(t))</p>\n"
            case .pageBreak: body += "<hr>\n"
            }
        }
        let page = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>\(esc(title))</title><style>body{font-family:-apple-system,Segoe UI,sans-serif;max-width:46em;margin:2em auto;line-height:1.5;padding:0 1em}</style></head><body>\n\(body)</body></html>\n"
        return Data(page.utf8)
    }

    static func word(_ doc: PDFDocument) -> Data {
        var body = ""
        for b in blocks(doc) {
            switch b {
            case .heading(let t):
                body += "<w:p><w:r><w:rPr><w:b/><w:sz w:val=\"32\"/></w:rPr><w:t xml:space=\"preserve\">\(esc(t))</w:t></w:r></w:p>"
            case .para(let t):
                body += "<w:p><w:r><w:t xml:space=\"preserve\">\(esc(t))</w:t></w:r></w:p>"
            case .pageBreak:
                body += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>"
            }
        }
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        let types = head + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>"
        let rels = head + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"
        let document = head + "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>\(body)<w:sectPr/></w:body></w:document>"
        return PdfTZip.make([("[Content_Types].xml", Data(types.utf8)), ("_rels/.rels", Data(rels.utf8)), ("word/document.xml", Data(document.utf8))])
    }

    /// One sheet a page; each line a row, its cells where the text has wide gaps (or tabs); numbers stay numbers.
    static func excel(_ doc: PDFDocument) -> Data {
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let relNs = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        var files: [(String, Data)] = []
        var overrides = "", sheets = "", wbRels = ""
        let count = max(doc.pageCount, 1)
        for k in 0..<count {
            var rows = ""
            var r = 0
            for line in (doc.page(at: k)?.string ?? "").components(separatedBy: .newlines) {
                let cells = cellsOf(line)
                if cells.isEmpty { continue }
                r += 1
                var row = "<row r=\"\(r)\">"
                for (c, v) in cells.enumerated() {
                    let ref = column(c) + String(r)
                    if let n = number(v) {
                        row += "<c r=\"\(ref)\"><v>\(n)</v></c>"
                    } else {
                        row += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(esc(v))</t></is></c>"
                    }
                }
                rows += row + "</row>"
            }
            let n = k + 1
            files.append(("xl/worksheets/sheet\(n).xml", Data((head + "<worksheet xmlns=\"\(ns)\"><sheetData>\(rows)</sheetData></worksheet>").utf8)))
            overrides += "<Override PartName=\"/xl/worksheets/sheet\(n).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
            sheets += "<sheet name=\"Page \(n)\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>"
            wbRels += "<Relationship Id=\"rId\(n)\" Type=\"\(relNs)/worksheet\" Target=\"worksheets/sheet\(n).xml\"/>"
        }
        let types = head + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>\(overrides)</Types>"
        let rels = head + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"\(relNs)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"
        let workbook = head + "<workbook xmlns=\"\(ns)\" xmlns:r=\"\(relNs)\"><sheets>\(sheets)</sheets></workbook>"
        let wb = head + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(wbRels)</Relationships>"
        files = [("[Content_Types].xml", Data(types.utf8)), ("_rels/.rels", Data(rels.utf8)), ("xl/workbook.xml", Data(workbook.utf8)),
                 ("xl/_rels/workbook.xml.rels", Data(wb.utf8))] + files
        return PdfTZip.make(files)
    }

    /// a line's cells: split at tabs or at three or more spaces
    static func cellsOf(_ line: String) -> [String] {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return [] }
        let re = try? NSRegularExpression(pattern: "\\t+| {3,}")
        let ns = t as NSString
        var out: [String] = []
        var at = 0
        for m in re?.matches(in: t, range: NSRange(location: 0, length: ns.length)) ?? [] {
            out.append(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            at = m.range.location + m.range.length
        }
        out.append(ns.substring(from: at))
        return out.filter { !$0.isEmpty }
    }

    /// "1,234.5", "12%", "-3" as a number Excel keeps; anything else nil
    static func number(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        var percent = false
        if t.hasSuffix("%") { percent = true; t.removeLast() }
        guard !t.isEmpty, t.count < 16, let d = Double(t), d.isFinite else { return nil }
        let v = percent ? d / 100 : d
        return v == v.rounded() && abs(v) < 1e15 ? String(Int64(v)) : String(v)
    }

    static func column(_ i: Int) -> String {
        var n = i + 1, s = ""
        while n > 0 {
            let r = (n - 1) % 26
            s = String(UnicodeScalar(UInt8(65 + r))) + s
            n = (n - 1) / 26
        }
        return s
    }

    /// each page as a PNG, twice the page's size
    static func pictures(_ doc: PDFDocument) -> [(String, Data)] {
        var out: [(String, Data)] = []
        for i in 0..<doc.pageCount {
            guard let p = doc.page(at: i) else { continue }
            let b = p.bounds(for: .cropBox)
            let turned = p.rotation % 180 != 0
            let size = CGSize(width: (turned ? b.height : b.width) * 2, height: (turned ? b.width : b.height) * 2)
            if let png = p.thumbnail(of: size, for: .cropBox).pngData() { out.append((String(format: "Page %03d.png", i + 1), png)) }
        }
        return out
    }

    static func esc(_ s: String) -> String {
        var o = ""
        for ch in s.unicodeScalars {
            switch ch {
            case "&": o += "&amp;"
            case "<": o += "&lt;"
            case ">": o += "&gt;"
            case "\"": o += "&quot;"
            default:
                // XML 1.0 refuses most control characters
                if ch.value < 0x20 && ch != "\t" && ch != "\n" && ch != "\r" { continue }
                o.unicodeScalars.append(ch)
            }
        }
        return o
    }
}

/// A plain zip (stored, not squeezed): what Word and Excel files are inside. Enough for the few small parts an export writes.
enum PdfTZip {
    static func make(_ files: [(String, Data)]) -> Data {
        var out = Data(), central = Data()
        for (name, data) in files {
            let nameBytes = Data(name.utf8)
            let crc = crc32(data)
            let offset = UInt32(out.count)
            out.le32(0x0403_4b50); out.le16(20); out.le16(0x0800); out.le16(0); out.le16(0); out.le16(0x21)
            out.le32(crc); out.le32(UInt32(data.count)); out.le32(UInt32(data.count)); out.le16(UInt16(nameBytes.count)); out.le16(0)
            out.append(nameBytes)
            out.append(data)
            central.le32(0x0201_4b50); central.le16(20); central.le16(20); central.le16(0x0800); central.le16(0); central.le16(0); central.le16(0x21)
            central.le32(crc); central.le32(UInt32(data.count)); central.le32(UInt32(data.count)); central.le16(UInt16(nameBytes.count))
            central.le16(0); central.le16(0); central.le16(0); central.le16(0); central.le32(0); central.le32(offset)
            central.append(nameBytes)
        }
        let at = UInt32(out.count)
        out.append(central)
        out.le32(0x0605_4b50); out.le16(0); out.le16(0); out.le16(UInt16(files.count)); out.le16(UInt16(files.count))
        out.le32(UInt32(central.count)); out.le32(at); out.le16(0)
        return out
    }

    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in d { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { for k in 0..<4 { append(UInt8((v >> (8 * UInt32(k))) & 0xFF)) } }
}
