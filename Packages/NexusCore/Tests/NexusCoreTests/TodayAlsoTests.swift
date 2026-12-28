import XCTest
@testable import NexusCore

/// Today as redrawn (TodayAlso.swift): what Also today says, the hours' scale, the list by time and Spread them out.
final class TodayAlsoTests: XCTestCase {
    private func words(_ set: (inout TodayAlso.Facts) -> Void) -> [String] {
        var f = TodayAlso.Facts(); set(&f)
        return TodayAlso.things(f).map(\.say)
    }

    func testOnlyWhatHasSomething() {
        XCTAssertEqual(words { _ in }, [])
        XCTAssertEqual(words { $0.lessons = ["Half-equations"]; $0.cards = 12; $0.practice = 2; $0.replies = [.init(from: "Priya", call: false)]; $0.wins = 1; $0.others = 1 },
                       ["Carry on: Half-equations", "12 cards due", "From study, 2", "Reply to Priya", "1 quick win", "1 due from others"])
    }

    func testItsWords() {
        XCTAssertEqual(words { $0.lessons = ["Half-equations"]; $0.checks = 1 }, ["2 from Learn"])
        XCTAssertEqual(words { $0.checks = 1 }, ["1 from Learn"])
        XCTAssertEqual(words { $0.cards = 1; $0.practice = 1; $0.oralOnly = true }, ["1 card due", "Oral practice"])
        XCTAssertEqual(words { $0.practice = 1 }, ["From study, 1"])
        XCTAssertEqual(words { $0.replies = [.init(from: "Sam", call: true)] }, ["Call Sam"])
        XCTAssertEqual(words { $0.replies = [.init(from: "Sam", call: true), .init(from: "Priya", call: false)]; $0.mail = 1; $0.tabs = 2 },
                       ["2 replies", "1 mail back today", "2 tabs back today"])
        XCTAssertEqual(words { $0.habits = 3; $0.habitsKept = 2; $0.since = true }, ["Habits, 2 of 3", "Since yesterday"])
        XCTAssertEqual(words { $0.sometime = 2; $0.weeks = 2 }, ["This week, 2 with no day"])
        XCTAssertEqual(words { $0.sometime = 2; $0.weeks = 1 }, ["This week and month, 2 with no day"])
        XCTAssertEqual(words { $0.sometime = 1 }, ["This month, 1 with no day"])
        XCTAssertEqual(words { $0.working = ["Physics IA"] }, ["Working on: Physics IA"])
        XCTAssertEqual(words { $0.working = ["Physics IA", "Essay"] }, ["Working on 2"])
    }

    func testTheHoursFillTheirColumn() {
        let s = DayScale([], night: 28, height: 14 * 50 + 18)
        XCTAssertEqual([s.first, s.fitted, s.last], [8, 22, 28])
        XCTAssertEqual(s.hour, 50)
        XCTAssertEqual(s.y(22 * 60), 709, "10pm stands at the foot of the column")
        XCTAssertEqual(DayScale([], night: 28, height: 200).hour, DayScale.least, "never too short to read")
        XCTAssertEqual(DayScale([], night: 28).hour, DayScale.usual)
    }

    func testTheHoursStretch() {
        let early = DayScale([.init(6 * 60 + 30, 7 * 60)], night: 28)
        XCTAssertEqual([early.first, early.fitted], [6, 22])
        let late = DayScale([.init(21 * 60 + 30, 24 * 60 + 30)], night: 28)
        XCTAssertEqual([late.first, late.fitted, late.last], [8, 25, 28])
        XCTAssertEqual(DayScale([], now: 25 * 60 + 10, night: 28).fitted, 26, "the line for now is in sight after midnight")
        XCTAssertEqual(DayScale([.init(0, 40 * 60)], night: 28).fitted, 28)
    }

