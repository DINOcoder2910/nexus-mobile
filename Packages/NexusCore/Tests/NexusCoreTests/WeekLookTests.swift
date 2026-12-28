import XCTest
@testable import NexusCore

final class WeekLookTests: XCTestCase {
    let today = "2026-12-23" // a Wednesday

    func testTheWeekInWords() {
        XCTAssertEqual(WeekLook.words(from: "2026-12-21", to: "2026-12-27"), "21 to 27 December")
        XCTAssertEqual(WeekLook.words(from: "2026-12-28", to: "2027-01-03"), "28 December to 3 January")
    }

    func testTheArrows() {
        XCTAssertEqual(WeekLook.monday("2026-12-27"), "2026-12-21", "a Sunday ends its week")
        XCTAssertEqual(WeekLook.monday("2026-12-21"), "2026-12-21")
        XCTAssertEqual(WeekLook.step(nil, by: -1, today: today), "2026-12-14")
        XCTAssertEqual(WeekLook.step("2026-12-14", by: -1, today: today), "2026-12-07")
        XCTAssertEqual(WeekLook.step("2026-12-07", by: 1, today: today), "2026-12-14")
        XCTAssertNil(WeekLook.step("2026-12-14", by: 1, today: today), "back to this week")
        XCTAssertNil(WeekLook.step(nil, by: 1, today: today), "no week to come")
    }

    func testAnOlderBackendsAnswerIsNotTheWeekAskedFor() {
        XCTAssertTrue(WeekLook.answers(from: "2026-12-21", asked: nil))
        XCTAssertTrue(WeekLook.answers(from: "2026-12-14", asked: "2026-12-14"))
        XCTAssertFalse(WeekLook.answers(from: "2026-12-21", asked: "2026-12-14"))
        XCTAssertFalse(WeekLook.answers(from: nil, asked: "2026-12-14"))
    }

    func testNamesInALine() {
        XCTAssertEqual(WeekLook.names(["a", "b", "c"]).shown, ["a", "b", "c"], "one more than fits is said")
        let five = WeekLook.names(["a", "b", "c", "d", "e"])
        XCTAssertEqual(five.shown, ["a", "b"])
        XCTAssertEqual(five.more, 3)
        XCTAssertEqual(WeekLook.names(["a", "b", "c", "d"], whole: true).more, 0)
    }

    func testNextWeeksLines() {
        let due = [WeekLook.Due(id: "1", title: "Redox", day: "2026-12-28"),
                   WeekLook.Due(id: "2", title: "Bonding", day: "2026-12-28", key: true, exam: true, planned: false),
                   WeekLook.Due(id: "3", title: "Card", day: "2026-12-29", planned: false, minutes: 20)]
        let l = WeekLook.lines([("2026-12-28", 300, 600), ("2026-12-29", 700, 100), ("2026-12-30", 0, 0)], due: due)
        XCTAssertEqual(l.map(\.over), [false, true, false], "a day with nothing planned is never over")
        XCTAssertEqual(l[1].share, 1)
        XCTAssertEqual(l[0].due.first?.title, "Redox")
        XCTAssertEqual(l.map(\.more), [1, 0, 0])
        XCTAssertEqual(due[1].title, "Exam: Bonding ★")
        XCTAssertEqual(due.map(\.bare), [false, true, false], "a short one needs no time of its own")
        XCTAssertEqual(WeekLook.nextWords(deadlines: 1, planned: ""), "1 deadline")
        XCTAssertEqual(WeekLook.nextWords(deadlines: 0, planned: "3h"), "no deadlines, 3h planned")
    }

    func testAllToTomorrowLeavesWhatCannotMove() {
        func task(_ id: String, _ plan: [PlanEntry], due: String? = nil, every: String? = nil) -> NexusTask {
            var t = NexusTask(id: id, title: id, file: "t.yaml", workstream: nil)
            t.plan = plan
            t.due = due
            t.everyRaw = every
            return t
        }
        let sat = "2026-12-19", friday = "2026-12-25", tomorrow = "2026-12-24"
        let moved = WeekLook.toTomorrow([
            (task("planned", [PlanEntry(day: sat, time: "16:00"), PlanEntry(day: friday)]), sat, false),
            (task("late", [], due: sat), sat, true),
            (task("repeats", [PlanEntry(day: sat)], every: "week"), sat, false),
            (task("due today", [PlanEntry(day: sat)], due: today), sat, false),
            (task("there", [PlanEntry(day: sat), PlanEntry(day: tomorrow)]), sat, false),
        ], today: today)
        XCTAssertEqual(moved.map(\.task.id), ["planned", "late"])
        XCTAssertEqual(moved[0].plan, [PlanEntry(day: friday), PlanEntry(day: tomorrow, time: "16:00")])
        XCTAssertEqual(moved[1].plan, [PlanEntry(day: tomorrow)])
    }

    func testTheNoteStaysWithItsWeek() {
        var n = WeekNote()
        XCTAssertTrue(n.take(path: "a.md", text: "one", asOf: 0))
        n.type("one two", in: "a.md")
        XCTAssertTrue(n.unsaved)
        XCTAssertTrue(n.take(path: "a.md", text: "from sync", asOf: 0))
        XCTAssertEqual(n.text, "one two", "a read never takes the place of words being typed")
        XCTAssertFalse(n.take(path: "b.md", text: "other", asOf: 0), "another week waits until these are saved")
        XCTAssertEqual(n.path, "a.md")
        n.saved("one two")
        XCTAssertTrue(n.take(path: "a.md", text: "one", asOf: 0))
        XCTAssertEqual(n.text, "one two", "a read from before the save is old")
        XCTAssertTrue(n.take(path: "b.md", text: "other", asOf: 1))
        n.type("late words", in: "a.md")
        XCTAssertEqual(n.text, "other")
    }
}
