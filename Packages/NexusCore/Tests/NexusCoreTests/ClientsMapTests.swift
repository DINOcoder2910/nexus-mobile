import XCTest
@testable import NexusCore

/// The try-out on a request and the map of a client's app, as the laptop writes them (nexus docs/clients-tryouts.md and docs/clients-map.md).
final class ClientsMapTests: XCTestCase {
    var data: URL!
    /// 2026-12-20 10:00 UTC
    let now = Date(timeIntervalSince1970: 1_797_760_800)

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("clients-map-\(UUID().uuidString)")
        try put("client.json", #"{"id":"northgate","name":"Northgate","appName":"Northgate Orders","people":[{"id":"asha","name":"Asha"},{"id":"ravi","name":"Ravi"}]}"#)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    func put(_ rel: String, _ text: String) throws { try write("clients/northgate/" + rel, text) }
    func write(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    func ago(_ days: Double) -> String { Clients.stamp(now.addingTimeInterval(-days * 86_400), TimeZone(secondsFromGMT: 0)!) }
    func request(_ tryout: String, _ more: String = "") throws -> ClientRequest {
        try put("work.jsonl", #"{"id":"w1","state":"ready","title":"T","needsFix":true,"items":[{"person":"asha","id":"m1"}],"fix":{"commit":"1a2b"}\#(more)\#(tryout.isEmpty ? "" : ",\"tryout\":" + tryout)}"# + "\n")
        return try XCTUnwrap(Clients.requests(of: "northgate", in: data, now: now)?["w1"])
    }

    // MARK: the try-out

    func testWhoHasItAndWhatTheySaid() throws {
        let t = try XCTUnwrap(try request(#"{"id":"t1","state":"sent","title":"Bigger text","note":"N","for":["asha","ravi"],"at":"\#(ago(5))","round":1,"said":{"ravi":{"say":"wrong","at":"\#(ago(1))","text":"Too big"},"asha":{"say":"opened","at":"\#(ago(2))"}}}"#).tryout)
        XCTAssertEqual(t.state, .sent)
        XCTAssertEqual([t.title, t.note], ["Bigger text", "N"])
        XCTAssertEqual(t.people.map(\.words), ["Asha opened it", "Ravi: not right"])
        XCTAssertEqual(t.people.map(\.text), ["", "Too big"])
        XCTAssertNil(t.untriedDays, "somebody opened it")
        XCTAssertFalse(t.liked)
        let good = try XCTUnwrap(try request(#"{"id":"t1","state":"sent","for":["asha","ravi"],"said":{"asha":{"say":"good"}}}"#).tryout)
        XCTAssertEqual(good.people.map(\.words), ["Asha: looks good", "Ravi hasn't opened it yet"])
        XCTAssertTrue(good.liked)
    }

    /// The laptop's rule: out, nobody said a thing, and three days or more since it went.
    func testUntried() throws {
        func days(_ state: String, _ d: Double, _ said: String = "{}") throws -> Int? { try request(#"{"id":"t1","state":"\#(state)","for":["asha"],"at":"\#(ago(d))","said":\#(said)}"#).tryout?.untriedDays }
        XCTAssertNil(try days("sent", 2.99))
        XCTAssertEqual(try days("sent", 3), 3)
        XCTAssertEqual(try days("sent", 5.5), 5)
        XCTAssertNil(try days("making", 5))
        XCTAssertNil(try days("ended", 5))
        XCTAssertNil(try days("sent", 5, #"{"asha":{"say":"opened"}}"#))
        XCTAssertNil(try request(#"{"id":"t1","state":"sent","for":["asha"],"at":"soon"}"#).tryout?.untriedDays, "no time, no count")
    }

    func testTryoutsThatSayLittle() throws {
        XCTAssertNil(try request("").tryout)
        XCTAssertFalse(try request("").canTry)
        // who could have one, and nothing sent
        XCTAssertNil(try request(#"{"can":{"asha":true}}"#).tryout)
        XCTAssertNil(try request("7").tryout)
        let odd = try request(#"{"id":"t1","state":"paused","for":["asha","../x",4,"asha"],"said":{"meera":{"say":"later"},"ravi":3},"new":[1]}"#)
        XCTAssertEqual(odd.tryout?.state, .other)
        XCTAssertEqual(odd.tryout?.people.map(\.id), ["asha", "meera", "ravi"])
        XCTAssertEqual(odd.tryout?.heard, [])
        XCTAssertTrue(odd.canTry)
        XCTAssertEqual(try request(#"{"id":"t1","state":"failed","why":"No"}"#).tryout?.why, "No")
    }

    func testTheTalksLines() throws {
        try put("asha/talk.jsonl", """
        {"id":"t1","from":"me","at":"\(ago(1))","kind":"tryout","text":"Bigger text","state":"sent","tryout":{"id":"t1","title":"Bigger text","work":"w1"}}
        {"id":"m1","from":"them","at":"\(ago(0.5))","kind":"tryout","text":"Too big","tryout":{"id":"t1","title":"Bigger text","work":"w1","say":"wrong"}}
        {"id":"m2","from":"them","at":"\(ago(0.2))","kind":"tryout"}

        """)
        let p = try XCTUnwrap(Clients.person("asha", of: "northgate", in: data))
        XCTAssertEqual(p.talk.map(\.kind), [.tryout, .tryout, .tryout])
        XCTAssertEqual(p.talk.map { $0.tryout?.say }, [nil, .wrong, nil])
        XCTAssertEqual(p.talk[0].tryout?.sent, "You sent a change to try: Bigger text")
        XCTAssertEqual(p.talk[1].tryout?.work, "w1")
        XCTAssertEqual(p.person.lastWords, "Tried it")
        // Not right stands with the try-out that is out, and among the words of the request once another replaced it
        let now = #"{"id":"t1","state":"sent","for":["asha"],"said":{"asha":{"say":"wrong","text":"Too big"}}}"#
        XCTAssertEqual(try request(now).words, [])
        XCTAssertEqual(try request(#"{"id":"t2","state":"sent","for":["asha"]}"#).words.map(\.text), ["Too big"])
    }

    // MARK: the map

    let map = #"{"map":{"format":1,"app":"Northgate Orders","screens":[{"id":"action-points","name":"Action points","for":"What is left","asked":{"who":"Asha","when":"2026-10-06","words":"One list"},"from":"feature","parts":["table","gone","table"],"opens":["report","nowhere","action-points"]},{"id":"report"},{"id":"report","name":"Twice"},{"name":"No id"}],"parts":[{"id":"table","name":"Table","for":"Lists","shared":"table","screens":["action-points","gone"]},{"id":"search","everywhere":true,"in":["table"]}]},"parts":[{"id":"table","name":"Table","for":"Lists","from":"northgate","uses":{"other":2,"northgate":1,"odd":"x"},"newest":2,"what":"Faster"}],"at":"2026-12-20T10:00:00Z","new":1}"#

    func testTheMap() throws {
        XCTAssertNil(Clients.map(of: "northgate", in: data))
        try put("map.json", map)
        let m = try XCTUnwrap(Clients.map(of: "northgate", in: data))
        XCTAssertEqual(m.words, "2 screens, 1 shared part")
        XCTAssertEqual(m.screens.map(\.name), ["Action points", "report"])
        let s = m.screens[0]
        XCTAssertEqual(s.asked, .init(who: "Asha", when: "2026-10-06", words: "One list"))
        XCTAssertTrue(s.extra)
        XCTAssertEqual([s.pieces, s.opens], [["table"], ["report"]])
        XCTAssertNil(m.screens[1].asked)
        XCTAssertEqual(m[piece: "table"]?.screens, ["action-points"])
        XCTAssertEqual(m[piece: "table"]?.shared, "table")
        XCTAssertEqual(m[piece: "search"]?.within, ["table"])
        XCTAssertEqual(m[piece: "search"]?.everywhere, true)
        XCTAssertEqual(m.shared[0].uses, [.init(client: "northgate", version: 1), .init(client: "other", version: 2)])
        XCTAssertEqual(m.shared[0].uses.map(m.shared[0].isBehind), [true, false])
        XCTAssertEqual(m.shared[0].news, "Faster")
    }

    func testNoMapYet() throws {
        for t in [#"{"map":null,"parts":[]}"#, #"{"map":{"screens":"x"}}"#, "[]", "{", ""] {
            try put("map.json", t)
            XCTAssertNil(Clients.map(of: "northgate", in: data), t)
        }
        XCTAssertNil(Clients.map(of: "../northgate", in: data))
    }

    /// The case the laptop's own test holds (desktop/backend/src/clients/map.rs), and a shipped one, which is still open.
    func testReportsByScreen() throws {
        try put("map.json", map)
        try put("asha/talk.jsonl", [("m1", "Action points"), ("m2", "report"), ("m3", "Elsewhere"), ("m4", " action_Points")].map { #"{"id":"\#($0.0)","from":"them","kind":"feedback","text":"x","screen":"\#($0.1)"}"# + "\n" }.joined())
        func line(_ id: String, _ state: String, _ items: [String]) -> String {
            #"{"id":"\#(id)","title":"\#(id)","state":"\#(state)","items":[\#(items.map { #"{"person":"asha","id":"\#($0)"}"# }.joined(separator: ","))]}"# + "\n"
        }
        try put("work.jsonl", line("w1", "asked", ["m1", "m4"]) + line("w2", "ready", ["m2"]) + line("w3", "asked", ["m3"]) + line("w4", "closed", ["m1"]) + line("w5", "sent", ["m1"]) + line("w6", "shipped", ["m1", "none"]))
        let m = try XCTUnwrap(Clients.map(of: "northgate", in: data))
        XCTAssertEqual(m[screen: "action-points"]?.reports, [.init(id: "w1", title: "w1", state: .asked), .init(id: "w6", title: "w6", state: .shipped)])
        XCTAssertEqual(m[screen: "report"]?.reports, [.init(id: "w2", title: "w2", state: .ready)])
    }

    func testTheSample() throws {
        let day = Date()
        for (k, v) in ClientsSample.files(now: day).merging(ClientsSample.tryoutFiles(now: day), uniquingKeysWith: { _, b in b }) { try write(k, v) }
        let r = try XCTUnwrap(Clients.requests(of: ClientsSample.client, in: data, now: day))
        let states: [ClientTryout.State?] = ["w-making", "w-good", "w-wrong", "w-quiet", "w-failed", "w-ended"].map { r[$0]?.tryout?.state }
        XCTAssertEqual(states, [.making, .sent, .sent, .sent, .failed, .ended])
        XCTAssertEqual(r["w-quiet"]?.tryout?.untriedDays, 4)
        XCTAssertEqual(r["w-wrong"]?.tryout?.people.map(\.text), [ClientsSample.tryoutWords])
        let m = try XCTUnwrap(Clients.map(of: ClientsSample.client, in: data))
        XCTAssertEqual(m.words, "6 screens, 2 shared parts")
        XCTAssertEqual(m[screen: "orders"]?.reports.map(\.title), ["The total counts every branch"])
        XCTAssertEqual(m[screen: "stock-levels"]?.reports.map(\.id), ["w-quiet"])
        XCTAssertEqual(Clients.person("asha", of: ClientsSample.client, in: data)?.person.lastWords, "Not right: " + ClientsSample.tryoutWords)
    }
}
