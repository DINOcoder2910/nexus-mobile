import XCTest
@testable import NexusCore

/// The evening's choices: the first guess, the parts' buttons, what closing the day writes, its one Undo, and tomorrow in its order.
final class EveningPlanTests: XCTestCase {
    let today = "2030-01-07"
    let tomorrow = "2030-01-08"

    private func task(_ id: String, due: String? = nil, plan: [String] = [], hours: Double? = nil) -> NexusTask {
        var t = NexusTask(id: id, title: id.uppercased(), file: "inbox.yaml", workstream: nil)
        t.due = due
        t.plan = plan.compactMap { PlanEntry($0) }
        t.est = hours.map { "\(Int($0 * 60))m" }
        return t
    }
    private func now(_ t: NexusTask, canEdit: Bool = true) -> EveningPlan.Row { .init(t, today: today, canEdit: canEdit) }
    private func old(_ t: NexusTask, was: String = "2030-01-04", late: Bool = false) -> EveningPlan.Row { .init(t, today: today, was: was, late: late) }
    private func raws(_ m: EveningPlan.Move?) -> [String]? { m?.after.map(\.raw) }

    func testTheFirstGuess() {
        var c = EveningPlan.Choices()
        XCTAssertEqual(c.put(now(task("a", due: today, plan: [today])), today: today), .day(today), "due today stays")
        XCTAssertEqual(c.put(now(task("b", plan: [today], hours: 3)), today: today), .day(tomorrow))
        let long = old(task("c", plan: ["2030-01-04"], hours: 0.75)), short = old(task("d", plan: ["2030-01-04"], hours: 0.5))
        XCTAssertTrue(long.wantsFit)
        XCTAssertFalse(short.wantsFit)
        XCTAssertFalse(now(task("b", hours: 3)).wantsFit, "only from earlier days")
        XCTAssertEqual(c.put(long, today: today), .day(tomorrow), "until a day is found")
        c.fits = ["c": "2030-01-10"]
        XCTAssertEqual(c.put(long, today: today), .day("2030-01-10"))
        c.fits = ["c": today]
        XCTAssertEqual(c.put(long, today: today), .day(tomorrow), "a day no later than tomorrow is tomorrow")
        c.set([long], .stay)
        c.fits = ["c": "2030-01-10"]
        XCTAssertEqual(c.put(long, today: today), .stay, "a day found never replaces his choice")
    }

    func testThePartsButtons() {
        var c = EveningPlan.Choices()
        var weekly = task("w", plan: [today])
        weekly.everyRaw = "week"
        let rows = [now(task("a", due: today, plan: [today])), now(task("b", plan: [today])), now(task("c", plan: [today])), now(weekly),
                    now(task("x", plan: [today]), canEdit: false)]
        let keep = EveningPlan.bulk(rows, earlier: false, choices: c, today: today)
        XCTAssertEqual(keep?.words, "Keep them on today")
        XCTAssertEqual(keep?.rows.map(\.id), ["b", "c"], "not what is due today, a repeat, or what can't be written")
        c.set(keep!.rows, keep!.put)
        XCTAssertEqual(c.put(rows[1], today: today), .day(today))
        XCTAssertEqual(EveningPlan.bulk(rows, earlier: false, choices: c, today: today)?.words, "All to tomorrow")
        XCTAssertNil(EveningPlan.bulk(Array(rows.prefix(2)), earlier: false, choices: c, today: today), "one alone needs no button")

        let earlier = [old(task("d", plan: ["2030-01-04"])), old(task("e", due: "2030-01-04"), late: true)]
        let wait = EveningPlan.bulk(earlier, earlier: true, choices: c, today: today)
        XCTAssertEqual(wait?.words, "Let them wait")
        c.set(wait!.rows, wait!.put)
        XCTAssertEqual(EveningPlan.bulk(earlier, earlier: true, choices: c, today: today)?.words, "All to tomorrow")
        XCTAssertEqual(EveningPlan.closing(earlier, choices: c, today: today), [], "what waits isn't written")
    }

    func testWhatClosingWrites() {
        let a = now(task("a", plan: [today + " 17:00", "2030-01-12"]))
        XCTAssertEqual(raws(EveningPlan.move(a, to: .day(tomorrow), today: today)), ["2030-01-08 17:00", "2030-01-12"], "its time and its other days stay")
        XCTAssertNil(EveningPlan.move(a, to: .day(today), today: today))
        XCTAssertEqual(raws(EveningPlan.move(a, to: .none, today: today)), ["2030-01-12"])
        let both = now(task("b", plan: [today + " 17:00", tomorrow + " 09:00"]))
        XCTAssertEqual(raws(EveningPlan.move(both, to: .day(tomorrow), today: today)), ["2030-01-08 09:00"], "tomorrow keeps its own time")
        XCTAssertNil(EveningPlan.move(now(task("c", due: today)), to: .day(today), today: today), "due today, not planned: nothing to write")
        let late = old(task("d", due: "2030-01-04"), late: true)
        XCTAssertNil(late.from)
        XCTAssertNil(EveningPlan.move(late, to: .none, today: today))
        XCTAssertEqual(raws(EveningPlan.move(late, to: .day(today), today: today)), [today])
        XCTAssertEqual(raws(EveningPlan.move(old(task("e", plan: ["2030-01-04"])), to: .day(tomorrow), today: today)), [tomorrow])
        XCTAssertNil(EveningPlan.move(now(task("f", plan: [today]), canEdit: false), to: .day(tomorrow), today: today))
        XCTAssertEqual(EveningPlan.said([.day(tomorrow)], today: today), "1 task moved to tomorrow")
        XCTAssertEqual(EveningPlan.said([.day(tomorrow), .none], today: today), "2 tasks put where you chose")
        XCTAssertNil(EveningPlan.said([], today: today))
    }

