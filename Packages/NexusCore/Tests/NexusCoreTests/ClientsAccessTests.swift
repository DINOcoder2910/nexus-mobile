import XCTest
@testable import NexusCore

/// Who gets what at a client, as the iPad and iPhone read it: the case shared with the laptop, then the words and what only this side holds.
final class ClientsAccessTests: XCTestCase {
    var data: URL!

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("access-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    func put(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    private func sample() throws -> ClientAccess {
        for (k, v) in ClientsSample.files(now: Date()) { try put(k, v) }
        return try XCTUnwrap(Clients.all(in: data)[ClientsSample.client]).access
    }

    func testTheSharedCase() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/client-access.json")
        let c = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
        for (rel, v) in try XCTUnwrap(c["files"]?.object) { try put(rel, v.text) }
        let a = try XCTUnwrap(Clients.all(in: data)["northgate"]).access
        func n(_ i: Int) -> JSONValue { .number(Double(i)) }
        func s(_ t: String?) -> JSONValue { t.map { .string($0) } ?? .null }
        func list(_ l: [String]) -> JSONValue { .array(l.map { .string($0) }) }
        let versions: [JSONValue] = a.versions.map { .object([("id", s($0.id)), ("people", n($0.people))]) }
        let invites: [JSONValue] = a.invites.map { .object([("id", s($0.id)), ("state", s($0.state.rawValue)), ("used", list($0.used))]) }
        let people: [JSONValue] = a.people.map { p in
            let has: [(String, JSONValue)] = p.features.map { ($0.key, s($0.value.rawValue)) }
            let asked: JSONValue = p.askedAt.map { .object([("at", .number($0.timeIntervalSince1970)), ("note", s(p.note))]) } ?? .null
            return .object([("person", s(p.id)), ("name", s(p.name)), ("state", s(p.state.rawValue)), ("version", s(p.version)), ("versionName", s(p.versionName)),
                            ("features", .object(has)), ("own", .bool(p.own)), ("invite", s(p.invite)), ("asked", asked)])
        }
        let got = JSONValue.object([("signIn", list(a.signIn)), ("default", s(a.main)), ("asks", n(a.asks.count)), ("versions", .array(versions)), ("invites", .array(invites)), ("people", .array(people))])
        XCTAssertEqual(byKey(got).pretty, c["expect"].map { byKey($0).pretty })
    }
    /// the same whatever order an object's keys are in
    private func byKey(_ v: JSONValue) -> JSONValue {
        if let o = v.object { return .object(o.map { ($0.0, byKey($0.1)) }.sorted { $0.0 < $1.0 }) }
        return v.array.map { .array($0.map(byKey)) } ?? v
    }

    func testTheSamplesWords() throws {
        let a = try sample()
        XCTAssertEqual(a.title, "Invitations")
        XCTAssertFalse(a.hasLinks)
        XCTAssertEqual(a.line, "Meera asked to come in")
        XCTAssertEqual(a.inOrder.map(\.name), ["The store managers", "Ravi", "Asha", "Tomas", "Lena", "Spring fair"])
        XCTAssertEqual(a.inOrder.map(a.stands), ["Not used yet", "Not used yet", "On 1 computer", "Used by Tomas", "Used by Lena", "Turned off"])
        XCTAssertEqual(a.inOrder.map(a.works), ["Works 5 times, until Thu 31 Dec", "One computer", "2 computers", "Works once", "Works once", "Works until you turn it off"])
        XCTAssertEqual(a.versions.map(a.words), ["The basics", "2 features, 1 on offer"])
        XCTAssertEqual(a.versions.map(\.people), [0, 2])
        XCTAssertEqual(a.came.map(\.id), [ClientsSample.asha, ClientsSample.tomas])
        let tomas = try XCTUnwrap(a.person(ClientsSample.tomas))
        XCTAssertEqual(a.words(version: tomas.version, changes: tomas.changes), "Office, with 1 change")
        XCTAssertEqual(a.cameBy(tomas), "Tomas's invitation")
        XCTAssertTrue(tomas.waiting, "the change he made is newer than what the G14 has")
        XCTAssertEqual(tomas.accounts.map(\.name), ["Microsoft"])
        XCTAssertFalse(tomas.accounts[0].sure)
        XCTAssertEqual(a.features.all.map { a.mode($0.id, for: tomas) }, [.on, .on, .on, .hide])
        XCTAssertEqual(a.person(ClientsSample.asha).flatMap(a.cameBy), "Their code")
        XCTAssertEqual(a.codes(of: ClientsSample.ravi).map(\.name), ["Ravi"])
        XCTAssertEqual(a.ended.map(\.id), [ClientsSample.lena])
    }

    func testTheListOfWhatTheyGet() throws {
        let f = try sample().features
        XCTAssertEqual(f.all.map(\.id), ["charts", "export", "stock", "forecast"], "what everyone has is no feature to give")
        func names(_ show: ClientFeatures.Show, _ find: String = "") -> [String] { f.listed(show, find: find).flatMap(\.items).map(\.name) }
        XCTAssertEqual(names(.always), ["Orders", "Stores"])
        XCTAssertEqual(names(.choose).count, 4)
        XCTAssertEqual(names(.all, "SHOPS"), ["Stores"], "by its other words")
        XCTAssertEqual(names(.all, "excel file"), ["Excel export"])
        XCTAssertEqual(names(.choose, "shops"), [])
    }

    /// No access yet, a file that can't be read, and no list of features from the laptop.
    func testLittleOrNothingThere() throws {
        try put("clients/northgate/client.json", #"{"id":"northgate","name":"Northgate","appName":"Northgate Orders","people":[{"id":"asha","name":"Asha"}]}"#)
        try put("clients/northgate/came.json", "{not json")
        var a = try XCTUnwrap(Clients.all(in: data)["northgate"]).access
        XCTAssertEqual(a.signIn, ["code"], "one set up before there was a choice uses a code")
        XCTAssertEqual(a.title, "Codes and versions")
        XCTAssertEqual(a.line, "Nobody can come in yet")
        XCTAssertEqual(a.person("asha")?.state, ClientAccessPerson.State.none)
        XCTAssertTrue(a.features.groups.isEmpty)

        try put("clients/northgate/access.json", #"{"versions":[{"id":"all","name":"Everything","rev":1,"features":{"stock-levels":"on"}}],"invites":[],"people":{}}"#)
        a = try XCTUnwrap(Clients.all(in: data)["northgate"]).access
        XCTAssertEqual(a.versions.map(\.name), ["Everything in Northgate Orders"])
        XCTAssertEqual(a.features.all.map(\.name), ["Stock levels"], "a feature with no words of its own is named after its id")
        XCTAssertEqual(a.versions.map(a.words), ["1 feature"], "not every feature: nobody said how many there are")
        XCTAssertTrue(a.versions[0].waiting, "the G14 has never answered")
    }

    /// An invitation's last day is a whole day where he made it.
    func testTheLastDay() throws {
        let i = try JSONValue.parse(#"{"off":false,"until":"2026-12-26","uses":null,"at":"2026-12-22T21:00:00+05:30"}"#)
        func at(_ t: String) throws -> ClientInvite.State { ClientAccess.state(i, used: 0, now: try XCTUnwrap(Clients.date(t))) }
        XCTAssertEqual(try at("2026-12-26T18:29:59Z"), .live)
        XCTAssertEqual(try at("2026-12-26T18:30:00Z"), .over)
    }

    /// The codes and the key are the laptop's: nothing read here can hold one, whatever a file says.
    func testNoSecretIsRead() throws {
        _ = try sample()
        let a = try XCTUnwrap(Clients.all(in: data)[ClientsSample.client]).access
        for word in ["token", "code:", "link:"] { XCTAssertFalse("\(a.invites)".lowercased().contains(word), word) }
    }
}
