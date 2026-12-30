import XCTest
@testable import NexusCore

/// The Inbox's rules (NexusCore InboxQueue), on the laptop's own cases (nexus desktop/tests/tosort.mjs, queue.ts): the quiet line, what
/// the main button does, the places offered, what comes next; and a place, a day and a length written as one step with one Undo.
final class InboxQueueTests: XCTestCase {
    private let today = "2026-12-28" // a Monday

    private func row(_ title: String = "Vocab test prep", sender: String? = nil, via: String? = nil, waiting: String? = nil, due: String? = nil, days: [String] = [], est: Int = 0, age: Int? = 0) -> InboxQueue.Row {
        InboxQueue.Row(title: title, sender: sender, via: via, waitingOn: waiting, due: due, days: days, est: est, age: age)
    }
    private func words(_ r: InboxQueue.Row) -> String { InboxQueue.quietWords(r, today: today) }

    func testQuietLine() {
        XCTAssertEqual(words(row()), "Added today")
        XCTAssertEqual(words(row(age: 1)), "Added yesterday")
        XCTAssertEqual(words(row(age: 4)), "Added on Thursday")
        XCTAssertEqual(words(row(age: 9)), "9 days here")
        XCTAssertTrue(InboxQueue.quietLine(row(age: 9), today: today).old)
        XCTAssertFalse(InboxQueue.quietLine(row(age: 7), today: today).old)
        XCTAssertEqual(words(row(age: nil)), "", "with no date it was added it says nothing")
        XCTAssertEqual(words(row(sender: "Ms Rao", via: "Email · Ms Rao: Field trip", due: "2026-12-30", age: 1)), "From Ms Rao's mail, due Wed")
        XCTAssertEqual(words(row(due: "2026-12-29", age: 9)), "Due tomorrow", "a deadline matters more than its age")
        XCTAssertEqual(words(row(due: "2026-12-20")), "Past its deadline")
        XCTAssertEqual(words(row(waiting: "Dad", due: "2026-12-29")), "Waiting on Dad")
        XCTAssertEqual(words(row(due: "2026-12-29", days: ["2027-01-10"])), "Back Sun 10 Jan")
        XCTAssertEqual(words(row(via: "Mail", age: 24)), "From Mail, 24 days here")
        XCTAssertEqual(words(row("Submit the essay — Schoology", age: 0)), "From Schoology, today")
        XCTAssertEqual(words(row(via: "Email from Ms Rao: Lab report (school mail)", age: nil)), "From Ms Rao's school mail")
    }

    func testDatesWords() {
        XCTAssertEqual(InboxQueue.dateFrom("Email · Mr Shah: Museum"), "from Mr Shah's mail")
        XCTAssertEqual(InboxQueue.dateFrom("WhatsApp · Maths AA HL"), "WhatsApp · Maths AA HL")
        XCTAssertNil(InboxQueue.sender("Email · "))
        XCTAssertNil(InboxQueue.sender(nil))
        XCTAssertEqual(InboxQueue.dateWhen("2027-01-01", time: "10:00", today: today), "Fri 10am")
        XCTAssertEqual(InboxQueue.dateWhen("2026-12-28", time: "14:30", today: today), "Today 2:30pm")
        XCTAssertEqual(InboxQueue.dateWhen("2027-01-06", time: nil, today: today), "In 9 days")
        XCTAssertEqual(InboxQueue.dateWhen("2026-12-25", time: "10:00", today: today), "3 days late")
        XCTAssertEqual(InboxQueue.dateWhen("", time: nil, today: today), "No day")
    }

    func testWhatTheMainButtonDoes() {
        let r = row(days: ["2026-12-30"], est: 45)
        var d = InboxQueue.draft(r, guess: nil, today: today)
        XCTAssertEqual(d, InboxQueue.Draft(place: nil, day: "2026-12-30", est: 45))
        XCTAssertNil(InboxQueue.does(r, d, today: today), "nothing chosen, nothing to do")
        d.est = 60
        XCTAssertEqual(InboxQueue.does(r, d, today: today), .save)
        XCTAssertFalse(InboxQueue.moves(on: .save), "it still waits for its place")
        d.day = "2026-12-29"
        XCTAssertEqual(InboxQueue.does(r, d, today: today), .plan)
        d.someday = true
        XCTAssertEqual(InboxQueue.does(r, d, today: today), .park)
        d.place = "spanish"
        XCTAssertEqual(InboxQueue.does(r, d, today: today), .file)
        XCTAssertEqual(InboxQueue.does(row(), InboxQueue.draft(row(), guess: "spanish", today: today), today: today), .file, "a guess is ready to file")
    }

