import XCTest
@testable import NexusCore

/// Checklists he keeps (Checklists.swift): the shared cases, the files of `checklists/`, and a list added to a task or captured with one.
final class ChecklistsTests: XCTestCase {
    var dir: URL!
    var editor: TaskEditor { TaskEditor(root: dir) }
    var lists: ChecklistFolder { ChecklistFolder(editor) }
    let day = "2027-01-02"

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-lists-\(UUID().uuidString)")
        try put("nexus.yaml", "nexus: 2\n")
        try put("inbox.yaml", "tasks:\n  - id: goa\n    title: Goa trip\n    subtasks:\n      - id: a\n        title: medicines\n        done: 2027-01-01\n"
            + "      - id: b\n        title: Clothes\n        est: 1.5h\n        due: 2027-01-05\n        subtasks:\n          - {id: c, title: Hat}\n  - id: next\n    title: Next\n")
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func put(_ rel: String, _ text: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }
    func text(_ rel: String) -> String? { try? String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8) }
    func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("checklists").path)) ?? []).sorted() }
    func item(_ title: String, _ depth: Int = 0, _ est: String? = nil) -> Checklist.Item { Checklist.Item(title: title, depth: depth, est: est) }

    // MARK: the shared cases

    func testSharedCases() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/checklists/cases.json")
        let c = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        func all(_ key: String) throws -> [[String: Any]] {
            let list = try XCTUnwrap(c[key] as? [[String: Any]], key)
            XCTAssertFalse(list.isEmpty, key)
            return list
        }
        func items(_ any: Any?) -> [Checklist.Item] {
            (any as? [[String: Any]] ?? []).map { item($0["title"] as? String ?? "", $0["depth"] as? Int ?? -1, $0["est"] as? String) }
        }
        let starters = try all("starters")
        XCTAssertEqual(Checklists.starters.map(\.name), starters.map { $0["name"] as? String ?? "" })
        XCTAssertEqual(Checklists.starters.map(\.text), starters.map { $0["text"] as? String ?? "" })
        for x in try all("read") { XCTAssertEqual(Checklists.read(x["text"] as? String ?? ""), items(x["items"]), "\(x["name"] ?? "")") }
        for x in try all("typed") { XCTAssertEqual(Checklists.typed(x["text"] as? String ?? ""), items(x["items"]), "\(x["name"] ?? "")") }
        for x in try all("write") { XCTAssertEqual(Checklists.write(items(x["items"]), old: x["old"] as? String), x["text"] as? String, "\(x["name"] ?? "")") }
        for x in try all("add") {
            let got = Checklists.addPlan(items(x["items"]), has: x["has"] as? [String] ?? [])
            XCTAssertEqual(got.added, items(x["added"]), "\(x["name"] ?? "")")
            XCTAssertEqual(got.skipped, x["skipped"] as? Int, "\(x["name"] ?? "")")
        }
        for x in try all("names") { XCTAssertEqual(Checklists.cleanName(x["typed"] as? String ?? ""), x["name"] as? String, "\(x["typed"] ?? "")") }
    }

    func testWhatTheEditorShowsReadsBack() {
        for s in Checklists.starters {
            let items = Checklists.read(s.text)
            XCTAssertEqual(Checklists.typed(Checklists.plain(items)), items)
            XCTAssertEqual(Checklists.write(items, old: nil), s.text)
        }
        XCTAssertEqual(Checklists.write([item("New")], old: "Only words\r\n"), "Only words\r\n\r\n- New\r\n")
        XCTAssertEqual(Checklists.write([item("New")], old: "Top\r\n- A\r\n- B\r\nEnd\r\n"), "Top\r\n- New\r\nEnd\r\n")
        XCTAssertEqual(Checklists.write([item("New")], old: "- A"), "- New\n")
        XCTAssertEqual(Checklists.write([item("A")], old: "* [ ] A\n"), "* [ ] A\n", "nothing changed, nothing rewritten")
        XCTAssertEqual(Checklists.read("\u{feff}- A(1H 30M)\n- B (1h30)\n"), [item("A", 0, "1h30m"), item("B (1h30)")])
    }

    // MARK: the files

    func testStartersAreWrittenWithTheFirstChangeAndUndoTakesThemAway() throws {
        XCTAssertEqual(lists.lists().map(\.name), ["Packing", "Exam bag", "IA hand-in"])
        XCTAssertEqual(files(), [], "showing them writes nothing")

        let made = try lists.save("Beach: day", [item("Towel"), item("Sun cream", 1)])
        XCTAssertEqual(files(), ["Beach day.md", "Exam bag.md", "IA hand-in.md", "Packing.md"])
        XCTAssertEqual(text("checklists/Beach day.md"), "- Towel\n  - Sun cream\n")
        try editor.undo(made)
        XCTAssertEqual(files(), [])

        let gone = try lists.delete("packing")
        XCTAssertEqual(files(), ["Exam bag.md", "IA hand-in.md"])
        try editor.undo(gone)
        XCTAssertEqual(files(), [])
        XCTAssertEqual(lists.lists().count, 3)

        let renamed = try lists.save("Trips", [item("Bag")], was: "Packing")
        XCTAssertEqual(files(), ["Exam bag.md", "IA hand-in.md", "Trips.md"])
        try editor.undo(renamed)
        XCTAssertEqual(files(), [])
    }

    func testEditRenameDeleteAndTheirUndo() throws {
        let old = "For any trip.\n\n- Old\n\nBuy the rest there.\n"
        try put("checklists/Packing.md", old)
        try put("checklists/Gym.md", "- Shoes\n")
        XCTAssertEqual(lists.lists().map(\.name), ["Gym", "Packing"])

        let c = try lists.save("Travel", [item("New", 0, "30m")], was: "Packing")
        XCTAssertEqual(files(), ["Gym.md", "Travel.md"])
        XCTAssertEqual(text("checklists/Travel.md"), "For any trip.\n\n- New (30m)\n\nBuy the rest there.\n")
        XCTAssertEqual(Set(c.paths ?? []), ["checklists/Travel.md", "checklists/Packing.md"], "sync is told both")
        try editor.undo(c)
        XCTAssertEqual(files(), ["Gym.md", "Packing.md"])
        XCTAssertEqual(text("checklists/Packing.md"), old)

        // another case of a name is the same list, and a name he has is only written over when he was told so
        XCTAssertThrowsError(try lists.save("packing", [item("X")]))
        XCTAssertThrowsError(try lists.save("gym", [item("X")], was: "Packing"))
        XCTAssertThrowsError(try lists.save("//", [item("X")]))
        XCTAssertEqual(text("checklists/Packing.md"), old)
        _ = try lists.save("PACKING", [item("X")], replace: true)
        XCTAssertEqual(files(), ["Gym.md", "Packing.md"])

        let d = try lists.delete("Gym")
        XCTAssertEqual(files(), ["Packing.md"])
        try put("checklists/Gym.md", "- Someone else's\n")
        XCTAssertThrowsError(try editor.undo(d), "a file that came back meanwhile isn't written over")
        try FileManager.default.removeItem(at: dir.appendingPathComponent("checklists/Gym.md"))
        try editor.undo(d)
        XCTAssertEqual(text("checklists/Gym.md"), "- Shoes\n")
    }

    // MARK: with a task

    func testAddToATaskTwiceAndUndo() throws {
        let before = text("inbox.yaml")
        var s = DataFolder.load(dir)
        var t = try XCTUnwrap(s.tasks["goa"])
        let packing = Checklists.read(Checklists.starters[0].text)
        let plan = Checklists.addPlan(packing, has: s.children(of: t).map(\.title))
        XCTAssertEqual(plan.added.count, 6)
        XCTAssertEqual(Checklists.addedWords("Packing", added: 6, skipped: plan.skipped), "Added 6 from Packing · 2 were already there")
        let items = plan.added + [item("Bag", 0, "1h30m"), item("Small", 1), item("Smaller", 2), item("Last")]
        let c = try editor.addItems(items, under: t, in: s, today: day, message: "m")
        s = DataFolder.load(dir)
        t = try XCTUnwrap(s.tasks["goa"])
        XCTAssertEqual(s.children(of: t).map(\.title), ["medicines", "Clothes", "Passport, tickets and money", "Phone and laptop chargers", "Plug adapter",
                                                       "Toothbrush and wash bag", "Headphones", "Water bottle", "Bag", "Last"])
        let bag = try XCTUnwrap(s.children(of: t).first { $0.title == "Bag" })
        XCTAssertEqual(bag.est, "1h30m")
        let small = try XCTUnwrap(s.children(of: bag).first)
        XCTAssertEqual(s.children(of: small).map(\.title), ["Smaller"])
        XCTAssertEqual(Checklists.addPlan(items, has: s.children(of: t).map(\.title)).added, [], "adding twice doubles nothing")
        try editor.undo(c)
        XCTAssertEqual(text("inbox.yaml"), before)
    }

    func testSavingFromATaskKeepsTitlesDepthAndEstimates() throws {
        let s = DataFolder.load(dir)
        let t = try XCTUnwrap(s.tasks["goa"])
        XCTAssertEqual(Checklists.items(from: t, in: s), [item("medicines"), item("Clothes", 0, "1h30m"), item("Hat", 1)])
    }

    func testACapturedLineWithAListIsOneStep() throws {
        let before = text("inbox.yaml")
        let s = DataFolder.load(dir)
        let p = CaptureParse.parseLine("Pack for Goa #trip; passport, tickets and money; Snacks 15m", in: s, today: day, commands: false)
        let packing = Checklists.read(Checklists.starters[0].text)
        let got = try editor.addCaptured(p, list: packing, to: "inbox.yaml", parent: nil, due: "2027-01-09", plan: [], key: false, est: nil, in: s, today: day, message: "Added")
        let now = DataFolder.load(dir)
        let t = try XCTUnwrap(now.tasks[got.id])
        XCTAssertEqual(t.title, p.title)
        XCTAssertEqual(t.due, "2027-01-09")
        XCTAssertEqual(now.children(of: t).map(\.title).prefix(3), ["passport, tickets and money", "Snacks", "Phone and laptop chargers"])
        XCTAssertEqual(got.subs, 9)
        XCTAssertEqual(now.descendants(of: t).count, 12)
        XCTAssertEqual(got.change.after, text("inbox.yaml"))
        try editor.undo(got.change)
        XCTAssertEqual(text("inbox.yaml"), before)
    }
}
