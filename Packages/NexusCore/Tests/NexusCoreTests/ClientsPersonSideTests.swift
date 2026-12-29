import XCTest
@testable import NexusCore

/// What stands beside a person's chat, and the room its drafts get.
final class ClientsPersonSideTests: XCTestCase {
    var data: URL!
    let now = ISO8601DateFormatter().date(from: "2026-03-05T12:00:00Z")!
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("clients-side-\(UUID().uuidString)")
        try put("client.json", #"{"id":"northgate","name":"Northgate","appName":"Northgate Orders","people":[{"id":"asha","name":"Asha"},{"id":"ravi","name":"Ravi"}]}"#)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    func put(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent("clients/northgate/" + rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    func lines(_ devices: String) throws -> [ClientComputerLine] {
        try put("asha/status.json", #"{"devices":{\#(devices)}}"#)
        return try XCTUnwrap(Clients.person("asha", of: "northgate", in: data)).computerLines(now: now, calendar: utc)
    }

    func testOneSentenceAComputer() throws {
        let l = try lines(#""a":{"os":"macos","osVersion":"macOS 15.3","version":"1.3.0","seen":"2026-03-05T11:48:00Z","startMs":1100,"errors":0}"#)
        XCTAssertEqual(l.map(\.name), ["Mac"])
        XCTAssertEqual(l.first?.seen, "macOS 15.3, 12 min ago")
        XCTAssertEqual(l.first?.runs, "Opens in 1.1 seconds, no errors.")
        XCTAssertTrue(l.first?.state.hasPrefix("Has version 1.3") == true && l.first?.state.hasSuffix(".") == true, l.first?.state ?? "")
        XCTAssertEqual(l.first?.warn, false)
    }

    func testOnlyAFailedInstallIsAProblem() throws {
        let l = try lines(#""a":{"os":"windows","version":"1.2.0","seen":"","errors":3},"b":{"os":"windows","version":"1.2.0","startMs":5400,"errors":1,"updateState":{"version":"1.3.0","state":"failed","why":"The disk is full."}}"#)
        XCTAssertEqual(Set(l.map(\.name)), ["Windows 1", "Windows 2"], "two of a kind are numbered")
        let slow = try XCTUnwrap(l.first { $0.id == "a" }), failed = try XCTUnwrap(l.first { $0.id == "b" })
        XCTAssertEqual(slow.seen, "not seen yet")
        XCTAssertEqual(slow.runs, "3 errors.")
        XCTAssertFalse(slow.warn, "errors are said, not amber")
        XCTAssertEqual(failed.state, "Couldn't install version 1.3. The disk is full.")
        XCTAssertEqual(failed.runs, "Opens in 5.4 seconds, 1 error.")
        XCTAssertTrue(failed.warn)
    }

    func testTheNewestFiveTheyAskedFor() throws {
        func work(_ n: Int, _ who: String, _ more: String = #","state":"asked""#) -> String {
            #"{"id":"w\#(n)","at":"2026-02-0\#(n)T08:00:00Z","changedAt":"2026-03-0\#(8 - n)T08:00:00Z","kind":"change","title":"Ask \#(n)","items":[{"person":"\#(who)","id":"i\#(n)"}]\#(more)}"#
        }
        let all = [work(1, "asha"), work(2, "asha"), work(3, "asha", #","state":"sent","version":"1.3.0""#), work(4, "ravi"), work(5, "asha"), work(6, "asha"), work(7, "asha")]
        try put("work.jsonl", all.joined(separator: "\n") + "\n")
        let r = try XCTUnwrap(Clients.requests(of: "northgate", in: data, now: now))
        let theirs = r.asked(by: "asha")
        XCTAssertEqual(theirs.map(\.id), ["w7", "w6", "w5", "w3", "w2"], "by when they asked, not by what changed last")
        XCTAssertEqual(theirs.first { $0.id == "w3" }?.stands, "In 1.3")
        XCTAssertEqual(theirs.first?.stands, "Noted")
        XCTAssertEqual(r.asked(by: "nobody"), [])
    }

    func testTheRoomForDrafts() {
        XCTAssertEqual(ClientChatRoom.drafts(column: 1000, editing: false, replying: false), 460)
        XCTAssertEqual(ClientChatRoom.drafts(column: 640, editing: false, replying: false) ?? 0, 352, accuracy: 0.01)
        XCTAssertEqual(ClientChatRoom.drafts(column: 200, editing: false, replying: false), 176)
        XCTAssertEqual(ClientChatRoom.drafts(column: 330, editing: true, replying: false), 330, "the one he changes has it all")
        XCTAssertNil(ClientChatRoom.drafts(column: 330, editing: false, replying: true), "his own reply over a keyboard comes first")
        XCTAssertNotNil(ClientChatRoom.drafts(column: 900, editing: false, replying: true))
    }

    func testHowFarBackAMessageIs() {
        let ids = (0..<200).map { "m\($0)" }
        XCTAssertEqual(ClientChatRoom.rows(toReach: "m199", in: ids, showing: 80), 80)
        XCTAssertEqual(ClientChatRoom.rows(toReach: "m50", in: ids, showing: 80), 160)
        XCTAssertEqual(ClientChatRoom.rows(toReach: "m0", in: ids, showing: 80), 200)
        XCTAssertNil(ClientChatRoom.rows(toReach: "gone", in: ids, showing: 80))
    }
}
