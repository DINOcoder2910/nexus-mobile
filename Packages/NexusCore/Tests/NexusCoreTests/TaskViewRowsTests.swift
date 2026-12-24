import XCTest
@testable import NexusCore

/// What a Tasks view lists (TaskViewRows.swift), the same for the Tasks screen and the view kept on the Second screen: its places and
/// tags, what it hides, its sections, Shortest first, the cut to a few rows, and a view that was forgotten.
final class TaskViewRowsTests: XCTestCase {
    var dir: URL!
    var p: Planning!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-viewrows-\(UUID().uuidString)")
        func write(_ rel: String, _ text: String) throws {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try write("nexus.yaml", "nexus: 2\n")
        try write("inbox.yaml", "tasks:\n  - id: in1\n    title: Sign the form\n    tags: [admin]\n    est: 15m\n")
        try write("classes/group.yaml", "label: Classes\n")
        try write("classes/chemistry/workstream.yaml", "id: chem\nname: Chemistry HL\ncolor: green\n")
        try write("classes/chemistry/tasks.yaml", "tasks:\n  - id: c1\n    title: Lab write-up\n    due: 2026-11-18\n    tags: [lab]\n    est: 2h\n  - id: c2\n    title: Redox set\n    due: 2026-11-25\n    est: 1h\n")
        try write("classes/physics/workstream.yaml", "id: phys\nname: Physics HL\ncolor: blue\n")
        try write("classes/physics/tasks.yaml", "tasks:\n  - id: p1\n    title: Pendulum lab\n    tags: [lab, admin]\n    due: 2026-11-20\n    est: 30m\n")
        p = Planning(DataFolder.load(dir), today: "2026-11-20")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func view(group: String = "none", ws: [String] = [], tags: [String] = [], short: Bool = false, hideWs: [String] = [], hideTags: [String] = [], lens: Planning.Lens = .all) -> TaskView {
        TaskView(name: "V", lens: lens, view: "list", group: group, ws: ws, tags: tags, short: short, hideWs: hideWs, hideTags: hideTags)
    }
    private func ids(_ v: TaskView) -> [String] { v.rows(p).map(\.id) }

    func testAPlainViewIsItsLensAsItIs() {
        XCTAssertEqual(ids(view()), TaskLenses.rows(p, .all).map(\.id))
        XCTAssertEqual(Set(ids(view())), ["in1", "c1", "c2", "p1"])
        XCTAssertEqual(ids(view(lens: .deadlines)), TaskLenses.rows(p, .deadlines).map(\.id))
    }

    func testPlacesAndTagsKeepTheirTasks() {
        XCTAssertEqual(Set(ids(view(ws: ["chem"]))), ["c1", "c2"])
        XCTAssertEqual(ids(view(ws: ["inbox"])), ["in1"], "the Inbox is a place too")
        XCTAssertEqual(Set(ids(view(tags: ["lab"]))), ["c1", "p1"])
        XCTAssertEqual(ids(view(ws: ["phys"], tags: ["lab"])), ["p1"], "a place and a tag: both")
        var t = p.s.tasks["c2"]!
        t.also = ["phys"]
        XCTAssertTrue(TaskView.picks(t, ws: ["phys"], tags: []), "a task also in a place counts there")
    }

    func testWhatIsHiddenIsLeftOut() {
        XCTAssertEqual(Set(ids(view(hideWs: ["chem"]))), ["in1", "p1"])
        XCTAssertEqual(Set(ids(view(hideTags: ["admin"]))), ["c1", "c2"])
        XCTAssertEqual(ids(view(tags: ["lab"], hideTags: ["admin"])), ["c1"], "hidden wins over picked")
    }

    func testShortestFirst() {
        XCTAssertEqual(ids(view(short: true)), ["in1", "p1", "c2", "c1"])
    }

    func testSections() {
        let plain = view().sections(p) { _ in "x" }
        XCTAssertEqual(plain.map(\.name), [""], "not grouped: one section without a name")
        let bySubject = view(group: "subject", short: true).sections(p) { $0.workstream == "chem" ? "Chemistry HL" : $0.workstream ?? "Inbox" }
        XCTAssertEqual(bySubject.map(\.key), ["inbox", "phys", "chem"], "in the order the list has them")
        XCTAssertEqual(bySubject.last?.name, "Chemistry HL")
        XCTAssertEqual(bySubject.last?.rows.map(\.id), ["c2", "c1"])
        let byDay = view(group: "when").sections(p) { _ in "" }
        XCTAssertEqual(byDay.map(\.key), ["when-late", "when-today", "when-week", "when-none"])
        XCTAssertEqual(byDay.first?.rows.map(\.id), ["c1"])
        XCTAssertTrue(view(group: "subject", ws: ["gone"]).sections(p) { _ in "" }.isEmpty)
        XCTAssertTrue(view(ws: ["gone"]).sections(p) { _ in "" }.isEmpty, "nothing to show, no section")
    }

    func testTheCutKeepsTheFirstRowsInOrder() {
        let all = view(group: "subject", short: true).sections(p) { _ in "" }
        XCTAssertEqual(TaskView.cut(all, max: 3).map { $0.rows.map(\.id) }, [["in1"], ["p1"], ["c2"]])
        XCTAssertEqual(TaskView.cut(all, max: 1).map(\.key), ["inbox"])
        XCTAssertEqual(TaskView.cut(all, max: 40), all)
    }

    func testAForgottenViewIsNoView() {
        let v = view()
        XCTAssertEqual(TaskView.chosen("V", in: [v]), v)
        XCTAssertNil(TaskView.chosen("V", in: []), "forgotten: the screen's own list")
        XCTAssertNil(TaskView.chosen("", in: [v]))
        var changed = v
        changed.ws = ["chem"]
        XCTAssertEqual(TaskView.chosen("V", in: [changed])?.ws, ["chem"], "changed on the laptop: as it is now")
    }
}
