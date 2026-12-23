import XCTest
@testable import NexusCore

/// Clients as the iPad and iPhone read them: the case shared with the laptop, then what only this side has to hold.
final class ClientsTests: XCTestCase {
    var data: URL!
    let utc = TimeZone(secondsFromGMT: 0)!

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("clients-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    func put(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    func put(_ files: [String: String]) throws { for (k, v) in files { try put(k, v) } }
    func client(_ fix: String = "ask") throws {
        try put("clients/northgate/client.json", #"{"id":"northgate","name":"Northgate","appName":"Northgate Orders","people":[{"id":"asha","name":"Asha"},{"id":"ravi","name":"Ravi"},{"id":"../out","name":"No"}],"loop":{"fix":"\#(fix)"}}"#)
    }

    // MARK: the shared case

    func testTheSharedCase() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/clients.json")
        let c = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
        func line(_ v: JSONValue) -> String { v.string ?? v.text }
        for (rel, v) in try XCTUnwrap(c["files"]?.object) { try put(rel, v.array.map { $0.map { line($0) + "\n" }.joined() } ?? line(v)) }
        let l = Clients.all(in: data)
        func n(_ i: Int) -> JSONValue { .number(Double(i)) }
        func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
        let got = o(("unread", n(l.unread)), ("badge", n(l.badge)), ("clients", .array(l.clients.map { c in
            o(("id", .string(c.id)), ("name", .string(c.name)), ("appName", .string(c.appName)), ("unread", n(c.unread)),
              ("requests", o(("ready", n(c.requests.ready)), ("stuck", n(c.requests.stuck)), ("open", n(c.requests.open)))),
              ("newest", o(("macos", .string(c.newestMac?.version ?? "")), ("windows", .string(c.newestWindows?.version ?? "")))),
              ("people", .array(c.people.map { p in
                  o(("id", .string(p.id)), ("unread", n(p.unread)), ("draft", .bool(p.hasDraft)),
                    ("last", o(("from", .string(p.last?.from.rawValue ?? "")), ("kind", .string(p.last?.kind.rawValue ?? "")), ("text", .string(p.last?.text ?? "")), ("at", .string(p.last?.at ?? "")))),
                    ("versions", .array(p.computers.map { o(("os", .string($0.os?.rawValue ?? "")), ("version", .string($0.version)), ("behind", .bool($0.behind))) })))
              })),
              ("updates", .array(c.updates.map { u in
                  o(("version", .string(u.version)), ("os", .string(u.system)), ("has", .array(u.has.map { .string("\($0.person)/\($0.computer)") })))
              })))
        })))
        XCTAssertEqual(got.pretty, c["expect"]?.pretty)
    }

    // MARK: the invented client the UI tests use

    func testTheSample() throws {
        let now = Date(timeIntervalSince1970: 1_772_600_000)
        try put(ClientsSample.files(now: now))
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual([c.unread, c.requests.ready, c.requests.stuck, c.requests.open, c.badge], [1, 1, 1, 4, 3])
        XCTAssertEqual(c.people.map { $0.computers[0].updateWords.text }, ["Has 1.2.0, 1.3.0 is offered", "Couldn't install 1.3.0"])
        XCTAssertEqual(c.people.map { $0.computers[0].installFailed }, [false, true])
        XCTAssertEqual(c.people[1].computers[0].updateWords.why, "The disk is full.")
        XCTAssertTrue(c.people[0].computers[0].behind)

        let p = try XCTUnwrap(Clients.person("asha", of: "northgate", in: data))
        XCTAssertEqual(p.talk.count, 5)
        XCTAssertEqual(p.talk.map(\.unread), [false, false, false, false, true])
        XCTAssertEqual(p.talk[2].kind, .feedback)
        XCTAssertEqual(p.talk[2].place, "Orders › Total")
        XCTAssertEqual(p.talk[2].files.map(\.path), ClientsSample.pictures(now: now))
        XCTAssertTrue(p.talk[2].files[0].isPicture)
        XCTAssertEqual(p.talk[2].requests.map(\.state), [.ready])
        XCTAssertEqual(p.draft?.text, ClientsSample.draftText)
        XCTAssertEqual(p.draft?.mine, false)
        XCTAssertEqual(p.updates.count, 2)

        let r = try XCTUnwrap(Clients.requests(of: "northgate", in: data))
        XCTAssertEqual(r.look.map(\.status), ["Fix to look at", "Stuck", "Waits for your go"])
        XCTAssertEqual(r.on.map(\.status), ["Changing the settings screen"])
        XCTAssertEqual(r.done.map(\.status), ["Went out in 1.3.0"])
        XCTAssertEqual(r.look[0].words.map(\.text), ["The total here counts every branch, not only mine."])
        XCTAssertEqual(r.look[0].words[0].files.count, 1)
        XCTAssertEqual(r.look[0].fix?.checks, "The app's 2 checks passed")
        XCTAssertEqual(r.look[0].fix?.files.count, 2)
    }

    // MARK: requests

    func testGroupsOrderAndWords() throws {
        func w(_ id: String, _ state: String, _ day: Int, _ more: String = #","needsFix":true"#) -> String {
            #"{"id":"\#(id)","state":"\#(state)","at":"2026-03-01T09:00:00Z","changedAt":"2026-03-0\#(day)T09:00:00+00:00","items":[]\#(more)}"#
        }
        let lines = [w("sent-old", "sent", 2), w("asked", "asked", 9), w("question", "asked", 3, #","needsFix":false,"kind":"riddle""#), w("stuck", "stuck", 8), w("ready-old", "ready", 1), w("ready-new", "ready", 2),
                     w("queued", "queued", 9), w("shipping", "shipping", 1), w("working", "working", 1), w("closed", "closed", 5, #","answered":true"#), w("shipped", "shipped", 1), w("set-aside", "closed", 1), w("new-word", "resting", 9)]
        try client()
        try put("clients/northgate/work.jsonl", lines.joined(separator: "\n"))
        var r = try XCTUnwrap(Clients.requests(of: "northgate", in: data))
        XCTAssertEqual(r.look.map(\.id), ["ready-new", "ready-old", "stuck", "asked", "question"])
        XCTAssertEqual(r.on.map(\.id), ["working", "shipping", "queued"])
        XCTAssertEqual(r.done.map(\.id), ["shipped", "closed", "sent-old", "set-aside"])
        XCTAssertEqual(r.look.suffix(2).map(\.status), ["Waits for your go", "Answer in the chat"])
        XCTAssertEqual(r.on.map(\.status), ["Claude is on it", "Shipping", "In line"])
        XCTAssertEqual(r.done.map(\.status), ["In the next update", "Answered", "Went out", "Closed"])
        XCTAssertEqual(r["question"]?.kind, .change)
        try client("auto")
        r = try XCTUnwrap(Clients.requests(of: "northgate", in: data))
        XCTAssertEqual(r.on.map(\.id), ["working", "shipping", "queued", "asked"])
        XCTAssertEqual(r["asked"]?.status, "In line")
        XCTAssertEqual(r.look.last?.id, "question")
    }

    func testCheckWords() throws {
        func words(_ t: String) throws -> String { Clients.checkWords(try JSONValue.parse(t)) }
        XCTAssertEqual(try words(#""All good""#), "All good")
        XCTAssertEqual(try words(#"{"ok":false}"#), "The app's checks didn't pass")
        XCTAssertEqual(try words(#"["types"]"#), "The app's check passed")
        XCTAssertEqual(try words(#"[{"name":"types","ok":true},{"name":"screens","ok":false},{"ok":false}]"#), "Didn't pass: screens, a check")
        XCTAssertEqual(try words("[]"), "")
        XCTAssertEqual(Clients.checkWords(nil), "")
    }

    // MARK: what can't be read, and paths

    func testNothingThereAndBadFiles() throws {
        XCTAssertEqual(Clients.all(in: data), ClientList())
        XCTAssertNil(Clients.requests(of: "northgate", in: data))
        try put("clients/broken/client.json", "{ not json")
        try put("clients/other/client.json", #"{"id":"northgate","name":"Another's id"}"#)
        try client()
        try put("clients/northgate/asha/seen.json", "")
        try put("clients/northgate/asha/status.json", #"{"devices":{"pc":{"version":7,"os":"haiku","startMs":1e300},"BAD":{},"x":5}}"#)
        try put("clients/northgate/updates.jsonl", "null\n7\n{\"os\":\"windows\"}\n")
        let f = data.appendingPathComponent("clients/northgate/asha/talk.jsonl")
        var bytes = Data("{\"id\":\"1\",\"from\":\"them\",\"kind\":\"wave\",\"text\":\"one\"}\r\n\n[1]\n{\"id\":\"2\",\"from\":\"nobody\"}\n".utf8)
        bytes.append(contentsOf: [0xff, 0xfe, 0x0a])
        bytes.append(Data("{\"id\":\"3\",\"from\":\"me\",\"state\":\"flying\",\"text\":\"three\"}\n{\"id\":\"4\",\"fr".utf8))
        try bytes.write(to: f)
        let l = Clients.all(in: data)
        XCTAssertEqual(l.clients.map(\.id), ["northgate"])
        XCTAssertEqual(l.clients[0].people.map(\.id), ["asha", "ravi"])
        XCTAssertEqual(l.unread, 1)
        XCTAssertEqual(l.clients[0].updates, [])
        let pc = try XCTUnwrap(l.clients[0].people[0].computers.first)
        XCTAssertEqual(l.clients[0].people[0].computers.count, 1)
        XCTAssertNil(pc.os); XCTAssertNil(pc.startMs); XCTAssertFalse(pc.behind)
        let p = try XCTUnwrap(Clients.person("asha", of: "northgate", in: data))
        XCTAssertEqual(p.talk.map(\.text), ["one", "three"])
        XCTAssertEqual(p.talk[0].kind, .message)
        XCTAssertNil(p.talk[1].state)
    }

    func testPathsStayInTheClientsFolder() throws {
        for good in ["northgate", "a", "x-1", String(repeating: "a", count: 40)] { XCTAssertTrue(Clients.isName(good), good) }
        for bad in ["", "..", "a/b", "North", "-a", "a.b", "é", "con", "com1", String(repeating: "a", count: 41)] { XCTAssertFalse(Clients.isName(bad), bad) }
        try client()
        let paths = ["clients/northgate/asha/files/1-0.png", "clients/northgate/../other/x.png", "clients/other/asha/files/1.png", "/etc/passwd", "clients/northgate", "clients/northgate//x.png",
                     #"clients/northgate/..\\x.png"#, "tasks/inbox.yaml"]
        try put("clients/northgate/asha/talk.jsonl", #"{"id":"1","from":"them","files":["# + paths.map { #"{"name":"p","path":"\#($0)"}"# }.joined(separator: ",") + "]}")
        XCTAssertEqual(Clients.person("asha", of: "northgate", in: data)?.talk[0].files.map(\.path), [paths[0]])
        XCTAssertNil(Clients.person("../out", of: "northgate", in: data))
        XCTAssertNil(Clients.person("asha", of: "../clients/northgate", in: data))
        XCTAssertNil(Clients.draftPath("..", of: "northgate"))
    }

    func testVersionsAndTimes() {
        let order = ["nonsense", "1.2.0-beta.2", "1.2.0-beta.10", "1.2.0-beta.x", "1.2.0", "1.9.0", "1.10.0"]
        for i in order.indices { for j in order.indices { XCTAssertEqual(Clients.compareVersions(order[i], order[j]).signum(), (i - j).signum(), "\(order[i]) \(order[j])") } }
        XCTAssertEqual(Clients.compareVersions("1.02.0", "1.0"), 0)
        XCTAssertEqual(Clients.ms("2026-03-03T01:09:40.25Z") - Clients.ms("2026-03-03T06:39:40+05:30"), 250)
        XCTAssertNil(Clients.date("yesterday"))
    }

    // MARK: the two writes

    func testMarkRead() throws {
        try client()
        let now = Date(timeIntervalSince1970: 1_772_500_200)
        XCTAssertNil(Clients.markRead("asha", of: "northgate", in: data, now: now), "nothing said yet")
        try put("clients/northgate/asha/talk.jsonl", "{\"id\":\"5\",\"from\":\"them\"}\n{\"id\":\"3\",\"from\":\"them\",\"late\":true}\n{\"id\":\"9\",\"from\":\"me\"}\n")
        let w = try XCTUnwrap(Clients.markRead("asha", of: "northgate", in: data, now: now, timeZone: utc))
        XCTAssertEqual(w, ClientWrite(path: "clients/northgate/asha/seen.json", text: #"{"last":"5","at":"2026-03-03T01:10:00+00:00"}"#))
        XCTAssertEqual(Clients.all(in: data).unread, 2)
        try put(w.path, w.text)
        XCTAssertEqual(Clients.all(in: data).unread, 1, "the late one stays until the laptop clears it")
        XCTAssertNil(Clients.markRead("asha", of: "northgate", in: data, now: now), "read already")
        try put("clients/northgate/asha/seen.json", #"{"last":"7"}"#)
        XCTAssertNil(Clients.markRead("asha", of: "northgate", in: data, now: now), "never back")
        XCTAssertNil(Clients.markRead("nobody", of: "northgate", in: data, now: now))
    }

    func testKeepDraft() throws {
        try client()
        let now = Date(timeIntervalSince1970: 1_772_500_200)
        let w = try XCTUnwrap(Clients.keepDraft("  Yes,\nwhich \"columns\"?\n", for: "asha", of: "northgate", now: now, timeZone: TimeZone(secondsFromGMT: 19_800)!))
        XCTAssertEqual(w.path, "clients/northgate/asha/draft.json")
        XCTAssertEqual(w.path, Clients.draftPath("asha", of: "northgate"))
        XCTAssertEqual(w.text, #"{"text":"Yes,\nwhich \"columns\"?","why":"","by":"me","at":"2026-03-03T06:40:00+05:30"}"# + "\n")
        try put(w.path, w.text)
        let p = try XCTUnwrap(Clients.person("asha", of: "northgate", in: data))
        XCTAssertEqual(p.draft?.mine, true)
        XCTAssertTrue(p.person.hasDraft)
        XCTAssertNil(Clients.keepDraft(" \n", for: "asha", of: "northgate"), "no words: throw it away instead")
        XCTAssertNil(Clients.keepDraft("Hi", for: "../asha", of: "northgate"))
        XCTAssertEqual(Clients.keepDraft(String(repeating: "é", count: 20_050), for: "asha", of: "northgate").map { try? JSONValue.parse($0.text)["text"]?.string?.count }, 20_000)
    }
}
