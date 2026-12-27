import XCTest
@testable import NexusCore

/// PDFs with layers put together without PDFKit's writer, which loses the layers (Nexus PDF on the iPad, Dec 24).
final class PdfWholeTests: XCTestCase {
    private func pdf(_ objects: [(Int, [UInt8])], root: Int = 1) -> [UInt8] {
        var out = Array("%PDF-1.5\n".utf8), at: [Int: Int] = [:]
        for (n, o) in objects { at[n] = out.count; out += Array("\(n) 0 obj\n".utf8) + o + Array("\nendobj\n".utf8) }
        let xref = out.count, size = (at.keys.max() ?? 0) + 1
        var s = "xref\n0 \(size)\n0000000000 65535 f\r\n"
        for n in 1..<size { s += String(format: "%010d 00000 n\r\n", at[n] ?? 0) }
        s += "trailer\n<</Size \(size)/Root \(root) 0 R>>\nstartxref\n\(xref)\n%%EOF\n"
        return out + Array(s.utf8)
    }
    private func words(_ s: String) -> [UInt8] { Array(s.utf8) }
    private func stream(_ s: String) -> [UInt8] { words("<</Length \(s.utf8.count)>>\nstream\n\(s)\nendstream") }

    /// two pages with a layer shown and one hidden, an annotation on the hidden one, and a bookmark to the second page
    private func plan(_ name: String = "Wiring") -> [UInt8] {
        pdf([(1, words("<</Type/Catalog/Pages 2 0 R/Outlines 11 0 R/OCProperties<</OCGs[8 0 R 9 0 R]/D<</Order[8 0 R 9 0 R]/OFF[9 0 R]>>>>>>")),
             (2, words("<</Type/Pages/Kids[3 0 R 4 0 R]/Count 2/MediaBox[0 0 595.276 841.89]/Resources<</Properties<</A 8 0 R/B 9 0 R>>>>>>")),
             (3, words("<</Type/Page/Parent 2 0 R/Contents 5 0 R/Annots[7 0 R]/PieceInfo<</App(secret)>>>>")),
             (4, words("<</Type/Page/Parent 2 0 R/Contents 6 0 R>>")),
             (5, stream("/OC/A BDC first shown EMC /OC/B BDC first hidden EMC")),
             (6, stream("/OC/A BDC second shown EMC /OC/B BDC second hidden EMC")),
             (7, words("<</Type/Annot/Subtype/Link/Rect[10 10 60 30]/OC 9 0 R>>")),
             (8, words("<</Type/OCG/Name(Rooms)>>")), (9, words("<</Type/OCG/Name(\(name))>>")),
             (11, words("<</Type/Outlines/First 12 0 R/Last 12 0 R/Count 1>>")), (12, words("<</Title(Upstairs)/Parent 11 0 R/Dest[4 0 R/Fit]>>"))])
    }
    /// what PDFKit makes of a PDF: every page drawn anew, no layers, its own numbers; a note on page `noted`
    private func kit(_ pages: Int, noted: Int = 0) -> [UInt8] {
        var list: [(Int, [UInt8])] = [(1, words("<</Type/Catalog/Pages 2 0 R>>")),
            (2, words("<</Type/Pages/Count \(pages)/Kids[\((0..<pages).map { "\(10 + $0) 0 R" }.joined(separator: " "))]/MediaBox[0 0 300 300]>>"))]
        for k in 0..<pages {
            list.append((10 + k, words("<</Type/Page/Parent 2 0 R/Contents 3 0 R" + (k == noted ? "/Annots[4 0 R 5 0 R]" : "") + ">>")))
        }
        list += [(3, stream("drawn by PDFKit")), (4, words("<</Type/Annot/Subtype/Link/Rect[10 10 60.2 30]/OC 7 0 R/P \(10 + noted) 0 R>>")),
                 (5, words("<</Type/Annot/Subtype/Square/Rect[5 5 9 9]/AP<</N 6 0 R>>>>")), (6, stream("the mark")), (7, words("<</Type/OCG/Name(Wiring)>>"))]
        return pdf(list)
    }
    private func content(_ f: PdfRawFile, _ page: Int) -> String {
        guard let n = PdfAnnots.pages(f)[page].dict["Contents"]?.ref?.0, let b = f.body(n) else { return "" }
        return String(decoding: f.bytes[b], as: UTF8.self)
    }
    private func layers(_ f: PdfRawFile) -> (all: [String], off: [String]) {
        let root = f.resolve(f.trailer["Root"])?.dict, o = f.resolve(root?["OCProperties"])?.dict
        func names(_ a: PdfObj?) -> [String] { (f.resolve(a)?.array ?? []).compactMap { f.resolve($0)?.dict?["Name"]?.text } }
        return (names(o?["OCGs"]), names(f.resolve(o?["D"])?.dict?["OFF"]))
    }

