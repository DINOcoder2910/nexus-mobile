import XCTest
@testable import NexusCore

/// What co-developers built, as the iPad reads it: the case shared with the laptop (codev-build.json), then what the laptop's own tests
/// hold (desktop/backend/src/clients/builds_test.rs) and the reading mark only this side writes.
final class ClientsBuildsTests: XCTestCase {
    var data: URL!
    let key = "habits-3f2a9c"

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("builds-\(UUID().uuidString)")
        try put("client.json", #"{"id":"northgate","name":"Northgate","people":[{"id":"sam","name":"Sam"},{"id":"mina","name":"Mina"}]}"#)
        try put("access.json", #"{"people":{"sam":{"state":"in","build":"kit"},"mina":{"state":"in","build":"all"}}}"#)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    func put(_ rel: String, _ text: String) throws { try write("clients/northgate/\(rel)", text) }
    func write(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    func shared() throws -> JSONValue {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/codev-build.json")
        return try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
    }
    func id(_ n: Int) -> String { "176648000000\(n)-aabbcc" }
    /// a round as the laptop keeps it, with its line of the talk
    func keep(_ person: String, _ file: String, _ n: Int, _ build: JSONValue, unasked: Bool = false, files: JSONValue = .array([])) throws {
        let k = build["key"]?.string ?? ""
        var head: [(String, JSONValue)] = [("id", .string(id(n))), ("at", .string("2026-12-23T19:00:0\(n)+05:30")), ("person", .string(person)), ("who", .string("Someone")), ("files", files), ("build", build)]
        if unasked { head.append(("unasked", .bool(true))) }
        try put("builds/\(person)/\(k)/\(file).json", JSONValue.object(head).text)
        let count = Double(build["changes"]?.array?.count ?? 0)
        var about: [(String, JSONValue)] = [("key", .string(k)), ("round", build["round"] ?? .null), ("changes", .number(count)), ("starting", .bool(build["starting"]?.bool == true))]
        if unasked { about.append(("unasked", .bool(true))) }
        let line = JSONValue.object([("id", .string(id(n))), ("from", .string("them")), ("at", .string("2026-12-23T19:00:0\(n)+05:30")), ("kind", .string("build")), ("text", .string("sent you \(n)")), ("build", .object(about))])
        let talk = data.appendingPathComponent("clients/northgate/\(person)/talk.jsonl")
        let was = (try? String(contentsOf: talk, encoding: .utf8)) ?? ""
        try put("\(person)/talk.jsonl", was + line.text + "\n")
    }
    func build(_ person: String = "sam", _ k: String? = nil) throws -> ClientBuild { try XCTUnwrap(Clients.builds(of: "northgate", in: data)?[person, k ?? key]) }
    func change(_ b: ClientBuild, _ id: String) throws -> ClientBuildChange { try XCTUnwrap(b.changes.first { $0.id == id }) }
    func patch(_ path: String, _ hunks: String) -> String { "diff --git a/\(path) b/\(path)\n--- a/\(path)\n+++ b/\(path)\n\(hunks)" }
    func made(_ k: String, feature: String? = "habits", round: Int = 1, base: String = "1.0.0", _ changes: [(String, String)]) -> JSONValue {
        let all: [JSONValue] = changes.map { c in .object([("id", .string(c.0)), ("title", .string("Title \(c.0)")), ("patch", .string(c.1))]) }
        return .object([("key", .string(k)), ("feature", feature.map { .string($0) } ?? .null), ("own", .string(feature ?? "my-own")), ("name", .string("Habits")), ("round", .number(Double(round))),
                        ("base", .object([("version", .string(base))])), ("changes", .array(all))])
    }

    // MARK: the shared case

    func testTheSharedCase() throws {
        let v = try shared()
        let start = try XCTUnwrap(v["starting"]), round = try XCTUnwrap(v["round"])
        try keep("sam", "0", 1, start)
        var b = try build()
        XCTAssertTrue(b.starting && b.unread && b.changes.isEmpty)
        XCTAssertEqual([b.about, b.personName], [start["about"]?.string, "Sam"])
        XCTAssertEqual(b.sentLevel, .kit)
        XCTAssertEqual(b.level?.words, "Building kit")

        try keep("sam", "1", 2, round)
        b = try build()
        XCTAssertFalse(b.starting)
        XCTAssertEqual([b.feature, b.base, b.note, b.access], ["habits", "1.0.0", round["note"]?.string, "in"])
        XCTAssertEqual(b.rounds.map(\.round), ["0", "1"])
        XCTAssertEqual(b.left.map(\.title), ["Confetti at ten days"])
        XCTAssertFalse(b.left[0].broken)
        for (id, ids) in try XCTUnwrap(v["pieces"]?.object) {
            let want = ids.array?.compactMap(\.string) ?? []
            XCTAssertEqual(try change(b, id).pieces.map(\.id), want, id)
            XCTAssertEqual(Clients.buildCode(id, key: key, by: "sam", of: "northgate", in: data)?.pieces.map(\.id), want, id)
        }
        let two = try change(b, "c-1b2c3d")
        XCTAssertEqual(two.files, ["desktop/src/habits/a.ts", "desktop/src/habits/pause.ts"])
        XCTAssertEqual([two.added, two.removed], [2, 0])
        XCTAssertEqual(two.size, "Small, 2 files")

        // the lines that stay and the lines that come, over each change in order, are the files as theirs were
        var files: [String: String] = [:]
        for (f, t) in try XCTUnwrap(v["given"]?.object) { files[f] = t.string }
        for x in b.changes {
            for p in try XCTUnwrap(Clients.buildCode(x.id, key: key, by: "sam", of: "northgate", in: data)).pieces {
                XCTAssertTrue(p.text.hasPrefix("@@ -"))
                func side(_ out: ClientBuildCode.Line.Kind) -> String { p.lines.filter { $0.kind != out }.map { $0.text + "\n" }.joined() }
                let was = files[p.file] ?? "", from = side(.added), to = side(.removed)
                XCTAssertTrue(from.isEmpty || was.contains(from), "\(x.id) \(p.id)")
                files[p.file] = from.isEmpty ? was + to : was.replacingOccurrences(of: from, with: to)
            }
        }
        for (f, t) in try XCTUnwrap(v["theirs"]?.object) { XCTAssertEqual(files[f], t.string, f) }

        // what he decided, as a line of the talk
        let d = try XCTUnwrap(v["decision"])
        try put("sam/talk.jsonl", JSONValue.object([("id", .string(id(3))), ("from", .string("me")), ("at", .string("")), ("kind", .string("build")), ("text", d["text"] ?? .null), ("build", d["build"] ?? .null)]).text)
        let said = try XCTUnwrap(Clients.person("sam", of: "northgate", in: data)?.talk.first)
        XCTAssertEqual(said.kind, .build)
        XCTAssertEqual(said.build?.answers, ["c-0a1b2c": .taken, "c-1b2c3d": .asked, "c-2c3d4e": .left])
        XCTAssertEqual(said.build?.changes, 3)
    }

    // MARK: a patch

    func testPiecesOfAwkwardPatches() {
        let moved = "diff --git a/old name.ts b/new name.ts\nsimilarity index 100%\nrename from old name.ts\nrename to new name.ts\n"
        let picture = "diff --git a/x/icon.png b/x/icon.png\nnew file mode 100644\nGIT binary patch\nliteral 4\nLc${NkU\n\n"
        let windows = "diff --git a/w.ts b/w.ts\r\n--- a/w.ts\r\n+++ b/w.ts\r\n@@ -4,2 +4,2 @@ fn b/ @@ x\r\n-one\r\n+two\r\n same\r\n\\ No newline at end of file"
        let far = patch("f.ts", "@@ -9223372036854775807,9223372036854775807 +99999999999999999999999 @@\n-a\n+b\n")
        let all = ClientPatch.pieces("not a patch\n" + moved + picture + windows + "\n" + far)
        XCTAssertEqual(all.map(\.id), ["1.0", "2.0", "3.1", "4.1"])
        XCTAssertEqual(all.map(\.file), ["new name.ts", "x/icon.png", "w.ts", "f.ts"])
        XCTAssertEqual(all[0].movedFrom, "old name.ts")
        XCTAssertTrue(all[0].lines.isEmpty && all[1].lines.isEmpty)
        XCTAssertEqual(all[2].head, "fn b/ @@ x")
        XCTAssertEqual(all[2].lines, [.init(kind: .removed, text: "one"), .init(kind: .added, text: "two"), .init(kind: .same, text: "same")])
        XCTAssertEqual(ClientPatch.pieces("").count, 0)
    }

    // MARK: rounds and what he decided

    func testRoundsAndDecisions() throws {
        let one = patch("a.ts", "@@ -1 +1,2 @@\n a\n+b\n"), other = patch("a.ts", "@@ -1 +1,2 @@\n a\n+B\n")
        try keep("sam", "1", 1, made(key, round: 1, [("c-1", one), ("c-2", patch("b.ts", "@@ -1,2 +1 @@\n a\n-b\n@@ -9 +8 @@\n-x\n+y\n")), ("c-3", one)]),
                 files: try JSONValue.parse(#"[{"name":"a.png","path":"clients/northgate/builds/sam/habits-3f2a9c/1-picture-1.png"},{"name":"x","path":"clients/northgate/builds/sam/x.bin"},{"name":"out","path":"clients/other/x.png"}]"#))
        try keep("sam", "2", 2, made(key, round: 2, [("c-1", other), ("c-2", patch("b.ts", "@@ -1,2 +1 @@\n a\n-b\n@@ -9 +8 @@\n-x\n+y\n"))]))
        try put("builds/sam/\(key)/state.json", #"{"read":"\#(id(1))","changes":{"c-1":{"state":"asked","at":"2026-12-23T19:00:00Z","file":"1","text":"Bolder?"},"c-2":{"state":"taken","file":"1","pieces":["1.2"]},"c-3":{"state":"left","file":"1"}}}"#)
        let b = try build()
        XCTAssertEqual(b.rounds.map(\.changes), [["c-1", "c-2", "c-3"], ["c-1", "c-2"]])
        XCTAssertEqual(b.pictures.map(\.name), ["a.png"], "the last round that had any, only pictures, only in this client")
        XCTAssertEqual(b.changes.map(\.state), [.asked, .taken, .left])
        XCTAssertEqual(b.changes.map(\.changedSince), [true, false, false])
        XCTAssertEqual(b.changes.map(\.inLast), [true, true, false])
        XCTAssertEqual(b.changes.map(\.round), ["2", "2", "1"])
        XCTAssertEqual(b.changes[0].said, "Bolder?")
        XCTAssertEqual(b.changes[1].piecesIn, ["1.2"])
        XCTAssertFalse(b.changes[1].isIn)
        XCTAssertEqual([b.changes[1].added, b.changes[1].removed], [1, 2])
        XCTAssertTrue(b.unread)
        // the code of a round by name, or of the last one that has it
        func code(_ c: String, _ round: String? = nil) -> ClientBuildCode? { Clients.buildCode(c, key: key, by: "sam", of: "northgate", round: round, in: data) }
        XCTAssertEqual([code("c-1")?.round, code("c-1", "1")?.round, code("c-3")?.round, code("c-3", "2")?.round], ["2", "1", "1", nil])
        XCTAssertNil(code("c-9"))
        XCTAssertNil(Clients.buildCode("c-1", key: "../\(key)", by: "sam", of: "northgate", in: data))
    }

    func testWhoTouchesTheSameLines() throws {
        // Sam's second change is at line 13 of what his first one left, which is line 11 of what he was sent
        try keep("sam", "1", 1, made(key, [("c-1", patch("a.ts", "@@ -1 +1,3 @@\n a\n+b\n+c\n")), ("c-2", patch("a.ts", "@@ -13 +13 @@\n-x\n+y\n"))]))
        try keep("mina", "1", 2, made("habits-2", [("c-1", patch("a.ts", "@@ -11 +11 @@\n-x\n+z\n")), ("c-2", patch("a.ts", "@@ -30 +30 @@\n-x\n+z\n")), ("c-3", patch("b.ts", "@@ -11 +11 @@\n-x\n+z\n"))]))
        try keep("mina", "1", 3, made("own-1", feature: nil, base: "1.1.0", [("c-1", patch("a.ts", "@@ -11 +11 @@\n-x\n+z\n"))]))
        let sam = try build(), mina = try build("mina", "habits-2")
        XCTAssertEqual(sam.changes[0].touches, [])
        XCTAssertEqual(sam.changes[1].touches.map { "\($0.personName) \($0.key) \($0.title) \($0.file) \($0.sure)" }, ["Mina habits-2 Title c-1 a.ts true", "Mina own-1 Title c-1 a.ts false"])
        XCTAssertEqual(mina.changes.map { $0.touches.map(\.change) }, [["c-2"], [], []], "never her own")
        let all = try XCTUnwrap(Clients.builds(of: "northgate", in: data))
        XCTAssertEqual(all.features.map(\.feature), [nil, "habits"], "the latest first")
        XCTAssertEqual(all.features[1].builds.map(\.person), ["mina", "sam"])
        XCTAssertEqual(all.features[0].own, "my-own")
    }

    // MARK: new, read, and who isn't a co-developer

    func testCountsAndTheReadingMark() throws {
        let c = made(key, [("c-1", patch("a.ts", "@@ -1 +1 @@\n-a\n+b\n"))])
        func sam() throws -> ClientPerson { try XCTUnwrap(Clients.all(in: data)["northgate"]?.people.first) }
        try keep("sam", "0", 1, c)
        try keep("sam", "1", 2, c)
        XCTAssertEqual(try sam().builds, ClientBuildCounts(all: 1, new: 1, newest: .init(key: key, text: "sent you 2", at: "2026-12-23T19:00:02+05:30")))
        XCTAssertEqual(try sam().unread, 0, "a build isn't an unread message as well")
        XCTAssertEqual(Clients.all(in: data).badge, 1)

        let before = try build()
        let w = try XCTUnwrap(Clients.markBuildRead(before, in: data, now: Date(timeIntervalSince1970: 0), timeZone: TimeZone(secondsFromGMT: 0)!))
        XCTAssertEqual(w, ClientWrite(path: "clients/northgate/builds/sam/\(key)/read.json", text: #"{"read":"\#(id(2))","at":"1970-01-01T00:00:00+00:00"}"#))
        try write(w.path, w.text)
        XCTAssertEqual(try sam().builds, ClientBuildCounts(all: 1, new: 0))
        XCTAssertFalse(try build().unread)
        XCTAssertEqual(try build().rounds.count, 2, "read.json is no round")
        XCTAssertNil(Clients.markBuildRead(before, in: data))
        // another round is new again, whatever the older marks say; the laptop's mark alone is enough too
        try keep("sam", "2", 3, c)
        try put("builds/sam/\(key)/state.json", #"{"read":"\#(id(1))"}"#)
        XCTAssertEqual(try sam().builds.new, 1)
        XCTAssertNil(Clients.markBuildRead(before, in: data), "only what was looked at is read")
        try put("builds/sam/\(key)/state.json", #"{"read":"\#(id(3))"}"#)
        XCTAssertEqual(try sam().builds.new, 0)
        XCTAssertNil(Clients.markBuildRead(try build(), in: data))
    }

    func testOneNobodyAskedFor() throws {
        let c = made(key, [("c-1", "")])
        try keep("sam", "1-\(id(1))", 1, c, unasked: true)
        let p = try XCTUnwrap(Clients.person("sam", of: "northgate", in: data))
        XCTAssertEqual([p.person.unread, p.person.builds.all, p.person.builds.new, p.client.badge], [1, 0, 0, 1])
        XCTAssertEqual(p.talk[0].build?.unasked, true)
        XCTAssertTrue(try build().unasked)
        XCTAssertEqual(Clients.builds(of: "northgate", in: data)?.unread, 0)
        // once they are a co-developer, what they send then is the build
        try keep("sam", "1", 2, c)
        XCTAssertFalse(try build().unasked)
        XCTAssertEqual(try build().rounds.map(\.round), ["1"])
        XCTAssertEqual(Clients.builds(of: "northgate", in: data)?.unread, 1)
    }

    func testTheLevelIsOnlyForSomeoneWhoIsIn() throws {
        try put("access.json", #"{"people":{"sam":{"state":"ended","build":"kit"},"mina":{"state":"in","build":"boss"}}}"#)
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual(c.people.map(\.build), [nil, nil])
        XCTAssertFalse(c.hasBuilds)
        // what they built stays, also when they are off the list
        try put("client.json", #"{"id":"northgate","name":"Northgate","people":[]}"#)
        try keep("sam", "1", 1, made(key, []))
        XCTAssertEqual([try build().personName, try build().access], ["Someone", "ended"])
        XCTAssertNil(try build().level)
        XCTAssertNil(Clients.builds(of: "nobody", in: data))
    }

    // MARK: the invented client the UI tests use

    func testTheSample() throws {
        let now = Date(timeIntervalSince1970: 1_772_600_000)
        for (k, v) in ClientsSample.files(now: now, builds: true) { try write(k, v) }
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        XCTAssertEqual(c.people.map(\.build), [nil, nil, nil, nil, .kit, .all])
        XCTAssertEqual(c.people.map(\.builds.all), [0, 0, 0, 0, 2, 2])
        XCTAssertEqual(c.people.map(\.builds.new), [0, 0, 0, 0, 2, 0])
        XCTAssertEqual(c.people[4].builds.newest?.text, "is starting Mood log")
        XCTAssertEqual(c.people.map(\.unread), [1, 0, 0, 0, 0, 0])
        // an answer's lines are sentences on the one line of a row
        XCTAssertTrue(try XCTUnwrap(c.people[5].last?.text).hasPrefix("Asked about: How many days this week, on the row. Left for now: Brighter ticks. "))

        let all = try XCTUnwrap(Clients.builds(of: "northgate", in: data))
        XCTAssertEqual(all.features.map(\.name), ["Mood log", "Habits", "Tide times"])
        XCTAssertEqual(all.features.map(\.isNew), [true, false, true])
        XCTAssertEqual(all.unread, 2)
        let sam = try XCTUnwrap(all["sam", ClientsSample.samHabits]), mina = try XCTUnwrap(all["mina", ClientsSample.minaHabits])
        XCTAssertEqual(sam.rounds.count, 2)
        XCTAssertEqual(sam.changes.map(\.inLast), [true, true, false])
        XCTAssertEqual(mina.changes.map(\.state), [.taken, .left, .asked])
        XCTAssertTrue(mina.changes[0].isIn)
        XCTAssertEqual(sam.changes[0].touches.map(\.change), ["c-c3d4e5"])
        XCTAssertEqual(mina.changes[2].touches.map(\.personName), ["Sam"])
        XCTAssertTrue(try XCTUnwrap(all["sam", ClientsSample.samMoods]).starting)
        let drawn = Set(ClientsSample.pictures(now: now, builds: true))
        XCTAssertEqual(drawn.count, 4)
        XCTAssertTrue(all.features.flatMap(\.builds).flatMap(\.rounds).flatMap(\.pictures).allSatisfy { drawn.contains($0.path) })
        // each hunk says how many lines it has
        for b in all.features.flatMap(\.builds) {
            for x in b.changes {
                for p in try XCTUnwrap(Clients.buildCode(x.id, key: b.key, by: b.person, of: b.client, in: data)).pieces {
                    let nums = p.text.split(separator: "\n")[0].split(separator: " ")[1...2].map { Int($0.split(separator: ",").last ?? "") ?? -1 }
                    XCTAssertEqual(nums, [p.lines.filter { $0.kind != .added }.count, p.lines.filter { $0.kind != .removed }.count], "\(b.key) \(x.id)")
                }
            }
        }
    }
}
