import XCTest
@testable import NexusCore

/// When everything was used and done, as the laptop says it: the cases of nexus dev/unit-client-activity.mjs. An opened day in time order, when
/// each lesson was, what they use, and the line for what isn't known.
final class ClientsWhenTests: XCTestCase {
    private typealias Span = ClientActivity.Span
    private let utc = TimeZone(identifier: "UTC")!
    /// a Friday
    private let today = "2026-12-25"
    private let now = Clients.date("2026-12-25T12:00:00Z")!

    private func span(_ a: String, _ b: String) -> Span { Span(from: ClientActivity.clock(a)!, to: ClientActivity.clock(b)!) }
    private func course(_ days: [ClientCourse.Day], tests: [ClientCourse.Test] = [], lessons: [ClientCourse.Lesson] = [], at: String = "", done: Int = 1, seconds: Int = 1) -> ClientCourse {
        ClientCourse(id: "physics10", at: at, topicsDone: done, topicsTotal: 10, seconds: seconds, right: 0, tried: 0, hints: 0, videos: 0, tests: tests, lessons: lessons, days: days)
    }
    private var plain: ClientCourse {
        course([.init(day: "2026-12-20", seconds: 600, right: 5, tried: 5, hints: 0, videos: 0, times: [], lessons: []),
                .init(day: "2026-12-23", seconds: 1200, right: 9, tried: 12, hints: 2, videos: 1, times: [span("16:05", "16:25")], lessons: ["Projectiles"])],
               tests: [.init(title: "Test 1", got: 9, of: 12, at: "2026-12-22T21:30:00Z")])
    }
    private var learnt: ClientCourse {
        let part = ClientCourse.Part(lesson: "Projectiles", seconds: 1200, times: [span("16:20", "16:40"), span("22:00", "22:10")], right: 9, tried: 12)
        return course([.init(day: "2026-12-23", seconds: 1800, right: 9, tried: 12, hints: 2, videos: 1, times: [span("16:20", "16:46"), span("22:00", "22:10")],
                             lessons: ["Projectiles", "Test 1"], parts: [part])], tests: [.init(title: "Test 1", got: 9, of: 12, at: "2026-12-23T16:44:00")])
    }
    private func told(_ times: String = "", day: String = "2026-12-23", more: String = "") throws -> JSONValue {
        try JSONValue.parse("""
        {"days":{"\(day)":{"mins":60,"times":[\(times)["16:05","16:47"],["20:10","20:20"]],"screens":{"planner":{"opens":2,"mins":20},"physics10":{"opens":1,"mins":20},"today":{"mins":10}},
          "actions":{"tick":4,"cardGrade":9,"webKeysSet":27},"visits":[{"from":"20:10","to":"20:20","screen":"today"},{"from":"16:05","to":"16:10","screen":"planner","did":{"tick":1}},
          {"from":"16:10","to":"16:10","screen":"inbox"},{"from":"16:10","to":"16:10","screen":"today","did":null},{"from":"16:11","to":"16:11","screen":"settings/look"},
          {"from":"16:11","to":"16:18","screen":"planner","did":{"tick":2,"cardGrade":9,"boardTextSave":4}},{"from":"16:19","to":"16:47","screen":"physics10"},{"from":"9","to":"16:50","screen":"x"},7]}\(more)}}
        """)
    }
    private func lines(_ all: [ClientActivity.Sitting]) -> [[String]] {
        all.map { s in
            var out = ["\(s.title) (\(s.length))"]
            for l in s.lines { out.append((l.sub ? "> " : "") + [l.at, l.name, l.length, l.note].filter { !$0.isEmpty }.joined(separator: " ")) }
            return s.passed.isEmpty ? out : out + [s.passed]
        }
    }
    private func groups(_ all: [ClientActivity.Group]) -> [String] { all.flatMap { g in [g.title] + g.lines.map { $0.value.isEmpty ? $0.name : "\($0.name) \($0.value)" } } }

