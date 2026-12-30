import XCTest
@testable import NexusCore

/// "Working on" bars without a screen (Stretches.swift), the laptop's Stretches.tsx: 2026-12-22 is a Tuesday.
final class StretchesTests: XCTestCase {
    private let today = "2026-12-22"

    private func bar(_ id: String, _ from: String, _ to: String, done: Bool = false) -> Stretch {
        Stretch(id: id, title: id, from: from, to: to, done: done)
    }

    func testReadsTheBackendsRows() throws {
        let text = """
        {"today": "2026-12-22", "rows": [
          {"id": "k3f2", "title": "Math IA", "ws": {"id": "math-aa", "name": "Math AA", "color": "red"}, "from": "2026-12-21", "to": "2026-12-25",
           "done": null, "state": "now", "day": 2, "days": 5, "open": 3, "next": {"id": "t1", "title": "IA draft", "due": "2026-12-23"}},
          {"id": "p1", "title": "Read", "ws": null, "from": "2026-12-24", "to": "2026-12-31", "done": "2026-12-22", "next": null},
          {"id": "bad", "title": "No days"}]}
        """
        let rows = Stretches.rows(try JSONValue.parse(text))
        XCTAssertEqual(rows.map(\.id), ["k3f2", "p1"])
        XCTAssertEqual(rows[0].place, Stretch.Place(id: "math-aa", name: "Math AA"))
        XCTAssertEqual(rows[0].next, Stretch.Next(title: "IA draft", due: "2026-12-23"))
        XCTAssertFalse(rows[0].done)
        XCTAssertNil(rows[1].place)
        XCTAssertTrue(rows[1].done)
        XCTAssertEqual(rows[0].spoken, "Math IA, 21 Dec to 25 Dec")
    }

