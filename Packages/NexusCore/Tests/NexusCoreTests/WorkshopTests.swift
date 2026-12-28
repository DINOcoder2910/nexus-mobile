import XCTest
@testable import NexusCore

final class WorkshopTests: XCTestCase {
    /// what `workshopGet` answers (nexus desktop/backend workshop.rs)
    private let answer = """
    {"id": "desk-crank", "name": "Desk crank", "folder": "projects/desk-crank", "about": {"model": "Desk crank.glb", "live": "https://claude.ai/artifact/x"},
     "model": "projects/desk-crank/build/Desk crank.glb", "models": [{"path": "projects/desk-crank/build/Desk crank.glb", "name": "Desk crank.glb", "kind": "model"}],
     "sum": {"parts": 4, "ready": 1, "queued": 0, "ordered": 1, "missing": 2, "cost": 138, "left": 30.5, "unpriced": 2, "currency": "INR", "budget": null, "steps": 3, "stepsDone": 1},
     "loose": [],
     "parts": [
      {"id": "Base", "name": "Base", "group": "Frame", "how": "print", "qty": 1, "ready": 1, "status": "ready", "nodes": ["Base"], "files": [], "material": "PETG", "prints": []},
      {"id": "Wheel", "name": "Wheel", "group": "Drive", "how": "print", "qty": 2, "ready": 0, "status": "missing", "nodes": ["Wheel_L", "Wheel_R"], "material": "PETG",
       "files": [{"path": "p/Wheel_v2.stl", "name": "Wheel_v2.stl", "kind": "print"}, {"path": "p/Wheel.stl", "name": "Wheel.stl", "kind": "print"}], "prints": [{"name": "Wheel", "end": "2026-12-20T18:00", "result": "failed"}]},
      {"id": "bearing", "name": "Bearing 608", "group": "Drive", "how": "buy", "qty": 2, "ready": 0, "status": "ordered", "nodes": ["bearing"], "files": [], "cost": 45, "prints": []},
      {"id": "pin_long", "how": "make", "qty": 1, "ready": 0, "status": "missing", "nodes": ["pin_long"], "files": [], "prints": []}],
     "changes": [{"id": "c2", "part": "Wheel", "name": "Wheel", "ask": "Two more spokes", "state": "asked", "before": "p/Wheel_v2.stl", "after": null, "files": [], "was": {"material": "PETG"}},
      {"id": "c1", "part": "Base", "name": "Base", "ask": "2 mm thicker", "did": "8 mm instead of 6.", "state": "made", "before": "p/changes/c1/before.stl", "after": "p/changes/c1/after.stl",
       "files": [{"path": "p/changes/c1/Base.3mf", "name": "Base.3mf", "kind": "print"}], "was": {"size": "80 x 60 x 6", "material": "PETG"}, "set": {"size": "80 x 60 x 8", "grams": 41}}],
     "steps": [{"id": "s1", "title": "Press the bearings in", "group": "Frame", "parts": ["Base", "bearing"], "done": "2026-12-20"},
      {"id": "s2", "title": "Slide the wheel on", "group": "Drive", "parts": ["Base", "Wheel"]}, {"id": "s3", "title": "Turn it", "group": "Frame"}]}
    """

    private func build() throws -> Workshop.Build { try XCTUnwrap(Workshop.build(try JSONValue.parse(answer))) }

    func testReadsABuild() throws {
        let b = try build()
        XCTAssertEqual(b.sum.stand, "1 of 4 parts ready")
        XCTAssertEqual(b.live, "https://claude.ai/artifact/x")
        XCTAssertEqual(b.part(node: "Wheel_R")?.id, "Wheel", "a part that is in the model twice")
        XCTAssertEqual(b.name(node: "side_plate"), "side plate", "a piece the list doesn't have")
        XCTAssertEqual(b.part("pin_long")?.name, "pin long", "a part with no name takes its id's")
        let wheel = try XCTUnwrap(b.part("Wheel"))
        XCTAssertEqual(wheel.printFile?.name, "Wheel_v2.stl")
        XCTAssertEqual(wheel.failed, "2026-12-20")
        XCTAssertEqual(wheel.count, "0/2")
        XCTAssertEqual(wheel.line, "Printed, PETG")
        XCTAssertNil(Workshop.build(.null))
    }

    func testAChangedPartBeforeAndAfter() throws {
        let b = try build()
        XCTAssertEqual(b.open.map(\.id), ["c2", "c1"])
        XCTAssertEqual(b.change(of: "Base")?.state, .made)
        XCTAssertNil(b.change(of: "bearing"))
        let c = b.changes[1]
        XCTAssertEqual(c.facts().map(\.name), ["Size", "Weight"], "the filament is the same")
        XCTAssertEqual(c.facts()[1].was, "not known")
        XCTAssertEqual(c.facts(measuredBefore: "80 x 60 x 6", measuredAfter: "80 x 60 x 8.2")[0].now, "80 x 60 x 8.2", "measured before listed")
        XCTAssertTrue(b.changes[0].brief(build: b.name).contains("make the change c2 to the part “Wheel” (Wheel). What I want: Two more spokes"))
        let one = Model3D.Part(name: "Base", points: [0, 0, 0, 10, 0, 0, 0, 10, 0], color: nil)
        let two = Model3D.Part(name: "Base", points: [0, 0, 0, 10, 0, 0, 0, 12, 0], color: nil)
        let m = Model3D(parts: [try XCTUnwrap(two)], turned: false).over(Model3D(parts: [try XCTUnwrap(one)], turned: false))
        XCTAssertEqual(m.parts.map(\.name), ["Base", "over:Base"])
        XCTAssertEqual(m.high[1], 12)
    }

