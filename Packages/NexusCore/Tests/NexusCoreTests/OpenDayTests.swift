import XCTest
@testable import NexusCore

/// The Calendar's day sums give the laptop's answers (nexus desktop/src/screens/calDay.tsx, Calendar.tsx `lay` and its band, Dec 23 2026).
final class OpenDayTests: XCTestCase {
    private typealias S = OpenDay.Seg
    private typealias O = OpenDay.Open

    func testOpenTimeIsWhatIsLeftInsideTheDay() {
        // 8:30–9:30, 9–10 over it, and planned work 12–13: before 8:30 is just long enough
        let day = [S(id: "b", start: 540, end: 600), S(id: "a", start: 510, end: 570), S(id: "t", start: 720, end: 780, task: true)]
        XCTAssertEqual(OpenDay.open(day), [O(480, 510), O(600, 720), O(780, 1320)])
        XCTAssertEqual(OpenDay.open(day, least: 60), [O(600, 720), O(780, 1320)])
        XCTAssertEqual(OpenDay.open([]), [O(480, 1320)])
        XCTAssertEqual(OpenDay.open([S(id: "all", start: 300, end: 1400)]), [])
        // something in the evening after the day's hours doesn't stretch it
        XCTAssertEqual(OpenDay.open([S(id: "late", start: 1350, end: 1410)]), [O(480, 1320)])
    }

    func testTodayOnlyWhatIsAheadAndDoneWorkTakesNoTime() {
        let day = [S(id: "a", start: 660, end: 720), S(id: "done", start: 780, end: 900, task: true, done: true)]
        // 10:15 stays, 10:16 begins at the next quarter
        XCTAssertEqual(OpenDay.open(day, after: 615), [O(615, 660), O(720, 1320)])
        XCTAssertEqual(OpenDay.open(day, after: 616), [O(630, 660), O(720, 1320)])
        XCTAssertEqual(OpenDay.open(day, after: 1300), [])
        XCTAssertEqual(OpenDay.open(day, after: 25 * 60), [])
    }

    func testTheHoursFoldRoundWhatIsInThem() {
        XCTAssertEqual(OpenDay.hours([]), .init(from: 480, to: 1320, foldFrom: 480, foldTo: 1320))
        let day = [S(id: "run", start: 390, end: 430), S(id: "film", start: 1290, end: 1385)]
        XCTAssertEqual(OpenDay.hours(day), .init(from: 360, to: 1440, foldFrom: 360, foldTo: 1440))
        XCTAssertEqual(OpenDay.hours([], now: 1325), .init(from: 480, to: 1380, foldFrom: 480, foldTo: 1380))
        XCTAssertEqual(OpenDay.hours([], now: 1500), .init(from: 480, to: 1320, foldFrom: 480, foldTo: 1320))
        XCTAssertEqual(OpenDay.hours([], early: true), .init(from: 0, to: 1320, foldFrom: 480, foldTo: 1320))
        XCTAssertEqual(OpenDay.hours([], late: true), .init(from: 480, to: 1440, foldFrom: 480, foldTo: 1320))
        XCTAssertEqual(OpenDay.Waking(from: 9, to: 5), OpenDay.Waking(from: 9, to: 10))
    }

    func testTheRibbonIsTheDaysHoursOrWider() {
        let r = OpenDay.ribbon([S(id: "a", start: 480, end: 900)], now: 690)
        XCTAssertEqual(r.bits, [.init(id: "a", at: 0, width: 0.5, task: false, done: false)])
        XCTAssertEqual(r.gone, 0.25)
        XCTAssertEqual(r.now, 0.25)
        // from 6:00, so the day is sixteen hours
        let wide = OpenDay.ribbon([S(id: "a", start: 360, end: 480, task: true)])
        XCTAssertEqual(wide.bits.first?.width, 0.125)
        XCTAssertNil(wide.now)
        // before it begins nothing is gone; after it has ended all of it is, with no mark
        XCTAssertEqual(OpenDay.ribbon([], now: 300), .init(bits: [], gone: 0, now: nil))
        XCTAssertEqual(OpenDay.ribbon([], now: 1400), .init(bits: [], gone: 1, now: nil))
    }

