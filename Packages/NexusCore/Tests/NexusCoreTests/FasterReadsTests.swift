import XCTest
@testable import NexusCore

/// Reading the folder again after a change (Dec 22 2026, the iPad's and iPhone's freezes): only what changed is parsed again, the look
/// for changes and the sums take the quick way, and every answer is the one the slow way gave.
final class FasterReadsTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("faster-\(UUID().uuidString)")
        try put("nexus.yaml", "nexus: 2\n")
        try put("classes/group.yaml", "label: Classes\norder: 1\nkind: class\ncolor: green\n")
        try put("classes/physics-hl/workstream.yaml", "id: physics-hl\nname: Physics HL\nweek_goal: 3\n")
        try put("classes/physics-hl/tasks.yaml", "tasks:\n  - id: aaaa\n    title: Sheet\n    subtasks:\n      - id: aaab\n        title: Q1\n  - id: aaac\n    title: Lab\n    also: [maths-aa]\n")
        try put("classes/maths-aa/workstream.yaml", "id: maths-aa\nname: Maths AA\nkind: project\ncolor: blue\n")
        try put("classes/maths-aa/tasks.yaml", "tasks:\n  - id: bbbb\n    title: Vectors\n  - id: bbbc\n    title: Done one\n    done: true\n")
        try put("inbox.yaml", "tasks:\n  - id: cccc\n    title: Buy tape\n")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func put(_ rel: String, _ text: String) throws {
        let u = root.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }

    /// The days off (nexus.yaml) and the bars of the Planner (planner/stretches.yaml), changed by the other device.
    func testDaysOffAndStretchesAreSeen() throws {
        XCTAssertEqual(DataFolder.load(root).daysOff, [])
        let first = DataFolder.fingerprint(root)
        try put("nexus.yaml", "nexus: 2\ndays_off: [2026-12-25, nonsense, 2026-12-26]\n")
        XCTAssertEqual(DataFolder.load(root).daysOff, ["2026-12-25", "2026-12-26"])
        XCTAssertEqual(DataFolder.load(root).daysOff, ["2026-12-25", "2026-12-26"]) // from the kept read
        XCTAssertNil(DataFolder.load(root).readOnlyReason)
        let second = DataFolder.fingerprint(root)
        XCTAssertNotEqual(second, first)
        try put(Stretches.file, "stretches: []\n")
        let third = DataFolder.fingerprint(root)
        XCTAssertNotEqual(third, second)
        try put(Stretches.file, "stretches: [] # touched\n")
        XCTAssertNotEqual(DataFolder.fingerprint(root), third)
        try put("nexus.yaml", "nexus: 3\n")
        let newer = DataFolder.load(root)
        XCTAssertNotNil(newer.readOnlyReason)
        XCTAssertEqual(newer.daysOff, [])
    }

    func testAReadAgainSeesEveryChange() throws {
        let first = DataFolder.load(root)
        XCTAssertEqual(first.order, ["bbbb", "bbbc", "aaaa", "aaab", "aaac", "cccc"])
        XCTAssertEqual(first.workstreams["physics-hl"]?.kind, "class") // the group's
        XCTAssertEqual(first.workstreams["physics-hl"]?.color, "green")
        XCTAssertEqual(first.workstreams["physics-hl"]?.weekGoal, 3)
        XCTAssertEqual(first.workstreams["maths-aa"]?.kind, "project") // its own
        XCTAssertEqual(first.workstreams["maths-aa"]?.color, "blue")

        // nothing changed: the same tasks
        let again = DataFolder.load(root)
        XCTAssertEqual(again.order, first.order)
        XCTAssertEqual(again.tasks, first.tasks)

        // a change that keeps the file's size is seen, whatever its time says
        let file = root.appendingPathComponent("classes/maths-aa/tasks.yaml")
        let at = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as! Date
        try put("classes/maths-aa/tasks.yaml", "tasks:\n  - id: bbbb\n    title: Vektors\n  - id: bbbc\n    title: Done one\n    done: true\n")
        try FileManager.default.setAttributes([.modificationDate: at], ofItemAtPath: file.path)
        XCTAssertEqual(DataFolder.load(root).tasks["bbbb"]?.title, "Vektors")

        // the group's kind changed: laid under a workstream whose own file did not
        try put("classes/group.yaml", "label: School\norder: 1\nkind: club\n")
        let s = DataFolder.load(root)
        XCTAssertEqual(s.groups.first?.label, "School")
        XCTAssertEqual(s.workstreams["physics-hl"]?.kind, "club")
        XCTAssertNil(s.workstreams["physics-hl"]?.color)

        // the workstream's id changed: its tasks are under the new one
        try put("classes/physics-hl/workstream.yaml", "id: physics\nname: Physics HL\n")
        XCTAssertEqual(DataFolder.load(root).tasks["aaaa"]?.workstream, "physics")
    }

    func testABrokenFileIsSaidEachTimeAndComesBack() throws {
        let good = try String(contentsOf: root.appendingPathComponent("inbox.yaml"), encoding: .utf8)
        _ = DataFolder.load(root)
        try put("inbox.yaml", "tasks:\n  - id: cccc\n    title: \"Buy tape\n")
        for _ in 0..<2 {
            let s = DataFolder.load(root)
            XCTAssertTrue(s.brokenFiles.contains("inbox.yaml"))
            XCTAssertNil(s.tasks["cccc"])
        }
        try put("inbox.yaml", good)
        let s = DataFolder.load(root)
        XCTAssertTrue(s.brokenFiles.isEmpty)
        XCTAssertEqual(s.tasks["cccc"]?.title, "Buy tape")
        // gone with its folder
        try FileManager.default.removeItem(at: root.appendingPathComponent("classes/maths-aa"))
        XCTAssertNil(DataFolder.load(root).tasks["bbbb"])
    }

    func testTheLookForChangesSeesWhatLoadReads() throws {
        var was = DataFolder.fingerprint(root)
        XCTAssertEqual(DataFolder.fingerprint(root), was)
        for (rel, text) in [("inbox.yaml", "tasks:\n  - id: cccc\n    title: Buy more tape\n"), ("nexus-day-order.yaml", "2026-12-22: [cccc]\n"),
                            ("classes/group.yaml", "label: C\n"), ("classes/physics-hl/tasks.yaml", "tasks: []\n"),
                            ("classes/new/workstream.yaml", "id: new\nname: New\n"), ("time/laptop/2026-12.yaml", "format: nexus-time/1\n"),
                            ("shortcuts/laptop.yaml", "keys: {}\n")] {
            try put(rel, text)
            let now = DataFolder.fingerprint(root)
            XCTAssertNotEqual(now, was, rel)
            was = now
        }
        // what no task screen reads is not a change
        try put("classes/physics-hl/notes.md", "x")
        try put(".nexus/state.yaml", "x")
        XCTAssertEqual(DataFolder.fingerprint(root), was)
    }

    func testFilesUnderAFolder() throws {
        try put("classes/physics-hl/files/b/two.pdf", "22")
        try put("classes/physics-hl/files/a one.pdf", "1")
        try put("classes/physics-hl/files/.hidden", "1")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("classes/physics-hl/files/link.pdf"),
                                                   withDestinationURL: root.appendingPathComponent("inbox.yaml"))
        let dir = root.path + "/classes/physics-hl/files"
        XCTAssertEqual(FolderScan.paths(dir), ["a one.pdf", "b/two.pdf"])
        XCTAssertEqual(FolderScan.files(dir) { $0 == "b" }.map(\.size), [1])
        XCTAssertEqual(FolderScan.paths(root.path + "/nowhere"), [])
        XCTAssertNil(FolderScan.stamp(dir))
        // a workstream's files for its page: its tasks and settings left out
        XCTAssertEqual(Set(DataFolder.files(root, in: "classes/physics-hl").map(\.path)),
                       ["classes/physics-hl/files/a one.pdf", "classes/physics-hl/files/b/two.pdf"])
        let u = root.appendingPathComponent("classes/physics-hl/files/a one.pdf")
        let real = try FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as! Date
        let said = DataFolder.files(root, in: "classes/physics-hl").first { $0.path.hasSuffix("one.pdf") }!.modified
        XCTAssertEqual(said.timeIntervalSince1970, real.timeIntervalSince1970, accuracy: 0.001)
    }

    func testOpenCountsAreTheListsOwn() {
        let p = Planning(DataFolder.load(root), today: "2026-12-22")
        for w in ["physics-hl", "maths-aa", "nowhere"] {
            XCTAssertEqual(p.openCount(w), p.open.filter { $0.shows(in: w) }.count, w)
        }
        XCTAssertEqual(p.openCount("maths-aa"), 2) // its own open one, and the one that is also there
        XCTAssertEqual(p.openCount(nil), 1)
    }

    func testStampsReadTheSameBothWays() {
        let zones = ["+05:30", "Z", "-08:00", "+00:00", "+14:00", "-03:30", "+05:45"]
        for y in [1999, 2000, 2024, 2026, 2027] {
            for m in 1...12 {
                for d in [1, 15, 28, 29, 30, 31] {
                    let s = String(format: "%04d-%02d-%02dT%02d:%02d:%02d", y, m, d, (m * 7 + d) % 24, (d * 13) % 60, (m * 11) % 60) + zones[(m + d) % zones.count]
                    XCTAssertEqual(TimeLog.date(s), TimeLog.slowDate(s), s)
                    if d <= 28 { XCTAssertNotNil(TimeLog.quickDate(s), s) }
                }
            }
        }
        for s in ["2026-11-16 10:00", "2026-11-16T10:00:00", "2026-11-16T10:00:00+0530", " 2026-11-16T10:00:00Z ", "2026-11-16T24:00:00Z",
                  "2026-02-30T10:00:00Z", "soon", "", "2026-11-16T10:00:0xZ", "2026-11-16T10:00:00*05:30"] {
            XCTAssertNil(TimeLog.quickDate(s), s)
            XCTAssertEqual(TimeLog.date(s), TimeLog.slowDate(s), s)
        }
        XCTAssertNotNil(TimeLog.date("2026-11-16 10:00"))
    }

    func testAChangeNamesTheFilesItWrote() {
        var c = Change(file: "a.yaml", before: "", after: "x", message: "", also: [Change(file: "b.yaml", before: "", after: "y", message: "")])
        XCTAssertEqual(c.paths, ["a.yaml", "b.yaml"])
        c.moved = .init(from: "a", to: "b")
        XCTAssertNil(c.paths) // a folder moved: anything under it
    }
}