    func testReadsWordsAndCaptureLines() throws {
        let read = StretchRead(try JSONValue.parse(#"{"title": "Math IA", "ws": null, "from": null, "to": null, "open": 0, "next": null}"#))
        XCTAssertEqual(read.title, "Math IA")
        XCTAssertNil(read.span)
        let aim = try JSONValue.parse(#"{"label": "x", "target": "Working on", "rest": "Math IA", "from": "2026-12-28", "to": "2027-01-03"}"#)
        XCTAssertEqual(StretchLine(aim: aim)?.words, "Working on: Math IA, 28 Dec to 3 Jan")
        XCTAssertNil(StretchLine(aim: try JSONValue.parse(#"{"label": "x", "target": "Read later", "rest": "a"}"#)))
        XCTAssertNil(StretchLine(aim: .null))
    }

    func testABarKeepsItsLineAcrossTheDays() {
        let rows = [bar("c", "2026-12-26", "2026-12-28"), bar("b", "2026-12-21", "2026-12-22"), bar("a", "2026-12-21", "2026-12-25"), bar("d", "2026-12-23", "2026-12-24"), bar("z", "2027-02-01", "2027-02-02")]
        let laned = Stretches.lanes(rows, from: "2026-12-21", to: "2026-12-27")
        XCTAssertEqual(laned.map(\.id), ["a", "b", "d", "c"])
        XCTAssertEqual(laned.map(\.lane), [0, 1, 1, 0])
        XCTAssertEqual(Stretches.depth(laned), 2)
        XCTAssertEqual(Stretches.depth([]), 0)
        XCTAssertEqual(Stretches.columns(rows[0], from: "2026-12-21", count: 7), 5...6)
        XCTAssertEqual(Stretches.columns(rows[2], from: "2026-12-22", count: 3), 0...2)
    }

    func testAMonthsWeekShowsTheBarsThatFit() {
        let week = Stretches.lanes((1...5).map { bar("b\($0)", "2026-12-28", "2027-01-03") }, from: "2026-12-28", to: "2027-01-03")
        func fit(_ room: Double) -> [Int] { let f = Stretches.fitting(week, room: room, bar: 14, gap: 3); return [f.lanes, f.more] }
        XCTAssertEqual(fit(82), [5, 0])
        XCTAssertEqual(fit(81), [4, 1])
        XCTAssertEqual(fit(42), [2, 3])
        XCTAssertEqual(fit(-5), [0, 5])
        XCTAssertEqual(Stretches.fitting([], room: 40, bar: 14, gap: 3).lanes, 0)
    }

    func testAFullWeekTakesHeightFromEmptyOnes() {
        XCTAssertEqual(Stretches.weekHeights(needs: [46, 46, 80, 80], total: 400, least: 60), [100, 100, 100, 100])
        XCTAssertEqual(Stretches.weekHeights(needs: [46, 46, 130, 90], total: 400, least: 60).map { ($0 * 10).rounded() / 10 }, [86.7, 86.7, 130, 96.7])
        // more asked for than there is: the empty ones stop at the least, and nothing goes past the whole
        XCTAssertEqual(Stretches.weekHeights(needs: [46, 46, 300, 300], total: 400, least: 60), [60, 60, 140, 140])
        XCTAssertEqual(Stretches.weekHeights(needs: [], total: 400, least: 60), [])
    }

    func testWhereADragLeavesTheDays() {
        let s = StretchSpan(from: "2026-12-21", to: "2026-12-25")
        XCTAssertEqual(Stretches.dragged(.new, nil, at: "2026-12-24", over: "2026-12-22"), StretchSpan(from: "2026-12-22", to: "2026-12-24"))
        XCTAssertEqual(Stretches.dragged(.move, s, at: "2026-12-22", over: "2026-12-29"), StretchSpan(from: "2026-12-28", to: "2027-01-01"))
        XCTAssertEqual(Stretches.dragged(.from, s, at: s.from, over: "2026-12-30"), StretchSpan(from: "2026-12-25", to: "2026-12-25"))
        XCTAssertEqual(Stretches.dragged(.to, s, at: s.to, over: "2026-12-10"), StretchSpan(from: "2026-12-21", to: "2026-12-21"))
        XCTAssertEqual(Stretches.dragged(.to, s, at: s.to, over: "2026-12-27").to, "2026-12-27")
    }

    func testTheDaysOffered() {
        XCTAssertEqual(Stretches.fresh(from: today), StretchSpan(from: today, to: "2026-12-27"))
        XCTAssertEqual(Stretches.fresh(from: "2026-12-27"), StretchSpan(from: "2026-12-27", to: "2027-01-02"))
        let q = Stretches.quick(today: today)
        XCTAssertEqual(q.map(\.name), ["This week", "Next week", "Next two weeks"])
        XCTAssertEqual(q.map(\.span), [StretchSpan(from: today, to: "2026-12-27"), StretchSpan(from: "2026-12-28", to: "2027-01-03"), StretchSpan(from: "2026-12-28", to: "2027-01-10")])
        let s = StretchSpan(from: "2026-12-21", to: "2026-12-25")
        XCTAssertEqual(Stretches.startingOn("2026-12-23", s), StretchSpan(from: "2026-12-23", to: "2026-12-25"))
        XCTAssertEqual(Stretches.startingOn("2026-12-28", s), StretchSpan(from: "2026-12-28", to: "2027-01-01"))
    }

    func testTheWords() {
        XCTAssertEqual(Stretches.words(StretchSpan(from: "2026-12-28", to: "2027-01-05")), "28 Dec to 5 Jan")
        XCTAssertEqual(Stretches.count(StretchSpan(from: today, to: today)), "1 day")
        XCTAssertEqual(Stretches.standing(bar("a", "2026-12-21", "2026-12-25"), today: today), "day 2 of 5, until Fri 25 Dec")
        XCTAssertEqual(Stretches.standing(bar("a", "2026-12-21", today), today: today), "day 2 of 2, the last one")
        XCTAssertEqual(Stretches.standing(bar("a", "2026-12-15", "2026-12-20"), today: today), "ended Sun 20 Dec")
        XCTAssertEqual(Stretches.standing(bar("a", "2026-12-24", "2026-12-31"), today: today), "24 Dec to 31 Dec")
        XCTAssertEqual(Stretches.standing(bar("a", "2026-12-21", "2026-12-25", done: true), today: today), "done")
        let n = Stretch.Next(title: "IA draft", due: "2026-12-23")
        XCTAssertEqual(Stretches.due(n, ending: "2026-12-25").words, "IA draft is due Wed 23 Dec, before this ends")
        XCTAssertFalse(Stretches.due(n, ending: "2026-12-23").soon)
        let rows = [bar("on", "2026-12-21", "2026-12-25"), bar("late", "2026-12-10", "2026-12-19"), bar("old", "2026-12-10", "2026-12-18"), bar("ahead", "2026-12-23", "2026-12-24"), bar("done", "2026-12-21", "2026-12-22", done: true)]
        XCTAssertEqual(Stretches.onToday(rows, today: today).map(\.id), ["on", "late"])
    }

    /// The Planner's Show row: the bars go with their pill, or with a hidden class.
    func testThePlannersShowRowHidesThem() {
        var show = PlannerShow()
        let row = Stretch(id: "a", title: "Math IA", place: Stretch.Place(id: "math", name: "Math"), from: today, to: today)
        XCTAssertTrue(show.shows(row))
        show.flip(workstream: "math")
        XCTAssertFalse(show.shows(row))
        XCTAssertTrue(show.shows(bar("b", today, today)))
        show = PlannerShow()
        show.flip(.st)
        XCTAssertFalse(show.shows(row))
        XCTAssertEqual(PlannerShow(text: show.text), show)
    }

    /// A change to the file (this app's or sync's) shows as a change of the folder, so the open screens read it again.
    func testTheFoldersFingerprintSeesTheFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("stretches-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("planner")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let before = DataFolder.fingerprint(root)
        try "stretches:\n".write(to: root.appendingPathComponent(Stretches.file), atomically: true, encoding: .utf8)
        XCTAssertNotEqual(DataFolder.fingerprint(root), before)
    }
}
