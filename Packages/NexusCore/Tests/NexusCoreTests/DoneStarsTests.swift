import XCTest
@testable import NexusCore

/// Things done as stars on the day's path (DoneStars.swift), by the laptop's rules (nexus `desktop/src/screens/SkyStars.tsx` and
/// `WeeklyReview.tsx`).
final class DoneStarsTests: XCTestCase {
    private func star(_ id: String) -> DoneStars.Star { .init(id: id, title: id, workstream: nil) }

    private func done(_ id: String, on: String?) -> NexusTask {
        var t = NexusTask(id: id, title: id, file: "inbox.yaml", workstream: nil)
        t.done = on != nil
        t.doneOn = on
        return t
    }

    func testThePathIsTheLaptops() {
        let ends = [0, 0.5, 1].map { DoneStars.onPath($0) }
        XCTAssertEqual(ends.map(\.x), [0, 0.5, 1])
        XCTAssertEqual(ends.map(\.y), [1, 0, 1], "up from the horizon and down to it again")
        XCTAssertEqual(DoneStars.onPath(0.9).y, 0.64, accuracy: 1e-9)
    }

    func testStarsStandEvenlyShortOfTheSun() {
        XCTAssertEqual(DoneStars.along(0, of: 1), 0.5, accuracy: 1e-9)
        // from + (i + 1) / (n + 1) × (to − from), as SkyStars.tsx
        let three = (0..<3).map { DoneStars.along($0, of: 3, to: DoneStars.eveningTo) }
        for (a, b) in zip(three, [0.235, 0.44, 0.645]) { XCTAssertEqual(a, b, accuracy: 1e-9) }
        XCTAssertLessThan(DoneStars.along(19, of: 20, to: DoneStars.eveningTo), DoneStars.sun)
    }

    func testEverythingDoneTodayOnce() {
        let plan = [done("a", on: "2026-12-23")]
        let all = [done("b", on: "2026-12-23 18:20"), done("a", on: "2026-12-23"), done("c", on: "2026-12-22"), done("d", on: nil)]
        XCTAssertEqual(DoneStars.done(plan: plan, all: all, day: "2026-12-23").map(\.id), ["a", "b"])
    }

    func testTheEveningsWords() {
        func said(_ b: [HomeSky.Bit]) -> String { b.map(\.text).joined() }
        XCTAssertEqual(said(DoneStars.sentence(done: 7, open: 8, closed: false, tomorrow: "")), "7 things done today. 8 things still open from today's plan.")
        XCTAssertEqual(said(DoneStars.sentence(done: 1, open: 0, closed: false, tomorrow: "")), "1 thing done today. Nothing left open from today.")
        XCTAssertEqual(said(DoneStars.sentence(done: 0, open: 0, closed: false, tomorrow: "")), "Nothing was planned today.")
        let next = DoneStars.starts(event: "English A", at: "9am", first: "Redox")
        XCTAssertEqual(said(DoneStars.sentence(done: 2, open: 3, closed: true, tomorrow: next)), "2 things done today. Tomorrow starts with English A at 9am.")
        XCTAssertEqual(DoneStars.starts(event: nil, at: nil, first: "Redox"), "Tomorrow starts with Redox.")
        XCTAssertEqual(DoneStars.starts(event: nil, at: nil, first: nil), "Nothing is planned for tomorrow yet.")
        XCTAssertTrue(DoneStars.nothing(week: 14).hasSuffix("the week still has 14 things done."))
        XCTAssertTrue(DoneStars.nothing(week: 0).hasSuffix("Tomorrow is a fresh one."))
    }

    func testTheWeekAndItsBestDay() {
        let rows = [(star("a"), "2026-12-21"), (star("b"), "2026-12-22 09:10"), (star("c"), "2026-12-22"), (star("d"), "2026-12-23")]
        let days = DoneStars.week(from: "2026-12-21", today: "2026-12-23", done: rows.map { (star: $0.0, on: $0.1) })
        XCTAssertEqual(days.map(\.stars.count), [1, 2, 1, 0, 0, 0, 0])
        XCTAssertEqual(days.map(\.when), [.gone, .gone, .today, .ahead, .ahead, .ahead, .ahead])
        XCTAssertEqual(days[1].stars.map(\.id), ["b", "c"])
        XCTAssertEqual(DoneStars.most(days), "2026-12-22")
        XCTAssertNil(DoneStars.most(Array(days.prefix(1))), "one thing is no best day")
        let tie = DoneStars.week(from: "2026-12-21", today: "2026-12-23", done: [("a", "2026-12-21"), ("b", "2026-12-21"), ("c", "2026-12-22"), ("d", "2026-12-22")].map { (star: star($0.0), on: $0.1) })
        XCTAssertNil(DoneStars.most(tie), "two days share it")
    }

    func testTheLightOfEachDay() {
        XCTAssertEqual(DoneStars.hour(.gone, now: 600), .night)
        XCTAssertEqual(DoneStars.hour(.ahead, now: 1290), .morning)
        XCTAssertEqual([100, 600, 1100, 1290].map { DoneStars.hour(.today, now: $0) }, [.dawn, .morning, .dusk, .dusk], "today is never a night")
        XCTAssertEqual(DoneStars.weekSun(420), 0.08)
        XCTAssertEqual(DoneStars.weekSun(900), 0.5)
        XCTAssertEqual(DoneStars.weekSun(1430), 0.9)
        XCTAssertFalse(DoneStars.air(.gone, best: false, now: 0).orb)
        XCTAssertEqual(DoneStars.air(.gone, best: true, now: 0).at, 0.86)
        XCTAssertEqual(DoneStars.air(.today, best: false, now: 1290).to, 0.86, accuracy: 1e-9, "short of the sun")
        XCTAssertFalse(DoneStars.air(.ahead, best: false, now: 0).orb)
    }
}
