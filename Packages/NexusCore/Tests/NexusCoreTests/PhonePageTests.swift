import XCTest
@testable import NexusCore

final class PhonePageTests: XCTestCase {
    private func after(_ ys: [Double], end: Double = 1000) -> Bool {
        var f = FootScroll()
        for y in ys { f.moved(to: y, end: end) }
        return f.low
    }

    /// The Planner's week and the bank's three buttons went behind the system's ⋯ (Dec 30 2026): the name, its margins and the buttons
    /// have to fit the screen together.
    func testTheNameLeavesTheButtonsTheirRoom() {
        for width in [375.0, 390, 402, 440] {
            for (pushed, taken) in [(true, 166.0), (true, 112), (false, 166), (false, 178)] {
                let room = PhonePage.nameRoom(width: width, pushed: pushed, taken: taken)
                XCTAssertGreaterThanOrEqual(room, 96)
                XCTAssertLessThanOrEqual(16 + (pushed ? 60 : 4) + room + 14 + taken + 16, width, "\(width) \(pushed) \(taken)")
            }
        }
        XCTAssertGreaterThanOrEqual(PhonePage.nameRoom(width: 402, pushed: true, taken: 166), 127, "This week and its arrow, whole")
        XCTAssertEqual(PhonePage.nameRoom(width: 320, pushed: true, taken: 226), 96, "never nothing")
    }

    func testTheFootGoesOnTheWayDownAndComesBackOnTheWayUp() {
        XCTAssertFalse(after([0, 10, 20]), "a little way down is not yet a scroll")
        XCTAssertTrue(after([0, 20, 40]))
        XCTAssertTrue(after([0, 100, 90, 95]), "a tremble doesn't bring it back")
        XCTAssertFalse(after([0, 100, 200, 180]))
        XCTAssertTrue(after([0, 200, 180, 190, 205]), "down again")
    }

    func testTheEndsOfThePage() {
        XCTAssertFalse(after([0, 200, 195, 191, 8]), "always back at the top")
        XCTAssertTrue(after([0, 900, 1060, 1000]), "the bounce at the end is not a scroll up")
        XCTAssertFalse(after([0, 30, 40], end: 40), "a page that hardly scrolls keeps its foot")
        var f = FootScroll()
        f.moved(to: 0, end: 900); f.moved(to: 300, end: 900)
        f.reset()
        XCTAssertFalse(f.low)
        f.moved(to: 300, end: 900); f.moved(to: 310, end: 900)
        XCTAssertFalse(f.low, "it counts from where the page was left")
        f.moved(to: 330, end: 900)
        XCTAssertTrue(f.low)
    }

    func testTheEndMovesUnderHim() {
        var f = FootScroll()
        for y in [0.0, 500, 1000] { f.moved(to: y, end: 1000) }
        XCTAssertTrue(f.low)
        f.moved(to: 951, end: 951)
        XCTAssertTrue(f.low, "the page got shorter while he stood at its end")
        f.moved(to: 951, end: 1000); f.moved(to: 1000, end: 1000); f.moved(to: 1040, end: 1000); f.moved(to: 1000, end: 1000)
        XCTAssertTrue(f.low, "longer again, and the bounce")
        f.moved(to: 950, end: 1000)
        XCTAssertTrue(f.low, "a bar's height up from the end is the page's own move as the bar goes")
        f.moved(to: 920, end: 1000)
        XCTAssertFalse(f.low, "a real way up from the end")
        f.moved(to: 400, end: 1000); f.moved(to: 600, end: 1000)
        XCTAssertTrue(f.low)
        f.moved(to: 20, end: 20)
        XCTAssertFalse(f.low, "a page too short to scroll has its foot")
    }

    func testAPageThatMovesByItself() {
        var f = FootScroll()
        f.moved(to: 0, end: 2000, byHand: false); f.moved(to: 700, end: 2000, byHand: false)
        XCTAssertFalse(f.low, "the jump to now as the page opens is no scroll")
        f.moved(to: 710, end: 2000)
        XCTAssertFalse(f.low, "the finger's way counts from where the jump ended")
        f.moved(to: 730, end: 2000)
        XCTAssertTrue(f.low)
        f.moved(to: 300, end: 2000, byHand: false)
        XCTAssertTrue(f.low, "a jump up is no scroll up")
        f.moved(to: 290, end: 2000)
        XCTAssertTrue(f.low)
        f.moved(to: 280, end: 2000)
        XCTAssertFalse(f.low)
        f.moved(to: 400, end: 2000)
        f.moved(to: 0, end: 2000, byHand: false)
        XCTAssertFalse(f.low, "at the top it is back, however he got there")
    }

