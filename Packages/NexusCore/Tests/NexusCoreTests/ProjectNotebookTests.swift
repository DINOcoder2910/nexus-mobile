import XCTest
@testable import NexusCore

/// A notebook entry typed on the iPad or iPhone, as `projLog` takes it (nexus desktop/backend/src/notebook.rs).
final class ProjectNotebookTests: XCTestCase {
    func testArgs() throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let a = try XCTUnwrap(ProjectNotebook.args(project: "ftc-biobuzz", fields: ["goal": " Mount the intake ", "did": "Cut the plate", "next": ""],
                                                   team: "Sam, Ali", hours: "2.5", area: "Build", photos: [jpeg, jpeg]))
        let v = JSONValue.object(a)
        XCTAssertEqual(v["id"]?.string, "ftc-biobuzz")
        XCTAssertEqual(v["kind"]?.string, "notebook")
        XCTAssertEqual(v["entry"]?.object?.map(\.0), ["goal", "did", "team", "hours", "area"], "the template's order, empty boxes left out")
        XCTAssertEqual(v["entry"]?["goal"]?.string, "Mount the intake")
        XCTAssertEqual(v["photos"]?.array?.count, 2)
        XCTAssertEqual(v["photos"]?.array?.first?["name"]?.string, "Photo 1.jpg")
        XCTAssertEqual(v["photos"]?.array?.first?["data"]?.string, jpeg.base64EncodedString())
        // nothing said and no photo: nothing to send; a photo alone is an entry
        XCTAssertNil(ProjectNotebook.args(project: "p", fields: ["goal": "  "], team: "Sam"))
        XCTAssertNotNil(ProjectNotebook.args(project: "p", fields: [:], photos: [jpeg]))
        XCTAssertNil(ProjectNotebook.args(project: "p", fields: ["did": "x"])?.first { $0.0 == "photos" })
        XCTAssertEqual(ProjectNotebook.sections.map(\.label), ["Goal", "What we did", "Results and tests", "Decisions and why", "Next"])
    }
}