    func testPlanAndWords() {
        let r = row(days: ["2026-12-20", "2026-12-30", "2027-01-05"], est: 45)
        let was = r.days.map { PlanEntry(day: $0, time: nil) }
        var d = InboxQueue.draft(r, guess: "spanish", today: today)
        XCTAssertNil(InboxQueue.plan(was, r, d, today: today), "its day stays")
        XCTAssertEqual(InboxQueue.said(r, d, place: "Spanish", today: today), "Filed in Spanish")
        d.day = "2026-12-29"; d.est = 60
        XCTAssertEqual(InboxQueue.plan(was, r, d, today: today)?.map(\.day), ["2026-12-20", "2026-12-29", "2027-01-05"], "the next day moves, the others stay")
        XCTAssertEqual(InboxQueue.said(r, d, place: "Spanish", today: today), "Filed in Spanish, planned for tomorrow")
        d.place = nil
        XCTAssertEqual(InboxQueue.said(r, d, place: nil, today: today), "Planned for tomorrow: Vocab test prep")
        d.day = "2026-12-30"
        XCTAssertEqual(InboxQueue.said(r, d, place: nil, today: today), "About 1 hour: Vocab test prep")
        d.someday = true
        XCTAssertNil(InboxQueue.plan(was, r, d, today: today))
        XCTAssertEqual(InboxQueue.said(r, d, place: nil, today: today), "Parked for someday: Vocab test prep")
        XCTAssertEqual(InboxQueue.short("Reply to the robotics club about the summer workshop — Mail"), "Reply to the robotics club about the…")
    }

    func testChoices() {
        XCTAssertEqual(InboxQueue.near(today), ["2026-12-28", "2026-12-29", "2026-12-30"])
        XCTAssertEqual(InboxQueue.near("2026-12-31").last, "2027-01-04", "past the weekend")
        XCTAssertEqual(InboxQueue.lengths(45), [15, 30, 45, 60, 120])
        XCTAssertEqual(InboxQueue.lengths(0), [15, 30, 60, 120])
        XCTAssertEqual([45, 60, 90, 120].map(InboxQueue.length), ["45 min", "1 hour", "1h 30m", "2 hours"])
        let open = [(id: "eng", n: 5), (id: "chem", n: 6), (id: "maths", n: 6), (id: "spanish", n: 2)]
        XCTAssertEqual(InboxQueue.places(guess: "spanish", others: ["spanish"], open: open), ["spanish", "chem", "maths"])
        XCTAssertEqual(InboxQueue.places(guess: nil, others: ["eng", "phys", "phys"], open: open), ["phys", "eng", "chem"])
        let names = [(id: "a", name: "Maths AA HL"), (id: "b", name: "Applied maths club"), (id: "c", name: "Spanish")]
        XCTAssertEqual(InboxQueue.find("mat", in: names), ["a", "b"])
        XCTAssertEqual(InboxQueue.find("app", in: names), ["b"])
        XCTAssertEqual(InboxQueue.find(" ", in: names).count, 3)
        XCTAssertEqual(InboxQueue.find("zzz", in: names), [])
    }

    func testWhatComesNext() {
        let keys = ["a", "b", "c", "d"]
        XCTAssertEqual(InboxQueue.after("a", in: keys), "b")
        XCTAssertEqual(InboxQueue.after("d", in: keys), "a", "round to the start")
        XCTAssertEqual(InboxQueue.after("a", in: keys, passed: ["b"]), "c", "a skipped one is passed over")
        XCTAssertNil(InboxQueue.after("a", in: keys, passed: ["b", "c", "d"]), "nothing left: the end says so")
        XCTAssertNil(InboxQueue.after("a", in: ["a"]))
        XCTAssertNil(InboxQueue.next([], from: 0))
        XCTAssertEqual(InboxQueue.next(["a", "b"], from: 9), "a")
    }

    func testOneUndoTakesAllOfItBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-inbox-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = [
            "nexus.yaml": "nexus: 2\n",
            "inbox.yaml": "# mine\ntasks:\n  - id: io1\n    title: Vocab test prep\n    est: 45m\n  - id: io2\n    title: Sign the slip\n",
            "classes/group.yaml": "label: Classes\n",
            "classes/spanish/workstream.yaml": "id: spanish\nname: Spanish\ncolor: orange\n",
            "classes/spanish/tasks.yaml": "tasks:\n  - id: s1\n    title: Spanish vocab list 3\n",
        ]
        for (rel, text) in files {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        let read = { (rel: String) in try? String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8) }
        let editor = TaskEditor(root: dir)
        let s = DataFolder.load(dir), t = try XCTUnwrap(s.tasks["io1"])
        let c = try editor.together([
            { try $0.setPlan(t, [PlanEntry(day: "2026-12-29", time: nil)], in: s) },
            { try $0.setEstimate(t, "60m", in: s) },
            { try $0.moveTask(t, to: "spanish", in: s) },
        ], message: "Filed in Spanish")
        let now = DataFolder.load(dir).tasks["io1"]
        XCTAssertEqual(now?.workstream, "spanish")
        XCTAssertEqual(now?.plannedDays, ["2026-12-29"])
        XCTAssertEqual(now?.est, "60m")
        XCTAssertEqual(c.message, "Filed in Spanish")
        try editor.undo(c)
        for (rel, text) in files { XCTAssertEqual(read(rel), text, rel) }

        // one that fails takes the ones before it back
        XCTAssertThrowsError(try editor.together([
            { try $0.setEstimate(t, "60m", in: s) },
            { _ in throw CocoaError(.fileNoSuchFile) },
        ], message: ""))
        XCTAssertEqual(read("inbox.yaml"), files["inbox.yaml"])
    }
}