    func testAnAllDayEventKeepsItsLine() {
        let days = ["2026-12-23", "2026-12-24", "2026-12-25"]
        let events = [OpenDay.Span(id: "results", from: "2026-12-24", to: "2026-12-24"), OpenDay.Span(id: "fair", from: "2026-12-22", to: "2026-12-24"),
                      OpenDay.Span(id: "trip", from: "2026-12-24", to: "2026-12-25"), OpenDay.Span(id: "fair", from: "2026-12-22", to: "2026-12-24")]
        let band = OpenDay.band(days, events: events) { $0 == "2026-12-25" ? ["d1", "d2"] : ["d3"] }
        XCTAssertEqual(band["2026-12-23"], ["fair", "d3"])
        XCTAssertEqual(band["2026-12-24"], ["fair", "trip", "results", "d3"])
        XCTAssertEqual(band["2026-12-25"], ["d1", "trip", "d2"])
    }

    func testTheBandIsThreeLines() {
        XCTAssertEqual(OpenDay.shown(["a", "b", "c"]).lines, 3)
        XCTAssertEqual(OpenDay.shown(["a", "b", "c"]).more, 0)
        XCTAssertEqual(OpenDay.shown(["a", nil, nil, "d", "e"]).lines, 2)
        XCTAssertEqual(OpenDay.shown(["a", nil, nil, "d", "e"]).more, 2)
    }

    private func task(_ id: String, _ hours: Double?, due: String? = nil, key: Bool = false, at: String? = nil) -> NexusTask {
        var t = NexusTask(id: id, title: id, file: "inbox.yaml", workstream: nil)
        t.est = hours.map { "\($0)h" }
        t.due = due
        t.key = key
        if let at { t.plan = [PlanEntry(day: "2026-12-23", time: at)] }
        return t
    }

    func testWhatFitsAnOpenStretch() {
        let rows = [task("short", 0.5), task("long", 3), task("hour", 1), task("timed", 0.5, at: "15:00"), task("star", nil, key: true)]
        let bank = [task("late", 0.5, due: "2026-12-20"), task("hour", 1), task("b1", 0.25), task("b2", 1, due: "2026-12-23"), task("b3", 0.5)]
        let fits = OpenDay.fits(60, on: "2026-12-23", rows: rows, bank: bank)
        XCTAssertEqual(fits.map(\.id), ["star", "hour", "short", "b2", "b3"])
        XCTAssertEqual(fits.map(\.planned), [true, true, true, false, false])
        XCTAssertEqual(OpenDay.fits(15, on: "2026-12-23", rows: rows, bank: bank).map(\.id), ["b1"])
    }

    func testBlocksTooNarrowToReadWaitBehindACount() {
        let spans = ["a", "b", "c", "d"].enumerated().map { DayLayout.Span(id: $0.element, start: 900 + $0.offset * 10, end: 960 + $0.offset * 10) }
        // 200 wide: (200 - 22) / 56 is three
        let three = DayLayout.lay(spans, width: 200)
        XCTAssertEqual(three.placed.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(three.placed.map(\.columns), [3, 3, 3])
        XCTAssertTrue(three.placed.allSatisfy { $0.beside && $0.span == 1 })
        XCTAssertEqual(three.more, [.init(start: 930, end: 990, ids: ["d"])])
        // 100 wide: one, and the rest are one count over all their time
        let one = DayLayout.lay(spans, width: 100)
        XCTAssertEqual(one.placed.map(\.id), ["a"])
        XCTAssertEqual(one.more, [.init(start: 910, end: 990, ids: ["b", "c", "d"])])
        // room enough, or two side by side: as before
        XCTAssertTrue(DayLayout.lay(spans, width: 400).more.isEmpty)
        XCTAssertTrue(DayLayout.lay(Array(spans.prefix(2)), width: 50).more.isEmpty)
        XCTAssertEqual(DayLayout.lay(spans).placed, DayLayout.stack(spans))
    }
}
