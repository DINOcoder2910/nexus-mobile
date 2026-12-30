import XCTest
@testable import NexusCore

/// The Activity part of a person's page: who they are at the hub, their days, and the words, sums and hours the page shows.
final class ClientsActivityTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private func json(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }
    /// Thu 24 Dec 2026, 17:00 UTC
    private let now = Clients.date("2026-12-24T17:00:00Z")!

    func testWhoTheyAre() throws {
        let hub = try json("""
        {"people":[{"install":"old","name":"Mila H","email":"Mila@Example.com","lastActive":10},{"install":"new","name":"Mila H","email":"mila@example.com","lastActive":20},
          {"install":"ines","name":"ines","email":null},{"install":"tom1","name":"Tomas"},{"install":"tom2","name":"Tomas Berg","email":""},{"install":"noah","name":"Noah","email":"someone@example.com"},{"name":"Vera"}]}
        """)
        func find(_ name: String, _ mails: [String] = []) -> String? { ClientActivity.install(of: name, emails: mails, in: hub) }
        XCTAssertEqual(find("Someone else", ["MILA@example.com "]), "new", "by email, the computer used last")
        XCTAssertEqual(find("Ines Duarte", ["ines@example.com"]), "ines", "by first name, when the row has no email")
        XCTAssertNil(find("Tomas Berg"), "two could be him")
        XCTAssertNil(find("Noah Lindqvist"), "a row with another's email is another")
        XCTAssertNil(find("Vera"), "no install, nothing to ask for")
        XCTAssertNil(find(""))
    }

    private func general() throws -> JSONValue {
        try json("""
        {"profile":{"tz":"Asia/Dubai","name":"Mila"},"messages":[{"text":"private"}],"days":{
          "2026-12-24":{"mins":99,"times":[["20:00","20:42"],["16:05","16:05"],["9:5","10:00"]],"screens":{"planner":{"opens":3,"mins":12.4},"subject/study/learn":{"opens":1,"mins":20},"subject/study/cards":{"opens":1,"mins":5}},"actions":{"taskAdd":4,"cardGrade":9}},
          "2026-12-20":{"mins":30.4},"2026-12-01":{"mins":500},"2026-13-01":{"mins":5},"2026-12-22":{"mins":0,"screens":{},"actions":{}}}}
        """)
    }

    private func groups(_ all: [ClientActivity.Group]) -> [String] {
        all.flatMap { g in [g.title] + g.lines.map { $0.value.isEmpty ? $0.name : "\($0.name): \($0.value)" } }
    }

    func testAllOfNexus() throws {
        let a = ClientActivity(hub: try general())
        XCTAssertEqual(a.days.map(\.day), ["2026-12-01", "2026-12-20", "2026-12-24"], "a day with nothing in it is none")
        XCTAssertEqual(a.days.map(\.minutes), [500, 30.4, 43], "its spans, at least 1 each, else what it says")
        XCTAssertEqual(groups(a.days[2].groups),
                       ["Screens", "A class, Study: 25m, opened 2 times", "Planner: 12m, opened 3 times", "What they did", "Cards reviewed: 9", "Tasks added: 4"])
        let look = ClientActivityLook(a, now: now, device: utc)
        XCTAssertFalse(look.empty)
        XCTAssertEqual(look.last, "Last here today, 8:00 to 8:42 PM")
        XCTAssertEqual(look.zone, "Times are theirs (Asia/Dubai)")
        XCTAssertNil(ClientActivityLook(a, now: now, device: TimeZone(identifier: "Asia/Muscat")!).zone, "the same clock under another name")
        XCTAssertEqual(look.facts.map { "\($0.name): \($0.value)" }, ["Time this week: 43m", "Days used: 2 of the last 14", "A usual day: 37m"])
        XCTAssertEqual(look.rows.count, 14)
        XCTAssertEqual(look.rows.prefix(2).map(\.name), ["Today", "Wed 23 Dec"])
        XCTAssertEqual(look.rows[0].spoken, "Thursday 24 December, 43 minutes, 4:05 PM, 8:00 to 8:42 PM")
        XCTAssertEqual(look.rows[0].bars.count, 2)
        XCTAssertEqual(look.rows[1].spoken, "Wednesday 23 December, nothing")
        XCTAssertFalse(look.rows[2].used, "a day with nothing in it")
        XCTAssertTrue(look.rows[4].noTimes)
        XCTAssertEqual(look.rows[4].spoken, "Sunday 20 December, 30 minutes, time of day not recorded")
        XCTAssertEqual(look.hours.map(\.name), ["4 PM", "6 PM", "8 PM", "10 PM"])
    }

    /// Late in the evening here it is tomorrow there.
    func testTheirDay() throws {
        let late = Clients.date("2026-12-23T21:00:00Z")!
        XCTAssertEqual(ClientActivityLook(ClientActivity(hub: try general()), now: late, device: utc).rows[0].id, "2026-12-24")
        // without a zone, a day that is already there counts as today
        let bare = try json(#"{"days":{"2026-12-24":{"mins":5}}}"#)
        XCTAssertEqual(ClientActivityLook(ClientActivity(hub: bare), now: late, device: utc).last, "Last here today")
    }

    func testNothingYet() throws {
        let look = ClientActivityLook(ClientActivity(hub: try json("{}")), now: now, device: utc)
        XCTAssertTrue(look.empty)
        XCTAssertEqual(look.hours, [])
        XCTAssertEqual(look.last, "")
    }

    func testKeptIsOnlyWhatShows() throws {
        let hub = try general(), kept = ClientActivity.kept(hub)
        XCTAssertFalse(kept.text.contains("private"))
        XCTAssertEqual(ClientActivity(hub: kept), ClientActivity(hub: hub))
        XCTAssertEqual(ClientActivity(hub: try JSONValue.parse(kept.text)), ClientActivity(hub: hub))
    }

    func testACourse() {
        let day = ClientCourse.Day(day: "2026-12-23", seconds: 1840, right: 9, tried: 12, hints: 2, videos: 1, times: [.init(from: 965, to: 1007)], lessons: ["Motion", "Graphs"])
        let old = ClientCourse.Day(day: "2026-12-18", seconds: 20, right: 1, tried: 1, hints: 0, videos: 0, times: [], lessons: [])
        let test = ClientCourse.Test(title: "Test 1", got: 7, of: 10, at: "2026-12-22T21:30:00Z")
        let c = ClientCourse(id: "physics10", at: "2026-12-23T18:00:00Z", topicsDone: 1, topicsTotal: 10, seconds: 1860, right: 10, tried: 13, hints: 2, videos: 1, tests: [test], lessons: [], days: [old, day])
        let a = ClientActivity(course: c, zone: "Asia/Dubai", device: utc)
        XCTAssertTrue(a.isCourse)
        XCTAssertEqual(a.days.map(\.minutes), [20.0 / 60, 42])
        XCTAssertEqual(groups(a.days[1].groups),
                       ["Lessons", "Motion", "Graphs", "What they did", "Right first time: 9 of 12", "Hints used: 2", "Videos played: 1", "Test 1: 7 of 10"], "the test on their day, not on this device's")
        XCTAssertEqual(ClientActivity(course: c, device: utc).days[1].groups[1].lines.count, 3)
        let look = ClientActivityLook(a, now: now, device: utc)
        XCTAssertEqual(look.last, "Last here yesterday, 4:05 to 4:47 PM")
        XCTAssertEqual(look.facts.last.map { "\($0.name): \($0.value)" }, "Right first time this week: 9 of 12")
    }

    func testTheHours() {
        func axis(_ spans: (Int, Int)...) -> ClosedRange<Int>? { ClientActivityLook.axis(spans.map { .init(from: $0.0, to: $0.1) }) }
        XCTAssertNil(axis())
        XCTAssertEqual(axis((965, 1007)), 14...20)
        XCTAssertEqual(axis((5, 20)), 0...6, "never before midnight")
        XCTAssertEqual(axis((1430, 1439)), 18...24, "nor after it")
        XCTAssertEqual(axis((480, 540), (1200, 1261)), 8...22)
        XCTAssertEqual(ClientActivityLook.hours(0...24).map(\.name), ["12 AM", "6 AM", "12 PM", "6 PM", "12 AM"])
        XCTAssertEqual(ActivityWords.clock(.init(from: 710, to: 740)), "11:50 AM to 12:20 PM")
        XCTAssertEqual(ActivityWords.clock(.init(from: 0, to: 0)), "12:00 AM")
    }

    func testTheSample() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("activity-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (path, text) in ClientsSample.boardFiles(now: now) {
            let url = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let mila = try XCTUnwrap(Clients.person("mila", of: Clients.community, in: dir))
        XCTAssertTrue(mila.sharesUse)
        XCTAssertEqual(mila.courses.first?.days.count, 4)
        XCTAssertEqual(ClientActivity.install(of: mila.person.name, emails: mila.emails, in: ClientsSample.hub("/v2/community", now: now)), "k3j9x2ab")
        let hub = ClientsSample.hub("/v2/community/person", now: now)
        XCTAssertEqual(ClientActivityLook(ClientActivity(hub: hub), now: now).rows.filter(\.used).count, 4)
        let look = ClientActivityLook(ClientActivity(hub: hub, courses: mila.courses), now: now)
        XCTAssertEqual(look.rows.filter(\.used).count, 7, "the course's days are in it")
        XCTAssertEqual(look.rows.filter(\.noTimes).count, 2)
        XCTAssertTrue(look.earlier)
        XCTAssertEqual(look.last, "Last here yesterday, 4:38 to 5:21 PM")
        XCTAssertEqual(look.facts.map(\.value), ["2h 4m", "7 of the last 14", "45m", "4 to 9 PM"])
        XCTAssertEqual(look.rows[1].sittings.map(\.passed), ["", "For a moment: Inbox, Search and Calendar"])
        let them = ClientActivity.Them(mila, zone: nil, now: now)
        XCTAssertEqual(them.line(ClientActivity(hub: hub, courses: mila.courses), mila.courses), "")
        let card = ClientCourseLook(mila.courses[0], them)
        XCTAssertNil(card.missing)
        XCTAssertEqual(card.lessons.map(\.when), ["15 Dec, 5:10 to 6:08 PM", "20 Dec, 6:12 PM to 21 Dec, 8:27 PM", "Started 23 Dec, 5 PM", "", ""])
        XCTAssertEqual(card.facts.last?.more, "21 Dec, 8:28 PM")

        let tomas = try XCTUnwrap(Clients.person("tomas", of: Clients.community, in: dir)), his = ClientActivity.Them(tomas, zone: nil, now: now)
        XCTAssertEqual(ClientCourseLook(tomas.courses[0], his).missing?.hasSuffix("When each lesson was done shows here once Tomas Berg's Nexus has the next version, which isn't sent yet; it's on 23 Dec's now."), true)
        XCTAssertEqual(his.line(ClientActivity(hub: nil, courses: tomas.courses), tomas.courses)?.hasSuffix("2 of 10 topics done in the 10-hour intro to physics. When they use Nexus shows here once Tomas Berg's Nexus has shared it."), true)
    }
}
