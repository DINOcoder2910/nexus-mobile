import XCTest
@testable import NexusCore

/// Find in Clients: which apps and people stay, and the messages it finds, in the laptop's rules (find.rs). Invented clients only.
final class ClientsFindTests: XCTestCase {
    var data: URL!

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("clients-find-\(UUID().uuidString)")
        try client("northgate", "Northgate", "Northgate Orders", [("asha", "Asha"), ("ravi", "Ravi")])
        try client("harbour", "Harbour Club", "Harbour Club", [("omar", "Omar Said")])
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    private func put(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    private func client(_ id: String, _ name: String, _ app: String, _ people: [(String, String)]) throws {
        let list = people.map { #"{"id":"\#($0.0)","name":"\#($0.1)","off":false}"# }.joined(separator: ",")
        try put("clients/\(id)/client.json", #"{"id":"\#(id)","name":"\#(name)","appName":"\#(app)","people":[\#(list)]}"#)
    }
    private func line(_ id: String, _ from: String, _ at: String, _ text: String) -> String {
        JSONValue.object([("id", .string(id)), ("from", .string(from)), ("at", .string(at)), ("kind", .string("message")), ("text", .string(text))]).text + "\n"
    }
    private func find(_ q: String) -> [ClientHit] { Clients.find(q, in: data) }

    func testEveryChatNewestFirstWithoutCapitals() throws {
        try put("clients/northgate/asha/talk.jsonl", line("a1", "them", "2026-02-01T08:00:00Z", "The TOTAL is wrong") + line("a2", "me", "2026-02-03T08:00:00Z", "I see the total now"))
        try put("clients/harbour/omar/talk.jsonl", line("o1", "them", "2026-02-02T08:00:00+02:00", "Where is\n my   Total?") + "not a line\n")
        let hits = find("  ToTaL ")
        XCTAssertEqual(hits.map(\.id), ["northgate/asha/a2", "harbour/omar/o1", "northgate/asha/a1"])
        XCTAssertEqual(hits.map(\.from), [.me, .them, .them])
        XCTAssertEqual(hits[1].text, "Where is my Total?", "on one line, as it was written")
        XCTAssertEqual(find("is  my").map(\.message), ["o1"], "the space between words doesn't count")
        XCTAssertEqual(find("invoice"), [])
    }

    func testFromTwoLettersAndMarksNothing() throws {
        try put("clients/northgate/ravi/talk.jsonl", line("r1", "them", "2026-02-01T08:00:00Z", "Ça va, Émile?"))
        let before = try FileManager.default.subpathsOfDirectory(atPath: data.path).sorted()
        XCTAssertEqual(find("v"), [])
        XCTAssertEqual(find(" v "), [])
        XCTAssertEqual(find("va").count, 1)
        XCTAssertEqual(find("éM").count, 1, "a letter with an accent has a small one too")
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: data.path).sorted(), before, "looking wrote something")
        XCTAssertEqual(Clients.all(in: data)["northgate"]?.people.first { $0.id == "ravi" }?.unread, 1)
    }

    func testFortyAtMost() throws {
        try put("clients/northgate/asha/talk.jsonl", (10..<60).map { line("m\($0)", "them", "2026-02-01T08:\($0):00Z", "again") }.joined())
        let hits = find("again")
        XCTAssertEqual(hits.count, 40)
        XCTAssertEqual([hits.first?.message, hits.last?.message], ["m59", "m20"])
    }

    func testTheWordsAround() throws {
        let long = String(repeating: "before ", count: 10) + "needle" + String(repeating: " after", count: 30)
        try put("clients/northgate/asha/talk.jsonl", line("a1", "them", "2026-02-01T08:00:00Z", long))
        let text = try XCTUnwrap(find("needle").first?.text)
        XCTAssertTrue(text.hasPrefix("…before before before before needle after"), text)
        XCTAssertTrue(text.hasSuffix("…"), text)
        XCTAssertLessThan(text.count, 140)
    }

    func testWhichAppsAndPeopleStay() throws {
        try put("clients/northgate/asha/talk.jsonl", line("a1", "them", "2026-02-01T08:00:00Z", "Could it go to Excel?"))
        let all = Clients.all(in: data).clients
        func seen(_ q: String) -> [String] { Clients.narrowed(all, to: q).map { "\($0.id): " + $0.people.map(\.id).joined(separator: ",") } }
        XCTAssertEqual(seen(" "), ["harbour: omar", "northgate: asha,ravi"])
        XCTAssertEqual(seen("ORDERS"), ["northgate: asha,ravi"], "the app's name brings everyone")
        XCTAssertEqual(seen("rav"), ["northgate: ravi"])
        XCTAssertEqual(seen("excel"), ["northgate: asha"], "the last thing said counts")
        XCTAssertEqual(seen("zzz"), [])
    }
}
