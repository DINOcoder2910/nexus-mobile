import XCTest
@testable import NexusCore

/// Editing waiting on, repeats, tags and the note, on the laptop's fixture folder: each edit reads back as written, keeps the
/// rest of the file, and Undo puts the file back byte for byte.
final class TaskFieldsTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        let src = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("data-vault")
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-fields-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: src, to: dir)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func reload() -> Snapshot { DataFolder.load(dir) }

    func testWaitingOnSomeoneAndNotAnyMore() throws {
        let e = TaskEditor(root: dir)
        var s = reload()
        let c = try e.setWaiting(s.tasks["lab4"]!, on: "Mr Kay, the technician", since: "2026-11-12", in: s)
        s = reload()
        XCTAssertEqual(s.tasks["lab4"]?.waitingOn, "Mr Kay, the technician")
        XCTAssertEqual(s.tasks["lab4"]?.waitingSince, "2026-11-12")
        XCTAssertTrue(c.after.contains("waiting: {on: \"Mr Kay, the technician\", since: 2026-11-12}"), c.after)
        _ = try e.setWaiting(s.tasks["lab7"]!, on: nil, since: nil, in: s)
        s = reload()
        XCTAssertNil(s.tasks["lab7"]?.waitingOn)
        XCTAssertEqual(s.problems, [])
    }

    /// a task's notes board (`board:`, the laptop's taskBoard): written, read back, taken off; a path that climbs out is not read
    func testTheNotesBoard() throws {
        let e = TaskEditor(root: dir)
        var s = reload()
        let c = try e.setBoard(s.tasks["lab4"]!, "notebooks/Chemistry HL/Task notes/Lab write-up.board", in: s)
        XCTAssertTrue(c.after.contains("board: notebooks/Chemistry HL/Task notes/Lab write-up.board"), c.after)
        s = reload()
        XCTAssertEqual(s.tasks["lab4"]?.board, "notebooks/Chemistry HL/Task notes/Lab write-up.board")
        _ = try e.setBoard(s.tasks["lab4"]!, "../elsewhere.board", in: s)
        s = reload()
        XCTAssertNil(s.tasks["lab4"]?.board)
        _ = try e.setBoard(s.tasks["lab4"]!, nil, in: s)
        s = reload()
        XCTAssertNil(s.tasks["lab4"]?.board)
        XCTAssertEqual(s.problems, [])
    }

    func testRepeats() throws {
        let e = TaskEditor(root: dir)
        var s = reload()
        _ = try e.setRepeat(s.tasks["lab4"]!, Repeat(freq: "week", on: ["fri"], until: "2026-12-18"), in: s)
        s = reload()
        let r = try XCTUnwrap(s.tasks["lab4"]?.every)
        XCTAssertEqual(r.freq, "week")
        XCTAssertEqual(r.on, ["fri"])
        XCTAssertEqual(r.until, "2026-12-18")
        _ = try e.setRepeat(s.tasks["lab4"]!, Repeat(freq: "week", on: ["mon", "thu"]), in: s)
        s = reload()
        XCTAssertEqual(s.tasks["lab4"]?.every?.on, ["mon", "thu"])
        _ = try e.setRepeat(s.tasks["lab4"]!, nil, in: s)
        s = reload()
        XCTAssertNil(s.tasks["lab4"]?.every)
    }

    /// A longer one gets the day it counts from, as the laptop's `repeat_from` (the same steps as its own test), and a missed day is
    /// ticked and unticked late as that day; every other line and unknown key stays.
    func testLongerRepeats() throws {
        let url = dir.appendingPathComponent("inbox.yaml")
        let start = "# mine\ntasks:\n  - id: m1\n    title: Rent  # the hall\n    every: {freq: month, on: 18, from: 2026-10-18}\n    ticked: [2026-10-18]\n    colour: blue\n  - id: m2\n    title: Club\n    added: 2026-11-01\n    mood: 3\n"
        try start.write(to: url, atomically: true, encoding: .utf8)
        let e = TaskEditor(root: dir), today = "2026-11-20"
        var s = reload()
        func text() throws -> String { try String(contentsOf: url, encoding: .utf8) }
        XCTAssertEqual(s.tasks["m1"]?.missedDay(today), "2026-11-18")
        XCTAssertEqual(s.tasks["m1"]?.missedWords(today), "for 18 Nov")
        XCTAssertEqual(TaskFact.of(s.tasks["m1"]!, today: today, byDay: true), TaskFact(.missed, "for 18 Nov", .near))
        XCTAssertFalse(Planning(s, today: today).dayPlan(on: "2026-11-21").contains { $0.id == "m1" }, "not tomorrow's too")
        _ = try e.tick(s.tasks["m1"]!, in: s, today: today)
        s = reload()
        XCTAssertEqual(s.tasks["m1"]?.tickedDays, ["2026-11-18"])
        XCTAssertFalse(s.tasks["m1"]!.done)
        XCTAssertTrue(s.tasks["m1"]!.isDone(on: today), "its circle stays ticked")
        XCTAssertFalse(Planning(s, today: today).todayPlan.contains { $0.id == "m1" })
        _ = try e.untick(s.tasks["m1"]!, in: s, today: today)
        s = reload()
        XCTAssertEqual(s.tasks["m1"]?.missedDay(today), "2026-11-18")
        func set(_ r: Repeat) throws -> NexusTask {
            _ = try e.setRepeat(s.tasks["m2"]!, r, in: s, today: today)
            s = reload()
            return s.tasks["m2"]!
        }
        var t = try set(Repeat(freq: "month", on: ["1"]))
        XCTAssertEqual(t.every?.from, "2026-12-01")
        XCTAssertEqual(t.repeatWords, "Monthly on the 1st")
        XCTAssertNil(t.missedDay(today))
        t = try set(Repeat(freq: "2 weeks", on: ["thu"]))
        XCTAssertEqual(t.every?.from, "2026-11-26")
        t = try set(Repeat(freq: "2 weeks", on: ["mon"]))
        XCTAssertEqual(t.every?.from, "2026-12-07", "in step with the weeks it had")
        t = try set(Repeat(freq: "2 weeks", on: ["mon"], until: "2027-01-31"))
        XCTAssertEqual(t.every?.from, "2026-12-07", "an end alone leaves it")
        t = try set(Repeat(freq: "year", on: ["03-14"]))
        XCTAssertEqual(t.every?.from, "2027-03-14")
        t = try set(Repeat(freq: "week", on: ["mon"]))
        XCTAssertNil(t.every?.from)
        let after = try text()
        for line in ["# mine", "title: Rent  # the hall", "every: {freq: month, on: 18, from: 2026-10-18}", "colour: blue", "mood: 3"] {
            XCTAssertTrue(after.contains(line), "lost: \(line)\n\(after)")
        }
        XCTAssertEqual(s.problems, [])
    }

    /// `every:` written as words, as the laptop reads it.
    func testRepeatsInWords() throws {
        let url = dir.appendingPathComponent("inbox.yaml")
        try "tasks:\n  - {id: w1, title: A, added: 2026-11-05, every: month until 2027-06-01}\n  - {id: w2, title: B, added: 2026-11-05, every: 2 weeks}\n  - {id: w3, title: C, added: 2026-11-05, every: month on 15}\n".write(to: url, atomically: true, encoding: .utf8)
        let s = reload()
        XCTAssertEqual(s.tasks["w1"]?.repeatWords, "Monthly on the 5th until 1 Jun 2027")
        XCTAssertEqual(s.tasks["w2"]?.repeatWords, "Every 2 weeks on Thursday")
        XCTAssertNil(s.tasks["w3"]?.repeatRule)
    }

    func testTagsAreCleanedAndKeptOnce() throws {
        let e = TaskEditor(root: dir)
        var s = reload()
        _ = try e.setTags(s.tasks["lab4"]!, ["#summative", "lab", "Lab", " "], in: s)
        s = reload()
        XCTAssertEqual(s.tasks["lab4"]?.tags, ["summative", "lab"])
        _ = try e.setTags(s.tasks["lab4"]!, [], in: s)
        s = reload()
        XCTAssertEqual(s.tasks["lab4"]?.tags, [])
    }

    func testTheNoteIsABlockAndUndoPutsItBack() throws {
        let e = TaskEditor(root: dir)
        var s = reload()
        let file = s.tasks["lab4"]!.file
        let original = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
        let c = try e.setNote(s.tasks["lab4"]!, "Bring the lab book.\n\n  Page 12: titration", in: s)
        s = reload()
        XCTAssertEqual(s.tasks["lab4"]?.note, "Bring the lab book.\n\n  Page 12: titration\n")
        XCTAssertEqual(s.tasks["lab4"]?.est, "15m")
        XCTAssertEqual(s.problems, [])
        try e.undo(c)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8), original)
    }

    func testANoteOnATaskThatHadNone() throws {
        let e = TaskEditor(root: dir)
        var s = reload()
        _ = try e.setNote(s.tasks["lab7"]!, "First line\n\nThird line", in: s)
        s = reload()
        XCTAssertEqual(s.tasks["lab7"]?.note, "First line\n\nThird line\n")
        XCTAssertEqual(s.tasks["lab7"]?.waitingOn, "Ms Sutton")
        _ = try e.setNote(s.tasks["lab7"]!, "", in: s)
        s = reload()
        XCTAssertNil(s.tasks["lab7"]?.note)
    }

    func testBlockScalar() {
        XCTAssertEqual(YamlEdit.blockScalar(key: "note", text: "a\n\nb  \n"), ["note: |", "  a", "", "  b"])
        XCTAssertEqual(YamlEdit.blockScalar(key: "note", text: "  indented"), ["note: |2", "    indented"])
        XCTAssertEqual(YamlEdit.flowScalar("Ms Sutton"), "Ms Sutton")
        XCTAssertEqual(YamlEdit.flowScalar("a, b"), "'a, b'")
    }
}
