import XCTest
@testable import NexusCore

/// One task, several places (Dec 2026, his ask: a task can have two tags, a club and a person): `also:` keeps one home and
/// shows the task on other workstreams' lists and counts (the laptop's core Task::also); the panel sets it, never its own home.
final class TaskAlsoTests: XCTestCase {
    var dir: URL!
    let file = "people/fenwick/tasks.yaml"

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-also-\(UUID().uuidString)")
        func write(_ rel: String, _ text: String) throws {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try write("nexus.yaml", "nexus: 2\n")
        try write("people/group.yaml", "label: People\n")
        try write("people/fenwick/workstream.yaml", "id: fenwick\nname: Theo Fenwick\ncolor: slate\n")
        try write("people/club/workstream.yaml", "id: club\nname: Robotics club\ncolor: purple\n")
        try write(file, "tasks:\n  - id: lt\n    title: Poster draft\n    also: [club, fenwick]\n  - id: plc\n    title: Order parts\n")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func snap() -> Snapshot { DataFolder.load(dir) }
    func text() -> String { (try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)) ?? "" }

    func testItShowsInItsOtherPlacesAndCountsThere() throws {
        let s = snap()
        let lt = try XCTUnwrap(s.tasks["lt"])
        XCTAssertEqual(lt.workstream, "fenwick", "its home is its file")
        XCTAssertEqual(lt.also, ["club"], "never its own home")
        XCTAssertTrue(lt.shows(in: "club") && lt.shows(in: "fenwick"))
        XCTAssertFalse(s.tasks["plc"]!.shows(in: "club"))
    }

    func testThePanelSetsAndTakesOffItsPlaces() throws {
        let e = TaskEditor(root: dir)
        let plc = try XCTUnwrap(snap().tasks["plc"])
        let c = try e.setAlso(plc, ["club", "fenwick", "nope", "club"], in: snap())
        XCTAssertTrue(text().contains("also: [club]"), text())
        XCTAssertEqual(c.message, "Shown in Robotics club too: Order parts")
        XCTAssertEqual(snap().tasks["plc"]?.also, ["club"])
        _ = try e.setAlso(snap().tasks["plc"]!, [], in: snap())
        XCTAssertEqual(text().components(separatedBy: "also:").count, 2, "only lt keeps one: \(text())")
    }
}
