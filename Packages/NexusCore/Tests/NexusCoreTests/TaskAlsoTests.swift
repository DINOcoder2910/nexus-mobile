import XCTest
@testable import NexusCore

/// One task, several places (Dec 2026, his "a task can have a northwestern and a viral doshi tag"): `also:` keeps one home and
/// shows the task on other workstreams' lists and counts (the laptop's core Task::also); the panel sets it, never its own home.
final class TaskAlsoTests: XCTestCase {
    var dir: URL!
    let file = "people/viral/tasks.yaml"

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-also-\(UUID().uuidString)")
        func write(_ rel: String, _ text: String) throws {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try write("nexus.yaml", "nexus: 2\n")
        try write("people/group.yaml", "label: People\n")
        try write("people/viral/workstream.yaml", "id: viral\nname: Viral Doshi\ncolor: slate\n")
        try write("people/nu/workstream.yaml", "id: nu\nname: Northwestern\ncolor: purple\n")
        try write(file, "tasks:\n  - id: lt\n    title: Letter of interest\n    also: [nu, viral]\n  - id: plc\n    title: PLC course\n")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func snap() -> Snapshot { DataFolder.load(dir) }
    func text() -> String { (try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)) ?? "" }

    func testItShowsInItsOtherPlacesAndCountsThere() throws {
        let s = snap()
        let lt = try XCTUnwrap(s.tasks["lt"])
        XCTAssertEqual(lt.workstream, "viral", "its home is its file")
        XCTAssertEqual(lt.also, ["nu"], "never its own home")
        XCTAssertTrue(lt.shows(in: "nu") && lt.shows(in: "viral"))
        XCTAssertFalse(s.tasks["plc"]!.shows(in: "nu"))
    }

    func testThePanelSetsAndTakesOffItsPlaces() throws {
        let e = TaskEditor(root: dir)
        let plc = try XCTUnwrap(snap().tasks["plc"])
        let c = try e.setAlso(plc, ["nu", "viral", "nope", "nu"], in: snap())
        XCTAssertTrue(text().contains("also: [nu]"), text())
        XCTAssertEqual(c.message, "Shown in Northwestern too: PLC course")
        XCTAssertEqual(snap().tasks["plc"]?.also, ["nu"])
        _ = try e.setAlso(snap().tasks["plc"]!, [], in: snap())
        XCTAssertEqual(text().components(separatedBy: "also:").count, 2, "only lt keeps one: \(text())")
    }
}
