import XCTest
@testable import NexusCore

/// Your tools (MyTools.swift): what the backend says about a tool, what its page may say, when a press counts, undo and redo; and the
/// backend itself (nexus mytools.rs in the core library) reading and changing only what a tool was made to.
final class MyToolsTests: XCTestCase {
    private func json(_ s: String) -> JSONValue { (try? JSONValue.parse(s)) ?? .null }

    func testAToolAndWhatItCanReach() throws {
        let t = try XCTUnwrap(MyTool(json(#"{"id": "exam-countdown", "name": "Exam countdown", "about": "Days to each paper", "icon": "clock", "reads": [{"id": "exams", "label": "Your exams"}, {"id": "time", "label": "Your tracked time"}], "changes": [], "edited": "2026-12-21T10:00:00.000Z", "asks": [{"v": 1, "at": "2026-12-21T10:00:00.000Z", "text": "A countdown", "say": null}]}"#)))
        XCTAssertEqual(t.symbol, "clock")
        XCTAssertEqual(t.can, "It reads your exams and your tracked time. It changes nothing in Nexus.")
        XCTAssertEqual(t.asks, [MyTool.Ask(version: 1, at: "2026-12-21T10:00:00.000Z", text: "A countdown", say: "")])
        XCTAssertNil(MyTool(json(#"{"name": "No id"}"#)))
        XCTAssertEqual(MyTool.listed(["Tick a task", "Add a task", "Log time"]), "tick a task, add a task and log time")
    }

    func testWhatAPageMaySay() {
        XCTAssertEqual(MyToolMessage(#"{"nexusTool":1,"type":"get","n":3,"what":"tasks","with":{"show":"open"}}"#), .get(n: 3, what: "tasks", with: json(#"{"show":"open"}"#)))
        XCTAssertEqual(MyToolMessage(#"{"nexusTool":1,"type":"do","n":4,"do":[{"do":"tick","id":"a"}]}"#), .change(n: 4, list: json(#"[{"do":"tick","id":"a"}]"#)))
        XCTAssertEqual(MyToolMessage(#"{"nexusTool":1,"type":"keep","kept":[1]}"#), .keep(.object([])), "a tool keeps an object")
        XCTAssertEqual(MyToolMessage(#"{"nexusTool":1,"type":"open","to":{"place":"tasks"}}"#), .open(.place("tasks")))
        XCTAssertNil(MyToolMessage(#"{"nexusTool":1,"type":"open","to":{"place":"settings"}}"#))
        XCTAssertNil(MyToolMessage(#"{"type":"do","n":4,"do":[]}"#))
        XCTAssertNil(MyToolMessage(#"{"nexusTool":1,"type":"delete","n":1}"#))
        XCTAssertNil(MyToolMessage("not json"))
    }

    func testAPressCountsForAMoment() {
        var g = PressGate()
        let t = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(g.open(at: t), "nothing pressed yet")
        g.press(at: t)
        XCTAssertTrue(g.open(at: t.addingTimeInterval(1)))
        XCTAssertFalse(g.open(at: t.addingTimeInterval(6)))
    }

    func testUndoAndRedoStepThroughChangesAndWhatItKeeps() {
        var s = MyToolSteps()
        let t = Date(timeIntervalSince1970: 1000)
        let a = json(#"{"goal":"1"}"#), b = json(#"{"goal":"12"}"#), none = JSONValue.object([])
        s.kept(none, a, at: t)
        s.kept(a, b, at: t.addingTimeInterval(0.4))
        XCTAssertEqual(s.done, [.keep(before: none, after: b)], "typing is one step")
        s.changed(.array([]), action: "x1")
        s.changed(.array([]), action: "x2")
        XCTAssertEqual(s.back(action: "x1"), .change(list: .array([]), action: "x1"), "a toast's Undo takes its own step")
        XCTAssertNil(s.back(action: "x1"))
        XCTAssertEqual(s.back(), .change(list: .array([]), action: "x2"))
        XCTAssertEqual(s.back(), .keep(before: none, after: b))
        XCTAssertNil(s.back())
        let again = s.again()
        XCTAssertEqual(again, .keep(before: none, after: b))
        if let again { s.redone(again) }
        XCTAssertEqual(s.undone.count, 2)
        s.kept(b, a, at: t.addingTimeInterval(9))
        XCTAssertTrue(s.undone.isEmpty, "something new: nothing to do again")
    }

    func testTheBackendKeepsAToolToItsList() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mytools-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func put(_ rel: String, _ text: String) throws {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try put("nexus.yaml", "groups:\n  - id: classes\n    label: Classes\n    kind: class\n")
        try put("classes/chem/workstream.yaml", "id: chem\nname: Chemistry HL\nkind: class\ncolor: green\n")
        try put("classes/chem/tasks.yaml", "tasks:\n  - id: c1\n    title: Redox set\n")
        try put("inbox.yaml", "tasks: []\n")
        try put("Tools/open-work/tool.json", #"{"format": "nexus-tool/1", "id": "open-work", "name": "Open work", "about": "", "icon": "flag", "reads": ["tasks"], "changes": ["tick"], "version": 1, "made": "", "edited": "", "asks": []}"#)
        try put("Tools/open-work/page.html", "<script>nexus.show(() => 1)</script>")
        let backend = SharedBackend()
        let id: (String, JSONValue) = ("id", .string("open-work"))
        XCTAssertEqual((try backend.call("myTools", folder: dir)["tools"]?.array ?? []).compactMap(MyTool.init).map(\.name), ["Open work"])
        let rows = try backend.call("myToolRead", [id, ("what", .string("tasks"))], folder: dir)
        XCTAssertEqual(rows.array?.first?["title"]?.string, "Redox set")
        XCTAssertThrowsError(try backend.call("myToolRead", [id, ("what", .string("grades"))], folder: dir))
        XCTAssertThrowsError(try backend.call("myToolDo", [id, ("do", json(#"{"do": "addTask", "title": "x"}"#))], folder: dir))
        let r = try backend.call("myToolDo", [id, ("do", json(#"{"do": "tick", "id": "c1"}"#))], folder: dir)
        XCTAssertEqual(r["action"]?["words"]?.string, "Open work: ticked “Redox set”")
    }
}
