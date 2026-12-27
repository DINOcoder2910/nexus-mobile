import XCTest
@testable import NexusCore

final class PdfLayersTests: XCTestCase {
    private func sample(_ ids: [String] = ["5R", "6R", "7R"]) -> [PdfLayerRow] {
        [PdfLayerRow(id: ids[0], name: "Base map"),
         PdfLayerRow(id: nil, name: "Services", kids: [PdfLayerRow(id: ids[1], name: "Pipes"), PdfLayerRow(id: ids[2], name: "Frame", locked: true)])]
    }

    func testReadsTheEnginesRows() throws {
        let json = #"[{"id":"5R","name":"Base map","locked":false,"kids":[]},{"id":null,"name":"Services","locked":false,"kids":[{"id":"6R","name":"Pipes","locked":false,"kids":[]},{"id":"7R","name":"Frame","locked":true,"kids":[]}]}]"#
        XCTAssertEqual(PdfLayerRow.read(try JSONSerialization.jsonObject(with: Data(json.utf8))), sample())
        XCTAssertEqual(PdfLayerRow.read(nil), [])
    }

    func testEyes() {
        var l = PdfLayers(rows: sample(), start: ["6R"])
        XCTAssertEqual(l.lines.map(\.depth), [0, 0, 1, 1])
        XCTAssertFalse(l.changed)
        XCTAssertFalse(l.plain)
        XCTAssertFalse(l.lit(l.rows[1]), "a heading is lit by what it can turn on")
        l.flip(l.rows[1])
        XCTAssertEqual(l.hidden, [])
        XCTAssertTrue(l.changed)
        XCTAssertTrue(l.allShown)
        XCTAssertFalse(l.plain, "it starts with one hidden, so PDFKit's own drawing can't be trusted")
        l.flip(l.rows[1].kids[1])
        XCTAssertEqual(l.hidden, [], "a locked layer stays")
        l.all(false)
        XCTAssertEqual(l.hidden, ["5R", "6R"])
        XCTAssertTrue(l.allHidden)
        XCTAssertTrue(PdfLayers(rows: sample(), start: []).plain)
    }

    func testHisChoicesGoOverToAChangedPdf() {
        var l = PdfLayers(rows: sample(), start: ["6R"])
        l.flip(l.rows[0])
        l.flip(l.rows[1])
        var next = PdfLayers(rows: sample(["21R", "22R", "23R"]), start: ["22R"])
        next.take(l.his)
        XCTAssertEqual(next.hidden, ["21R"])
        XCTAssertEqual(l.ids(in: next.rows), ["21R"])
        XCTAssertNil(l.ids(in: [PdfLayerRow(id: "1R", name: "Other")]))
        // a layer that starts hidden and isn't listed has no row, and stays hidden; a listed one goes by its eye
        XCTAssertEqual(l.ids(in: next.rows, hidden: ["22R", "30R"]), ["30R", "21R"])
    }

    func testFlattenSaysWhatGoes() {
        var l = PdfLayers(rows: sample(), start: [])
        XCTAssertTrue(l.flattenWords.hasPrefix("Everything is shown"))
        l.flip(l.rows[0])
        XCTAssertTrue(l.flattenWords.contains("what is hidden (Base map) is taken out"))
    }
}