    func testSavingKeepsTheLayersAndTheMarks() throws {
        let out = try XCTUnwrap(PdfWhole.write(kit(2), pages: [.init(from: (0, 0), turn: 0), .init(from: (0, 1), turn: 90)], files: [plan()], own: 0))
        let f = try XCTUnwrap(PdfRawFile(whole: out)), pages = PdfAnnots.pages(f)
        XCTAssertEqual(layers(f).all, ["Rooms", "Wiring"])
        XCTAssertEqual(layers(f).off, ["Wiring"])
        XCTAssertEqual(content(f, 0), "/OC/A BDC first shown EMC /OC/B BDC first hidden EMC", "what is on a hidden layer is still in it")
        XCTAssertEqual(pages.map { f.resolve($0.dict["MediaBox"])?.array?.last?.number }, [841.89, 841.89])
        XCTAssertEqual(pages.map { $0.dict["Rotate"]?.number }, [nil, 90])
        let notes = (f.resolve(pages[0].dict["Annots"])?.array ?? []).compactMap { f.resolve($0)?.dict }
        XCTAssertEqual(notes.map { $0["Subtype"]?.name }, ["Link", "Square"])
        let listed = f.resolve(f.resolve(f.resolve(f.trailer["Root"])?.dict?["OCProperties"])?.dict?["OCGs"])?.array
        XCTAssertEqual(notes[0]["OC"], listed?.last, "an annotation on a layer stays on the one in the list, not on PDFKit's copy of it")
        XCTAssertEqual(notes[0]["P"]?.ref?.0, pages[0].num)
        XCTAssertNotNil(f.body(try XCTUnwrap(f.resolve(notes[1]["AP"])?.dict?["N"]?.ref?.0)))
        let mark = f.resolve(f.resolve(f.resolve(f.trailer["Root"])?.dict?["Outlines"])?.dict?["First"])?.dict
        XCTAssertEqual(mark?["Dest"]?.array?.first?.ref?.0, pages[1].num, "its bookmarks still go to their pages")
        // and once more, from what was written
        let again = try XCTUnwrap(PdfWhole.write(kit(2), pages: [.init(from: (0, 0), turn: 0), .init(from: (0, 1), turn: 90)], files: [out], own: 0))
        XCTAssertEqual(again.count, out.count)
    }

    func testAPageTakenOutIsNotLeftInTheFile() throws {
        let out = try XCTUnwrap(PdfWhole.write(kit(2), pages: [.init(from: (0, 0), turn: 0), .init(from: nil, turn: 0)], files: [plan()], own: 0))
        XCTAssertFalse(String(decoding: out, as: UTF8.self).contains("second hidden"))
        let f = try XCTUnwrap(PdfRawFile(whole: out))
        XCTAssertEqual(content(f, 1), "drawn by PDFKit")
        XCTAssertEqual(f.resolve(PdfAnnots.pages(f)[1].dict["MediaBox"])?.array?.last?.number, 300)
        // the same page twice is two pages
        let twice = try XCTUnwrap(PdfRawFile(whole: try XCTUnwrap(PdfWhole.write(kit(2, noted: 1), pages: [.init(from: (0, 0), turn: 0), .init(from: (0, 0), turn: 0)], files: [plan()], own: 0))))
        XCTAssertEqual(PdfAnnots.pages(twice).map { twice.resolve($0.dict["Annots"])?.array?.count }, [nil, 2])
    }

