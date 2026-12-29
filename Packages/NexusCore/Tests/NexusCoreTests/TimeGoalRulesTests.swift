import XCTest
@testable import NexusCore

final class TimeGoalRulesTests: XCTestCase {
    func testHoursAsTyped() {
        XCTAssertEqual(["5", "2.5", "2,5", " 5h ", "5 H", ""].map { TimeGoalRules.minutes($0) }, [300, 150, 150, 300, 300, 0])
        for t in ["-1", "five", "nan", "inf", "1.2.3", "1e3"] { XCTAssertNil(TimeGoalRules.minutes(t), t) }
        XCTAssertEqual([nil, 0, 60, 150, 100, 599].map { TimeGoalRules.hours($0) }, ["", "", "1", "2.5", "1.7", "10"])
    }

    func testExams() throws {
        let v = try JSONValue.parse(#"{"subjects":[{"id":"chem","name":"Chemistry","exam":{"date":"2027-01-03","days":6}},{"id":"bio","name":"Biology","exam":{"date":"2027-01-10","days":14}},{"id":"it","name":"IT","exam":{"date":"2027-01-18","days":21}},{"id":"art","name":"Art","exam":{"date":"2027-01-19","days":22}},{"id":"past","name":"Past","exam":{"date":"2026-12-27","days":-1}},{"id":"none","name":"None","exam":null}]}"#)
        XCTAssertEqual(TimeGoalRules.exams(v).map { "\($0.id) \($0.hours)" }, ["chem 8", "bio 5", "it 3"])
    }

    /// Everything but the goal comes out as it was: comments, unknown keys, spacing, line ends.
    func testAHabitsGoal() {
        let text = """
        format: nexus-habits/1
        # mine, by hand
        extra: 1
        habits:
          - {"id":"run","name":"Run","kind":"minutes","goal":30,"week":3}\r
          - { "id": "study", "name": "The \\"goal\\": 9 one", "kind": "study", "goal" : 180.0, "colour": "teal" }
          # between
          - {"id":"plain","name":"Plain","kind":"study"}

        """
        let set = TimeGoalRules.habitGoal(text, id: "study", minutes: 150)
        XCTAssertEqual(set, text.replacingOccurrences(of: "\"goal\" : 180.0", with: "\"goal\":150"))
        XCTAssertEqual(TimeGoalRules.habitGoal(text, id: "run", minutes: 45), text.replacingOccurrences(of: "\"goal\":30", with: "\"goal\":45"))
        XCTAssertEqual(TimeGoalRules.habitGoal(text, id: "plain", minutes: 60), text.replacingOccurrences(of: "\"name\":\"Plain\",\"kind\":\"study\"}", with: "\"name\":\"Plain\",\"kind\":\"study\",\"goal\":60}"))
        XCTAssertNil(TimeGoalRules.habitGoal(text, id: "gone", minutes: 60))
    }

    private func at(_ s: String) -> Date { TimeLog.date(s)! }
    private func span(_ t: SessionTimes) -> [String] { [t.start, t.end].map { $0.map { String(TimeLog.stamp($0).prefix(19)) } ?? "running" } }

    func testASessionsTimes() {
        let now = at("2026-12-28T18:00:00")
        var t = SessionTimes(start: at("2026-12-27T10:15:20"), end: at("2026-12-27T11:20:40"))
        XCTAssertFalse(t.moved)
        t.from = 10 * 60
        XCTAssertEqual(span(t), ["2026-12-27T10:00:00", "2026-12-27T11:20:40"], "what wasn't touched keeps its seconds")
        t.from = 23 * 60
        XCTAssertEqual(span(t), ["2026-12-27T23:00:00", "2026-12-28T11:20:40"])
        XCTAssertTrue(t.overnight)
        t.from = 9 * 60
        XCTAssertEqual(span(t)[1], "2026-12-27T11:20:40", "back on its own day once the start is before it again")
        t.to = 9 * 60
        XCTAssertEqual(t.problem(now: now), "The end has to be after the start.")

        t = SessionTimes(start: at("2026-12-27T10:15:20"), end: at("2026-12-27T11:20:40"))
        t.day = at("2026-12-26T00:00:00")
        XCTAssertEqual(span(t), ["2026-12-26T10:15:20", "2026-12-26T11:20:40"])
        XCTAssertTrue(t.moved)
        t.day = at("2026-12-29T00:00:00")
        XCTAssertEqual(t.problem(now: now), "It can't start later than now.")
        t.day = at("2026-12-28T00:00:00")
        t.to = 20 * 60
        XCTAssertEqual(t.problem(now: now), "It can't end later than now.")

        // a timer left on for more than a day keeps its end until the end is what he changes
        t = SessionTimes(start: at("2026-12-25T10:00:00"), end: at("2026-12-27T09:00:00"))
        t.from = 11 * 60
        XCTAssertEqual(span(t)[1], "2026-12-27T09:00:00")
        t.to = 12 * 60
        XCTAssertEqual(span(t)[1], "2026-12-25T12:00:00")

        // the one running has no end to set
        t = SessionTimes(start: at("2026-12-28T17:00:00"), end: nil)
        t.from = 16 * 60 + 30
        XCTAssertEqual(span(t), ["2026-12-28T16:30:00", "running"])
        XCTAssertNil(t.problem(now: now))
    }

    func testTheStreakAtAGoalOfItsOwn() {
        let days = ["2026-12-05", "2026-12-06"].map { TimeLog.Entry(task: "a", start: $0 + "T10:00:00", end: $0 + "T12:00:00") }
        let now = at("2026-12-07T09:00:00")
        XCTAssertEqual(TimeLog.streakLine(studyHabit: nil, entries: days, today: "2026-12-07", goal: 7200, now: now), "2 days in a row at your goal")
        XCTAssertEqual(TimeLog.streakLine(studyHabit: nil, entries: days, today: "2026-12-07", goal: 7260, now: now), "0 days in a row at your goal")
    }
}
