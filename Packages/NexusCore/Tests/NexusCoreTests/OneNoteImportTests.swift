import XCTest
@testable import NexusCore

/// Import from OneNote: the words about what the importer's page answers, a notebook filed under its class, and that the boards the
/// importer writes are boards this app reads. Fixtures/onenote is what Resources/Tools/onenote.html made of onenote_parser's MIT sample
/// "Handwriting" (tools/onenote/test.mjs --write).
final class OneNoteImportTests: XCTestCase {
    private var fixture: URL { Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("onenote") }
    private func result() throws -> JSONValue { try JSONValue.parse(String(contentsOf: fixture.appendingPathComponent("result.json"), encoding: .utf8)) }

    func testWhatTheScanSays() throws {
        let scan = try XCTUnwrap(OneNoteScan(XCTUnwrap(result()["scan"])))
        XCTAssertEqual(scan.notebook, "Class notes")
        XCTAssertEqual(scan.said, "6 pages in 4 sections, with 62 ink strokes of handwriting.")
        XCTAssertEqual(scan.sections.map(\.label), ["Attachment", "Handwriting", "New Section Group › New Section 1", "New Section Group › New Section 2"])
        XCTAssertEqual(scan.sections.map(\.said), ["1 page", "2 pages · ink", "1 page", "2 pages"])
        let bad = try XCTUnwrap(OneNoteScan(JSONValue.parse(#"{"notebook":"N","pages":1,"strokes":0,"sections":[{"name":"A","path":"A.one","pages":1,"strokes":0},{"name":"B","path":"G/B.ONE","pages":0,"strokes":0,"error":"no"}]}"#)))
        XCTAssertEqual(bad.said, "1 page in 1 section.")
        XCTAssertEqual(bad.bad, 1)
        XCTAssertEqual(bad.sections[1].label + ": " + bad.sections[1].said, "G › B: can't be read")
        XCTAssertNil(OneNoteScan(.null))
    }

    func testWhatCameOver() throws {
        let r = try XCTUnwrap(OneNoteResult(XCTUnwrap(result()["run"])))
        XCTAssertEqual([r.path, r.name], ["notebooks/Class notes", "Class notes"])
        XCTAssertEqual(r.boards, 6)
        XCTAssertEqual(r.facts, ["10 typed blocks", "62 ink strokes", "2 pictures", "2 tables", "2 attached files"])
        XCTAssertEqual(r.lost + r.failed, [])
        let l = try XCTUnwrap(OneNoteResult(JSONValue.parse(#"{"path":"notebooks/N","boards":1204,"notes":{},"lost":{"pen pressure":12,"maths":1},"failed":[{"section":"S","error":"e"},{"section":"S","page":"P","error":"f"}]}"#)))
        XCTAssertEqual(l.lost, ["Pen pressure (12 pages)", "Maths"])
        XCTAssertEqual(l.failed, ["S: left out (e)", "S › P: left out (f)"])
        XCTAssertEqual(OneNoteWords.count(l.boards, "page"), "1,204 pages")
        XCTAssertEqual(OneNoteWords.count(1_234_567, "ink stroke"), "1,234,567 ink strokes")
    }

    func testProgress() throws {
        XCTAssertEqual(OneNoteWords.looking(try JSONValue.parse(#"{"phase":"scan","section":"Lab","done":1,"total":4}"#)), "Reading Lab (2 of 4)…")
        let page = OneNoteWords.importing(try JSONValue.parse(#"{"phase":"page","section":"Lab","page":"","n":3}"#), pages: 6)
        XCTAssertEqual(page?.line, "Lab › Untitled page")
        XCTAssertEqual(page?.share, 0.5)
        let section = OneNoteWords.importing(try JSONValue.parse(#"{"phase":"section","section":"Lab"}"#), pages: 6)
        XCTAssertEqual(section?.line, "Lab")
        XCTAssertNil(section?.share)
        XCTAssertFalse(OneNoteWords.allowed.contains("onenoteFinish"))
        XCTAssertEqual([".Lab.one.icloud", "Lab.one"].map(OneNoteWords.fetched), ["Lab.one", "Lab.one"])
        XCTAssertEqual(["A.ONE", "x.onetoc2", "a.pdf"].map(OneNoteWords.isOneNote), [true, true, false])
    }

    func testTheImportedBoardsOpen() throws {
        let nb = "notebooks/Class notes/Handwriting"
        let level = Notebook.level(fixture, nb)
        XCTAssertEqual(level.boards.map(\.name), ["Test Page", "Test Page 2"], "not in OneNote's order")
        let boards = try level.boards.map { try BoardFiles.load(fixture.appendingPathComponent($0.path)) }
        XCTAssertEqual(boards.map(\.readOnly), [nil, nil])
        XCTAssertEqual(boards.map(\.strokes.count).reduce(0, +), 62)
        XCTAssertTrue(boards.flatMap(\.strokes).allSatisfy { $0.points.count > 0 && $0.color.hasPrefix("#") })
        let items = boards[0].items
        let words = items.filter { $0.type == "text" }.compactMap { boards[0].texts[$0.id] }
        XCTAssertTrue(words.contains { $0.contains("Test Page") } && words.contains { $0.contains("ABCDEF") }, "the typed words: \(words)")
        let picture = try XCTUnwrap(items.first { $0.type == "image" })
        let board = fixture.appendingPathComponent(level.boards[0].path)
        let file = try XCTUnwrap(BoardFiles.resolve(picture.src ?? "", board: board, root: fixture))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the picture's file")
    }

    /// The printout as convert.js and importer.js write it: the PDF beside the board, its pages `gap` apart.
    func testAnImportedPrintout() throws {
        let tile = #"{"format":"nexus-board-tile/1","pointFields":["x","y"],"strokes":[],"items":[{"id":"p1","type":"pdf","src":"../Lab - Sheet.pdf","x":48,"y":96,"w":600,"gap":12}]}"#
        let pdf = try XCTUnwrap(BoardFiles.parseTile(tile).items.first)
        let frames = BoardFiles.pdfFrames(pdf, sizes: [(w: 100, h: 200), (w: 100, h: 200)])
        XCTAssertEqual(frames.map(\.y), [96.0, 1308.0])
        let root = URL(fileURLWithPath: "/data")
        XCTAssertEqual(BoardFiles.resolve("../Lab - Sheet.pdf", board: root.appendingPathComponent("notebooks/N/Lab.board"), root: root)?.path, "/data/notebooks/N/Lab - Sheet.pdf")
    }

    func testANotebookFiledUnderAClassIsThatClasss() {
        XCTAssertEqual(NotebookMeta.subject(#"{"format":"nexus-notebook/1","subject":"chemistry-hl"}"#), "chemistry-hl")
        XCTAssertNil(NotebookMeta.subject(#"{"subject":""}"#))
        XCTAssertNil(NotebookMeta.subject(nil))
        let c = ["notebooks/Chemistry", "notebooks/Class notes", "notebooks/Class notes/Chem", "notebooks/Physics"]
        let filed = ["notebooks/Class notes": "chemistry-hl", "notebooks/Physics": "physics-hl"]
        XCTAssertEqual(SubjectNotebooks.match(id: "chemistry-hl", name: "Chemistry HL", candidates: c, filed: filed), ["notebooks/Chemistry", "notebooks/Class notes"])
        // by its name it would be Chemistry's, but it is filed elsewhere
        XCTAssertEqual(SubjectNotebooks.match(id: "chemistry-hl", name: "Chemistry HL", candidates: c, filed: ["notebooks/Chemistry": "ee"]), ["notebooks/Class notes/Chem"])
    }
}