    func testStepsKnowTheirPartsAndWhatTheyWaitFor() throws {
        let b = try build()
        let s = try XCTUnwrap(b.next)
        XCTAssertEqual(s.id, "s2")
        XCTAssertEqual(b.nodes(of: s), ["Base", "Wheel_L", "Wheel_R"])
        XCTAssertEqual(b.waits(s).map(\.id), ["Wheel"])
        XCTAssertTrue(b.waits(b.steps[0]).isEmpty, "a step that is done waits for nothing")
        XCTAssertEqual(Workshop.stepGroups(b).map(\.title), ["Frame", "Drive", "Frame"], "a heading each time it changes")
        XCTAssertEqual(Workshop.stepGroups(b)[0].note, "1 of 1")
    }

    func testListsFilterAndGroup() throws {
        let b = try build()
        XCTAssertEqual(Workshop.partGroups(b, .all, find: "").map(\.title), ["Frame", "Drive", "Everything else"])
        XCTAssertEqual(Workshop.partGroups(b, .all, find: "")[0].note, "1 of 1")
        XCTAssertEqual(Workshop.partGroups(b, .missing, find: "").flatMap(\.rows).map(\.id), ["Wheel", "bearing", "pin_long"])
        XCTAssertEqual(Workshop.partGroups(b, .all, find: "petg whe").flatMap(\.rows).map(\.id), ["Wheel"])
        let prints = Workshop.printGroups(b)
        XCTAssertEqual(prints.map(\.note), ["2 still to print"])
        XCTAssertEqual(prints[0].rows.map(\.id), ["Wheel", "Base"], "still to print first")
    }

    func testTheFrontAndItsWords() throws {
        let f = Workshop.front(try JSONValue.parse("""
        {"builds": [{"id": "a", "name": "A", "parked": false, "stage": "building", "goal": null, "next": "Glue it", "cover": null, "coverAt": null, "lastLog": null, "sum": {"parts": 2, "ready": 2, "missing": 0, "currency": "USD"}},
          {"id": "b", "name": "B", "parked": true, "sum": {"parts": 3, "missing": 3}}], "projects": [{"id": "c", "name": "C"}]}
        """))
        XCTAssertEqual(f.lede, "1 thing being built", "what is parked isn't counted")
        XCTAssertEqual(f.builds[0].sum.stand, "All 2 parts ready")
        XCTAssertEqual(f.projects.map(\.name), ["C"])
    }

    func testTheFrontsFindAndWhatRests() throws {
        let f = Workshop.front(try JSONValue.parse("""
        {"builds": [{"id": "lamp", "name": "Desk lamp", "model": "p/lamp.glb", "modelAt": 12, "names": [["arm", "Long arm"], ["foot", "Heavy foot"]]},
          {"id": "crank", "name": "Desk crank", "model": null}, {"id": "bin", "name": "Bin", "stage": "paused"}, {"id": "box", "name": "Box", "stage": "done"},
          {"id": "old", "name": "Old", "parked": true}], "projects": []}
        """))
        XCTAssertEqual(f.builds.map(\.resting), [false, false, true, true, true])
        XCTAssertEqual(f.builds.map(\.paused), [false, false, true, false, true])
        XCTAssertEqual(f.builds[0].model, "p/lamp.glb")
        XCTAssertEqual(f.builds[0].modelAt, 12)
        XCTAssertNil(f.builds[1].model)
        XCTAssertEqual(f.builds[1].modelAt, 0, "an older library says neither")

        XCTAssertEqual(Workshop.find("  DESK ", in: f.builds).builds.map(\.id), ["lamp", "crank"])
        XCTAssertEqual(Workshop.find("arm long", in: f.builds).parts.map(\.id), ["lamp/arm"], "any order")
        XCTAssertTrue(Workshop.find("arm heavy", in: f.builds).isEmpty, "every word has to match")
        XCTAssertTrue(Workshop.find(" ", in: f.builds).isEmpty)
        let more = ["crank": [Workshop.PartName(id: "c", name: "Crank arm")]]
        XCTAssertEqual(Workshop.find("arm", in: f.builds, names: more).parts.map(\.buildName), ["Desk lamp", "Desk crank"], "parts read from the build itself")
        let many = ["crank": (0..<70).map { Workshop.PartName(id: "s\($0)", name: "Screw") }]
        let found = Workshop.find("screw", in: f.builds, names: many)
        XCTAssertEqual(found.parts.count, 60)
        XCTAssertEqual(found.more, 10)
    }

    func testNumbersAndFileNames() {
        XCTAssertEqual(Workshop.figure(2.5), "2.5")
        XCTAssertTrue(Workshop.money(120000, "INR").contains("1,20,000"), Workshop.money(120000, "INR"))
        XCTAssertTrue(Workshop.money(12.5, "USD").contains("12.5"))
        XCTAssertEqual(Workshop.number("1,200").value, 1200)
        XCTAssertFalse(Workshop.number("a lot").ok)
        XCTAssertTrue(Workshop.number(" ").ok)
        let had: Set<String> = ["Arm.3mf", "Arm_v2.3mf", "Lid.gcode.3mf", "Foot_v3.stl"]
        XCTAssertEqual(Workshop.freeName("New.stl") { had.contains($0) }, "New.stl")
        XCTAssertEqual(Workshop.freeName("Arm.3mf") { had.contains($0) }, "Arm_v3.3mf")
        XCTAssertEqual(Workshop.freeName("Lid.gcode.3mf") { had.contains($0) }, "Lid_v2.gcode.3mf")
        XCTAssertEqual(Workshop.freeName("Foot_v3.stl") { had.contains($0) }, "Foot_v4.stl")
    }
}
