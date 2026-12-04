import XCTest
@testable import NexusCore

/// Finding the words inside PDFs (Search boards' "Inside PDFs"): every word at the start of a word, the page holding them all,
/// the line there, and the kept file's name (the laptop's FNV-1a key).
final class PdfFindTests: XCTestCase {
    let docs = [
        PdfFind.Doc(path: "classes/chem/files/Equilibria booklet.pdf", pages: ["Contents\nBuffers", "A buffer resists a change in pH.\nThe Henderson–Hasselbalch equation gives the pH of a buffer.", "An indicator changes colour."]),
        PdfFind.Doc(path: "classes/chem/files/Antacids.pdf", pages: ["Antacids neutralise stomach acid. A buffer here too."]),
        PdfFind.Doc(path: "classes/phys/files/Waves.pdf", pages: ["Wavelength", "Doppler effect"]),
    ]

    func testEveryWordAtTheStartOfAWordAtTheFirstPageHoldingThemAll() {
        let h = PdfFind.search("hasselbalch BUFFER", in: docs)
        XCTAssertEqual(h.map(\.path), ["classes/chem/files/Equilibria booklet.pdf"])
        XCTAssertEqual(h.first?.page, 1)
        // "acid" starts a word in Antacids' "acid", not in "Antacids"
        XCTAssertEqual(PdfFind.search("acid", in: docs).map(\.path), ["classes/chem/files/Antacids.pdf"])
        XCTAssertEqual(PdfFind.search("buff", in: docs).count, 2)
        XCTAssertTrue(PdfFind.search("colour doppler", in: docs).isEmpty, "every word must be in the PDF")
        XCTAssertEqual(PdfFind.search("wave doppler", in: docs).first?.page, 0, "spread over pages: the first page with the first word")
        XCTAssertTrue(PdfFind.search("buffer", in: docs, skip: ["classes/chem/files/Antacids.pdf"]).allSatisfy { $0.path != "classes/chem/files/Antacids.pdf" })
        XCTAssertEqual(PdfFind.search("hásselbalch", in: docs).count, 1, "accents don't matter")
    }

    func testTheLineAroundTheWord() {
        let s = PdfFind.snippet("A buffer resists a change in pH.\nThe Henderson–Hasselbalch equation gives the pH of a buffer.", words: ["hasselbalch"], width: 40)
        XCTAssertTrue(s.contains("Hasselbalch"), s)
        XCTAssertFalse(s.contains("\n"))
    }

    func testTheKeptFileNameIsTheLaptops() {
        // FNV-1a 64 of "x.pdf", as pdftext.rs keep_path names it
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in "x.pdf".utf8 { h ^= UInt64(b); h = h &* 0x0100_0000_01b3 }
        XCTAssertEqual(PdfFind.keepName("x.pdf"), String(format: "%016llx", h) + ".json")
        XCTAssertEqual(PdfFind.keepName("x.pdf").count, 21)
    }
}
