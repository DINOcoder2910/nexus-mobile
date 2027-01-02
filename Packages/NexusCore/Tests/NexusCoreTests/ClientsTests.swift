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
                  o(("id", .string(p.id)), ("unread", n(p.unread)), ("drafts", n(p.drafts)),
                    ("last", o(("from", .string(p.last?.from.rawValue ?? "")), ("kind", .string(p.last?.kind.rawValue ?? "")), ("text", .string(p.last?.text ?? "")), ("at", .string(p.last?.at ?? "")))),
                    ("versions", .array(p.computers.map { o(("os", .string($0.os?.rawValue ?? "")), ("version", .string($0.version)), ("behind", .bool($0.behind))) })))
              })),
              ("updates", .array(c.updates.map { u in
                  o(("version", .string(u.version)), ("os", .string(u.system)), ("has", .array(u.has.map { .string("\($0.person)/\($0.computer)") })))
              })))
        })))
        XCTAssertEqual(got.pretty, c["expect"]?.pretty)

        // each person's drafts, in order
        for (who, want) in try XCTUnwrap(c["drafts"]?.object) where who != "about" {
            let id = who.components(separatedBy: "/")
            let has = try XCTUnwrap(Clients.person(id[1], of: id[0], in: data), who).drafts
            let said = has.map { d -> JSONValue in
                var v: [(String, JSONValue)] = [("id", .string(d.id)), ("text", .string(d.text))]
                if let w = d.original { v.append(("original", .string(w))) }
                v += [("why", .string(d.why)), ("by", .string(d.by)), ("at", .string(d.at))]
                return .object(v)
            }
            XCTAssertEqual(JSONValue.array(said).pretty, want.pretty, who)
        }

        // what a change leaves in the file (in any order of keys), and that draft.json goes
        func byKey(_ v: JSONValue) -> String { JSONValue.object((v.object ?? []).sorted { $0.0 < $1.0 }).pretty }
        for e in try XCTUnwrap(c["edits"]?.array) {
            let name = e["name"]?.string ?? "", id = try XCTUnwrap(e["id"]?.string), was = try XCTUnwrap(e["was"])
            let path = try XCTUnwrap(Clients.draftPath(id, for: "asha", of: "northgate"))
            try put(path, was.text)
            let change = Clients.editDraft(id, to: e["text"]?.string ?? "", for: "asha", of: "northgate", in: data)
            let left = try change?.write.map { try JSONValue.parse($0.text) } ?? was
            XCTAssertEqual(byKey(left), e["gives"].map(byKey), name)
            XCTAssertEqual(change?.id ?? id, e["newId"]?.string ?? id, name)
            XCTAssertEqual(change?.remove, id == Clients.oldDraft ? path : nil, name)
        }
    }

    // MARK: the invented client the UI tests use

    /// shared/client-project.json: which project is a client's own.
    func testWhichProjectIsAClients() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/client-project.json")
        let c = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
        let id = try XCTUnwrap(c["client"]?["id"]?.string), name = try XCTUnwrap(c["client"]?["name"]?.string)
        let all = try XCTUnwrap(c["cases"]?.array)
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let projects: [Workstream] = (x["projects"]?.array ?? []).map { p in
                let folder = p["folder"]?.string ?? ""
                var w = Workstream(id: p["id"]?.string ?? "", name: p["name"]?.string ?? "", kind: "project", color: nil,
                                   status: p["parked"] == .bool(true) ? "parked" : "active", aliases: [], folder: folder,
                                   group: folder.components(separatedBy: "/")[0])
                w.client = p["client"]?.string
                return w
            }
            XCTAssertEqual(ClientProject.of(client: id, named: name, in: projects)?.id, x["gives"]?.string, x["name"]?.string ?? "")
        }
    }

    /// The sample's project is read from its files as Northgate's, with its parts.
    func testTheSamplesProject() throws {
        try put(ClientsSample.files(now: Date(timeIntervalSince1970: 1_772_600_000)))
        try put("nexus.yaml", "nexus: 2\n")
        try put(ClientsSample.project(today: "2026-03-04"))
        let s = DataFolder.load(data)
        XCTAssertTrue(s.problems.isEmpty, "\(s.problems)")
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        let w = try XCTUnwrap(ClientProject.of(c, in: s))
        XCTAssertEqual([w.id, w.client, w.kind], ["northgate", "northgate", "project"])
        XCTAssertEqual(ClientProject.client(of: w, among: [c], in: s)?.id, "northgate")
        XCTAssertEqual(s.tasks.values.filter { $0.workstream == w.id }.count, 3)
        let notes = try XCTUnwrap(DataFolder.text(data, w.folder + "/notes.md"))
        XCTAssertEqual(WorkstreamText.decisions(notes).count, 1)
        XCTAssertEqual(Projects.log(folder: w.folder, files: DataFolder.files(data, in: w.folder).map { $0.path }) { DataFolder.text(self.data, $0) }.map(\.title), ["Call with Asha", "First version sent"])
    }

    /// Starting one writes `client:` in its workstream.yaml, also in a folder without any project yet, and never a second.
    func testStartingAProject() throws {
        try put(ClientsSample.files(now: Date(timeIntervalSince1970: 1_772_600_000)))
        try put("nexus.yaml", "nexus: 2\n")
        try put("classes/physics/workstream.yaml", "id: physics\nname: Physics\n")
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        let editor = WorkstreamEditor(root: data)
        XCTAssertNil(ClientProject.of(c, in: DataFolder.load(data)))
        let (_, id) = try editor.createProject(client: c.id, named: c.name, in: DataFolder.load(data))
        XCTAssertEqual(DataFolder.text(data, "projects/northgate/workstream.yaml"), "id: northgate\nname: Northgate\nkind: project\ncolor: blue\nclient: northgate\nstatus: active\n")
        let s = DataFolder.load(data)
        XCTAssertEqual(ClientProject.of(c, in: s)?.id, id)
        XCTAssertThrowsError(try editor.createProject(client: c.id, named: c.name, in: s))
    }

    func testTheSample() throws {
        let now = Date(timeIntervalSince1970: 1_772_600_000)
        try put(ClientsSample.files(now: now))
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual([c.unread, c.requests.ready, c.requests.stuck, c.requests.open, c.badge], [1, 1, 1, 4, 4], "the badge counts Meera, who asks to come in")
        XCTAssertEqual(c.people.prefix(2).map { $0.computers[0].updateWords.text }, ["Has version 1.2, 1.3 is offered", "Couldn't install version 1.3"])
        XCTAssertEqual(c.people.prefix(2).map { $0.computers[0].installFailed }, [false, true])
        XCTAssertEqual(c.people[1].computers[0].updateWords.why, "The disk is full.")
        XCTAssertTrue(c.people[0].computers[0].behind)

        let p = try XCTUnwrap(Clients.person("asha", of: "northgate", in: data))
        XCTAssertEqual(p.talk.count, 5)
        XCTAssertEqual(p.talk.map(\.unread), [false, false, false, false, true])
        XCTAssertEqual(p.talk[2].kind, .feedback)
        XCTAssertEqual(p.talk[2].place, "Orders › Total")
        XCTAssertEqual(p.talk[2].files.filter(\.isPicture).map(\.path), ClientsSample.pictures(now: now))
        XCTAssertTrue(p.talk[2].files[0].isPicture)
        XCTAssertTrue(p.talk[2].files[1].isColours)
        let tried = ClientTriedColours(try String(contentsOf: data.appendingPathComponent(p.talk[2].files[1].path), encoding: .utf8))
        XCTAssertEqual(tried?.list.map(\.name), ["Main buttons", "Page"], "what went along by itself isn't listed")
        XCTAssertEqual(tried?.list.map(\.now), ["#1f8a4c", "#fbf7ef"])
        XCTAssertEqual(tried?.dark, false)
        XCTAssertNil(ClientTriedColours("Main buttons  --go  red  #1f8a4c\nhello"), "another file stays a file")
        XCTAssertEqual(p.talk[2].requests.map(\.state), [.ready])
        XCTAssertEqual(p.drafts.map(\.text), [ClientsSample.draftText, ClientsSample.editedText, ClientsSample.ownText])
        XCTAssertEqual(p.drafts.map(\.mine), [false, false, true])
        XCTAssertEqual(p.drafts.map(\.original), [nil, ClientsSample.editedOriginal, nil])
        XCTAssertEqual(p.person.draftWords, "3 drafts")
        XCTAssertTrue(p.person.claudeDraft)
        XCTAssertNil(c.people[1].draftWords)
        XCTAssertEqual(p.updates.count, 2)

        let r = try XCTUnwrap(Clients.requests(of: "northgate", in: data))
        XCTAssertEqual(r.look.map(\.status), ["Fix to look at", "Stuck", "Waits for your go"])
        XCTAssertEqual(r.on.map(\.status), ["Changing the settings screen"])
        XCTAssertEqual(r.done.map(\.status), ["Went out in 1.3"])
        XCTAssertEqual(r.look[0].words.map(\.text), ["The total here counts every branch, not only mine."])
        XCTAssertEqual(r.look[0].words[0].files.count, 2)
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
        XCTAssertNil(Clients.draftPath("1-a", for: "..", of: "northgate"))
        for bad in ["..", "../seen", "a/b", "", "A.b"] {
            XCTAssertNil(Clients.draftPath(bad, for: "asha", of: "northgate"), bad)
            XCTAssertNil(Clients.removeDraft(bad, for: "asha", of: "northgate", in: data), bad)
            XCTAssertNil(Clients.editDraft(bad, to: "x", for: "asha", of: "northgate", in: data), bad)
        }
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

    // MARK: drafts

    /// Does what the app does with a change: writes first, then removes.
    func make(_ c: ClientDraftChange) throws {
        if let w = c.write { try put(w.path, w.text) }
        if let r = c.remove { try FileManager.default.removeItem(at: data.appendingPathComponent(r)) }
    }
    func drafts() -> [ClientDraft] { Clients.person("asha", of: "northgate", in: data)?.drafts ?? [] }
    func file(_ rel: String) -> String? { try? String(contentsOf: data.appendingPathComponent("clients/northgate/asha/" + rel), encoding: .utf8) }

    func testNewDraft() throws {
        try client()
        let now = Date(timeIntervalSince1970: 1_772_500_200.123)
        let c = try XCTUnwrap(Clients.newDraft("  Yes,\nwhich \"columns\"?\n", for: "asha", of: "northgate", now: now, timeZone: TimeZone(secondsFromGMT: 19_800)!))
        XCTAssertNotNil(c.id.range(of: "^1772500200123-[0-9a-f]{6}$", options: .regularExpression), c.id)
        XCTAssertEqual(c.write?.path, "clients/northgate/asha/drafts/\(c.id).json")
        XCTAssertEqual(c.write?.text, #"{"text":"Yes,\nwhich \"columns\"?","why":"","by":"me","at":"2026-03-03T06:40:00+05:30"}"# + "\n")
        XCTAssertNil(c.remove); XCTAssertNil(c.back)
        try make(c)
        let p = try XCTUnwrap(Clients.person("asha", of: "northgate", in: data))
        XCTAssertEqual(p.drafts.map(\.id), [c.id])
        XCTAssertEqual(p.person.draftWords, "Draft ready")
        XCTAssertFalse(p.person.claudeDraft)
        XCTAssertNil(Clients.newDraft(" \n", for: "asha", of: "northgate"), "no words")
        XCTAssertNil(Clients.newDraft("Hi", for: "../asha", of: "northgate"))
        let long = try XCTUnwrap(Clients.newDraft(String(repeating: "é", count: 20_050), for: "asha", of: "northgate")?.write)
        XCTAssertEqual(try JSONValue.parse(long.text)["text"]?.string?.count, 20_000)
        // his own never gets an original
        try make(try XCTUnwrap(Clients.editDraft(c.id, to: "No", for: "asha", of: "northgate", in: data)))
        XCTAssertEqual(file("drafts/\(c.id).json"), #"{"text":"No","why":"","by":"me","at":"2026-03-03T06:40:00+05:30"}"# + "\n")
        XCTAssertNil(Clients.revertDraft(c.id, for: "asha", of: "northgate", in: data))
    }

    func testDraftsInOrderAndBadOnesPassedOver() throws {
        try client()
        func d(_ text: String, _ at: String) -> String { #"{"text":"\#(text)","why":"","by":"loop","at":"\#(at)"}"# }
        let at = "clients/northgate/asha/drafts/"
        // 09:00 in India is before 04:00 UTC
        try put(at + "1772500000001-00000b.json", d("second", "2026-03-03T04:00:00Z"))
        try put(at + "1772500000001-00000a.json", d("tie", "2026-03-03T04:00:00Z"))
        try put(at + "1772500000009-00000f.json", d("first", "2026-03-03T09:00:00+05:30"))
        try put("clients/northgate/asha/draft.json", d("old", "2026-03-03T05:00:00Z"))
        try put(at + "1772500000002-00000a.json", "{ not json")
        try put(at + "1772500000002-00000b.json", #"{"why":"no words"}"#)
        try put(at + "Not an id.json", d("x", ""))
        try put(at + "draft.json", d("x", ""))
        try put(at + "1772500000003-00000a.txt", d("x", ""))
        XCTAssertEqual(drafts().map(\.text), ["first", "tie", "second", "old"])
        XCTAssertEqual(drafts().last?.id, "draft")
        XCTAssertEqual(ClientDraft.line("One\n\n two "), "One two")
    }

    func testEditRevertAndNotNow() throws {
        try client()
        let id = "1772500200123-0a1b2c", name = "drafts/\(id).json"
        let was = #"{"text":"Hello","why":"She asked","by":"loop","at":"2026-03-03T04:00:00Z","request":"w-1"}"# + "\n"
        try put("clients/northgate/asha/" + name, was)
        try put("clients/northgate/asha/drafts/1772500000002-00000a.json", #"{"text":"Other","by":"me"}"#)
        func edit(_ t: String) throws { try make(try XCTUnwrap(Clients.editDraft(id, to: t, for: "asha", of: "northgate", in: data))) }
        try edit("Hello there")
        try edit(" Hi \n")
        XCTAssertEqual(file(name), #"{"text":"Hi","why":"She asked","by":"loop","at":"2026-03-03T04:00:00Z","request":"w-1","original":"Hello"}"# + "\n")
        XCTAssertEqual(drafts().first { $0.id == id }?.original, "Hello")
        XCTAssertNil(Clients.editDraft(id, to: " \n", for: "asha", of: "northgate", in: data), "an empty edit is never saved")
        // the same words as at first
        try edit("Hello")
        XCTAssertEqual(file(name), was)
        XCTAssertNil(Clients.revertDraft(id, for: "asha", of: "northgate", in: data))

        try edit("Hi")
        let edited = file(name)
        let r = try XCTUnwrap(Clients.revertDraft(id, for: "asha", of: "northgate", in: data))
        XCTAssertNil(r.remove)
        try make(r)
        XCTAssertEqual(file(name), was)
        try put(try XCTUnwrap(r.back).path, try XCTUnwrap(r.back).text)
        XCTAssertEqual(file(name), edited, "Undo brings the edit back")

        let n = try XCTUnwrap(Clients.removeDraft(id, for: "asha", of: "northgate", in: data))
        XCTAssertNil(n.write)
        try make(n)
        XCTAssertEqual(drafts().map(\.text), ["Other"])
        XCTAssertNil(Clients.editDraft(id, to: "Hi", for: "asha", of: "northgate", in: data), "gone")
        XCTAssertNil(Clients.removeDraft(id, for: "asha", of: "northgate", in: data), "gone")
        try put(try XCTUnwrap(n.back).path, try XCTUnwrap(n.back).text)
        XCTAssertEqual(file(name), edited)
    }

    /// The old draft.json is read and removed, never written.
    func testTheOldDraft() throws {
        try client()
        let was = #"{"text":"Hello","why":"","by":"loop","at":"2026-03-03T04:00:00Z"}"#
        let old = "clients/northgate/asha/draft.json"
        try put(old, was)
        let e = try XCTUnwrap(Clients.editDraft("draft", to: "Hi", for: "asha", of: "northgate", in: data))
        XCTAssertEqual(e.remove, old)
        XCTAssertEqual(e.write?.path, "clients/northgate/asha/drafts/\(e.id).json")
        try make(e)
        XCTAssertNil(file("draft.json"))
        XCTAssertEqual(drafts(), [ClientDraft(id: e.id, text: "Hi", original: "Hello", why: "", by: "loop", at: "2026-03-03T04:00:00Z")])

        try put(old, was)
        let n = try XCTUnwrap(Clients.removeDraft("draft", for: "asha", of: "northgate", in: data))
        XCTAssertEqual(n.remove, old)
        XCTAssertEqual(n.back, ClientWrite(path: "clients/northgate/asha/drafts/\(n.id).json", text: was))
    }

    // MARK: a client's overview

    func testItsPeopleInTheOrderThatNeedsHim() throws {
        try put("clients/northgate/client.json", #"{"id":"northgate","name":"Northgate","appName":"Northgate Orders","people":[{"id":"off","name":"Off","off":true},{"id":"quiet","name":"Quiet"},{"id":"old","name":"Old"},{"id":"late","name":"Late"},{"id":"asks","name":"Asks"},{"id":"draft","name":"Draft"}]}"#)
        func said(_ id: String, _ from: String, _ at: String, _ text: String, kind: String = "message") -> String { #"{"id":"\#(id)","from":"\#(from)","at":"\#(at)","kind":"\#(kind)","text":"\#(text)"}"# + "\n" }
        try put("clients/northgate/off/talk.jsonl", said("1766400000000-aaaaaa", "them", "2026-12-22T10:00:00Z", "Bye"))
        try put("clients/northgate/old/talk.jsonl", said("1766200000000-aaaaaa", "me", "2026-12-20T10:00:00Z", "Try it on Monday."))
        try put("clients/northgate/late/talk.jsonl", said("1766300000000-aaaaaa", "me", "2026-12-21T10:00:00Z", "Done."))
        try put("clients/northgate/asks/talk.jsonl", said("1766100000000-aaaaaa", "them", "2026-12-19T10:00:00Z", "The total\\nis wrong", kind: "feedback"))
        try put("clients/northgate/draft/drafts/1766100000000-bbbbbb.json", #"{"text":"Hello","why":"","by":"loop","at":"2026-12-19T10:00:00Z"}"#)
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual(c.inOrder.map(\.id), ["asks", "draft", "late", "old", "quiet", "off"])
        XCTAssertEqual(c.inOrder.map(\.lastWords), ["Feedback: The total is wrong", "No messages yet", "You: Done.", "You: Try it on Monday.", "No messages yet", "Switched off"])
    }

    func testWhereItsRequestsAndUpdatesStand() throws {
        try client()
        var c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual(c.requestWords, "Nothing open")
        XCTAssertTrue(c.offers.isEmpty)
        c.requests = ClientRequestCounts(ready: 0, stuck: 0, open: 2)
        XCTAssertEqual(c.requestWords, "2 open, nothing for you to do")
        c.requests = ClientRequestCounts(ready: 1, stuck: 0, open: 1)
        XCTAssertEqual(c.requestWords, "1 to look at")
        c.requests = ClientRequestCounts(ready: 1, stuck: 1, open: 6)
        XCTAssertEqual(c.requestWords, "1 to look at, 1 Claude couldn't do, 6 in all")

        func update(_ v: String, _ os: String, _ more: String = "") -> String { #"{"version":"\#(v)","os":"\#(os)","title":"","note":"","for":["*"],"at":"2026-12-17T10:00:00Z","how":"link","state":"sent"\#(more)}"# + "\n" }
        func has(_ v: String, _ os: String) -> String { #"{"version":"\#(v)","os":"\#(os)","seen":"2026-12-20T10:00:00Z"}"# }
        try put("clients/northgate/updates.jsonl", update("1.2.0", "macos") + update("1.2.0", "windows") + update("1.3.0", "windows", #","withdrawn":true"#))
        try put("clients/northgate/asha/status.json", #"{"devices":{"mac-1":\#(has("1.1.0", "macos")),"mac-2":\#(has("1.2.0", "macos")),"win-1":\#(has("1.1.0", "windows"))}}"#)
        c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual(c.offers.map { "\($0.os.word) \($0.version): \($0.words)" }, ["Mac 1.2.0: Asha has it", "Windows 1.2.0: Nobody has it yet"])
        try put("clients/northgate/ravi/status.json", #"{"devices":{"win-1":\#(has("1.2.0", "windows"))}}"#)
        c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual(c.offers.last?.words, "1 of 2 have it")
        for i in c.people.indices { c.people[i].off = c.people[i].id == "asha" }
        XCTAssertEqual(c.offers.map(\.words), ["Nobody on Mac yet", "Ravi has it"])
    }

    // MARK: how someone gets on with a course

    func testACourse() throws {
        try client()
        XCTAssertEqual(Clients.person("asha", of: "northgate", in: data)?.courses, [])
        let good = #""topicsDone":2,"topicsTotal":10,"seconds":15720,"right":8,"tried":10,"hints":1,"videos":3"#
        try put("clients/northgate/asha/progress.json", """
        {"physics10":{"course":"physics10","at":"2026-12-22T10:00:00Z",\(good),
          "tests":[{"title":"Test 1","got":9,"of":12,"at":"2026-12-22T09:00:00Z"},{"title":"More than all","got":13,"of":12}],
          "days":[{"day":"2026-12-21","seconds":1840,"tried":12,"right":9,"hints":2,"videos":1,"times":[["16:05","16:48"],["9","x"]],"lessons":["Motion"],
              "parts":[{"lesson":"Motion","seconds":1200,"times":[["16:20","16:48"],null],"tried":12,"right":9},{"lesson":"","seconds":1,"tried":0,"right":0},{"lesson":"Graphs","seconds":-1,"tried":0,"right":0},7]},
            {"day":"2026-02-30","seconds":60,"tried":1,"right":1,"hints":0,"videos":0},
            {"day":"2026-12-22","seconds":60,"tried":1,"right":2,"hints":0,"videos":0},
            {"day":"2026-12-22","seconds":60,"tried":1,"right":1,"hints":0,"videos":0,"times":[["16:48","16:05"]]},
            {"day":"2026-12-22","seconds":60,"tried":1,"right":1,"hints":0,"videos":0}],
          "lessons":[{"title":"Motion","topic":1,"done":true,"seconds":3480,"right":8,"tried":10,"hints":1,"from":"2026-12-21T16:05","to":"soon","doneAt":"2026-12-21"},{"title":"Springs","from":null,"to":"2026-12-21","doneAt":"2026-02-30","topic":null,"done":false,"seconds":0,"right":0,"tried":0,"hints":0},{"title":"Broken","seconds":-1}]},
         "later":{"course":"later","at":"2026-12-23T10:00:00Z",\(good)},
         "no-day":{"course":"no-day","at":"soon",\(good)},
         "more":{"course":"more","at":"2026-12-23T10:00:00Z",\(good.replacingOccurrences(of: "\"right\":8", with: "\"right\":11"))},
         "half":{"course":"half","at":"2026-12-23T10:00:00Z",\(good.replacingOccurrences(of: "\"hints\":1", with: "\"hints\":1.5"))}}
        """)
        let all = try XCTUnwrap(Clients.person("asha", of: "northgate", in: data)).courses
        XCTAssertEqual(all.map(\.id), ["later", "physics10"])
        let c = all[1]
        XCTAssertEqual(c.name, "10-hour intro to physics")
        XCTAssertEqual(c.share, 0.2)
        XCTAssertEqual(c.facts.map { "\($0.name): \($0.value)" }, ["Time spent: 4h 22m", "Right first time: 8 of 10", "Hints used: 1", "Videos played: 3", "Test 1: 9 of 12"])
        XCTAssertEqual(c.lessons.map(\.words), ["58m, 8 of 10 right first time, 1 hint", ""])
        XCTAssertEqual(c.lessons.map(\.topic), [1, nil])
        XCTAssertEqual(c.days.map(\.day), ["2026-12-21", "2026-12-22"], "a bad day costs that day only")
        XCTAssertEqual(c.days.map(\.times), [[ClientActivity.Span(from: 965, to: 1008)], []])
        XCTAssertEqual(c.days.map(\.parts), [[.init(lesson: "Motion", seconds: 1200, times: [.init(from: 980, to: 1008)], right: 9, tried: 12)], []], "a bad part costs that part only")
        XCTAssertEqual(c.lessons.map { [$0.from, $0.to, $0.doneAt] }, [["2026-12-21T16:05", nil, "2026-12-21"], [nil, nil, nil]])
        XCTAssertEqual(all[0].days, [], "none from an older app")
        XCTAssertEqual(c.tests.map(\.at), ["2026-12-22T09:00:00Z"])
        XCTAssertEqual([20, 60, 3600, 3660].map(ClientCourse.spent), ["under 1m", "1m", "1h", "1h 1m"])
    }
}