    func testTheBarsShowTwoRowsUntilOpened() {
        func cut(_ lines: Int, _ lanes: Int, _ open: Bool = false) -> [Int] {
            let c = BarCut(lines: lines, lanes: lanes, open: open)
            return [c.lines, c.lanes, c.folds ? 1 : 0]
        }
        XCTAssertEqual(cut(0, 0), [0, 0, 0])
        XCTAssertEqual(cut(1, 1), [1, 1, 0], "two fit: nothing to open")
        XCTAssertEqual(cut(1, 4), [1, 1, 1])
        XCTAssertEqual(cut(0, 3), [0, 2, 1])
        XCTAssertEqual(cut(3, 2), [2, 0, 1], "what has a day comes before what goes on")
        XCTAssertEqual(cut(1, 4, true), [1, 4, 1])
        XCTAssertEqual(cut(1, 1, true), [1, 1, 0], "left open on a day with more, there is still nothing to fold")
    }

    func testTheDaysToCount() {
        let week = CalendarDays.week(of: "2026-12-30", weekends: true)
        XCTAssertEqual(PhonePage.reach(["2026-12-30"], week), week)
        XCTAssertEqual(PhonePage.reach(["2027-01-02", "2027-01-03", "2027-01-04"], week), week + ["2027-01-04"])
        XCTAssertEqual(PhonePage.foldKey("calendar", "allday"), "fold.calendar.allday")
    }

    func testAPlannersDayStaysAsHeLeftItAndOldOnesGo() {
        var f = DayFolds(text: "")
        XCTAssertNil(f.open("2026-12-30"))
        f.set("2026-12-30", open: false, today: "2026-12-30")
        f.set("2027-01-02", open: true, today: "2026-12-30")
        XCTAssertEqual(f.text, "-2026-12-30,+2027-01-02")
        XCTAssertEqual(DayFolds(text: f.text), f)
        f.set("2027-01-14", open: true, today: "2027-01-13")
        XCTAssertEqual(f.open("2026-12-30"), false, "two weeks after it is still known")
        f.set("2027-01-14", open: false, today: "2027-01-14")
        XCTAssertEqual(f.text, "+2027-01-02,-2027-01-14")
        XCTAssertEqual(DayFolds(text: "nonsense,,+x,-2026-12-30").text, "-2026-12-30")
    }

    func testTheDaysOpenByThemselves() {
        let week = [("2026-12-29", true), ("2026-12-30", false), ("2026-12-31", false), ("2027-01-01", true), ("2027-01-02", true)].map { (day: $0.0, something: $0.1) }
        XCTAssertEqual(DayFolds.byThemselves(week, today: "2026-12-30"), ["2026-12-30", "2027-01-01"])
        XCTAssertEqual(DayFolds.byThemselves(week, today: "2026-12-20"), ["2026-12-29"], "a week to come: its first day with something")
        XCTAssertEqual(DayFolds.byThemselves(week, today: "2027-02-01"), [], "a week gone by stays shut")
    }

    func testWhatADaySays() {
        func say(_ load: String, tasks: Int = 0, repeats: Int = 0, due: Int = 0, events: Int = 0, open: Bool = false) -> String {
            DayLine.words(load: load, free: "6h", tasks: tasks, repeats: repeats, due: due, events: events, open: open)
        }
        XCTAssertEqual(say("2h", tasks: 3, open: true), "2h of 6h")
        XCTAssertEqual(say("45m", tasks: 1), "45m, 1 task")
        XCTAssertEqual(say("", tasks: 2, open: true), "2 tasks")
        XCTAssertEqual(say("15m", repeats: 1), "15m, 1 that comes back")
        XCTAssertEqual(say("", due: 1, events: 2), "1 due")
        XCTAssertEqual(say("", events: 2), "2 events")
        XCTAssertEqual(say(""), "nothing yet")
        XCTAssertEqual(DayLine.events(4, first: "8:30"), "4 events, first 8:30")
        XCTAssertEqual(DayLine.events(2, first: ""), "2 events, all day")
        XCTAssertEqual(DayLine.week(goals: 3, met: 1, working: 2), "1 of 3 goals met · working on 2")
        XCTAssertEqual(DayLine.week(goals: 0, met: 0, working: 1), "Working on 1")
    }

    /// A page whose sections come and go: what he pressed is kept, the latest press wins, and old ones fall out.
    func testPressedFolds() {
        var p = PressedFolds(text: "")
        XCTAssertNil(p.open("February"))
        p.set("February", open: false)
        p.set("No day yet", open: true)
        p.set("February", open: true)
        p.set("February", open: false)
        XCTAssertEqual(p.text, "+No day yet\n-February")
        let again = PressedFolds(text: p.text + "\nnonsense\n-")
        XCTAssertEqual(again.open("February"), false)
        XCTAssertEqual(again.open("No day yet"), true)
        for i in 0..<70 { p.set("day \(i)", open: false) }
        XCTAssertNil(p.open("February"))
        XCTAssertNil(p.open("day 9"))
        XCTAssertEqual(p.open("day 10"), false)
    }
}
