import XCTest
@testable import NexusCore

/// Claude's day as one thread: what comes next and what it did (ClaudeDay), on a fixed clock.
final class ClaudeDayTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Dubai")!
        return c
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func job(_ name: String, _ when: String, on: Bool = true) -> ClaudeJobs.CloudJob {
        ClaudeJobs.CloudJob(name: name, what: nil, when: when, last: nil, ok: nil, model: "Plan", enabled: on)
    }

    private func auto(_ id: String, _ name: String, on: Bool = true, next: String?, steps: [String] = []) -> Automations.Item {
        Automations.Item(id: id, name: name, words: "", on: on, kind: next == nil ? "mail" : "time", whenWords: "",
                         steps: steps.map { Automations.Step(what: $0, subject: nil, how: "") }, model: nil, next: next, runs: [])
    }

    func testClockTimesOnlyFromAClock() {
        XCTAssertEqual(ClaudeDay.clockTimes("6:44 PM, 11:14 PM"), ["18:44", "23:14"])
        XCTAssertEqual(ClaudeDay.clockTimes("every day, 7:30 AM"), ["07:30"])
        XCTAssertEqual(ClaudeDay.clockTimes("Every day at 12:05\u{202F}AM"), ["00:05"])
        XCTAssertEqual(ClaudeDay.clockTimes("12:00 PM"), ["12:00"])
        XCTAssertEqual(ClaudeDay.clockTimes("21:00"), ["21:00"])
        for other in ["15th at 11:23 AM", "as mail arrives", "Mondays, 7:30 AM", "", "every day", "13:00 PM", "25:10", "7:30 AM, sometimes"] {
            XCTAssertEqual(ClaudeDay.clockTimes(other), [], other)
        }
    }

    func testWhatComesNextOverTheDaysEdge() {
        let autos = [auto("w", "The week ahead", next: "2026-12-24 18:00", steps: ["tell"]),
                     auto("off", "Off", on: false, next: "2026-12-24 08:00"),
                     auto("past", "Past", next: "2026-12-23 19:00"),
                     auto("mail", "Tutor mail", next: nil)]
        let cloud = [job("Daily run", "5:53 AM"), job("Old copy", "6:44 PM", on: false), job("Releases", "15th at 11:23 AM")]
        let next = ClaudeDay.next(briefs: ["07:30", "21:00"], autos: autos, cloud: cloud, now: at(23, 20), calendar: cal)
        XCTAssertEqual(next.map(\.name), ["Evening brief", "Daily run", "Morning brief", "The week ahead"])
        XCTAssertEqual(next.last?.sub, "Tell you")
        XCTAssertEqual(next.map(\.day), ["2026-12-23", "2026-12-24", "2026-12-24", "2026-12-24"])
        XCTAssertEqual(next.first?.at, at(23, 21))
        let up = ClaudeDay.above(next, today: "2026-12-23", limit: 4)
        XCTAssertEqual(up.map(\.next.name), ["The week ahead", "Morning brief", "Daily run", "Evening brief"])
        XCTAssertEqual(up.map(\.day), ["Tomorrow", "", "", "Today"])
        XCTAssertEqual(ClaudeDay.above(next, today: "2026-12-23", limit: 1).map(\.day), [""], "all today: no day is named")
        // at the minute it runs it is no longer next, and past the last one everything is tomorrow's
        let late = ClaudeDay.next(briefs: ["07:30", "21:00"], autos: [], cloud: [], now: at(23, 21), calendar: cal)
        XCTAssertEqual(late.map(\.at), [at(24, 7, 30), at(24, 21)])
        XCTAssertEqual(ClaudeDay.above(late, today: "2026-12-23", limit: 4).map(\.day), ["Tomorrow", ""])
    }

    func testNoJobsAndTwoAtOneMinute() {
        XCTAssertTrue(ClaudeDay.next(briefs: [], autos: [], cloud: [], now: at(23, 8), calendar: cal).isEmpty)
        XCTAssertTrue(ClaudeDay.next(briefs: ["soon"], autos: [], cloud: [job("x", "")], now: at(23, 8), calendar: cal).isEmpty)
        let same = ClaudeDay.next(briefs: ["21:00"], autos: [], cloud: [job("Night run", "9:00 PM")], now: at(23, 8), calendar: cal)
        XCTAssertEqual(same.map(\.name), ["Evening brief", "Night run"])
    }

    func testWhatItDidWithTheBriefInItsPlace() {
        let did: [(id: String, at: Double, day: String)] = [("a", 100, "2026-12-22"), ("c", 400, "2026-12-23"), ("b", 200, "2026-12-23")]
        let k = ClaudeDay.below(did: did, brief: (300, "2026-12-23"), today: "2026-12-23", limit: 8)
        XCTAssertEqual(k.map(\.did), ["c", nil, "b", "a"])
        XCTAssertEqual(k.map(\.day), ["", "", "", "Yesterday"])
        XCTAssertEqual(ClaudeDay.below(did: did, brief: (50, "2026-12-20"), today: "2026-12-23", limit: 2).map(\.day), ["", "", "Sun 20 Dec"])
        XCTAssertEqual(ClaudeDay.below(did: [], brief: nil, today: "2026-12-23", limit: 8), [])
    }

    /// the automations' own files, as On its own lists them, on the thread
    func testTheAutomationsFromTheirFiles() {
        XCTAssertEqual(Automations.list(files: [:], runs: [:], undone: [], now: at(23, 8), calendar: cal) { $0 }, [])
        let files = ["w.json": #"{"id":"w","name":"The week ahead","on":true,"when":{"kind":"time","at":"18:00","days":["sun"]},"steps":[{"do":"tell"},{"do":"task"}]}"#,
                     "x.json": #"{"id":"x","name":"Tutor mail","on":false,"when":{"kind":"mail"},"steps":[]}"#,
                     "nameless.json": #"{"id":"nameless"}"#]
        let runs = ["w-g14.json": #"{"runs":[{"id":"a","at":5,"fits":true},{"id":"b","at":9,"fits":true}]}"#]
        let a = Automations.list(files: files, runs: runs, undone: [], now: at(23, 8), calendar: cal) { $0 }
        XCTAssertEqual(a.map(\.id), ["w", "x"])
        XCTAssertEqual(a.first?.stepWords, "Tell you, a task")
        XCTAssertEqual(a.first?.last?.at, 9)
        XCTAssertNil(a.last?.next)
        let next = ClaudeDay.next(briefs: [], autos: a, cloud: [], now: at(23, 8), calendar: cal)
        XCTAssertEqual(next.map(\.at), [at(27, 18)])
        XCTAssertEqual(next.first?.sub, "Tell you, a task")
    }

    /// a change to a cloud job waits for the daily run: until then the thread has it as claude.ai does
    func testACloudJobOffAndOneWithAWaitingChange() {
        let c = ClaudeJobs.cloud(#"{"jobs":[{"name":"A","enabled":false},{"id":"b","name":"B","when":"9:00 PM"}]}"#, edits: #"{"edits":{"b":{"on":false}}}"#)
        XCTAssertEqual(c?.jobs.map(\.enabled), [false, true])
        XCTAssertEqual(c?.jobs.map(\.onNow), [false, false])
        XCTAssertEqual(ClaudeDay.next(briefs: [], autos: [], cloud: c?.jobs ?? [], now: at(23, 8), calendar: cal).map(\.name), ["B"])
    }

    func testLastNightInOneLine() {
        let night: [(String, JSONValue)] = [("woke", .string("07:50")), ("snoozes", .number(3)), ("bed", .string("02:30")), ("mins", .number(320)), ("short", .bool(true))]
        XCTAssertEqual(ClaudeDay.nightLine(.object(night)), "Up at 7:50am · in bed 5h 20m · snoozed 3 times")
        XCTAssertEqual(ClaudeDay.nightLine(.object([("woke", .string("07:00")), ("snoozes", .number(1)), ("mins", .null)])), "Up at 7am · snoozed once")
        XCTAssertNil(ClaudeDay.nightLine(.null))
        XCTAssertNil(ClaudeDay.nightLine(nil))
    }

    func testDayNames() {
        XCTAssertEqual(ClaudeDay.dayName("2027-01-01", today: "2026-12-31"), "Tomorrow")
        XCTAssertEqual(ClaudeDay.dayName("2026-12-31", today: "2026-12-31"), "Today")
        XCTAssertEqual(ClaudeDay.dayName("Dec 21", today: "2026-12-31"), "Dec 21")
    }
}
