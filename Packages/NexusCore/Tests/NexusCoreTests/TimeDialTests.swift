import XCTest
@testable import NexusCore

/// The Time screen's dial (the laptop's Dial.tsx, Starter.tsx and the week in Time.tsx): the ring's arithmetic, its words, the week's
/// outlines and the day's figures.
final class TimeDialCoreTests: XCTestCase {
    private func at(_ h: Int, _ m: Int) -> Date {
        Days.calendar.date(bySettingHour: h, minute: m, second: 0, of: Days.date("2026-12-22")!)!
    }

    private func entry(_ from: Date, _ to: Date?, goal: Int? = nil) -> TimeLog.Entry {
        TimeLog.Entry(task: "a", title: "A", start: TimeLog.stamp(from), end: to.map { TimeLog.stamp($0) }, goal: goal)
    }

    func testTheFace() {
        XCTAssertEqual(TimeDial.face(x: 0, y: -1), 0, accuracy: 0.001)
        XCTAssertEqual(TimeDial.face(x: 1, y: 0), 15, accuracy: 0.001)
        XCTAssertEqual(TimeDial.face(x: 0, y: 1), 30, accuracy: 0.001)
        XCTAssertEqual(TimeDial.face(x: -1, y: 0), 45, accuracy: 0.001)
        let s = TimeDial.spot(15, radius: 10)
        XCTAssertEqual(s.x, 10, accuracy: 0.001)
        XCTAssertEqual(s.y, 0, accuracy: 0.001)
        XCTAssertFalse(TimeDial.holds(0.1))
        XCTAssertTrue(TimeDial.holds(0.39))
        XCTAssertFalse(TimeDial.holds(0.6))
    }

    func testDragging() {
        // on the ring away from the knob: set there, in steps of five
        var d = TimeDial.Drag(at: 41, minutes: 25)
        XCTAssertEqual(d.minutes, 40)
        d.move(to: 43)
        XCTAssertEqual(d.minutes, 45)
        // the knob keeps what it had, past the top into the second lap, and no further than two hours
        d = TimeDial.Drag(at: 56, minutes: 55)
        XCTAssertEqual(d.minutes, 55)
        d.move(to: 6)
        XCTAssertEqual(d.minutes, 65)
        for f in [30.0, 55, 20, 45] { d.move(to: f) }
        XCTAssertEqual(d.minutes, 120)
        // back past the top is no end
        d = TimeDial.Drag(at: 5, minutes: 5)
        d.move(to: 50)
        XCTAssertEqual(d.minutes, 0)
        // the knob at the top, touched just before it, is still the knob
        XCTAssertEqual(TimeDial.Drag(at: 58, minutes: 60).minutes, 60)
        // a touch just past the top is the least length, not none
        XCTAssertEqual(TimeDial.Drag(at: 1, minutes: 25).minutes, 5)
    }

    func testLapsAndSteps() {
        XCTAssertEqual(TimeDial.laps(30).first, 0.5)
        XCTAssertEqual(TimeDial.laps(30).second, 0)
        XCTAssertEqual(TimeDial.laps(90).first, 1)
        XCTAssertEqual(TimeDial.laps(90).second, 0.5)
        XCTAssertEqual(TimeDial.stepped(120, up: true), 120)
        XCTAssertEqual(TimeDial.stepped(5, up: false), 0)
        XCTAssertEqual(TimeDial.stepped(25, up: true), 30)
        XCTAssertEqual(TimeDial.kept(500), 25)
        XCTAssertEqual(TimeDial.kept(0), 0)
    }

    func testWords() {
        XCTAssertEqual(TimeDial.under(25, now: at(10, 15)), "min, until 10:40am")
        XCTAssertEqual(TimeDial.under(60, now: at(23, 30)), "min, until 12:30am")
        XCTAssertEqual(TimeDial.under(0, now: at(10, 15)), "until you stop it")
        XCTAssertEqual(TimeDial.length(0), "No end")
        XCTAssertEqual(TimeDial.spoken(50), "50 minutes")
        XCTAssertEqual(TimeDial.mins(20), "1 min")
        XCTAssertEqual(TimeDial.mins(65 * 60), "1h 5m")
    }

    func testARunningTimer() {
        let focus = entry(at(10, 0), nil, goal: 25)
        XCTAssertEqual(TimeDial.clock(focus, now: at(10, 5)), "20:00")
        XCTAssertEqual(TimeDial.clock(focus, now: at(10, 26)), "+1:00")
        XCTAssertEqual(TimeDial.ring(focus, now: at(10, 5)), 20, accuracy: 0.01)
        XCTAssertEqual(TimeDial.ring(focus, now: at(10, 40)), 0)
        let plain = entry(at(10, 0), nil)
        XCTAssertEqual(TimeDial.clock(plain, now: at(11, 15)), "1:15:00")
        XCTAssertEqual(TimeDial.ring(plain, now: at(11, 15)), 15, accuracy: 0.01)
    }

    func testTheWeek() {
        let bars = TimeDial.week(["a", "b", "c"], planned: [7200, 0, 3600], spent: [3600, 1800, 0])
        XCTAssertEqual(bars.map(\.outline), [1, 0, 0.5])
        XCTAssertEqual(bars.map(\.fill), [0.5, 0.25, 0])
        XCTAssertNil(TimeDial.emptyWeek(bars, thisWeek: true))
        let none = TimeDial.week(["a", "b"], planned: [7200, 1800], spent: [0, 0])
        XCTAssertEqual(TimeDial.emptyWeek(none, thisWeek: true), "2h 30m planned this week. The outlines fill as you work.")
        XCTAssertEqual(TimeDial.emptyWeek(none, thisWeek: false), "Nothing was tracked that week.")
        // a short day isn't drawn as a full one
        XCTAssertEqual(TimeDial.week(["a"], planned: [], spent: [900])[0].fill, 0.25)
    }

    func testTheDaysFigures() {
        let all = [entry(at(9, 0), at(9, 30)), entry(at(3, 0), at(5, 0)), entry(at(11, 0), nil)]
        let f = TimeDial.figures(all, day: "2026-12-22", startHour: 4, now: at(11, 10))
        XCTAssertEqual(f.started, at(4, 0))
        XCTAssertEqual(f.last, at(11, 10))
        XCTAssertTrue(f.running)
        XCTAssertEqual(f.longest, 3600)
        XCTAssertEqual(f.sessions, 3)
        XCTAssertEqual(f.today, 6000)
        XCTAssertEqual(TimeDial.figures([], day: "2026-12-22", startHour: 4, now: at(11, 10)), TimeDial.Figures())
        XCTAssertEqual(TimeDial.lastStopped(all)?.start, all[0].start)
    }
}
