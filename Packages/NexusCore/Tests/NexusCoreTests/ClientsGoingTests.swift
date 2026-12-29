import XCTest
@testable import NexusCore

/// "How it's going" of the Community: the numbers, the days, the bars, who needs a look, and one person's card. The people are invented.
final class ClientsGoingTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    /// Thu 24 Dec 2026, 17:00 UTC
    private let now = Clients.date("2026-12-24T17:00:00Z")!
    private let today = "2026-12-24"
    private func going(_ s: String) throws -> ClientGoing { ClientGoing(hub: try JSONValue.parse(s), client: nil, today: today, now: now, zone: utc) }
    private func at(_ iso: String) -> Int { Int(Clients.date(iso)!.timeIntervalSince1970) }

    func testNumbersAndWhoNeedsALook() throws {
        let g = try going("""
        {"people":[
          {"install":"a","name":"Ada","first":\(at("2026-12-10T09:00:00Z")),"last":\(at("2026-12-24T16:58:00Z")),"mins30":89.6,"errors30":1,"top":["planner","settings/look","settings/sync"]},
          {"install":"b","name":"Bo","first":1,"lastActive":\(at("2026-12-15T09:00:00Z")),"last":\(at("2026-12-24T09:00:00Z")),"mins30":25,"quiet":true,"top":["today"]},
          {"install":"c","name":"Cy","first":1,"last":\(at("2026-12-23T08:00:00Z")),"mins30":0,"errors30":4},
          {"install":"d","name":"Di","first":1,"last":\(at("2026-12-10T08:00:00Z")),"quiet":true},
          {"name":"No install"}],
         "totals":{"people":4,"active7":2,"errors30":4,"crashes30":1,"startMs":1249,"pulse":0,"quiet":2},
         "activeByDay":[{"day":"2026-12-20","people":1},{"day":"2026-12-22","people":4},{"day":"bad","people":9}]}
        """)
        XCTAssertEqual(g.numbers.map(\.value), ["4", "0", "5", "1.2 s"])
        XCTAssertEqual(g.numbers.map(\.words), ["people, 1 new this month", "opened it today, 2 this week", "errors in 30 days, from 2 people", "to start, usually"])
        XCTAssertEqual(g.numbers.map(\.bad), [false, false, true, false])
        XCTAssertEqual(g.needs.map(\.id), ["c", "a", "d", "b"], "errors first, the most first, then the longest quiet")
        XCTAssertEqual(g.needs.map(\.need), ["4 errors in 30 days", "1 error in 30 days", "Hasn't opened it for 14 days", "Hasn't opened it for 9 days"])
        XCTAssertEqual(g.people.map(\.id), ["a", "c", "b", "d"])
        XCTAssertEqual(g.people.map(\.last), ["now", "yesterday", "9 days ago", "14 days ago"])
        XCTAssertEqual(g.people.map(\.uses), ["Planner and Settings, 2 h in 30 days", "Not used in 30 days", "Today, 25 min in 30 days", "Not used in 30 days"])
        // a day nobody was there keeps its place
        XCTAssertEqual(g.days.map(\.people), [1, 0, 4])
        XCTAssertEqual(g.days.last?.words, "Tuesday 22 December: 4 people")
        XCTAssertEqual(g.ends?.last, "Tue 22 Dec")
        XCTAssertEqual(g.facts.last?.value, "nobody said yet")
        XCTAssertFalse(g.hasCells)
    }

    func testNobodyAndNonsense() throws {
        XCTAssertEqual(try going("{}"), try going(#"{"people":[],"totals":{"people":3}}"#))
        XCTAssertTrue(try going("{}").numbers.isEmpty)
        let odd = try going(#"{"people":[{"install":"a","mins30":"many","top":[3],"days14":[1]}],"screens":[1],"activeByDay":[{"day":"0001-01-01","people":1},{"day":"2026-12-24","people":1}]}"#)
        XCTAssertEqual(odd.people.first?.name, "Someone")
        XCTAssertEqual(odd.days.count, 1)
        XCTAssertEqual(odd.ends?.last, "today, 1")
        XCTAssertEqual(odd.numbers[1].value, "1")
    }

    func testLastThere() {
        func ago(_ iso: String, _ day: String? = nil) -> String { ClientGoing.ago(Double(at(iso)), today: day ?? today, clock: now.timeIntervalSince1970, zone: utc) }
        XCTAssertEqual(ago("2026-12-24T16:20:00Z"), "40 min ago")
        XCTAssertEqual(ago("2026-12-24T14:50:00Z"), "2 h ago")
        XCTAssertEqual(ago("2026-12-23T23:00:00Z"), "yesterday")
        XCTAssertEqual(ago("2026-12-22T23:00:00Z"), "2 days ago")
        XCTAssertEqual(ago("2026-12-23T23:00:00Z", "2026-12-23"), "18 h ago", "his day goes on after midnight")
    }

    func testBars() throws {
        let g = try going("""
        {"people":[{"install":"a","name":"Ada"}],"screens":{"settings/look":{"mins":4},"planner":{"mins":1200.4},"settings/sync":{"mins":5},"today":{"mins":0}},
         "actions":{"cardGrade":2,"boardTextSave":87,"tick":2},"setup":{"cal":1,"guide":3,"ownThing":1}}
        """)
        XCTAssertEqual(g.screens.map(\.name), ["Planner", "Settings"], "two that read the same are one, and nothing is left out")
        XCTAssertEqual(g.screens.map(\.value), ["1,200", "9"])
        XCTAssertEqual(g.screens[0].share, 1)
        XCTAssertEqual(g.actions.map(\.name), ["Cards reviewed", "Tasks ticked"])
        XCTAssertEqual(g.setup.map(\.name), ["Guide opened", "Calendar joined", "Own thing"])
        XCTAssertEqual(ClientGoing.grouped(1_234_567), "1,234,567")
        XCTAssertEqual(ClientGoing.bars((0..<12).map { ("n\($0)", Double($0)) }).count, 8)
    }

    func testFourteenDays() throws {
        let g = try going("""
        {"people":[{"install":"a","name":"Ada","top":["planner"],"days14":{"2026-12-24":{"mins":70,"times":[["16:05","16:48"]]},"2026-12-23":{"mins":5},"2026-12-20":{"mins":29},"2026-12-01":{"mins":9}}},
          {"install":"b","name":"Bo","days14":{}}]}
        """)
        XCTAssertTrue(g.hasCells)
        let ada = try XCTUnwrap(g.people.first { $0.id == "a" }), bo = try XCTUnwrap(g.people.first { $0.id == "b" })
        XCTAssertEqual(ada.cells.map(\.step), [0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 1, 3], "the times count, not the total beside them")
        XCTAssertEqual(ada.total, "1h 17m")
        XCTAssertEqual(ada.lastHere, "Last here today, 4:05 to 4:48 PM")
        XCTAssertEqual(ada.mostUsed, "Most used: Planner")
        XCTAssertEqual(bo.lastHere, "Not here in the last 14 days")
        XCTAssertEqual(g.cellDays.last, today)
        // past midnight for somebody: the grid ends on their day
        let ahead = try going(#"{"people":[{"install":"a","name":"Ada","days14":{"2026-12-25":{"mins":5}}}]}"#)
        XCTAssertEqual(ahead.cellDays.last, "2026-12-25")
    }

    func testOneOfThem() throws {
        let p = ClientGoingPerson(hub: try JSONValue.parse("""
        {"profile":{"name":"Ada Moss","sender":"s-1","version":"1.3.0","os":"macos","osVersion":"15.3","tz":"Asia/Dubai","startMs":2590,"lastActive":\(at("2026-12-24T10:00:00Z")),"account":{"email":"ada@example.com","username":"ada"},
          "device":{"memGb":8,"diskFreeGb":41.5},"modules":{"mail":true,"games":false},"setup":["guide","task"],"pulse":{"score":4}},
         "days":{"2026-12-23":{"mins":40,"screens":{"planner":{"mins":30}}},"2026-12-22":{"mins":20,"screens":{"planner":{"mins":5},"today":{"mins":10}}}},
         "errors":[{"at":"2026-12-07T19:58:11Z","version":"1.2.0","where":"board","message":"first"},{"at":"2026-12-08T19:58:11Z","version":"1.3.0","where":"","message":"second"}],
         "update":{"version":"1.4.0"},"messages":[{"text":"private"}]}
        """)) { ClientActivity.iso($0, TimeZone(identifier: "UTC")!) }
        XCTAssertEqual(p.tag, "s-1")
        XCTAssertEqual(p.account.map(\.value), ["ada@example.com (not checked yet)", "@ada", "2026-12-24", "4 / 5"])
        XCTAssertEqual(p.days.map(\.words), ["Tue 22 Dec: 20 min", "Wed 23 Dec: 40 min"])
        XCTAssertEqual(p.days.map(\.share), [0.5, 1])
        XCTAssertEqual(p.screens.map(\.value), ["35", "10"])
        XCTAssertEqual(p.errors.map(\.words), ["second", "board: first"])
        XCTAssertEqual(p.errors.last?.at, "2026-12-07 19:58")
        func fact(_ n: String) -> String? { p.computer.first { $0.name == n }?.value }
        XCTAssertEqual(fact("Version"), "1.3.0 on Mac (15.3)")
        XCTAssertEqual(fact("Free disk"), "41.5 GB")
        XCTAssertEqual(fact("Start time"), "2.6 s")
        XCTAssertEqual(fact("Modules on"), "mail")
        XCTAssertEqual(fact("Update sent"), "1.4.0, not yet")
        XCTAssertNil(fact("Installed"), "what isn't known is left out")
        let nobody = ClientGoingPerson(hub: .object([])) { _ in "" }
        XCTAssertEqual(nobody.account.map(\.value), ["not signed in"])
        XCTAssertTrue(nobody.computer.isEmpty)
    }

    /// The sample the UI tests see: who has a chat is found by name, and what is kept on the device shows the same.
    func testTheSample() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("going-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, text) in ClientsSample.boardFiles(now: now) {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let client = try XCTUnwrap(Clients.all(in: root)[Clients.community])
        XCTAssertTrue(client.hasGoing)
        let hub = ClientsSample.hub("/v2/community", now: now)
        func look(_ v: JSONValue) -> ClientGoing { ClientGoing(hub: v, client: client, today: Days.today(now: now), now: now) }
        let g = look(hub)
        XCTAssertEqual(g.needs.map(\.name), ["Tomas Berg", "Noah Lindqvist"])
        XCTAssertEqual(g.needs.map(\.chat), ["tomas", "noah"])
        XCTAssertEqual(g.people.first?.chat, "mila")
        XCTAssertEqual(g.people.filter { $0.chat == nil }.map(\.name), ["Anton Reis", "Lena Holm"])
        XCTAssertEqual(g.days.count, 30)
        XCTAssertEqual(look(ClientGoing.kept(hub)), g)
        XCTAssertNil(ClientGoing.kept(hub)["people"]?.array?.first?["sender"])
        let tomas = ClientGoingPerson(hub: ClientsSample.hub("/v2/community/person", who: g.needs[0].id, now: now)) { _ in "then" }
        XCTAssertEqual(tomas.name, "Tomas Berg")
        XCTAssertEqual(tomas.errors.count, 3)
    }
}
