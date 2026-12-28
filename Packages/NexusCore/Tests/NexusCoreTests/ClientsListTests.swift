import XCTest
@testable import NexusCore

/// The list of Clients, what an app's page says, how its app runs, the version that is ready and its project, in the laptop's rules.
final class ClientsListTests: XCTestCase {
    var data: URL!
    let now = ISO8601DateFormatter().date(from: "2026-03-05T12:00:00Z")!
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("clients-list-\(UUID().uuidString)")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    func put(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    func client(_ people: [String], off: Set<String> = []) throws {
        let list = people.map { #"{"id":"\#($0)","name":"\#($0.capitalized)","off":\#(off.contains($0))}"# }.joined(separator: ",")
        try put("clients/northgate/client.json", #"{"id":"northgate","name":"Northgate","appName":"Northgate Orders","people":[\#(list)]}"#)
    }
    func said(_ who: String, _ from: String, _ day: Int) throws {
        try put("clients/northgate/\(who)/talk.jsonl", #"{"id":"\#(day)","from":"\#(from)","at":"2026-02-\#(String(format: "%02d", day))T08:00:00Z","kind":"message","text":"Hi"}"# + "\n")
    }
    func status(_ who: String, _ devices: String) throws { try put("clients/northgate/\(who)/status.json", #"{"devices":{\#(devices)}}"#) }
    func sent(_ lines: String...) throws { try put("clients/northgate/updates.jsonl", lines.map { $0 + "\n" }.joined()) }
    var it: Client { get throws { try XCTUnwrap(Clients.all(in: data)["northgate"]) } }

    // MARK: the list

    func testSixPeopleAllShow() throws {
        try client(["a", "b", "c", "d", "e", "f"])
        let l = try it.listed(everyone: false, picked: nil)
        XCTAssertEqual(l.people.map(\.id), ["a", "b", "c", "d", "e", "f"], "in the file's order")
        XCTAssertNil(l.more)
    }

    func testOverSixShowsWhoNeedsHimAndTheLatestFour() throws {
        try client(["a", "b", "c", "d", "e", "f", "g", "h"])
        for (i, who) in ["a", "b", "c", "d", "e", "f"].enumerated() { try said(who, "me", 10 + i) }
        try said("g", "them", 2)
        let c = try it
        XCTAssertEqual(c.listed(everyone: false, picked: nil).people.map(\.id), ["g", "f", "e", "d"])
        XCTAssertEqual(c.listed(everyone: false, picked: nil).more, 8)
        XCTAssertEqual(c.listed(everyone: false, picked: "h").people.map(\.id), ["g", "f", "e", "d", "h"], "the one who is open stays")
        XCTAssertEqual(c.listed(everyone: true, picked: nil).people.count, 8)
        for who in ["a", "b", "c", "d", "e"] { try said(who, "them", 3) }
        XCTAssertEqual(try it.listed(everyone: false, picked: nil).people.map(\.id).sorted(), ["a", "b", "c", "d", "e", "g"], "everyone who needs him, however many")
    }

    func testAnAppsOneFact() throws {
        try client([])
        XCTAssertEqual(try it.fact, "Nobody here yet")
        try client(["a", "b"], off: ["b"])
        XCTAssertEqual(try it.fact, "1 person")
        try sent(#"{"version":"1.9.0","os":"macos","for":["*"],"at":"2026-02-01T08:00:00Z","sentAt":"2026-02-01T08:00:00Z"}"#, #"{"version":"1.10.0","os":"windows","for":["*"],"at":"2026-02-02T08:00:00Z","sentAt":"2026-02-02T08:00:00Z"}"#)
        XCTAssertEqual(try it.fact, "version 1.10.0")
        try client(["a", "b", "c", "d", "e", "f", "g"])
        XCTAssertEqual(try it.fact, "7 people")
    }

    // MARK: how it runs

    func testHowTheAppRunsOnEachComputer() throws {
        try client(["a", "b", "c"], off: ["c"])
        try status("a", #""win":{"os":"windows","version":"1.2.0","seen":"2026-03-05T11:56:00Z","startMs":2300,"errors":2,"updateState":{"version":"1.3.0","state":"failed","why":"it was open"}}"#)
        try status("b", #""mac":{"os":"macos","version":"1.3.0","statusAt":"2026-03-04T08:00:00Z","startMs":1400,"errors":0,"updateState":{"version":"1.3.0","state":"failed"}}"#)
        try status("c", #""pc":{"os":"windows","version":"1.0.0","seen":"2026-03-05T11:59:00Z","startMs":9000,"errors":7}"#)
        let c = try it
        let a = c.people[0], b = c.people[1]
        XCTAssertEqual(a.runs.first?.failed, "1.3.0")
        XCTAssertNil(b.runs.first?.failed, "it went in after all")
        XCTAssertNotNil(b.runs.first?.seen, "when it last said something, where it doesn't say it was seen")
        XCTAssertEqual(c.standing(of: a), ClientStanding(words: "one install failed", warn: true))
        XCTAssertEqual(c.standing(of: b), ClientStanding(words: "has 1.3.0"))
        XCTAssertEqual(c.standing(of: c.people[2]), ClientStanding(words: "Switched off"))
        XCTAssertEqual(a.on(now: now, calendar: utc), "Windows, 4 min ago")
        XCTAssertEqual(b.on(now: now, calendar: utc), "Mac, yesterday")
        XCTAssertEqual(c.inOrder.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(c.runs(now: now, calendar: utc), [ClientFact(name: "Opens in", words: "1.4 to 2.3 seconds"), ClientFact(name: "Errors", words: "2, on one computer"), ClientFact(name: "Last opened", words: "4 min ago")],
                       "the one switched off isn't counted")
    }

    func testNothingReportedYet() throws {
        try client(["a"])
        XCTAssertEqual(try it.runs(now: now, calendar: utc), [])
        XCTAssertEqual(try it.standing(of: try it.people[0]).words, "No computer yet")
    }

    func testWhenItWasSeen() throws {
        func w(_ s: String) -> String { Clients.seenWords(ISO8601DateFormatter().date(from: s)!, now: now, calendar: utc) }
        XCTAssertEqual(w("2026-03-05T11:58:30Z"), "just now")
        XCTAssertEqual(w("2026-03-05T08:00:00Z"), "8am")
        XCTAssertEqual(w("2026-03-05T00:05:00Z"), "12:05am")
        XCTAssertEqual(w("2026-03-04T23:00:00Z"), "yesterday")
        XCTAssertEqual(w("2026-03-02T09:00:00Z"), "Mon")
        XCTAssertEqual(w("2026-02-20T09:00:00Z"), "20 Feb")
        XCTAssertEqual(w("2025-12-20T09:00:00Z"), "20 Dec 2025")
    }

    func testItsLastVersionsAndWhoHasThem() throws {
        try client(["a", "b"])
        try status("a", #""win":{"os":"windows","version":"1.2.0","seen":"2026-03-05T11:56:00Z"}"#)
        try status("b", #""win":{"os":"windows","version":"1.1.0","seen":"2026-03-05T11:56:00Z"}"#)
        func line(_ v: String, _ more: String = "") -> String { #"{"version":"\#(v)","os":"windows","for":["*"],"title":"T \#(v)","at":"2026-02-01T08:00:00Z","sentAt":"2026-02-01T08:00:00Z"\#(more)}"# }
        try sent(line("1.0.0"), line("1.1.0"), line("1.2.0"), line("1.3.0", #","how":"file""#))
        let v = try it.lastVersions
        XCTAssertEqual(v.map(\.version), ["1.3.0", "1.2.0", "1.1.0"])
        XCTAssertEqual(v.map(\.words), ["given as a file", "1 of 2 computers have it", "on both computers"])
        XCTAssertEqual(v[1].title, "T 1.2.0")
    }

    // MARK: ready to send

    func testTheVersionThatWaits() throws {
        try client(["a"])
        XCTAssertNil(Clients.ready(of: "northgate", in: data))
        try put("clients/northgate/ready.json", #"{"format":1,"builds":[{"version":"1.3.0","builtAt":"2026-03-05T11:00:00Z","title":"T","note":"N","files":[{"os":"macos"},{"os":"windows"}]}],"making":{"since":"2026-03-05T11:50:00Z","os":["macos"]},"problem":null}"#)
        let r = try XCTUnwrap(Clients.ready(of: "northgate", in: data))
        XCTAssertEqual(r.makingFor, [.macos])
        XCTAssertNotNil(r.makingSince)
        XCTAssertEqual(r.waiting(at: try it)?.rest, [.macos, .windows])
        try sent(#"{"version":"1.3.0","os":"macos","for":["*"],"at":"2026-03-05T11:30:00Z","sentAt":"2026-03-05T11:30:00Z"}"#)
        XCTAssertEqual(r.waiting(at: try it)?.rest, [.windows])
        XCTAssertEqual(r.waiting(at: try it)?.went, [.macos])
        try sent(#"{"version":"1.3.0","os":"macos","for":["*"],"at":"2026-03-05T11:30:00Z","sentAt":"2026-03-05T11:30:00Z"}"#, #"{"version":"1.4.0","os":"windows","for":["*"],"at":"2026-03-05T11:30:00Z","sentAt":"2026-03-05T11:30:00Z"}"#)
        XCTAssertNil(r.waiting(at: try it), "passed by a newer one")
        XCTAssertEqual(ClientReady.words([.windows, .macos]), "Mac and Windows")
    }

    // MARK: its project

    func testWhichProjectIsItsOwn() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/client-project.json")
        let all = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
        let (id, name) = (all["client"]?["id"]?.string ?? "", all["client"]?["name"]?.string ?? "")
        let cases = try XCTUnwrap(all["cases"]?.array)
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let ps = (c["projects"]?.array ?? []).map { p in (id: p["id"]?.string ?? "", name: p["name"]?.string ?? "", folder: p["folder"]?.string ?? "", client: p["client"]?.string) }
            XCTAssertEqual(Clients.project(of: id, named: name, in: ps), c["gives"]?.string, c["name"]?.string ?? "")
        }
    }

    func testTheSampleHasAllOfIt() throws {
        for (path, text) in ClientsSample.files(now: now).merging(ClientsSample.appFiles(now: now, today: "2026-03-05", tomorrow: "2026-03-06"), uniquingKeysWith: { _, b in b }) { try put(path, text) }
        let list = Clients.all(in: data)
        let north = try XCTUnwrap(list[ClientsSample.client]), harbour = try XCTUnwrap(list[ClientsSample.harbour])
        XCTAssertEqual(Clients.ready(of: north.id, in: data)?.waiting(at: north)?.build.version, ClientsSample.readyVersion)
        XCTAssertEqual(harbour.fact, "8 people")
        XCTAssertEqual(harbour.listed(everyone: false, picked: nil).people.map(\.id), ["omar", "zara", "hamid", "mila-h"])
        let w = Workstream(id: "northgate", name: "Northgate", kind: nil, color: nil, status: "active", aliases: [], folder: "projects/northgate", group: "projects")
        XCTAssertEqual(Clients.project(of: north, among: [w], in: data), ClientProject(id: "northgate", goal: "Orders and customers for every branch in one app"))
        let first = try XCTUnwrap(Clients.requests(of: north.id, in: data)).openFirst
        XCTAssertLessThanOrEqual(first.count, 5)
        XCTAssertTrue(first.allSatisfy { $0.state != .sent && $0.state != .closed })
        XCTAssertTrue([.ready, .stuck].contains(try XCTUnwrap(first.first).state))
    }
}
