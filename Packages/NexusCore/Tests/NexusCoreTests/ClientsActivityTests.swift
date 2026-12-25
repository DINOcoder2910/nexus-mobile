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

    func testAllOfNexus() throws {
        let a = ClientActivity(hub: try general())
        XCTAssertEqual(a.days.map(\.day), ["2026-12-01", "2026-12-20", "2026-12-22", "2026-12-24"])
        XCTAssertEqual(a.days.map(\.minutes), [500, 30, 0, 43], "its spans, at least 1 each, else what it says")
        XCTAssertEqual(a.days[3].lines.map { "\($0.name): \($0.value)" },
                       ["A class, Study: 25 min, opened 2 times", "Planner: 12 min, opened 3 times", "Card grade: 9", "Tasks added: 4"])
        let look = ClientActivityLook(a, now: now, device: utc)
        XCTAssertFalse(look.empty)
        XCTAssertEqual(look.last, "Last here today, 8:00 to 8:42 PM")
        XCTAssertEqual(look.zone, "Times are theirs (Asia/Dubai)")
        XCTAssertNil(ClientActivityLook(a, now: now, device: TimeZone(identifier: "Asia/Muscat")!).zone, "the same clock under another name")
        XCTAssertEqual(look.facts.map { "\($0.name): \($0.value)" }, ["Time this week: 43m", "Days used: 2 of the last 14", "A usual day: 37m"])
        XCTAssertEqual(look.rows.count, 14)
        XCTAssertEqual(look.rows[0].name, "Thu 24 Dec")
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
        XCTAssertEqual(a.days.map(\.minutes), [1, 42])
        XCTAssertEqual(a.days[1].lines.map { "\($0.name): \($0.value)" },
                       ["Lessons: Motion, Graphs", "Right first time: 9 of 12", "Hints used: 2", "Videos played: 1", "Test 1: 7 of 10"], "the test on their day, not on this device's")
        XCTAssertEqual(ClientActivity(course: c, device: utc).days[1].lines.count, 4)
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
        XCTAssertEqual(ClientActivityLook.clock(.init(from: 710, to: 740)), "11:50 AM to 12:20 PM")
        XCTAssertEqual(ClientActivityLook.clock(.init(from: 0, to: 0)), "12:00 AM")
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
        let look = ClientActivityLook(ClientActivity(hub: ClientsSample.hub("/v2/community/person", now: now)), now: now)
        XCTAssertEqual(look.rows.filter(\.used).count, 4)
        XCTAssertEqual(look.rows.filter(\.noTimes).count, 1)
    }
}
