import XCTest
@testable import NexusCore

/// Nexus PDF's marks on the iPad (PdfMarks.swift) read and write the laptop's marks (nexus desktop/src/pdf/marks.ts), draw the
/// same way, and the picked-pages words read as Print or save reads them.
final class PdfMarksTests: XCTestCase {
    /// a comment with a reply as the laptop's markpdf.ts writes it into /NexusMark (fill null, numbers as Date.now())
    let laptopNote = ##"{"id":"k3j2h1g0","page":3,"kind":"note","color":"#ffd54f","fill":null,"width":1,"opacity":1,"rect":[100,700,120,720],"text":"Check this step","author":"Ali","at":1766263000000,"mod":1766263005000,"replies":[{"id":"r1","author":"Ali","at":1766263001000,"text":"Done"}]}"##

    func testReadsTheLaptopsMarkAndWritesItBack() throws {
        let m = try XCTUnwrap(PdfMark.from(json: laptopNote))
        XCTAssertEqual(m.kind, .note)
        XCTAssertEqual(m.rect, [100, 700, 120, 720])
        XCTAssertNil(m.fill)
        XCTAssertEqual(m.replies.map(\.text), ["Done"])
        XCTAssertEqual(m.mod, 1766263005000)
        XCTAssertEqual(m.pdfName, "nexus:k3j2h1g0")
        // written back: the same mark, with the keys the laptop reads (replies always there, even empty)
        let again = try XCTUnwrap(PdfMark.from(json: m.json))
        XCTAssertEqual(again, m)
        XCTAssertTrue(m.json.contains(#""replies":[{"#))
        XCTAssertTrue(m.json.contains(#""kind":"note""#))
        let bare = PdfMark(page: 0, kind: .ink, color: "#111111", pts: [0, 0, 10, 10])
        XCTAssertTrue(bare.json.contains(#""replies":[]"#), "the laptop's Mark always has replies")
    }

    func testAMarkWithKeysMissingStillReads() throws {
        let m = try XCTUnwrap(PdfMark.from(json: #"{"id":"a","kind":"rect","rect":[0,0,50,20]}"#))
        XCTAssertEqual(m.kind, .rect)
        XCTAssertEqual(m.width, 2)
        XCTAssertEqual(m.replies, [])
        XCTAssertNil(PdfMark.from(json: #"{"id":"a","kind":"hologram"}"#), "a kind Nexus doesn't know stays a plain annotation")
    }

    func testMeasurementsReadAtTheScale() {
        // 2.54 cm of page (72 points) at 1 cm = 1 m
        var d = PdfMark(page: 0, kind: .distance, color: "#d93025", width: 1, pts: [0, 0, 72, 0], scale: .init(page: 1, pageUnit: "cm", real: 1, unit: "m"))
        XCTAssertEqual(d.measureWords, "2.54 m")
        d.scale = .init(page: 1, pageUnit: "in", real: 10, unit: "ft")
        XCTAssertEqual(d.measureWords, "10 ft")
        let a = PdfMark(page: 0, kind: .area, color: "#d93025", width: 1, pts: [0, 0, 72, 0, 72, 72, 0, 72], scale: .init(page: 1, pageUnit: "in", real: 1, unit: "in"))
        XCTAssertEqual(a.measureWords, "1 in²")
        XCTAssertEqual(PdfMark.scaleWords(.init(page: 1, pageUnit: "cm", real: 2.5, unit: "m")), "1 cm = 2.5 m")
        XCTAssertEqual(PdfMark.nice(12.345), "12.3")
        XCTAssertEqual(PdfMark.nice(3.10), "3.1")
    }

    func testLooksAsTheLaptopDrawsThem() {
        let r = PdfMark(page: 0, kind: .rect, color: "#1a73e8", width: 2, rect: [10, 10, 110, 60])
        XCTAssertEqual(r.look.draws.count, 1)
        XCTAssertEqual(r.look.bbox, [7, 7, 113, 63], "the line's half width and a point round it, then grown by 1")
        let arrow = PdfMark(page: 0, kind: .arrow, color: "#000000", width: 2, pts: [0, 0, 100, 0])
        XCTAssertEqual(arrow.look.draws.count, 2, "the line and its head")
        let stamp = PdfMark.stampMark(PdfMark.stamps[0], page: 0, at: 200, 400)
        XCTAssertEqual(stamp.label, "APPROVED")
        XCTAssertEqual(stamp.look.texts.first?.text, "APPROVED")
        XCTAssertEqual((stamp.rect ?? [0, 0, 0, 0])[3] - (stamp.rect ?? [0, 0, 0, 0])[1], 28)
        let dated = PdfMark.stampMark(PdfMark.stamps.first { $0.id == "received" }!, page: 0, at: 200, 400)
        XCTAssertEqual(dated.look.texts.count, 2, "a dated stamp says who and when under its word")
        let pen = PdfMark(page: 0, kind: .ink, color: "#000000", width: 2, pts: [0, 0, 5, 5, 10, 10], press: [0.2, 0.5, 0.9])
        XCTAssertEqual(pen.look.draws.count, 2, "a pen with pressure is drawn piece by piece")
        let sig = PdfMark(page: 0, kind: .stamp, color: "#000000", rect: [0, 0, 120, 40], stamp: "signature", img: "data:image/png;base64,AAAA")
        XCTAssertEqual(sig.look.pic?.rect, [0, 0, 120, 40])
        XCTAssertEqual(sig.name, "Signature")
        let callout = PdfMark(page: 0, kind: .callout, color: "#d93025", width: 1, rect: [0, 0, 200, 60], pts: [300, 100], text: "Units?", size: 12)
        XCTAssertEqual(callout.look.texts.map(\.text), ["Units?"])
        XCTAssertEqual(PdfMark(page: 0, kind: .reply, color: "#000000").look.bbox, [0, 0, 0, 0])
    }

    func testMovingSizingAndHitting() {
        let r = PdfMark(page: 0, kind: .rect, color: "#000000", width: 2, rect: [10, 10, 110, 60])
        XCTAssertEqual(r.moved(5, -5).rect, [15, 5, 115, 55])
        XCTAssertEqual(r.resized(from: [10, 10, 110, 60], to: [10, 10, 210, 110]).rect, [10, 10, 210, 110])
        let line = PdfMark(page: 0, kind: .line, color: "#000000", width: 2, pts: [0, 0, 100, 0])
        XCTAssertTrue(line.hit(50, 3, slop: 4))
        XCTAssertFalse(line.hit(50, 30, slop: 4))
        XCTAssertTrue(r.hit(60, 30, slop: 0))
        XCTAssertTrue(PdfMark.inside(5, 5, [0, 0, 10, 0, 10, 10, 0, 10]))
        let s = PdfMark.smooth([0, 0, 0.1, 0.1, 10, 10, 20, 20, 30, 30, 40, 40], [0.5, 0.5, 0.5, 0.5, 0.5, 0.5])
        XCTAssertEqual(s.pts.count, 10, "a point closer than 0.6 to the last is dropped")
        XCTAssertEqual(Array(s.pts.prefix(2)), [0, 0], "the ends stay")
    }

    func testPickedPages() {
        XCTAssertEqual(PdfPageRange.pages("", count: 4), [0, 1, 2, 3])
        XCTAssertEqual(PdfPageRange.pages("1-3, 6", count: 10), [0, 1, 2, 5])
        XCTAssertEqual(PdfPageRange.pages("3-1", count: 10), [2, 1, 0])
        XCTAssertEqual(PdfPageRange.pages("2, 2, 40", count: 10), [1], "each page once, none past the end")
        XCTAssertEqual(PdfPageRange.pages("8-", count: 10), [7, 8, 9])
        XCTAssertEqual(PdfPageRange.pages("", count: 5, only: .odd), [0, 2, 4])
        XCTAssertEqual(PdfPageRange.pages("", count: 5, only: .even), [1, 3])
        XCTAssertEqual(PdfPageRange.pages("words", count: 5), [])
        XCTAssertEqual(PdfPageRange.words([0, 1, 2, 5]), "1-3, 6")
    }

    func testFreeNames() {
        XCTAssertEqual(PdfNames.free("Lab.pdf", taken: ["other.pdf"]), "Lab.pdf")
        XCTAssertEqual(PdfNames.free("Lab.pdf", taken: ["lab.PDF", "Lab (2).pdf"]), "Lab (3).pdf")
        XCTAssertEqual(PdfNames.clean("a/b: c?. "), "ab c")
    }
}