    func testAPlaceOnTheHoursIsATime() {
        let s = DayScale([], night: 28)
        for m in [8 * 60, 10 * 60 + 15, 21 * 60 + 45] { XCTAssertEqual(s.minute(at: s.y(m)), m) }
        XCTAssertEqual(s.minute(at: s.y(10 * 60) + 3), 10 * 60)
        XCTAssertEqual(s.minute(at: -50), 8 * 60)
        XCTAssertEqual(s.minute(at: s.height), 23 * 60 + 45, "a time is on its own day")
    }

    // MARK: with a folder

    private func planning(_ rows: String) throws -> (Planning, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-also-\(UUID().uuidString)")
        let chem = dir.appendingPathComponent("classes/chem")
        try FileManager.default.createDirectory(at: chem, withIntermediateDirectories: true)
        for (u, t) in [(dir.appendingPathComponent("nexus.yaml"), "nexus: 2\n"), (dir.appendingPathComponent("inbox.yaml"), "tasks: []\n"),
                       (dir.appendingPathComponent("classes/group.yaml"), "label: Classes\norder: 1\nkind: class\n"),
                       (chem.appendingPathComponent("workstream.yaml"), "id: chem\nname: Chemistry HL\ncolor: green\n"),
                       (chem.appendingPathComponent("tasks.yaml"), "tasks:\n" + rows)] {
            try t.write(to: u, atomically: true, encoding: .utf8)
        }
        return (Planning(DataFolder.load(dir), today: "2026-11-20"), dir)
    }

    func testTheListByTime() throws {
        let (p, dir) = try planning("""
          - {id: b1, title: Later, plan: ['2026-11-20 16:00'], est: 1h}
          - {id: b2, title: Read, plan: ['2026-11-20'], est: 30m}
          - {id: b3, title: First, plan: ['2026-11-20 10:30'], est: 1h}
          - {id: b4, title: No length, plan: ['2026-11-20']}

        """)
        defer { try? FileManager.default.removeItem(at: dir) }
        let v = TodayPlan.day(p, now: 9 * 60, events: { _ in [] })
        let s = try XCTUnwrap(v.suggestions.first { $0.id == "b2" })
        let ids = v.byTime.map(\.id)
        XCTAssertEqual(ids.sorted(), v.list.map(\.id).sorted(), "none is lost")
        let at: (String) -> Int = { id in id == "b1" ? 16 * 60 : id == "b3" ? 10 * 60 + 30 : id == "b2" ? s.span.start : v.suggestions.first { $0.id == id }?.span.start ?? .max }
        XCTAssertEqual(ids.map(at), ids.map(at).sorted(), "not by time: \(ids)")
        XCTAssertFalse(v.order(without: "b2").contains("b2"))
        XCTAssertEqual(v.order(without: "b2"), ["b4"])
    }

    func testSpreadThemOut() throws {
        let (p, dir) = try planning("""
          - {id: c1, title: One, plan: ['2026-11-18'], est: 2h}
          - {id: c2, title: Two, plan: ['2026-11-18'], est: 2h}
          - {id: c3, title: Due soon, plan: ['2026-11-18'], due: 2026-11-22, est: 1h}
          - {id: c4, title: Late, due: 2026-11-19, est: 1h}
          - {id: c5, title: Too long, plan: ['2026-11-18'], due: 2026-11-22, est: 20h}

        """)
        defer { try? FileManager.default.removeItem(at: dir) }
        func day(_ d: String, _ load: Int, _ free: Int) -> WeekPlan.Day { .init(date: d, planned: [], deadlines: [], load: load, free: free, past: false) }
        let days = [day("2026-11-20", 100, 120), day("2026-11-21", 0, 180), day("2026-11-22", 0, 400), day("2026-11-23", 0, 330), day("2026-11-24", 0, 900)]
        let tasks = ["c1", "c2", "c3", "c4", "c5"].compactMap { id in p.open.first { $0.id == id } }
        XCTAssertEqual(tasks.count, 5)
        let got = WeekPlan.spread(tasks, days: days, off: ["2026-11-24"], today: "2026-11-20")
        XCTAssertEqual(got.map(\.to), ["2026-11-22", "2026-11-23", "2026-11-21", "2026-11-21", "2026-11-20"])
    }
}
