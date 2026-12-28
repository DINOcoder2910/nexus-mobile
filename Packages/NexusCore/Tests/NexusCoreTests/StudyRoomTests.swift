import XCTest
@testable import NexusCore

/// The room of Study with friends: rings, rows of lamps, days in a row (as the laptop's msg/study.rs and friends/StudyFriends.tsx).
final class StudyRoomTests: XCTestCase {
    private func tally(_ from: String, _ day: String, _ mins: Double) -> JSONValue {
        .object([("from", .string(from)), ("at", .number(0)),
                 ("m", .object([("t", .string("tally")), ("day", .string(day)), ("ms", .number(mins * 60_000))]))])
    }

    func testDaysInARowStopAtAGapAndAtAShortDay() {
        let r = StudyRoom.inARow([
            tally("k", "2026-12-24", 90), tally("k", "2026-12-26", 45), tally("k", "2026-12-27", 10), tally("k", "2026-12-27", 80),
            tally("k", "2026-12-28", 31), tally("d", "2026-12-26", 200), tally("d", "2026-12-27", 12), tally("s", "", 90),
        ])
        XCTAssertEqual(r["k"], StudyRoom.Row(days: 3, last: "2026-12-28"))
        XCTAssertEqual(r["d"], StudyRoom.Row(days: 1, last: "2026-12-26"))
        XCTAssertNil(r["s"])
    }

    func testDaysInARowShowWhileTheLastIsTodayOrYesterday() {
        let r = StudyRoom.Row(days: 6, last: "2026-12-31")
        XCTAssertEqual(StudyRoom.daysInARow(r, today: "2026-12-31"), 6)
        XCTAssertEqual(StudyRoom.daysInARow(r, today: "2027-01-01"), 6)
        XCTAssertNil(StudyRoom.daysInARow(r, today: "2027-01-02"))
        XCTAssertNil(StudyRoom.daysInARow(StudyRoom.Row(days: 1, last: "2026-12-31"), today: "2026-12-31"))
        XCTAssertNil(StudyRoom.daysInARow(nil, today: "2026-12-31"))
    }

    func testRing() {
        XCTAssertEqual(StudyRoom.ring(ms: 90, goalMs: 180, most: 90), 0.5)
        XCTAssertEqual(StudyRoom.ring(ms: 200, goalMs: 180, most: 200), 1)
        XCTAssertEqual(StudyRoom.ring(ms: 30, goalMs: 0, most: 120), 0.25)
        XCTAssertEqual(StudyRoom.ring(ms: 0, goalMs: 0, most: 0), 0)
    }

    func testLampsPerRow() {
        func per(_ people: Int, _ width: Double) -> Int { StudyRoom.perRow(people: people, width: width, least: 104, gap: 12) }
        XCTAssertEqual(per(4, 900), 4)
        XCTAssertEqual(per(6, 900), 6)
        XCTAssertEqual(per(7, 900), 4)
        XCTAssertEqual(per(8, 900), 4)
        // an iPhone: three fit
        XCTAssertEqual(per(3, 358), 3)
        XCTAssertEqual(per(4, 358), 2)
        XCTAssertEqual(per(8, 358), 3)
        // and with the largest text one
        XCTAssertEqual(StudyRoom.perRow(people: 4, width: 358, least: 300, gap: 12), 1)
        XCTAssertEqual(per(0, 358), 1)
        XCTAssertEqual(StudyRoom.rows(people: 8, perRow: 3), [0..<3, 3..<6, 6..<8])
        XCTAssertEqual(StudyRoom.rows(people: 0, perRow: 3), [])
    }

    func testTimeCountsTheRunningTimerSinceTheLastTotal() {
        var t = StudyFold.Tally()
        t.day = "2026-12-28"; t.ms = 1000; t.at = 500
        let live = StudyFold.Live(what: "Redox", since: 100, at: 600)
        XCTAssertEqual(StudyRoom.time(t, live: live, range: "day", today: "2026-12-28", now: 700), 1200)
        XCTAssertEqual(StudyRoom.time(t, live: nil, range: "day", today: "2026-12-28", now: 700), 1000)
        XCTAssertEqual(StudyRoom.time(nil, live: live, range: "day", today: "2026-12-28", now: 700), 600)
        let away = StudyFold.Live(what: "Redox", since: 100, brk: 650, at: 650)
        XCTAssertEqual(StudyRoom.time(t, live: away, range: "day", today: "2026-12-28", now: 700), 1000)
    }

    func testWords() {
        XCTAssertEqual(StudyRoom.spell(59_000), "just started")
        XCTAssertEqual(StudyRoom.spell(18 * 60_000), "18 min")
        XCTAssertEqual(StudyRoom.spell(65 * 60_000), "1h 5m")
        XCTAssertEqual(StudyRoom.goalWords(180), "Everyone's goal is 3 hours a day")
        XCTAssertEqual(StudyRoom.goalWords(90), "Everyone's goal is 1h 30m a day")
        XCTAssertEqual(StudyRoom.goalWords(0), "No daily goal")
        XCTAssertEqual(StudyRoom.sessionWords(by: "Kyra", mins: 50, going: ["Kyra", "Dev"]), "Kyra started 50 minutes, 2 are in: Kyra, Dev")
        XCTAssertEqual(StudyRoom.sessionWords(by: "You", mins: 25, going: ["you"]), "You started 25 minutes, 1 is in")
        XCTAssertEqual(StudyRoom.colours(["b", "a"]), ["a": "blue", "b": "amber"])
    }

    /// a focus counts from the timer's own start: 40 minutes in, joining a session with 30 left, it runs for 70
    func testJoiningWithATimerRunning() {
        let s = MsgSession(title: "Waves", mins: 50, until: 30 * 60_000, video: false, going: [])
        XCTAssertEqual(s.joinMinutes(now: 0), 30)
        XCTAssertEqual(s.focusMinutes(now: 0, since: -40 * 60_000), 70)
    }
}
