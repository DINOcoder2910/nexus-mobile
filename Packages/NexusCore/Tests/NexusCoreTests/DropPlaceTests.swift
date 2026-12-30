import XCTest
@testable import NexusCore

/// The class a file's name says (DropPlace.swift), by the laptop's rule and its cases (nexus `desktop/tests/run.mjs`, "drop: what came…").
final class DropPlaceTests: XCTestCase {
    private let classes = ["Physics HL", "Chemistry HL", "English A essay", "Économie SL"]

    private func says(_ file: String) -> String? { DropPlace.says(file, classes).map { classes[$0] } }

    func testTheLaptopsCases() {
        XCTAssertEqual(says("Chem lab.txt"), "Chemistry HL")
        XCTAssertEqual(says("Chem redox.pdf"), "Chemistry HL")
        XCTAssertNil(says("Redox notes.pdf"), "a name that says no class gets no guess")
        XCTAssertNil(says("IMG_0042.png"))
    }

    func testAWholeWordOrItsStart() {
        XCTAssertEqual(says("physics_data-2.csv"), "Physics HL")
        XCTAssertEqual(says("ESSAY.docx"), "English A essay")
        XCTAssertNil(says("Chemicals.pdf"), "the file's word is the start of the class's, never the other way round")
        XCTAssertNil(says("che.pdf"), "three letters say nothing")
        XCTAssertNil(says("HL.pdf"))
    }

    func testAccentsEndingsAndSeveral() {
        XCTAssertEqual(says("econ graph.png"), "Économie SL")
        XCTAssertEqual(says("économie"), "Économie SL")
        XCTAssertNil(says("scan.chem"), "the ending isn't part of the name")
        XCTAssertEqual(says("Chemistry and physics.pdf"), "Physics HL", "the first of the list")
        XCTAssertNil(DropPlace.says("Chem.pdf", []))
    }
}