    func testUndoGivesEachPlanBack() {
        let a = task("a", plan: [today + " 17:00", tomorrow + " 09:00", "2030-01-12"]), b = task("b", due: "2030-01-04"), c = task("c", plan: [today])
        var plans: [String: [PlanEntry]] = ["a": a.plan, "b": b.plan, "c": c.plan]
        var record = EveningPlan.Record()
        let moves = EveningPlan.closing([now(a), old(b, late: true), now(c)], choices: .init(), today: today)
        for m in moves { plans[m.id] = m.after }
        record.add(moves)
        XCTAssertEqual(record.said(today: today), "3 tasks moved to tomorrow")
        // changed again after closing: Undo still goes back to before the evening
        var again = b
        again.plan = plans["b"]!
        let more = EveningPlan.move(.init(again, today: tomorrow), to: .day("2030-01-10"), today: tomorrow)!
        plans["b"] = more.after
        record.add([more])
        // and one he moved somewhere else since is left alone
        plans["c"] = [PlanEntry(day: "2030-01-20")]
        let back = record.back { plans[$0] }
        XCTAssertEqual(back.map(\.id), ["a", "b"])
        XCTAssertEqual(back[0].plan, a.plan)
        XCTAssertEqual(back[1].plan, [])
        XCTAssertTrue(record.back { _ in nil }.isEmpty, "a task that is gone")
        XCTAssertTrue(record.back { ["a": a.plan, "b": b.plan, "c": c.plan][$0] }.isEmpty, "all back already")
    }

    func testTomorrowInItsOrder() {
        let list = [task("untimed", plan: [tomorrow], hours: 0.5), task("timed", plan: [tomorrow + " 17:00"], hours: 2), task("both", due: tomorrow, plan: [tomorrow])]
        let due = [list[2], task("due", due: tomorrow)]
        let rows = [now(task("a", plan: [today], hours: 1)), now(task("due", due: tomorrow, plan: [today])), now(task("untimed", plan: [today, tomorrow])),
                    old(task("o", plan: ["2030-01-04"])), now(task("stays", due: today, plan: [today]))]
        var c = EveningPlan.Choices()
        let coming = EveningPlan.coming(rows, choices: c, there: list, due: due, today: today)
        XCTAssertEqual(coming.map(\.id), ["a", "o"], "nothing twice")
        let lessons = [EveningPlan.Lesson(workstream: "eng", name: "English", start: 540, homework: ["Outline"])]
        let events = [EveningPlan.Event(title: "Info session", start: 960, end: 1020), .init(title: "English", start: 540, end: 600)]
        let slots = EveningPlan.slots(date: tomorrow, lessons: lessons, events: events, list: list, due: due, coming: coming)
        XCTAssertEqual(slots.map(\.title), ["English", "Info session", "TIMED", "UNTIMED", "BOTH", "DUE", "A", "O"])
        XCTAssertEqual(slots.map(\.says), ["due: Outline", "until 5pm", "2h", "30m", "due", "due", "from today", "from earlier"])
        XCTAssertEqual(slots.map(\.due), [true, false, false, false, true, true, false, false])
        XCTAssertEqual(Set(slots.map(\.id)).count, slots.count)
        XCTAssertEqual(EveningPlan.head(slots, planned: 150, coming: coming, free: 540), "starts at 9am, 3h 30m planned of 9h free")
        XCTAssertEqual(EveningPlan.head([], planned: 0, coming: [], free: 540), "")
        c.set([rows[0]], .day("2030-01-10"))
        XCTAssertEqual(EveningPlan.coming(rows, choices: c, there: list, due: due, today: today).map(\.id), ["o"], "it follows his choices")
    }

    func testNineThenMore() {
        let many: [NexusTask] = (0..<16).map { task("t\($0)", plan: [tomorrow]) }
        func shown(_ n: Int) -> Int {
            EveningPlan.first(EveningPlan.slots(date: tomorrow, lessons: [], events: [], list: Array(many.prefix(n)), due: [], coming: [])).count
        }
        XCTAssertEqual(shown(16), 9)
        XCTAssertEqual(shown(10), 10, "never \"1 more\"")
    }
}
