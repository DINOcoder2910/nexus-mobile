import XCTest
@testable import NexusCore

/// Pictures found by what is in them (Dec 17 2026, Roadmap i6517sg3), read from the G14's answer as the laptop reads them
/// (nexus desktop/backend/src/meaning.rs `picture`).
final class PictureFoundTests: XCTestCase {
    private func answer() -> JSONValue {
        .object([("results", .array([])), ("pictures", .array([
            .object([("file", .string("Drop/IMG_20261216_102033.jpg")), ("kind", .string("picture")), ("path", .string("Drop/IMG_20261216_102033.jpg")),
                     ("anchor", .string("")), ("title", .string("IMG_20261216_102033")), ("place", .string("Chemistry HL · Drop")),
                     ("taken", .string("2026-12-16T10:20")), ("class", .string("Chemistry HL"))]),
            .object([("file", .string("recordings/2026-12-16 1000 Titration class/pictures/0754.jpg")), ("kind", .string("moment")),
                     ("path", .string("recordings/2026-12-16 1000 Titration class")), ("anchor", .string("754")), ("title", .string("Titration class")),
                     ("place", .string("Chemistry HL › Recordings")), ("taken", .null), ("class", .null)]),
            .object([("file", .string("notebooks/Chem/R1.board/files/clip.png")), ("kind", .string("picture")), ("path", .string("notebooks/Chem/R1.board")),
                     ("anchor", .string("")), ("title", .string("R1")), ("place", .string("Chemistry HL")), ("taken", .null), ("class", .null)]),
            .object([("file", .string("../secret.jpg")), ("kind", .string("picture")), ("path", .string("../secret.jpg")), ("title", .string("x"))]),
            .object([("file", .string("Drop/a.jpg")), ("kind", .string("picture")), ("path", .string("../up")), ("title", .string("y"))]),
        ]))])
    }

    func testReadsEachPictureWithItsLineAndWhereItOpens() {
        let p = PictureFound.read(answer())
        XCTAssertEqual(p.count, 3, "a path out of the data folder is left out")
        XCTAssertEqual(p[0].file, "Drop/IMG_20261216_102033.jpg")
        XCTAssertEqual(p[0].line, "Taken in Chemistry HL, 16 Dec 2026, 10:20")
        XCTAssertEqual(p[0].opens, .file("Drop/IMG_20261216_102033.jpg"))
        XCTAssertEqual(p[0].place, "Chemistry HL · Drop")
        XCTAssertEqual(p[1].line, "At 12:34 in the recording")
        XCTAssertEqual(p[1].opens, .recording("recordings/2026-12-16 1000 Titration class", 754))
        XCTAssertEqual(p[2].line, "")
        XCTAssertEqual(p[2].opens, .board("notebooks/Chem/R1.board"))
    }

    func testTheLineWithLessKnown() {
        XCTAssertEqual(PictureFound.line(taken: nil, inClass: "Econ HL", seconds: nil), "Taken in Econ HL")
        XCTAssertEqual(PictureFound.line(taken: "2026-01-05T09:03", inClass: nil, seconds: nil), "Taken 5 Jan 2026, 09:03")
        XCTAssertEqual(PictureFound.line(taken: "2026-01", inClass: nil, seconds: nil), "", "a time too short to read says nothing")
        XCTAssertEqual(PictureFound.line(taken: nil, inClass: nil, seconds: 59), "At 0:59 in the recording")
    }

    func testNoPicturesInAnAnswerWithout() {
        XCTAssertEqual(PictureFound.read(.object([("results", .array([]))])).count, 0)
        XCTAssertEqual(PictureFound.read(nil).count, 0)
    }

    func testPicturesIsOneOfSearchsTypes() {
        XCTAssertTrue(SearchTypes.all.contains { $0.id == "picture" })
        XCTAssertEqual(SearchTypes.of(goId: "in:picture:Drop/a.jpg"), "picture")
    }
}