    func testPagesOfTwoPdfsKeepBothLists() throws {
        let out = try XCTUnwrap(PdfWhole.write(kit(3), pages: [.init(from: (0, 1), turn: 0), .init(from: (1, 0), turn: 0), .init(from: nil, turn: 0)], files: [plan(), plan("Pipes")]))
        let f = try XCTUnwrap(PdfRawFile(whole: out))
        XCTAssertEqual(layers(f).all, ["Rooms", "Wiring", "Rooms", "Pipes"])
        XCTAssertEqual(layers(f).off, ["Wiring", "Pipes"])
        XCTAssertNil(f.resolve(f.trailer["Root"])?.dict?["Outlines"], "a new PDF has neither's bookmarks")
        XCTAssertEqual((0..<3).map { content(f, $0).contains("first") }, [false, true, false])
    }

    func testCleanLeavesOtherAppsNotesOut() throws {
        let pages: [PdfWhole.Page] = [.init(from: (0, 0), turn: 0), .init(from: (0, 1), turn: 0)]
        XCTAssertTrue(String(decoding: try XCTUnwrap(PdfWhole.write(kit(2), pages: pages, files: [plan()], own: 0)), as: UTF8.self).contains("secret"))
        XCTAssertFalse(String(decoding: try XCTUnwrap(PdfWhole.write(kit(2), pages: pages, files: [plan()], clean: true)), as: UTF8.self).contains("secret"))
    }

    /// as most apps write one: the objects packed together, and a layer named in an old alphabet
    func testPackedObjectsAreRead() throws {
        let pack = [UInt8](try XCTUnwrap(Data(base64Encoded: "eNptj8GKwjAQhl9ljutp0lYrC9KDWfQg3UpRPBQPwQ4lsHZKUmH3kX0LxwRkRXOYTP6Z+b9JDgrmkOaQwCyDFJL8E+SeZ7BY4O5vIKz0Gr/NmT5q5rOfFMVr5WCd7bv/JW1G88Mdbk1HXmwV1CEvuSXce6q0TG8dD+RGS17GxMw3+b1R9pF4xK+76lpyz3K1WjUxLcJ5MAMLN7b1TRZbNV/6ERIsqbVmyb+NEj1VChKljliT54s7BfrTKvUVAhEPkfmGI8GReMefae5HeXmYxna4AaOEYiA=")))
        // (an attached PDF not packed: its objects are not this one's)
        let inner = "1 0 obj\n<</Type/Catalog/Fake true>>\nendobj\n4 0 obj\n(no)\nendobj"
        let file = pdf([(4, stream("/OC/R\u{E9} BDC in EMC")), (9, words("<</Length \(inner.utf8.count)>>\nstream\n\(inner)\nendstream")),
                        (5, words("<</Type/ObjStm/N 5/First 26/Filter/FlateDecode/Length \(pack.count)>>\nstream\n") + pack + words("\nendstream"))])
        let out = try XCTUnwrap(PdfWhole.write(kit(1), pages: [.init(from: (0, 0), turn: 0)], files: [file], own: 0))
        let f = try XCTUnwrap(PdfRawFile(whole: out))
        XCTAssertEqual(layers(f).off, ["Wiring"])
        XCTAssertEqual(f.resolve(f.trailer["Root"])?.dict?["PageMode"]?.name, "UseOC")
        XCTAssertNil(f.resolve(f.trailer["Root"])?.dict?["Fake"])
        XCTAssertTrue(String(decoding: out, as: UTF8.self).contains("/R#E9 "), "the name keeps its byte")
        // broken: nothing is written, rather than a PDF with a part missing
        XCTAssertNil(PdfWhole.write(kit(1), pages: [.init(from: (0, 0), turn: 0)], files: [pdf([(5, words("<</Type/ObjStm/N 5/First 26/Filter/LZWDecode/Length 2>>\nstream\nab\nendstream"))])], own: 0))
        XCTAssertNil(PdfWhole.write(kit(2), pages: [.init(from: (0, 0), turn: 0)], files: [plan()], own: 0), "PDFKit's file has other pages")
    }
}
