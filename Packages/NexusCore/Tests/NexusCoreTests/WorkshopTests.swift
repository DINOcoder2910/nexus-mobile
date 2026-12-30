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
      {"id": "bearing", "name": "Bearing 608", "group": "Drive", "how": "buy", "qty": 2, "ready": 0, "status": "ordered", "nodes": ["bearing"], "files": [], "cost": 45, "supplier": "Corner Hardware", "prints": []},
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
        XCTAssertEqual(wheel.count, "0 of 2")
        XCTAssertNil(Workshop.build(.null))
        XCTAssertEqual(b.part("bearing")?.supplier, "Corner Hardware")
        XCTAssertEqual(wheel.supplier, "")
        XCTAssertEqual(b.sum.costLine?.main, "Parts: \(Workshop.money(107.5, "INR")) so far, \(Workshop.money(30.5, "INR")) left to buy")
        XCTAssertEqual(b.sum.costLine?.more, "2 without a price")
        XCTAssertNil(Workshop.Sum().costLine, "no part has a price")
    }

    func testTheLogsPhotos() throws {
        let body = "Pressed in.\n![Bench](files/bench%20one.jpg) ![](files/two.PNG)\n![x](https://example.com/a.jpg) ![y](../other/b.jpg) ![z](files/c.gif)"
        XCTAssertEqual(Projects.photos(in: body, folder: "projects/crank"), ["projects/crank/files/bench one.jpg", "projects/crank/files/two.PNG"])
        func entry(_ day: String, _ photos: [String]) -> Projects.LogEntry { Projects.LogEntry(path: day, date: day, title: day, kind: nil, by: nil, text: "", photos: photos) }
        XCTAssertTrue(Projects.photoStrip([entry("2026-12-03", ["c"]), entry("2026-12-02", [])]).isEmpty, "one entry has nothing beside it to compare")
        XCTAssertEqual(Projects.photoStrip([entry("2026-12-03", ["c"]), entry("2026-12-01", ["a", "b"])]).map(\.path), ["a", "b", "c"], "the oldest first")
        XCTAssertNil(Projects.logArgs(project: "crank", kind: "progress", text: " ", photos: []))
        let args = JSONValue.object(try XCTUnwrap(Projects.logArgs(project: "crank", kind: "progress", text: "", photos: [Data([1, 2])])))
        XCTAssertEqual(args["photos"]?.array?.first?["name"]?.string, "Photo 1.jpg")
    }

    /// a photo on a one-line entry through the shared backend: the log reads it back, and Undo takes both away
    func testAPhotoOnALine() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("log-photo-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try SampleFolder.make(at: root, today: "2026-11-30")
        let backend = SharedBackend()
        let made = try backend.call("workshopStart", [("name", .string("Desk crank"))], folder: root)
        let id = try XCTUnwrap(made["id"]?.string), folder = try XCTUnwrap(made["folder"]?.string)
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0, 0xFF, 0xD9])
        func log() -> [Projects.LogEntry] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(folder).path)) ?? []
            return Projects.log(folder: folder, files: names.map { "\(folder)/\($0)" }) { try? String(contentsOf: root.appendingPathComponent($0), encoding: .utf8) }.filter { !$0.photos.isEmpty }
        }
        for words in ["Wheel fitted", ""] {
            let r = try backend.call("projLog", try XCTUnwrap(Projects.logArgs(project: id, kind: "progress", text: words, photos: [jpeg])), folder: root)
            let l = log()
            XCTAssertEqual(l.count, 1, "“\(words)”")
            let photo = try XCTUnwrap(l.first?.photos.first)
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(photo).path), photo)
            _ = try backend.call("projLog", [("undo", try XCTUnwrap(r["undo"]))], folder: root)
            XCTAssertEqual(log().count, 0, "Undo takes the entry away")
        }
        // where a part is bought is kept with it
        _ = try backend.call("workshopPart", [("id", .string(id)), ("part", .object([("name", .string("Switch")), ("how", .string("buy")), ("supplier", .string("Corner Hardware"))]))], folder: root)
        let b = try XCTUnwrap(Workshop.build(try backend.call("workshopGet", [("id", .string(id))], folder: root)))
        XCTAssertEqual(b.parts.first?.supplier, "Corner Hardware")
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
        let all = Workshop.partLists(b)
        XCTAssertEqual(all.needed.map(\.title), ["Drive", "Everything else"])
        XCTAssertEqual(all.needed.map(\.note), ["0 of 2 ready", "0 of 1 ready"])
        XCTAssertEqual(all.ready.map(\.title), ["Frame"])
        XCTAssertEqual([all.neededCount, all.readyCount], [3, 1])
        XCTAssertTrue(all.has("Base"))
        XCTAssertEqual(Workshop.partLists(b, .buy).needed.flatMap(\.rows).map(\.id), ["bearing"])
        XCTAssertFalse(Workshop.partLists(b, .buy).has("Base"))
        XCTAssertEqual(Workshop.partLists(b, find: "petg whe").needed.flatMap(\.rows).map(\.id), ["Wheel"])
        XCTAssertEqual(Workshop.partLists(b, find: "pin").needed.map(\.title), [""], "alone it needs no heading")
        let prints = Workshop.printGroups(b)
        XCTAssertEqual(prints.map(\.note), ["2 still to print"])
        XCTAssertEqual(prints[0].rows.map(\.id), ["Wheel", "Base"], "still to print first")
    }

    func testReadyStartsFoldedOnlyWhenItIsLong() throws {
        var b = try build()
        XCTAssertFalse(Workshop.partLists(b).startsFolded, "one ready part hides nothing")
        let base = try XCTUnwrap(b.part("Base"))
        for i in 0..<8 { var p = base; p.id = "more\(i)"; b.parts.append(p) }
        XCTAssertTrue(Workshop.partLists(b).startsFolded)
        b.parts.removeAll { $0.status != .ready }
        XCTAssertFalse(Workshop.partLists(b).startsFolded, "nothing is needed: the ready ones are the list")
    }

    func testAPartsLineAndWhatIsPrinting() throws {
        let b = try build()
        func line(_ id: String, _ on: Workshop.Printing? = nil) throws -> String { Workshop.line(try XCTUnwrap(b.part(id)), on, currency: "INR") }
        XCTAssertEqual(try line("Base"), "printed, PETG")
        XCTAssertEqual(try line("Wheel"), "to print, PETG")
        XCTAssertEqual(try line("bearing"), "ordered, Corner Hardware, \(Workshop.money(90, "INR"))", "both of them, and where it comes from")
        XCTAssertEqual(try line("pin_long"), "to make")
        func now(_ job: String, _ state: String = "RUNNING") throws -> Printer.Now {
            try XCTUnwrap(Printer.now(#"{"at": "2026-12-28T03:00", "state": "\#(state)", "job": "\#(job)", "percent": 50, "left": 55, "eta": {"time": "03:55"}}"#))
        }
        let at = try XCTUnwrap(TimeLog.date("2026-12-28T03:10"))
        let on = Workshop.printing(b, try now("wheel_plate_1.gcode.3mf"), at: at)
        XCTAssertEqual(on, Workshop.Printing(part: "Wheel", words: "printing", until: "03:55"))
        XCTAssertEqual(try line("Wheel", on), "printing, done at 3:55am, PETG")
        let wheel = try XCTUnwrap(b.part("Wheel"))
        XCTAssertEqual(Workshop.state(wheel, on), "printing")
        XCTAssertEqual(Workshop.state(wheel, nil), "still needed")
        XCTAssertEqual(Workshop.printing(b, try now("Wheel", "PAUSE"), at: at)?.words, "paused")
        XCTAssertNil(Workshop.printing(b, try now("Desk hook"), at: at), "another job")
        XCTAssertNil(Workshop.printing(b, try now("Wheel", "FINISH"), at: at))
        XCTAssertNil(Workshop.printing(b, try now("Wheel"), at: at.addingTimeInterval(86_400)), "an old report")
    }

    func testThePickedPartLeavesRoomForTheList() {
        XCTAssertEqual(Workshop.foot(column: 1000, tabs: 56, under: false), 450)
        XCTAssertEqual(Workshop.foot(column: 550, tabs: 56, under: true), 248)
        XCTAssertNil(Workshop.foot(column: 370, tabs: 56, under: true), "an iPhone: it takes the list's place")
        XCTAssertEqual(Workshop.foot(column: 370, tabs: 56, under: false), 167)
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
