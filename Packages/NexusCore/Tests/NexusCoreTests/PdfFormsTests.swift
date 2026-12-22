import XCTest
@testable import NexusCore

/// Nexus PDF's forms (round 6): the same answers as the laptop's forms.ts.
final class PdfFormsTests: XCTestCase {
    func testScriptsAcrobatWritesAndReadsBack() {
        let num = PdfForms.formatJs(.number(dec: 2, sep: 0, cur: "$"))
        XCTAssertEqual(num.F, "AFNumber_Format(2, 0, 0, 0, \"$\", true);")
        XCTAssertEqual(PdfForms.parseFormat(num.F), .number(dec: 2, sep: 0, cur: "$"))
        XCTAssertEqual(PdfForms.parseFormat(PdfForms.formatJs(.percent(dec: 1)).F), .percent(dec: 1))
        XCTAssertEqual(PdfForms.parseFormat(PdfForms.formatJs(.date("d mmm yyyy")).F), .date("d mmm yyyy"))
        XCTAssertEqual(PdfForms.parseFormat("AFDate_Format(2);"), .date("mm/dd/yy"))
        XCTAssertNil(PdfForms.parseFormat("event.value = 1;"))
        let calc = PdfField.Calc(op: .SUM, of: ["Price 1", "Price \"2\""])
        XCTAssertEqual(PdfForms.calcJs(calc), #"AFSimple_Calculate("SUM", new Array("Price 1", "Price \"2\""));"#)
        XCTAssertEqual(PdfForms.parseCalc(PdfForms.calcJs(calc)), calc)
        XCTAssertEqual(PdfForms.parseCalc(#"AFSimple_Calculate("AVG", "a, b");"#), PdfField.Calc(op: .AVG, of: ["a", "b"]))
        XCTAssertEqual(PdfForms.parseCalc(#"AFSimple_Calculate("MAX", ['x', 'y']);"#), PdfField.Calc(op: .MAX, of: ["x", "y"]))
    }

    func testNamesAndOrder() {
        XCTAssertEqual(PdfForms.labelName("1. Full name (as on passport):"), "Full name")
        XCTAssertEqual(PdfForms.labelName("☐ I agree"), "I agree")
        XCTAssertEqual(PdfForms.freeName("Text", used: ["Text1"], numbered: true), "Text2")
        XCTAssertEqual(PdfForms.freeName("Name", used: []), "Name")
        let a = PdfField(kind: .text, name: "", page: 0, rect: [0, 0, 10, 10]), b = PdfField(kind: .check, name: "", page: 0, rect: [0, 0, 10, 10])
        var c = PdfField(kind: .text, name: "Name", page: 0, rect: [0, 0, 10, 10])
        XCTAssertEqual(PdfForms.nameAll([a, b, c], keep: []).map(\.name), ["Text1", "Check Box1", "Name"])
        c.name = "Total"; c.calc = .init(op: .SUM, of: ["Sub", "Tax"])
        var sub = PdfField(kind: .text, name: "Sub", page: 0, rect: [0, 0, 1, 1]); sub.calc = .init(op: .SUM, of: ["A", "B"])
        var tax = PdfField(kind: .text, name: "Tax", page: 0, rect: [0, 0, 1, 1]); tax.calc = .init(op: .PRD, of: ["Sub", "Rate"])
        XCTAssertEqual(PdfForms.calcOrder([c, tax, sub]), ["Sub", "Tax", "Total"])
        let date = PdfField(kind: .date, name: "When", page: 0, rect: [0, 0, 1, 1])
        XCTAssertEqual(PdfForms.script(date).F, "AFDate_FormatEx(\"dd/mm/yyyy\");")
        XCTAssertNil(PdfForms.script(date).C)
    }

    func testFillingIn() {
        let c = PdfField.Calc(op: .SUM, of: ["Item"])
        XCTAssertEqual(PdfForms.calculate(c, values: ["Item.0": "$1,200.50", "Item.1": "3", "Other": "9"]), 1203.5)
        XCTAssertEqual(PdfForms.calculate(.init(op: .AVG, of: ["a", "b"]), values: ["a": "2", "b": ""]), 1)
        XCTAssertEqual(PdfForms.calculate(.init(op: .MIN, of: ["a", "b"]), values: ["a": "2", "b": "-4"]), -4)
        XCTAssertEqual(PdfForms.number("1.234,5", sep: 2), 1234.5)
        XCTAssertEqual(PdfForms.value(1203.5, .number(dec: 2, sep: 0, cur: "$")), "1203.50")
        XCTAssertEqual(PdfForms.shown(1203.5, .number(dec: 2, sep: 0, cur: "$")), "$1,203.50")
        XCTAssertEqual(PdfForms.shown(1234567, .number(dec: 0, sep: 2, cur: "")), "1.234.567")
        XCTAssertEqual(PdfForms.shown(0.25, .percent(dec: 0)), "25%")
        XCTAssertEqual(PdfForms.date(year: 2027, month: 5, day: 3, "dd/mm/yyyy"), "03/05/2027")
        XCTAssertEqual(PdfForms.date(year: 2027, month: 5, day: 3, "mmmm d, yyyy"), "May 3, 2027")
        XCTAssertEqual(PdfForms.date(year: 2027, month: 12, day: 25, "d mmm yyyy"), "25 Dec 2027")
    }

    func testDataFilesOutAndIn() throws {
        let vals: [PdfForms.FieldValue] = [
            .init(name: "Name", kind: .text, value: .one("Ali \"K\" & co")),
            .init(name: "Item.0", kind: .text, value: .one("3")),
            .init(name: "Agree", kind: .check, value: .one("Yes")),
            .init(name: "Pick", kind: .list, value: .many(["A", "C"])),
            .init(name: "Note", kind: .text, value: .one("Ünïcode, line")),
        ]
        for kind in PdfForms.DataKind.allCases {
            let file = PdfForms.dataFile(kind, vals, pdfName: "form.pdf")
            let back = try PdfForms.readDataFile(file)
            XCTAssertEqual(back["Name"]?.first, "Ali \"K\" & co", "\(kind)")
            XCTAssertEqual(back["Item.0"]?.first, "3", "\(kind)")
            XCTAssertEqual(back["Agree"]?.first, "Yes", "\(kind)")
            XCTAssertEqual(back["Note"]?.first, "Ünïcode, line", "\(kind)")
            if kind == .csv { XCTAssertEqual(back["Pick"]?.first, "A; C") } else { XCTAssertEqual(back["Pick"], .many(["A", "C"]), "\(kind)") }
        }
        let xfdf = PdfForms.dataFile(.xfdf, vals, pdfName: "form.pdf")
        XCTAssertTrue(xfdf.contains("<field name=\"Item\">\n      <field name=\"0\">"))
        XCTAssertEqual(try PdfForms.readDataFile("{\"Done\": true, \"N\": 4}")["Done"], .one("Yes"))
        XCTAssertEqual(try PdfForms.readDataFile("a\tb\n1\t2\n")["b"], .one("2"))
        XCTAssertThrowsError(try PdfForms.readDataFile("just words"))
    }

    /// a page 200 x 100 points drawn at 2 pixels a point: a box, a line with "Name:" beside it, a small square, and "Date ____"
    func testFindFields() {
        let S = 2.0, W = 400, H = 200
        var dark = [UInt8](repeating: 0, count: W * H)
        func hline(_ x1: Int, _ x2: Int, _ y: Int) { for x in x1...x2 { dark[y * W + x] = 1 } }
        func vline(_ x: Int, _ y1: Int, _ y2: Int) { for y in y1...y2 { dark[y * W + x] = 1 } }
        // the box: page x 20…120, y 70…90 (pixels 40…240, 20…60 from the top)
        hline(40, 240, 20); hline(40, 240, 60); vline(40, 20, 60); vline(240, 20, 60)
        // a line to write on at page y 40, x 60…160, with "Name:" to its left
        hline(120, 320, 120)
        // a small square, page 180…188 x 80…88
        hline(360, 376, 24); hline(360, 376, 40); vline(360, 24, 40); vline(376, 24, 40)
        let items = [
            PdfForms.Item(str: "Name:", x: 30, y: 41, w: 26, h: 9),
            PdfForms.Item(str: "Date ______", x: 20, y: 10, w: 55, h: 9),
            PdfForms.Item(str: "Paid", x: 190, y: 81, w: 18, h: 8),
        ]
        let found = PdfForms.findFields(.init(dark: dark, w: W, h: H, scale: S), items: items, page: 0, taken: [])
        let box = found.first { $0.kind == .text && $0.rect[1] > 65 }
        XCTAssertNotNil(box, "\(found)")
        XCTAssertEqual(box?.rect[0] ?? 0, 21, accuracy: 1.5)
        let line = found.first { $0.kind == .text && abs($0.rect[1] - 41) < 2 }
        XCTAssertEqual(line?.name, "Name")
        XCTAssertEqual(found.first { $0.kind == .check }?.name, "Paid")
        let date = found.first { $0.kind == .text && $0.rect[1] < 12 }
        XCTAssertEqual(date?.name, "Date")
        // a place a field already covers is left alone
        XCTAssertFalse(PdfForms.findFields(.init(dark: dark, w: W, h: H, scale: S), items: items, page: 0, taken: [[0, 60, 200, 100]]).contains { $0.rect[1] > 65 })
    }

    /// a small PDF the way PDFKit writes one: a text field and two radio buttons of one name, each a field of its own
    func samplePdf() -> [UInt8] {
        var s = "%PDF-1.4\n"
        s += "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n"
        s += "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n"
        s += "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Annots [4 0 R 5 0 R 6 0 R] >>\nendobj\n"
        s += "4 0 obj\n<< /Type /Annot /Subtype /Widget /FT /Tx /T (Total) /Rect [10 10 90 30] /AA << /Bl << /S /JavaScript /JS (1;) >> >> >>\nendobj\n"
        s += "5 0 obj\n<< /Type /Annot /Subtype /Widget /FT /Btn /Ff 49152 /T <FEFF005000ef0063006b> /AS /A /Rect [10 40 20 50] >>\nendobj\n"
        s += "6 0 obj\n<< /Type /Annot /Subtype /Widget /FT /Btn /Ff 49152 /T <FEFF005000ef0063006b> /AS /Off /Rect [30 40 40 50] >>\nendobj\n"
        let xref = s.utf8.count
        s += "xref\n0 7\n0000000000 65535 f\r\n"
        s += "trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Array(s.utf8)
    }

    func testPatchWritesScriptsOrderAndRadioGroups() throws {
        let pdf = samplePdf()
        var total = PdfField(kind: .text, name: "Total", page: 0, rect: [10, 10, 90, 30])
        total.format = .number(dec: 2, sep: 0, cur: "$")
        total.calc = .init(op: .SUM, of: ["A", "B"])
        let out = try XCTUnwrap(PdfFormPatch.apply(pdf, scripts: ["Total": PdfForms.script(total)], order: ["Total"]))
        XCTAssertTrue(out.starts(with: pdf), "an incremental update keeps the file as it was")
        let read = PdfFormPatch.read(out)
        XCTAssertEqual(read.order, ["Total"])
        XCTAssertEqual(PdfForms.parseCalc(read.scripts["Total"]?.C), total.calc)
        XCTAssertEqual(PdfForms.parseFormat(read.scripts["Total"]?.F), total.format)
        let f = try XCTUnwrap(PdfRawFile(out))
        // the form's own script (/Bl) stays
        XCTAssertNotNil(f.object(4)?.dict?["AA"]?.dict?["Bl"])
        // the two radio buttons are one group named Pïck, with the picked one's value
        let kid = try XCTUnwrap(f.object(5)?.dict)
        let parent = try XCTUnwrap(f.object(try XCTUnwrap(kid["Parent"]?.ref).0)?.dict)
        XCTAssertEqual(parent["T"]?.text, "Pïck")
        XCTAssertEqual(parent["V"]?.name, "A")
        XCTAssertEqual(parent["Kids"]?.array?.count, 2)
        XCTAssertNil(kid["T"])
        let form = try XCTUnwrap(f.resolve(f.object(1)?.dict?["AcroForm"])?.dict)
        XCTAssertEqual(form["Fields"]?.array?.count, 2)
        XCTAssertEqual(form["DA"]?.text, "/Helv 0 Tf 0 g")
        // done again with the same scripts, nothing changes
        XCTAssertNil(PdfFormPatch.apply(out, scripts: ["Total": PdfForms.script(total)], order: ["Total"]))
        // the scripts taken off
        let off = try XCTUnwrap(PdfFormPatch.apply(out, scripts: ["Total": .init()], order: []))
        XCTAssertNil(PdfFormPatch.read(off).scripts["Total"])
        XCTAssertEqual(PdfFormPatch.read(off).order, [])
    }

    func testObjectsReadAndWrite() {
        var p = PdfParser(Array("<< /A [1 2.5 (a\\(b\\)) <48 69>] /B#20C 3 0 R /D true /E null >>".utf8))
        let d = p.value()?.dict
        XCTAssertEqual(d?["A"]?.array?.count, 4)
        XCTAssertEqual(d?["A"]?.array?[2].text, "a(b)")
        XCTAssertEqual(d?["A"]?.array?[3].text, "Hi")
        XCTAssertEqual(d?["B C"]?.ref?.0, 3)
        XCTAssertEqual(d?["D"], .bool(true))
        let w = PdfObj.dict(d!).write()
        var q = PdfParser(Array(w.utf8))
        XCTAssertEqual(q.value()?.dict, d)
        XCTAssertEqual(PdfObj.num(2.5).write(), "2.5")
        XCTAssertEqual(PdfObj.text("é").write(), "<FEFF00E9>")
    }
}

/// Nexus marks' keys written onto and read from a PDF's own annotations, as PDFKit doesn't keep them.
final class PdfAnnotsTests: XCTestCase {
    func samplePdf() -> [UInt8] {
        var s = "%PDF-1.4\n"
        s += "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n"
        s += "2 0 obj\n<< /Type /Pages /Kids [3 0 R 7 0 R] /Count 2 >>\nendobj\n"
        s += "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Annots [4 0 R] >>\nendobj\n"
        s += "4 0 obj\n<< /Type /Annot /Subtype /Text /Rect [500.2 740 522 762.4] /Contents (Check) >>\nendobj\n"
        s += "7 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Annots 8 0 R >>\nendobj\n"
        s += "8 0 obj\n[9 0 R]\nendobj\n"
        s += "9 0 obj\n<< /Type /Annot /Subtype /Square /Rect [10 10 50 50] >>\nendobj\n"
        let xref = s.utf8.count
        s += "xref\n0 10\n0000000000 65535 f\r\ntrailer\n<< /Size 10 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Array(s.utf8)
    }

    func testStampsAndReadsMarksByPageAndBox() throws {
        let json = #"{"id":"lap00001","kind":"note","text":"Check — the units"}"#
        let marks = [PdfAnnots.Mark(page: 0, rect: [500, 740, 522, 762], nm: "nexus:lap00001", json: json),
                     PdfAnnots.Mark(page: 1, rect: [10, 10, 50, 50], nm: "nexus:sq", json: "{}")]
        let out = try XCTUnwrap(PdfAnnots.stamp(samplePdf(), marks: marks))
        let found = PdfAnnots.read(out)
        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(found[0].page, 0)
        XCTAssertEqual(found[0].nm, "nexus:lap00001")
        XCTAssertEqual(found[0].json, json)
        XCTAssertEqual(found[1].page, 1)
        XCTAssertEqual(found[1].nm, "nexus:sq")
        XCTAssertNil(PdfAnnots.stamp(out, marks: marks), "already there: nothing to write")
        XCTAssertNil(PdfAnnots.match(0, [100, 100, 120, 120], in: found, taken: []))
    }
}