    func testAnOpenedDay() throws {
        let open = ClientActivity(hub: try told(), courses: [learnt], device: utc).days[0]
        XCTAssertEqual(lines(open.sittings), [
            ["4:05 to 4:47 PM (42m)", "4:05 PM Planner 12m 9 cards reviewed, 3 tasks ticked", "4:19 PM 10-hour intro to physics 28m", "> 4:20 PM Projectiles 20m",
             "> 4:44 PM Test 1 9 of 12", "For a moment: Inbox, Today and Settings"],
            ["8:10 to 8:20 PM (10m)", "8:10 PM Today 10m"],
            ["10:00 to 10:10 PM (10m)", "10:00 PM 10-hour intro to physics: Projectiles 10m 9 of 12 right first time"],
        ])
        XCTAssertEqual(open.sittings[0].lines[0].spoken, "4:05 PM, Planner, 12 minutes, 9 cards reviewed, 3 tasks ticked")
        XCTAssertEqual(open.groups, [], "with a visit in every sitting the totals go")
        XCTAssertEqual(open.minutes, 62)
        let two = ClientActivity.visits(try JSONValue.parse(#"[{"from":"09:00","to":"09:00","screen":"today"},{"from":"09:01","to":"09:01","screen":"inbox"}]"#))
        XCTAssertEqual(lines(ClientActivity.sittings([span("09:00", "09:01")], two, [])), [["9:00 to 9:01 AM (1m)", "9:00 AM Today under 1m", "9:01 AM Inbox under 1m"]], "two passes are lines")
        let before = ClientActivity(hub: try told(#"["08:00","08:30"],"#), device: utc).days[0]
        XCTAssertEqual(before.groups.map(\.title), ["Screens", "What they did"], "a sitting from before there were visits keeps the totals")
    }

    func testACoursesDays() {
        let only = ClientActivity(hub: nil, courses: [plain], device: utc)
        XCTAssertFalse(only.told)
        XCTAssertEqual(only.days.map(\.minutes), [10, 20])
        XCTAssertEqual(only.days.map { groups($0.groups) }, [[], ["10-hour intro to physics", "Projectiles"]])
        let own = ClientActivity(course: learnt, device: utc).days[0]
        XCTAssertEqual(lines(own.sittings), [["4:20 to 4:46 PM (26m)", "4:20 PM Projectiles 20m", "4:44 PM Test 1 9 of 12"], ["10:00 to 10:10 PM (10m)", "10:00 PM Projectiles 10m 9 of 12 right first time"]])
        XCTAssertEqual(groups(own.groups), ["What they did", "Right first time 9 of 12", "Hints used 2", "Videos played 1"])
    }

    func testUsuallyOn() {
        func at(_ days: [(String, String)]...) -> String? { ClientActivityLook.usual(days.map { $0.map { span($0.0, $0.1) } }) }
        XCTAssertEqual(at([("16:05", "17:50")], [("18:00", "20:30")], [("16:30", "19:10"), ("08:00", "08:05")]), "4 to 8 PM")
        XCTAssertEqual(at([("22:30", "23:59")], [("00:00", "00:50"), ("22:10", "23:00")], [("23:00", "23:59")]), "10 PM to 1 AM", "over midnight")
        XCTAssertEqual(at([("11:00", "12:30")], [("11:00", "13:50")], [("12:00", "13:59")]), "11 AM to 2 PM")
        XCTAssertNil(at([("16:00", "17:00")], [("16:00", "17:00")], []), "too few days")
        XCTAssertNil(at([("00:00", "08:00")], [("08:00", "16:00")], [("16:00", "23:59")]))
    }

    func testEarlierDays() throws {
        let days = [0, 3, 14, 20, 40].map { "\"\(Days.add(today, -$0))\":{\"mins\":5}" }.joined(separator: ",")
        let a = ClientActivity(hub: try JSONValue.parse("{\"days\":{\(days)}}"), device: utc)
        let looks = [14, 28, 42].map { ClientActivityLook(a, shown: $0, now: now, device: utc) }
        XCTAssertEqual(looks.map(\.rows.count), [14, 28, 42])
        XCTAssertEqual(looks.map { $0.rows.filter(\.used).count }, [2, 4, 5])
        XCTAssertEqual(looks.map(\.earlier), [true, true, false])
        XCTAssertEqual(Set(looks.map(\.newest)), [today])
        XCTAssertEqual(Set(looks.map { $0.facts[1].value }), ["2 of the last 14"])
    }

    /// The course's own screen and its lessons are one place.
    func testWhatTheyUse() throws {
        let more = #","2026-12-24":{"mins":30,"screens":{"planner":{"mins":30}},"actions":{"tick":1}},"2026-12-01":{"mins":900,"screens":{"board":{"mins":900}}}"#
        let look = ClientActivityLook(ClientActivity(hub: try told(more: more), courses: [learnt], device: utc), now: now, device: utc)
        XCTAssertEqual(look.places.map { "\($0.name), \($0.amount), \(Int(($0.share * 100).rounded())), \($0.days), \($0.last)" }, [
            "Planner, 50m, 100, 2 days, Yesterday", "10-hour intro to physics, 30m, 60, 1 day, Wed 23 Dec, 10:10 PM", "Today, 10m, 20, 1 day, Wed 23 Dec, 8:20 PM",
            "Inbox, under 1m, 0, 1 day, Wed 23 Dec, 4:10 PM", "Settings, under 1m, 0, 1 day, Wed 23 Dec, 4:11 PM"])
        XCTAssertEqual(look.did.map { "\($0.name), \($0.amount), \($0.last)" }, ["Cards reviewed, 9, Wed 23 Dec, 4:18 PM", "Tasks ticked, 5, Yesterday"])
        XCTAssertEqual([("tick", 1), ("claudeTurn", 1), ("cardGrade", 1), ("tick", 3)].map { ActivityWords.did($0.0, $0.1) }, ["1 task ticked", "1 question to Claude", "1 card reviewed", "3 tasks ticked"])
        XCTAssertEqual(ClientActivityLook(ClientActivity(course: learnt, device: utc), now: now, device: utc).places, [], "a course's lessons are its card")
    }

    private func lesson(_ title: String, _ done: Bool, _ from: String? = nil, _ to: String? = nil, _ doneAt: String? = nil) -> ClientCourse.Lesson {
        .init(title: title, topic: 1, done: done, seconds: 60, right: 0, tried: 0, hints: 0, from: from, to: to, doneAt: doneAt)
    }

    func testALessonInWords() {
        func when(_ l: ClientCourse.Lesson, _ days: [ClientCourse.Day] = []) -> String { course(days, lessons: [l]).when(l, utc) }
        XCTAssertEqual([
            when(lesson("A", true, "2026-12-23T16:05", "2026-12-24T09:00", "2026-12-23T17:10")), when(lesson("A", true, "2026-12-23T16:05", "2026-12-24T17:10", "2026-12-24T17:10")),
            when(lesson("A", false, "2026-12-24T18:00", "2026-12-24T18:30")), when(lesson("A", true, nil, nil, "2026-12-23")),
            when(lesson("A", true, "2026-12-23T16:05", "2026-12-23T17:10", "2026-12-23")), when(lesson("A", true, "2026-12-23T16:05", "2026-12-25T09:00", "2026-12-24")),
            when(lesson("A", true, "2026-12-23T16:05", "2026-12-23T16:20", "2026-12-10")), when(lesson("A", false)), when(lesson("A", true)),
        ], ["23 Dec, 4:05 to 5:10 PM", "23 Dec, 4:05 PM to 24 Dec, 5:10 PM", "Started 24 Dec, 6 PM", "Done 23 Dec", "23 Dec, 4:05 to 5:10 PM", "23 Dec, 4:05 PM to 24 Dec", "Done 10 Dec", "", ""])
        func bare(_ day: String, _ lessons: String...) -> ClientCourse.Day { .init(day: day, seconds: 60, right: 0, tried: 0, hints: 0, videos: 0, times: [span("16:05", "16:20")], lessons: lessons) }
        XCTAssertEqual([when(lesson("A", true), [bare("2026-12-22", "A", "B"), bare("2026-12-23", "B"), bare("2026-12-24", "A")]), when(lesson("A", true), [bare("2026-12-22", "A")]),
                        when(lesson("A", false), [bare("2026-12-22", "A")])], ["22 Dec to 24 Dec", "22 Dec", "Started 22 Dec"], "from the days alone, in days")
        XCTAssertEqual(when(lesson("Projectiles", false, "2026-12-23T16:22"), learnt.days), "Started 23 Dec, 4:20 PM", "its sitting begins before its first line in the log")
        XCTAssertEqual(learnt.satLines("Projectiles").map { [$0.day, $0.when, $0.length, $0.first] }, [["Wed 23 Dec", "4:20 to 4:40 PM", "20m", ""], ["Wed 23 Dec", "10:00 to 10:10 PM", "10m", "9 of 12"]])
        XCTAssertEqual(ClientCourse.testWhen("2026-12-22T18:20:00Z", TimeZone(identifier: "Asia/Dubai")!), "22 Dec, 10:20 PM")
    }

    func testTheCoursesEnds() {
        func ends(_ c: ClientCourse) -> [String] { let e = c.ends(today: today, utc); return [e.started, e.last] }
        XCTAssertEqual(ends(learnt), ["Wed 23 Dec, 4:20 PM", "Wed 23 Dec, 10:10 PM"])
        XCTAssertEqual(ends(course([], lessons: [lesson("A", true, nil, nil, "2026-12-24")])), ["yesterday", "yesterday"])
        XCTAssertEqual(ends(course([])), ["", ""])
    }

    private func them(_ version: String, _ sent: String...) -> ClientActivity.Them {
        let pc = ClientComputer(id: "a", os: .windows, osVersion: "", version: version, seen: "2026-12-24T23:49:00", startMs: nil, errors: nil, updateState: nil, newest: nil, behind: false)
        let updates = sent.map { v in
            ClientUpdate(version: v, system: "windows", os: .windows, title: "", note: "", people: ["*"], at: "\(today)T10:00:00", sentAt: "\(today)T10:00:00", size: nil, byHand: false, withdrawn: false, state: .sent, why: nil, has: [])
        }
        return .init(name: "Sam", computers: version.isEmpty ? [] : [pc], updates: updates, today: today, zone: utc)
    }

    func testWhatIsntKnown() throws {
        let known = course([], at: "2026-12-24T20:00:00"), heard = "Last heard from yesterday, 11:49 PM. ", each = "When each lesson was done shows here "
        XCTAssertEqual(them("0.20261223.900", "0.20261225.1158").line(known), heard + each + "once Sam's Nexus is on the version you sent today; it's still on 23 Dec's.")
        let next = heard + each + "once Sam's Nexus has the next version, which isn't sent yet; it's on 23 Dec's now."
        XCTAssertEqual(them("0.20261223.900").line(known), next)
        XCTAssertEqual(them("0.20261223.900", "0.20261224.800").line(known), next, "one that wouldn't tell it either")
        XCTAssertEqual(them("").line(known), "Last heard from yesterday, 8:00 PM. " + each + "once Sam's Nexus is updated.")
        XCTAssertEqual(them("0.20261226.1158").line(plain), "The time of each lesson shows here once Sam's Nexus has the next version, which isn't sent yet; it's on 26 Dec's now.")
        XCTAssertNil(them("9.0.0").line(learnt))
        XCTAssertEqual(them("9.0.0").line(course([], at: "2026-12-24T20:00:00", done: 0, seconds: 0)), heard + "When they use it shows here once Sam has started it.")

        let none = ClientActivity(hub: nil)
        XCTAssertNil(them("").line(none, []), "nothing at all")
        XCTAssertEqual(them("0.20261223.900", "0.20261225.1158").line(none, [known]),
                       heard + "1 of 10 topics done in the 10-hour intro to physics. When they use Nexus shows here once Sam's Nexus has shared it. It's still on 23 Dec's, not the version you sent today.")
        XCTAssertEqual(them("").line(ClientActivity(hub: nil, courses: [plain]), [plain]), "So far this is only the 10-hour intro to physics. What else they use shows here once Sam's Nexus has shared it.")
        XCTAssertEqual(them("9.0.0").line(ClientActivity(hub: try told()), []), "")
        XCTAssertEqual(them("9.0.0").line(ClientActivity(hub: try JSONValue.parse(#"{"days":{"2026-12-24":{"mins":5}}}"#)), []), "What was open at each time shows here the next time Sam is on.")
    }
}
