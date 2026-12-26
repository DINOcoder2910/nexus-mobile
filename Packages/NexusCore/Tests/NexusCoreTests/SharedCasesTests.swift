import XCTest
@testable import NexusCore

/// The shared cases: folders and files with the answers both apps must give, for the rules the laptop and NexusCore each implement.
/// `Fixtures/shared` is a copy of nexus `dev/shared` (its README says what each rule is; copy it again with
/// `sh tools/shared-cases/copy.sh <nexus checkout>`). The laptop runs the same files in nexus `dev/unit-shared.mjs`, so a rule can't
/// change on one side without failing on the other.
final class SharedCasesTests: XCTestCase {
    var shared: URL!

    override func setUpWithError() throws {
        shared = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared")
    }

    func json(_ url: URL) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], url.path)
    }
    func dirs(_ url: URL) -> [String] {
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.map(\.lastPathComponent).sorted()
    }
    func days(_ any: Any?) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (k, v) in any as? [String: Any] ?? [:] { out[k] = v as? [String] ?? [] }
        return out
    }

    /// Every rule folder is one this file runs (a new rule needs a runner here and in the laptop's dev/unit-shared.mjs).
    func testTheRules() {
        XCTAssertEqual(dirs(shared), ["capture", "capture-kind", "capture-project", "day-order-file", "deadline-hint", "english", "fsrs", "ias", "ideas", "mail-needs", "memory-evidence", "order", "parts", "planning", "project-link", "recordings", "repeat", "school-stretch", "season", "sometime", "spanish", "status", "study", "sync-transfers", "talk", "task-when", "tutor", "watch", "webvoice"])
    }

    /// spanish/cases.json: every Spanish rule by name (SpanishRules; the laptop's backend shared_spanish.rs).
    func testSpanish() throws {
        let all = try cases("spanish")["cases"]?.array ?? []
        XCTAssertGreaterThan(all.count, 40)
        for x in all {
            let what = x["ask"]?.string ?? "", args = x["args"] ?? .null
            do { let got = try SpanishRules.attempt(what, args); XCTAssertEqual(got, x["expect"], "\(what) \(args.text.prefix(200))") }
            catch { XCTAssertEqual("\(error)", x["expect"]?["error"]?.string, what) }
        }
    }

    /// english/cases.json: every English rule by name (SharedRules.english; the laptop's backend shared_english.rs).
    func testEnglish() throws {
        let all = try cases("english")["cases"]?.array ?? []
        XCTAssertGreaterThan(all.count, 20)
        for x in all {
            let what = x["ask"]?.string ?? "", args = x["args"] ?? .null
            do { let got = try SharedRules.english.attempt(what, args); XCTAssertEqual(got, x["expect"], "\(what) \(args.text.prefix(200))") }
            catch { XCTAssertEqual("\(error)", x["expect"]?["error"]?.string, what) }
        }
    }

    /// study/upload.json: a sheet uploaded and a sheet's label, every rule by name (SharedRules.upload; the laptop's shared_upload.rs).
    func testUploads() throws {
        let all = try JSONValue.parse(String(contentsOf: shared.appendingPathComponent("study/upload.json"), encoding: .utf8))["cases"]?.array ?? []
        XCTAssertGreaterThan(all.count, 20)
        for x in all {
            let what = x["ask"]?.string ?? "", args = x["args"] ?? .null
            do { let got = try SharedRules.upload.attempt(what, args); XCTAssertEqual(got, x["expect"], "\(what) \(args.text.prefix(200))") }
            catch { XCTAssertEqual("\(error)", x["expect"]?["error"]?.string, what) }
        }
    }

    /// deadline-hint/cases.json: the day a message names after "by" or "due" (MailBox.deadlineHint), null for none.
    func testDeadlineHint() throws {
        let all = try cases("deadline-hint")["cases"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let text = x["text"]?.string ?? ""
            XCTAssertEqual(MailBox.deadlineHint(text), x["expect"]?.string, text)
        }
    }


    /// ias/cases.json: which projects are IAs, and how one IA's two files become its page: each piece's place, what is counted and
    /// the To do list's groups (IA; the laptop's backend ias.rs).
    func testIAs() throws {
        let c = try cases("ias")
        let kinds = c["kinds"]?.array ?? [], views = c["views"]?.array ?? []
        XCTAssertFalse(kinds.isEmpty || views.isEmpty)
        for k in kinds {
            let name = k["name"]?.string ?? ""
            XCTAssertEqual(IA.kind(name)?.rawValue, k["kind"]?.string, name)
        }
        for v in views {
            let about = v["name"]?.string ?? ""
            let docs: JSONValue? = v["docs"]?.object == nil ? nil : v["docs"]
            let ia = IA(kind: .science, ia: v["ia"] ?? .null, docs: docs)
            let want = v["expect"]
            let wantPlaces: [(String, JSONValue)] = want?["places"]?.object ?? []
            XCTAssertEqual(ia.items.count, wantPlaces.count, about)
            for (id, place) in wantPlaces {
                XCTAssertEqual(ia.items.first { $0.itemId == id }?.place.rawValue, place.string, "\(about): \(id)")
            }
            let n = want?["counts"]
            func count(_ k: String) -> Int { Int(n?[k]?.number ?? -1) }
            XCTAssertEqual(ia.counts, IA.Counts(todo: count("todo"), answered: count("answered"), settled: count("settled"), notes: count("notes")), about)
            let got: [String] = ia.groups().map { g in g.part + ": " + g.items.map(\.itemId).joined(separator: ",") }
            let groups: [String] = (want?["groups"]?.array ?? []).map { g in
                (g["part"]?.string ?? "") + ": " + (g["ids"]?.array ?? []).compactMap(\.string).joined(separator: ",")
            }
            XCTAssertEqual(got, groups, about)
        }
    }

    /// memory-evidence/cases.json `parse`: a topic file of Claude's memory read as its facts, each with the lines indented under it
    /// and its sources, where it came from and each time it was seen again (ClaudeMemory.facts; the laptop's backend claudemem.rs).
    /// `source` (the line remember writes) is the backend's alone: the iPad remembers through it.
    func testMemoryEvidence() throws {
        let c = try cases("memory-evidence")
        let all = c["parse"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let about = x["about"]?.string ?? ""
            let (title, facts) = ClaudeMemory.facts(x["text"]?.string ?? "")
            XCTAssertEqual(title, x["expect"]?["title"]?.string, about)
            let want: [ClaudeMemory.Fact] = (x["expect"]?["facts"]?.array ?? []).map { f in
                ClaudeMemory.Fact(at: Int(f["at"]?.number ?? -1), text: f["text"]?.string ?? "", day: f["day"]?.string,
                                  upto: Int(f["upto"]?.number ?? -1),
                                  sources: (f["sources"]?.array ?? []).map { s in
                                      ClaudeMemory.Source(kind: s["kind"]?.string ?? "", title: s["title"]?.string ?? "", ref: s["ref"]?.string, day: s["day"]?.string ?? "")
                                  })
            }
            XCTAssertEqual(facts, want, about)
        }
    }

    /// status/cases.json: Roadmap's rows read as a status reply (AskStatus.view; the laptop's askstatus.js). Each case's rows are
    /// written as nexus-ideas.yaml and read as the app reads the file.
    func testStatus() throws {
        let c = try cases("status")
        let all = c["cases"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let about = x["about"]?.string ?? ""
            var yaml = "ideas:\n"
            for item in x["items"]?.array ?? [] {
                for (i, kv) in (item.object ?? []).enumerated() { yaml += "\(i == 0 ? "  - " : "    ")\(kv.0): \(kv.1.text)\n" }
            }
            let items = Ideas.parse(yaml).items
            let v = AskStatus.view(items, today: x["today"]?.string ?? "")
            let e = x["expect"]
            XCTAssertEqual(v.line, e?["line"]?.string, "line: \(about)")
            XCTAssertEqual(v.tone, e?["tone"]?.string, "tone: \(about)")
            let want: [String] = (e?["sections"]?.array ?? []).map { s in
                "\(s["key"]?.string ?? "")=" + (s["items"]?.array ?? []).map { r in ["id", "text", "sub", "tone"].map { r[$0]?.string ?? "" }.joined(separator: "|") }.joined(separator: ";")
            }
            let got = v.sections.map { s in "\(s.key)=" + s.items.map { [$0.id, $0.text, $0.sub, $0.tone].joined(separator: "|") }.joined(separator: ";") }
            XCTAssertEqual(got, want, "sections: \(about)")
        }
    }

    /// talk/cases.json: Talk to Claude's words (the backend's talkRead and talkSpeakable, through the core; no Swift copy).
    func testTalk() throws {
        let c = try cases("talk")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("talk-\(UUID().uuidString)", isDirectory: true)
        try SampleFolder.make(at: root, today: "2026-12-06")
        defer { try? FileManager.default.removeItem(at: root) }
        let backend = SharedBackend()
        for x in c["read"]?.array ?? [] {
            let text = x["text"]?.string ?? ""
            var args: [(String, JSONValue)] = [("text", .string(text)), ("waiting", .bool(x["waiting"]?.bool ?? false)), ("reading", .bool(x["reading"]?.bool ?? false))]
            if let w = x["words"] { args.append(("words", w)) }
            let got = try backend.call("talkRead", args, folder: root)
            for (k, v) in x["expect"]?.object ?? [] {
                XCTAssertEqual(canon(got[k] ?? .null), canon(v), "read \(text): \(k)")
            }
        }
        for x in c["wake"]?.array ?? [] {
            let text = x["text"]?.string ?? ""
            let got = try backend.call("talkRead", [("text", .string(text))], folder: root)
            XCTAssertEqual(canon(got["wake"] ?? .null), canon(x["expect"] ?? .null), "wake \(text)")
        }
        for x in c["echo"]?.array ?? [] {
            let heard = x["heard"]?.string ?? ""
            let got = try backend.call("talkRead", [("text", .string(heard)), ("spoken", .string(x["reading"]?.string ?? ""))], folder: root)
            XCTAssertEqual(got["echo"]?.bool, x["expect"]?.bool, "echo \(heard)")
        }
        for x in c["speakable"]?.array ?? [] {
            let got = try backend.call("talkSpeakable", [("text", .string(x["text"]?.string ?? ""))], folder: root)
            XCTAssertEqual(canon(got["lines"] ?? .null), canon(x["expect"] ?? .null), "speakable")
        }
    }

    /// webvoice/cases.json: voice that acts while he speaks, in the Browser (the backend's webVoiceCut, webVoiceMatch and
    /// webVoiceLine, through the core; no Swift copy). An expected act names only the keys that must match.
    func testWebVoice() throws {
        let c = try cases("webvoice")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("webvoice-\(UUID().uuidString)", isDirectory: true)
        try SampleFolder.make(at: root, today: "2026-12-23")
        defer { try? FileManager.default.removeItem(at: root) }
        let backend = SharedBackend()
        func holds(_ got: JSONValue?, _ want: JSONValue?) -> Bool {
            let g = got ?? .null, w = want ?? .null
            guard let keys = w.object else { return canon(g) == canon(w) }
            return keys.allSatisfy { holds(g[$0.0], $0.1) }
        }
        let cuts = c["cut"]?.array ?? []
        XCTAssertFalse(cuts.isEmpty)
        for x in cuts {
            let name = x["name"]?.string ?? ""
            var used = ""
            for s in x["steps"]?.array ?? [] {
                let text = s["text"]?.string ?? ""
                let got = try backend.call("webVoiceCut", [("text", .string(text)), ("used", .string(used)), ("still", .bool(s["still"]?.bool ?? false)),
                                                           ("end", .bool(s["end"]?.bool ?? false)), ("place", x["place"] ?? .string("web"))], folder: root)
                used = got["used"]?.string ?? ""
                let g = got["phrases"]?.array ?? [], w = s["expect"]?.array ?? []
                XCTAssertTrue(g.count == w.count && zip(g, w).allSatisfy { holds($0, $1) }, "cut \(name) at “\(text)”: \(JSONValue.array(g).text)")
            }
        }
        for x in c["match"]?.array ?? [] {
            let got = try backend.call("webVoiceMatch", [("name", x["name"] ?? .null), ("look", c["matchLook"] ?? .null), ("tabs", c["matchTabs"] ?? .null)], folder: root)
            XCTAssertEqual(canon(got), canon(x["expect"] ?? .null), "match \(x["name"]?.string ?? "")")
        }
        for x in c["line"]?.array ?? [] {
            let line = x["line"]?.string ?? ""
            let got = try backend.call("webVoiceLine", [("line", .string(line)), ("look", x["look"] ?? .null)], folder: root)
            if x["error"]?.bool == true { XCTAssertNotNil(got["error"]?.string, line) } else { XCTAssertTrue(holds(got, x["expect"]), "line \(line): \(got.text)") }
        }
    }

    /// project-link/: the words pasted into a project's own Claude (Projects.linkPrompt; the laptop's backend projects.rs reads
    /// prompt.txt itself), its name filled in, and where a project's Claude lives.
    func testProjectLink() throws {
        let dir = shared.appendingPathComponent("project-link")
        let words = try String(contentsOf: dir.appendingPathComponent("prompt.txt"), encoding: .utf8)
        XCTAssertEqual(Projects.linkWords, words, "NexusCore's copy of the link prompt is the laptop's word for word")
        let c = try cases("project-link")
        XCTAssertEqual(c["newProject"]?.string, Projects.newProjectURL)
        let names = c["prompt"]?.array ?? []
        XCTAssertFalse(names.isEmpty)
        for x in names {
            let got = Projects.linkPrompt(x["name"]?.string ?? "")
            XCTAssertEqual(got, words.replacingOccurrences(of: "<NAME>", with: x["as"]?.string ?? ""), "prompt for \(x["name"]?.string ?? "")")
        }
        for x in c["url"]?.array ?? [] {
            XCTAssertEqual(Projects.claudeProjectURL(x["id"]?.string ?? ""), x["expect"]?.string)
        }
    }

    /// study/cases.json: a deck read and asked, typed answers, review.yaml, units and the practice sheets (Study*.swift over the shared
    /// core; the laptop's studydeck.js and studysheets.js).
    func testStudy() throws {
        let c = try cases("study")
        func all(_ v: JSONValue?) -> [JSONValue] { let l = v?.array ?? []; XCTAssertFalse(l.isEmpty); return l }
        func s(_ v: JSONValue?) -> String { v?.string ?? "" }
        func strs(_ v: JSONValue?) -> [String] { (v?.array ?? []).map { $0.string ?? "" } }
        func at(_ x: JSONValue, _ i: Int) -> JSONValue? { let a = x.array ?? []; return i < a.count ? a[i] : nil }
        func n(_ v: JSONValue?) -> Int { Int(v?.number ?? -99) }

        for x in all(c["decks"]) {
            let about = s(x["fileId"]), p = StudyDeck.parse(s(x["text"]), fileId: s(x["fileId"]))
            XCTAssertEqual(p.deck != nil, x["ok"]?.bool, about)
            guard let k = p.deck else { XCTAssertNotNil(p.error); continue }
            XCTAssertEqual(p.problems, strs(x["problems"]), about)
            XCTAssertEqual([k.id, k.title], [s(x["id"]), s(x["title"])])
            XCTAssertEqual([k.reversible, k.flip], [x["reversible"]?.bool, x["flip"]?.bool], about)
            XCTAssertEqual(k.cards.map { [$0.id, $0.front, $0.back, $0.level] }, all(x["cards"]).map(strs), about)
            XCTAssertEqual(k.columns.map(\.label), strs(x["columns"]), about)
            XCTAssertEqual(k.tags().map { "\($0.tag) \($0.n)" }, (x["tags"]?.array ?? []).map { "\(s(at($0, 0))) \(n(at($0, 1)))" }, about)
            XCTAssertEqual(k.sections().map { [$0.title] + $0.cards.map(\.id) }, all(x["sections"]).map(strs), about)
            func card(_ v: JSONValue?) throws -> StudyDeck.Card { try XCTUnwrap(k.cards.first { $0.id == s(v) }) }
            for m in all(x["choices"]) {
                let g = k.choices(try card(at(m, 0)), StudyDeck.Direction(rawValue: s(at(m, 1)))!, seed: "42")
                XCTAssertEqual(g.options, strs(at(m, 2)), m.text); XCTAssertEqual(g.correct, n(at(m, 3)), m.text)
            }
            for m in all(x["reverse"]) {
                let g = StudyDeck.side(try card(at(m, 0)), .reverse)
                XCTAssertEqual([g.prompt, g.answer] + g.accept, [s(at(m, 1)), s(at(m, 2))] + strs(at(m, 3)), m.text)
            }
            for m in all(x["mix"]) { XCTAssertEqual(StudyDeck.flipSide(try card(at(m, 0)), .mix, seed: "42").prompt, s(at(m, 1)), m.text) }
            XCTAssertEqual([StudyUnits.practiceOptions(k), StudyUnits.practiceRound(k, seed: "42")], (x["practice"]?.array ?? []).map(strs), about)
        }
        for x in all(c["check"]) { XCTAssertEqual(StudyDeck.check(s(at(x, 0)), s(at(x, 1)), accept: strs(at(x, 2))).rawValue, s(at(x, 3)), x.text) }
        for x in all(c["review"]) {
            let about = s(x["about"])
            switch ReviewBook.parse(s(x["text"])) {
            case .success(let b): XCTAssertEqual(b.serialize(), x["written"]?.string, about)
            case .failure: XCTAssertNil(x["written"], about)
            }
        }
        for x in all(c["config"]) {
            XCTAssertEqual(StudyUnits.parseConfig(s(at(x, 0))), StudyUnits.Config(sheets: s(at(x, 1)?["sheets"]), language: s(at(x, 1)?["language"])), x.text)
        }
        for x in all(c["units"]) {
            guard case .ok(let u) = StudyUnits.parseUnits(s(x["text"])) else { XCTFail("units"); continue }
            XCTAssertEqual(u.map { [$0.code, $0.title, $0.status] + $0.sheets }, all(x["units"]).map { [s(at($0, 0)), s(at($0, 1)), s(at($0, 2))] + strs(at($0, 3)) })
            XCTAssertEqual(StudyUnits.themesOf(u).map { "\($0.code)|\($0.title)|\($0.units.count)" }, all(x["themes"]).map { "\(s(at($0, 0)))|\(s(at($0, 1)))|\(n(at($0, 2)))" })
        }
        let sh = c["sheets"], m = StudySheets.build(strs(sh?["files"]), root: s(sh?["root"]))
        XCTAssertEqual(m.sheets.map(\.path), all(sh?["expect"]).map { s($0["path"]) })
        for (g, w) in zip(m.sheets, all(sh?["expect"])) {
            XCTAssertEqual([g.title, g.kind, g.ms, g.era ?? "", g.level ?? "", StudySheets.factsLine(g)], ["title", "kind", "ms", "era", "level", "facts"].map { s(w[$0]) }, g.path)
            XCTAssertEqual(g.codes, strs(w["codes"]), g.path); XCTAssertEqual(g.files.map(\.role), strs(w["files"]), g.path)
        }
        XCTAssertEqual(m.groups.map { [$0.path, $0.label, $0.code ?? ""] }, all(sh?["groups"]).map(strs))
        for x in all(sh?["find"]) {
            let f = at(x, 0), v = { (k: String) in s(f?[k]) }
            let got = StudySheets.filter(m.sheets, .init(q: v("q"), unit: v("unit"), kind: v("kind"), era: v("era"), ms: v("ms"), level: v("level")))
            XCTAssertEqual(got.map(\.path), strs(at(x, 1)), x.text)
        }
        for x in all(sh?["sort"]) { XCTAssertEqual(StudySheets.sort(m.sheets, by: s(at(x, 0))).map(\.path), strs(at(x, 1)), x.text) }
        for x in all(c["names"]?["safe"]) { XCTAssertEqual(StudySheets.safeName(s(at(x, 0))), s(at(x, 1))) }
        for x in all(c["names"]?["folder"]) { XCTAssertEqual(StudySheets.sheetFolderName(title: s(at(x, 0)), details: s(at(x, 1)), ms: s(at(x, 2)), era: s(at(x, 3))), s(at(x, 4))) }
        for x in all(c["names"]?["file"]) { XCTAssertEqual(StudySheets.fileNameFor(s(at(x, 0)), role: s(at(x, 1))), s(at(x, 2))) }
    }

    /// ideas/cases.json: nexus-ideas.yaml read, written, changed, grouped, sorted by Claude and folded (Ideas.swift over the shared core;
    /// the laptop's ideas.js).
    func testIdeas() throws {
        let c = try cases("ideas")
        func text(_ v: JSONValue?) -> String {
            let t: String = v?.string ?? ""
            return t.hasPrefix("@") ? c["lists"]?[String(t.dropFirst())]?.string ?? t : t
        }
        func list(_ v: JSONValue?) -> [Idea] { Ideas.parse(text(v)).items }
        func all(_ k: String) -> [JSONValue] { let l = c[k]?.array ?? []; XCTAssertFalse(l.isEmpty, k); return l }
        func ids(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap(\.string) }
        // the file after, or the list as it was where a case has none
        func same(_ about: String, _ was: [Idea], _ got: [Idea], _ x: JSONValue) {
            if let w = x["written"]?.string { XCTAssertEqual(Ideas.serialize(got), w, about) } else { XCTAssertEqual(got, was, about) }
        }
        func about(_ x: JSONValue) -> String { x["about"]?.string ?? x.text }

        let w = c["words"]
        XCTAssertEqual(Ideas.file, w?["file"]?.string)
        XCTAssertEqual(Ideas.kinds, ids(w?["kinds"]))
        for k in Ideas.kinds { XCTAssertEqual(Ideas.kindLabel[k], w?["kindLabel"]?[k]?.string) }
        XCTAssertEqual(Ideas.quiet, 600)
        XCTAssertEqual([Ideas.feedbackTopic, Ideas.sortModel, Ideas.workModel, Ideas.organiseSystem, Ideas.workSystem].map(Optional.some),
                       ["feedbackTopic", "sortModel", "workModel", "organiseSystem", "workSystem"].map { w?[$0]?.string })
        for x in all("wordsId") { XCTAssertEqual(Ideas.wordsId(x.array?[0].string ?? "", prefix: "t"), x.array?[2].string) }

        for x in all("read") {
            let p = Ideas.parse(text(x["text"]))
            XCTAssertEqual(p.error == nil, x["expect"]?["error"] == nil, about(x))
            if p.error == nil { same("read: " + about(x), [], p.items, x) }
        }
        for x in all("todo") { same("to-do: " + x.text, [], Ideas.parse(nil, todo: x["todo"]?.string).items, x) }
        for x in all("edit") {
            let l = list(x["text"]), d = x["do"]
            let id: String = d?["id"]?.string ?? "", today: String = d?["today"]?.string ?? "", now: String? = d?["now"]?.string
            let got: [Idea]
            switch d?["op"]?.string ?? "" {
            case "rename": got = Ideas.rename(l, id, d?["title"]?.string ?? "", now: now)
            case "who": got = Ideas.setWho(l, id, d?["who"]?.string, now: now)
            case "sent": got = Ideas.markSent(l, id, today: today, reply: d?["reply"]?.string, now: now)
            case "tick": got = Ideas.tick(l, id, today: today, now: now)
            case "unmerge": got = Ideas.unmerge(l, id, now: now)
            default: got = Ideas.remove(l, id)
            }
            same("edit: " + about(x), l, got, x)
        }
        for x in all("add") {
            var got = Ideas.add([], x["text"]?.string ?? "", today: x["today"]?.string, now: x["now"]?.string, from: x["from"]?.string, file: x["file"]?.string, screen: x["screen"]?.string)
            for i in got.indices { got[i].id = "new1" }
            same("add: " + about(x), [], got, x)
        }
        let iso = ISO8601DateFormatter()
        for x in all("show") {
            let l = list(x["text"]), e = x["expect"], g = Ideas.group(l), today: String = x["today"]?.string ?? ""
            func rows(_ r: [Ideas.Row]) -> JSONValue { .array(r.map { .array([.string($0.id), .array($0.repeats.map { .string($0.id) })]) }) }
            XCTAssertEqual(g.waiting.map(\.id), ids(e?["waiting"]), about(x))
            XCTAssertEqual(JSONValue.array(g.topics.map { .array([.string($0.name), rows($0.rows)]) }), e?["topics"], about(x))
            XCTAssertEqual(rows(g.done), e?["done"], about(x))
            XCTAssertEqual(Ideas.countLine(l), e?["countLine"]?.string, about(x))
            XCTAssertEqual(Ideas.openFeedback(l).map(\.id), ids(e?["feedback"]), about(x))
            XCTAssertEqual(l.filter(\.originalShown).map(\.id), ids(e?["original"]), about(x))
            XCTAssertEqual(Ideas.due(l, today: today), e?["due"]?.bool, about(x))
            for n in e?["dueAt"]?.array ?? [] { XCTAssertEqual(Ideas.due(l, today: today, now: iso.date(from: n.array?[0].string ?? "")), n.array?[1].bool, about(x)) }
        }
        for x in all("prompt") {
            let p = Ideas.organisePrompt(list(x["text"]))
            XCTAssertEqual(p.prompt, x["expect"]?["prompt"]?.string, about(x))
            XCTAssertEqual(p.batch, ids(x["expect"]?["batch"]), about(x))
        }
        for x in all("work") {
            let l = list(x["text"])
            let y = try XCTUnwrap(l.first { $0.id == x["id"]?.string })
            XCTAssertEqual(Ideas.workPrompt(y, repeats: ids(x["repeats"]).compactMap { id in l.first { $0.id == id } }), x["expect"]?.string)
            XCTAssertEqual(Ideas.goesToDoor(y), x["door"]?.bool)
        }
        for x in all("reply") {
            let l = list(x["text"])
            guard let r = Ideas.readReply(x["reply"]?.string ?? "") else { XCTAssertEqual(x["none"]?.bool, true, about(x)); continue }
            let a = Ideas.applyOrganise(l, r, batch: ids(x["batch"]), today: x["today"]?.string ?? "", now: x["now"]?.string)
            XCTAssertEqual(Double(a.sorted), x["sorted"]?.number, about(x))
            XCTAssertEqual(a.topics, ids(x["topics"]), about(x))
            same("reply: " + about(x), l, a.items, x)
        }
        for x in all("fold") {
            let l = list(x["text"]), r = Ideas.fold(l, list(x["other"]))
            XCTAssertEqual(r.changed, x["written"] != nil, about(x))
            same("fold: " + about(x), l, r.items, x)
        }
        for x in all("conflict") { XCTAssertEqual(Ideas.isConflict(x.array?[0].string ?? ""), x.array?[1].bool, x.text) }
    }

    /// capture-kind/cases.json: a captured line as a task or an idea (Ideas.captureKind; the laptop's ideas.js captureKind).
    func testCaptureKind() throws {
        let c = try cases("capture-kind")
        let all = c["cases"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let text = x["text"]?.string ?? ""
            let k = Ideas.captureKind(text, hasFacts: x["hasFacts"]?.bool ?? false)
            XCTAssertEqual(k.kind, x["expect"]?["kind"]?.string, "kind: \(text)")
            XCTAssertEqual(k.text, x["expect"]?["text"]?.string, "text: \(text)")
            XCTAssertEqual(k.said, x["expect"]?["said"]?.bool, "said: \(text)")
        }
    }

    /// capture-project/cases.json: an idea or a Keep that names a project goes to its log; a talk with no project asks which
    /// (Ideas.captureProject; the laptop's ideas.js captureProject).
    func testCaptureProject() throws {
        let c = try cases("capture-project")
        var projects: [(id: String, name: String)] = []
        for p in c["projects"]?.array ?? [] {
            let id: String = p["id"]?.string ?? ""
            let name: String = p["name"]?.string ?? ""
            projects.append((id: id, name: name))
        }
        XCTAssertFalse(projects.isEmpty)
        let all = c["cases"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let text = x["text"]?.string ?? ""
            let got = Ideas.captureProject(text, projects: projects)
            XCTAssertEqual(got.project, x["expect"]?["project"]?.string, "project: \(text)")
            XCTAssertEqual(got.ask, x["expect"]?["ask"]?.bool, "ask: \(text)")
        }
    }

    /// order/<case>: Today's plan and each day's planned tasks, from the case's data folder, in the one order (DayOrder.swift).
    func testOrder() throws {
        let cases = dirs(shared.appendingPathComponent("order"))
        XCTAssertFalse(cases.isEmpty)
        for name in cases {
            let dir = shared.appendingPathComponent("order").appendingPathComponent(name)
            let c = try json(dir.appendingPathComponent("case.json"))
            let today = try XCTUnwrap(c["today"] as? String)
            let dayStart = c["dayStart"] as? Int ?? 0
            let expect = c["expect"] as? [String: Any] ?? [:]
            let s = DataFolder.load(dir.appendingPathComponent("data"))
            XCTAssertEqual(s.problems.map(\.message), [], "order/\(name): the folder reads cleanly")
            let p = Planning(s, today: today, dayStart: dayStart)
            XCTAssertEqual(p.todayPlan.map(\.id), expect["today"] as? [String] ?? [], "order/\(name): Today")
            for (day, ids) in days(expect["days"]) {
                XCTAssertEqual(p.planned(on: day).map(\.id), ids, "order/\(name): \(day)")
            }
        }
    }

    /// repeat/: a repeat's rule (cases.json `falls`), its `ticked:` list after a tick (`ticks`), and repeats on Today and the days
    /// ahead (`plan/`), by Model.swift's `Repeat` and Planning, as the laptop's core repeat.rs.
    func testRepeat() throws {
        let c = try json(shared.appendingPathComponent("repeat").appendingPathComponent("cases.json"))
        let falls = c["falls"] as? [[String: Any]] ?? []
        XCTAssertFalse(falls.isEmpty)
        for x in falls {
            let about = x["about"] as? String ?? ""
            let e = x["every"] as? [String: Any] ?? [:]
            let on = (e["on"] as? [String]) ?? (e["on"] as? String).map { [$0] } ?? []
            let r = Repeat(freq: e["freq"] as? String ?? "", on: on, until: e["until"] as? String)
            let from = x["from"] as? String ?? ""
            let anchor = x["anchor"] as? String
            let n = r.next(today: from, anchor: anchor)
            XCTAssertEqual(n?.day, x["next"] as? String, "falls: \(about): next")
            XCTAssertEqual(n?.live, x["live"] as? Bool, "falls: \(about): live")
            XCTAssertEqual(r.falls(on: from, anchor: anchor), x["falls"] as? Bool, "falls: \(about)")
        }
        for x in c["ticks"] as? [[String: Any]] ?? [] {
            let got = Repeat.ticked(x["ticked"] as? [String] ?? [], day: x["day"] as? String ?? "", done: x["done"] as? Bool ?? false, today: x["today"] as? String ?? "")
            XCTAssertEqual(got, x["expect"] as? [String], "ticks: \(x["about"] ?? "")")
        }
        let dir = shared.appendingPathComponent("repeat").appendingPathComponent("plan")
        let p = try json(dir.appendingPathComponent("case.json"))
        let s = DataFolder.load(dir.appendingPathComponent("data"))
        XCTAssertEqual(s.problems.map(\.message), [], "repeat/plan: the folder reads cleanly")
        let today = try XCTUnwrap(p["today"] as? String)
        let plan = Planning(s, today: today, dayStart: p["dayStart"] as? Int ?? 0)
        let expect = p["expect"] as? [String: Any] ?? [:]
        XCTAssertEqual(plan.todayPlan.map(\.id), expect["today"] as? [String] ?? [], "repeat/plan: Today")
        for (day, ids) in days(expect["days"]) {
            XCTAssertEqual(plan.dayRows(on: day).map(\.id), ids, "repeat/plan: \(day)")
        }
    }

    /// day-order-file/cases.json: reading and writing nexus-day-order.yaml, and a time read for the order.
    func testDayOrderFile() throws {
        let c = try json(shared.appendingPathComponent("day-order-file").appendingPathComponent("cases.json"))
        for x in c["read"] as? [[String: Any]] ?? [] {
            XCTAssertEqual(DayOrder.parse(x["text"] as? String), days(x["expect"]), "read: \(x["about"] ?? "")")
        }
        for x in c["write"] as? [[String: Any]] ?? [] {
            XCTAssertEqual(DayOrder.text(days(x["days"]), today: x["today"] as? String ?? ""), x["expect"] as? String, "write: \(x["about"] ?? "")")
        }
        for x in c["set"] as? [[String: Any]] ?? [] {
            XCTAssertEqual(DayOrder.with(days(x["days"]), day: x["day"] as? String ?? "", keys: x["keys"] as? [String] ?? []), days(x["expect"]), "set: \(x["about"] ?? "")")
        }
        for x in c["time"] as? [[String: Any]] ?? [] {
            XCTAssertEqual(DayOrder.minutes(x["time"] as? String, dayStart: x["dayStart"] as? Int ?? 0), x["expect"] as? Int, "time: \(x["time"] ?? "nil")")
        }
        let back = DayOrder.parse(DayOrder.text(["2026-11-20": ["b", "a"]], today: "2026-11-20"))
        XCTAssertEqual(back, ["2026-11-20": ["b", "a"]], "what is written reads back the same")
    }

    /// recordings/cases.json: the recording format (Recordings.swift), the same answers as the new laptop app's Rust core.
    func testRecordings() throws {
        let c = try JSONValue.parse(String(contentsOf: shared.appendingPathComponent("recordings/cases.json"), encoding: .utf8))
        for x in c["clock"]?.array ?? [] {
            XCTAssertEqual(Recordings.clock(x.array?[0].number ?? -1), x.array?[1].string, "clock")
        }
        for x in c["stamp"]?.array ?? [] {
            let d = try XCTUnwrap(Recordings.date(x["iso"]?.string ?? ""), "iso")
            let zone = try XCTUnwrap(TimeZone(secondsFromGMT: Int(x["offset"]?.number ?? 0) * 60))
            XCTAssertEqual(Recordings.localStamp(d, zone: zone), x["stamp"]?.string)
            XCTAssertEqual(Recordings.localDay(d, zone: zone), x["day"]?.string)
        }
        for x in c["status"]?.array ?? [] {
            var m = Recordings.Meta(id: "x", kind: .meeting, started: Date(), device: "d")
            m.state = x["state"]?.string ?? "done"
            let files = (x["files"]?.array ?? []).compactMap(\.string)
            let got = Recordings.status(m, transcript: files.contains("transcript"), proposal: files.contains("proposal"), filed: files.contains("filed"))
            XCTAssertEqual(got.rawValue, x["expect"]?.string, "status: \(x["about"]?.string ?? "")")
        }
        for x in c["reply"]?.array ?? [] {
            let subjects = Set((x["subjects"]?.array ?? []).compactMap(\.string))
            let got = Recordings.parseReply(x["text"]?.string ?? "", subjects: subjects)?.json ?? .null
            XCTAssertEqual(got.text, (x["expect"] ?? .null).text, "reply: \(x["about"]?.string ?? "")")
        }
        for x in c["summary"]?.array ?? [] {
            let meta = try XCTUnwrap(Recordings.Meta(json: try XCTUnwrap(x["meta"])))
            let p = try XCTUnwrap(Recordings.Proposal(json: try XCTUnwrap(x["proposal"])))
            let zone = try XCTUnwrap(TimeZone(secondsFromGMT: Int(x["offset"]?.number ?? 0) * 60))
            XCTAssertEqual(Recordings.summaryMarkdown(meta: meta, proposal: p, subjectName: x["subjectName"]?.string, zone: zone), x["expect"]?.string,
                           "summary: \(x["about"]?.string ?? "")")
        }
        for x in c["taskNote"]?.array ?? [] {
            let t = try XCTUnwrap(x["task"])
            let task = Recordings.ProposedTask(title: t["title"]?.string ?? "", at: t["at"]?.number, note: t["note"]?.string)
            XCTAssertEqual(Recordings.taskNote(task, title: x["title"]?.string ?? "", path: x["path"]?.string ?? ""), x["expect"]?.string)
        }
        for x in c["teaching"]?.array ?? [] {
            let k = try XCTUnwrap(x["class"])
            let notes = Recordings.ClassNotes(unit: k["unit"]?.string, taught: k["taught"]?.string ?? "", examples: (k["examples"]?.array ?? []).compactMap(\.string),
                                              teaching: k["teaching"]?.string ?? "")
            let moments = (x["moments"]?.array ?? []).map { Recordings.Moment(at: $0["at"]?.number ?? 0, kind: $0["kind"]?.string ?? "", what: $0["what"]?.string ?? "") }
            let got = Recordings.addTeaching(x["existing"]?.string, subjectName: x["subjectName"]?.string ?? "", date: x["date"]?.string ?? "",
                                             title: x["title"]?.string ?? "", path: x["path"]?.string ?? "", notes: notes, moments: moments)
            XCTAssertEqual(got, x["expect"]?.string, "teaching: \(x["about"]?.string ?? "")")
        }
        for x in c["autoPins"]?.array ?? [] {
            let segs = (x["segments"]?.array ?? []).map { Recordings.Segment(start: $0["start"]?.number ?? 0, end: $0["end"]?.number ?? 0, text: $0["text"]?.string ?? "") }
            let have = (x["existing"]?.array ?? []).compactMap(Recordings.Pin.init(json:))
            let got = JSONValue.array(Recordings.autoPins(segs, existing: have).map(\.json))
            XCTAssertEqual(got.text, (x["expect"] ?? .null).text, "autoPins: \(x["about"]?.string ?? "")")
        }
        XCTAssertFalse((c["autoPins"]?.array ?? []).isEmpty, "the autoPins cases are read")
    }

    // MARK: the rules NexusCore's Swift and the shared Rust core both answer (each case through both)

    /// sync-transfers/cases.json: the sync view's tracker and words (SyncTransfers; the laptop's renderer/src/sync/transfers.js).
    func testSyncTransfers() throws {
        let c = try json(shared.appendingPathComponent("sync-transfers").appendingPathComponent("cases.json"))
        for case let pair as [Any] in c["size"] as? [Any] ?? [] {
            let n = (pair[0] as? NSNumber)?.int64Value ?? -1
            XCTAssertEqual(SyncTransfers.sizeWords(n), pair[1] as? String, "size \(n)")
        }
        for case let pair as [Any] in c["speed"] as? [Any] ?? [] {
            let n = (pair[0] as? NSNumber)?.int64Value
            XCTAssertEqual(SyncTransfers.speedWords(n), pair[1] as? String, "speed \(String(describing: n))")
        }
        for case let pair as [Any] in c["eta"] as? [Any] ?? [] {
            let n = (pair[0] as? NSNumber)?.intValue
            XCTAssertEqual(SyncTransfers.etaWords(n), pair[1] as? String, "eta \(String(describing: n))")
        }
        for case let run as [String: Any] in c["runs"] as? [Any] ?? [] {
            let about = run["about"] as? String ?? ""
            var t = SyncTransfers()
            var i = 0
            for case let s as [String: Any] in run["steps"] as? [Any] ?? [] {
                i += 1
                let at = (s["at"] as? NSNumber)?.doubleValue ?? 0
                let dir = s["dir"] as? String ?? ""
                let path = s["path"] as? String ?? ""
                let note = s["note"] as? String ?? ""
                switch s["do"] as? String ?? "" {
                case "setDay":
                    t.setDay(s["day"] as? String ?? "")
                case "plan":
                    var files: [SyncTransfer] = []
                    for case let f as [String: Any] in s["files"] as? [Any] ?? [] {
                        let size: Int64 = (f["size"] as? NSNumber)?.int64Value ?? 0
                        files.append(SyncTransfer(path: f["path"] as? String ?? "", dir: dir, kind: f["kind"] as? String ?? "file",
                                                  peer: f["peer"] as? String ?? "", size: size))
                    }
                    t.plan(dir, files, at: at)
                case "begin":
                    t.begin(dir, path, at: at)
                case "bytes":
                    t.bytes(dir, path, (s["n"] as? NSNumber)?.int64Value ?? 0, at: at)
                case "finish":
                    t.finish(dir, path, at: at, ok: s["ok"] as? Bool ?? true, note: note)
                case "drop":
                    t.drop(dir, path)
                case "endCycle":
                    t.endCycle()
                case "stop":
                    t.stop(at: at, note: note)
                case "reload":
                    t = SyncTransfers(saved: t.saved())
                case "expect":
                    let v = t.snapshot(at: at)
                    let name = "sync-transfers: \(about) (step \(i))"
                    XCTAssertEqual(v.moving.map { $0.path }, s["moving"] as? [String] ?? [], name + " moving")
                    XCTAssertEqual(v.waitingCount, (s["waitingCount"] as? NSNumber)?.intValue ?? -1, name + " waitingCount")
                    let left = (s["left"] as? [NSNumber] ?? []).map { $0.int64Value }
                    XCTAssertEqual([Int64(v.left.files), v.left.bytes], left, name + " left")
                    let speed: [Int64?] = (s["speed"] as? [Any] ?? []).map { ($0 as? NSNumber)?.int64Value }
                    XCTAssertEqual([v.speedIn, v.speedOut], speed, name + " speed")
                    XCTAssertEqual(v.eta, (s["eta"] as? NSNumber)?.intValue, name + " eta")
                    let recent = v.recent.map { "\($0.dir):\($0.path):\($0.peer):\($0.state)" }
                    XCTAssertEqual(recent, s["recent"] as? [String] ?? [], name + " recent")
                    let today = (s["today"] as? [[NSNumber]] ?? []).map { pair in pair.map { $0.int64Value } }
                    let got: [[Int64]] = [[Int64(v.today.incoming.files), v.today.incoming.bytes], [Int64(v.today.outgoing.files), v.today.outgoing.bytes]]
                    XCTAssertEqual(got, today, name + " today")
                default:
                    XCTFail("unknown step \(s["do"] ?? "")")
                }
            }
        }
    }

    /// sometime/cases.json: a week or a month planned instead of a day (Sometime.swift; the laptop's core sometime.rs).
    func testSometime() throws {
        let c = try cases("sometime")
        let today = c["today"]?.string ?? ""
        for x in c["choice"]?.array ?? [] {
            XCTAssertEqual(Sometime.choice(x["word"]?.string ?? "", today: today), x["expect"]?.string, "choice: \(x["word"]?.string ?? "")")
        }
        for x in c["info"]?.array ?? [] {
            let got = Sometime.info(x["value"]?.string ?? "", today: today)
            let e = x["expect"]
            if e?.string == nil, e?.array == nil, e?["value"]?.string == nil { XCTAssertNil(got, "info: \(x["value"]?.string ?? "")"); continue }
            XCTAssertEqual(got.map { [$0.value, $0.kind, $0.from, $0.to, $0.label, $0.state] }, ["value", "kind", "from", "to", "label", "state"].map { e?[$0]?.string ?? "" }, "info: \(x["value"]?.string ?? "")")
        }
        for x in c["due"]?.array ?? [] {
            // (as Today's This week fold has it: a task with that value and those planned days)
            var t = NexusTask(id: "s1", title: "One", file: "inbox.yaml", workstream: nil), s = Snapshot(root: URL(fileURLWithPath: "/tmp"))
            t.sometime = x["value"]?.string
            t.plan = (x["plan"]?.array ?? []).compactMap(\.string).compactMap(PlanEntry.init)
            s.tasks["s1"] = t
            s.order = ["s1"]
            let shown = TodayPlan.day(Planning(s, today: today), now: 600) { _ in [] }.sometime
            XCTAssertEqual(!shown.isEmpty, x["expect"]?.bool, x["about"]?.string ?? "")
        }
    }

    /// watch/cases.json: the Browser's Watching mode (Watching.swift; the laptop's webwatch.rs): whose site an address is, what
    /// happens to a page asking to go somewhere or for a window, nexus-watching.yaml read and written, a place kept, a show's card.
    func testWatch() throws {
        let c = try cases("watch")
        func n(_ v: JSONValue?) -> Int? { v?.number.map { Int($0) } }
        func show(_ v: JSONValue) -> Watching.Show {
            func s(_ k: String) -> String { v[k]?.string ?? "" }
            return Watching.Show(show: s("show"), url: s("url"), site: s("site"), episode: n(v["episode"]), season: n(v["season"]), name: s("name"), image: s("image"), next: s("next"),
                                 t: n(v["t"]) ?? 0, d: n(v["d"]) ?? 0, seen: (v["seen"]?.array ?? []).compactMap { n($0) }, at: Int64(n(v["at"]) ?? 0))
        }
        func shows(_ v: JSONValue?) -> [Watching.Show] { (v?.array ?? []).map(show) }
        for x in c["same"]?.array ?? [] {
            let a = x["a"]?.string ?? "", b = x["b"]?.string ?? ""
            XCTAssertEqual(Watching.sameSite(a, b), x["is"]?.bool, "same: \(a) \(b)")
            XCTAssertEqual(Watching.sameSite(b, a), x["is"]?.bool, "same: \(b) \(a)")
        }
        for x in c["decide"]?.array ?? [] {
            let kind = try XCTUnwrap(Watching.Ask(rawValue: x["kind"]?.string ?? ""))
            XCTAssertEqual(Watching.decide(kind, at: x["at"]?.string ?? "", to: x["to"]?.string ?? "").rawValue, x["is"]?.string, "decide: \(kind) \(x["to"]?.string ?? "")")
        }
        for x in c["read"]?.array ?? [] { XCTAssertEqual(Watching.parse(x["text"]?.string), shows(x["gives"])) }
        for x in c["write"]?.array ?? [] {
            XCTAssertEqual(Watching.text(shows(x["items"])), x["gives"]?.string)
            XCTAssertEqual(Watching.parse(x["gives"]?.string), shows(x["items"]), "read back")
        }
        for x in c["put"]?.array ?? [] {
            let report = show(try XCTUnwrap(x["report"]))
            XCTAssertEqual(Watching.put(shows(x["items"]), report, now: Int64(n(x["now"]) ?? 0)), shows(x["gives"]), x["why"]?.string ?? "")
        }
        for x in c["card"]?.array ?? [] {
            let g = x["gives"]
            XCTAssertEqual(Watching.card(show(try XCTUnwrap(x["item"]))), Watching.Card(url: g?["url"]?.string ?? "", episode: n(g?["episode"]), t: n(g?["t"]) ?? 0, line: g?["line"]?.string ?? ""), x["why"]?.string ?? "")
        }
        // Undo of Remove: back where it stood
        let three = [5, 3, 1].map { Watching.Show(show: "S\($0)", url: "https://shows.com/\($0)", site: "shows.com", at: Int64($0)) }
        XCTAssertEqual(Watching.back([three[0], three[2]], three[1]), three)
    }

    /// slipped.json: what slipped, least late first, the same list on Today, Home's count and Tasks' Slipped (TodayPlan.slipped; the
    /// laptop's plan.rs runs the file too).
    func testSlipped() throws {
        let c = try JSONValue.parse(String(contentsOf: shared.appendingPathComponent("slipped.json"), encoding: .utf8))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-slipped-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        for (rel, text) in c["files"]?.object ?? [] {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (text.string ?? "").write(to: u, atomically: true, encoding: .utf8)
        }
        let p = Planning(DataFolder.load(dir), today: c["today"]?.string ?? "")
        let want: [[String]] = (c["expect"]?.array ?? []).map { [$0["title"]?.string ?? "", $0["was"]?.string ?? "", $0["why"]?.string ?? ""] }
        XCTAssertFalse(want.isEmpty, "slipped.json expects something")
        XCTAssertEqual(TodayPlan.slipped(p).map { [$0.task.title, $0.was, $0.late ? "late" : "carry"] }, want)
        XCTAssertEqual(TaskLenses.rows(p, .slipped).map(\.title), want.map { $0[0] }, "Tasks' Slipped is the same list")
        XCTAssertEqual(p.slipped.count, want.count, "and Home counts it")
    }

    func cases(_ rule: String) throws -> JSONValue {
        try JSONValue.parse(String(contentsOf: shared.appendingPathComponent(rule).appendingPathComponent("cases.json"), encoding: .utf8))
    }

    /// JSON text with every object's keys sorted, so two answers compare whatever order their keys came in.
    func canon(_ v: JSONValue) -> String {
        switch v {
        case .object(let o): return "{" + o.sorted { $0.0 < $1.0 }.map { JSONValue.string($0.0).text + ":" + canon($0.1) }.joined(separator: ",") + "}"
        case .array(let a): return "[" + a.map { canon($0) }.joined(separator: ",") + "]"
        default: return v.text
        }
    }

    func captureFacts(_ f: CaptureFacts) -> [(String, JSONValue)] {
        var o: [(String, JSONValue)] = []
        if let d = f.due { o.append(("due", .string(d))) }
        if f.key { o.append(("key", .bool(true))) }
        if !f.plan.isEmpty { o.append(("plan", .array(f.plan.map { JSONValue.string($0) }))) }
        if let e = f.est { o.append(("est", .string(e))) }
        if let w = f.waiting { o.append(("waiting", .object([("on", .string(w.on)), ("since", .string(w.since))]))) }
        if let e = f.every {
            var r: [(String, JSONValue)] = [("freq", .string(e.freq))]
            if let on = e.on { r.append(("on", .string(on))) }
            o.append(("every", .object(r)))
        }
        if !f.tags.isEmpty { o.append(("tags", .array(f.tags.map { JSONValue.string($0) }))) }
        return o
    }

    func flagText(_ code: String, _ text: String?) -> JSONValue { .string(code + ((text ?? "").isEmpty ? "" : ":" + (text ?? ""))) }

    /// CaptureParse's answer as the cases write it: {title, ...facts, subs, flags}, or {kind, text}.
    func captureView(_ p: CaptureParsed) -> JSONValue {
        switch p.kind {
        case .empty: return .object([("kind", .string("empty"))])
        case .claude, .palette: return .object([("kind", .string(p.kind.rawValue)), ("text", .string(p.text))])
        case .task:
            var o: [(String, JSONValue)] = [("title", .string(p.title))] + captureFacts(p.facts)
            if !p.subtasks.isEmpty {
                o.append(("subs", .array(p.subtasks.map { s -> JSONValue in
                    let f = captureFacts(s.facts)
                    return f.isEmpty ? .string(s.title) : .array([.string(s.title), .object(f)])
                })))
            }
            if !p.flags.isEmpty { o.append(("flags", .array(p.flags.map { flagText($0.code.rawValue, $0.text) }))) }
            return .object(o)
        }
    }

    /// The core's answer (the laptop's JSON) the same way.
    func captureView(_ p: JSONValue) -> JSONValue {
        guard p["kind"]?.string == "task" else {
            var o: [(String, JSONValue)] = [("kind", p["kind"] ?? .null)]
            if let t = p["text"]?.string, !t.isEmpty { o.append(("text", .string(t))) }
            return .object(o)
        }
        var o: [(String, JSONValue)] = [("title", p["title"] ?? .null)] + (p["facts"]?.object ?? [])
        let subs = p["subtasks"]?.array ?? []
        if !subs.isEmpty {
            o.append(("subs", .array(subs.map { s -> JSONValue in
                let f = s["facts"]?.object ?? []
                return f.isEmpty ? (s["title"] ?? .null) : .array([s["title"] ?? .null, .object(f)])
            })))
        }
        let flags = p["flags"]?.array ?? []
        if !flags.isEmpty { o.append(("flags", .array(flags.map { flagText($0["code"]?.string ?? "", $0["text"]?.string) }))) }
        return .object(o)
    }

    /// capture/cases.json: the capture line, by CaptureParse.swift and by the core (capture.rs).
    func testCapture() throws {
        let c = try cases("capture")
        let today = try XCTUnwrap(c["today"]?.string)
        let all = c["cases"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let text = x["text"]?.string ?? ""
            let day = x["today"]?.string ?? today
            let ws = (x["workstreamTags"]?.array ?? []).compactMap(\.string)
            let want = canon(x["expect"] ?? .null)
            let swift = CaptureParse.parse(text, today: day, plan: x["plan"]?.string, workstreamTag: { ws.contains($0) })
            XCTAssertEqual(canon(captureView(swift)), want, "capture (Swift): \(text)")
            let core = RustCore.capture(text, today: day, plan: x["plan"]?.string, workstreamTags: ws)
            XCTAssertEqual(canon(captureView(core)), want, "capture (core): \(text)")
        }
    }

    /// fsrs/cases.json: a study card after a grade, by StudyFSRS.swift and by the core (study/fsrs.rs), in the cases' time zone.
    func testFSRS() throws {
        let c = try cases("fsrs")
        XCTAssertEqual(c["timeZone"]?.string, "UTC")
        let zone = FSRS.timeZone, hour = Days.dayStartHour, tz = ProcessInfo.processInfo.environment["TZ"]
        FSRS.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        Days.dayStartHour = Int(c["dayStart"]?.number ?? 4)
        setenv("TZ", "UTC", 1) // the core counts days in the process's local time
        defer {
            FSRS.timeZone = zone; Days.dayStartHour = hour
            if let tz { setenv("TZ", tz, 1) } else { unsetenv("TZ") }
        }
        func card(_ v: JSONValue?) -> SRSCard {
            var k = SRSCard()
            k.state = SRSCard.Phase(rawValue: v?["state"]?.string ?? "new") ?? .new
            k.due = Int64(v?["due"]?.number ?? 0); k.s = v?["s"]?.number ?? 0; k.d = v?["d"]?.number ?? 0
            k.reps = Int(v?["reps"]?.number ?? 0); k.lapses = Int(v?["lapses"]?.number ?? 0); k.last = Int64(v?["last"]?.number ?? 0)
            return k
        }
        let all = c["cases"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for x in all {
            let about = x["about"]?.string ?? ""
            let grade = Int(x["grade"]?.number ?? 0), now = Int64(x["now"]?.number ?? 0)
            let want = card(x["expect"])
            XCTAssertEqual(FSRS.review(card(x["card"]), grade, now), want, "fsrs (Swift): \(about)")
            let core = RustCore.review(card: x["card"] ?? .null, grade: grade, now: now, dayStart: Days.dayStartHour)
            XCTAssertEqual(card(core), want, "fsrs (core): \(about)")
        }
    }

    /// tutor/cases.json: the reply in pieces (TutorReply.swift's own reader and the core's), a step checked (TutorSteps.swift and the
    /// core), and Check my maths (only the core has it).
    func testTutor() throws {
        let c = try cases("tutor")
        func said(_ ev: [TutorEvent]) -> [String] { ev.compactMap { e -> String? in if case .say(let s, _) = e { return s }; return nil } }
        func order(_ ev: [TutorEvent]) -> [String] { ev.map { e -> String in if case .say = e { return "say" }; return "step" } }
        func steps(_ ev: [TutorEvent]) -> [TutorStep] { ev.compactMap { e -> TutorStep? in if case .step(let s) = e { return s }; return nil } }
        func fields(_ s: TutorStep) -> [String: String] {
            var f = ["type": s.type]
            if let t = s.text { f["text"] = t }
            if let t = s.tex { f["tex"] = t }
            if let t = s.color { f["color"] = t }
            return f
        }
        func want(_ v: JSONValue) -> [String: String] {
            var f: [String: String] = [:]
            for (k, x) in v.object ?? [] where ["type", "text", "tex", "color"].contains(k) { f[k] = x.string }
            return f
        }
        let replies = c["reply"]?.array ?? []
        XCTAssertFalse(replies.isEmpty)
        for x in replies {
            let about = x["about"]?.string ?? ""
            let pieces = (x["pieces"]?.array ?? []).compactMap(\.string)
            let wantSaid = (x["said"]?.array ?? []).compactMap(\.string)
            let wantOrder = (x["order"]?.array ?? []).compactMap(\.string)
            let wantSteps = (x["steps"]?.array ?? []).map(want)
            let wantProblems = (x["problems"]?.array ?? []).map { [$0["problem"]?.string ?? "", $0["text"]?.string ?? ""] }

            let core = TutorReader()
            var ev = pieces.flatMap { core.push($0) }
            ev += core.end()
            XCTAssertEqual(said(ev), wantSaid, "reply (core): \(about): said")
            XCTAssertEqual(order(ev), wantOrder, "reply (core): \(about): order")
            XCTAssertEqual(steps(ev).map(fields), wantSteps, "reply (core): \(about): steps")
            XCTAssertEqual(core.problems.map { [$0.problem, $0.text] }, wantProblems, "reply (core): \(about): problems")

            let swift = SwiftTutorReader()
            var sev = pieces.flatMap { swift.push($0) }
            sev += swift.end()
            XCTAssertEqual(said(sev), wantSaid, "reply (Swift): \(about): said")
            XCTAssertEqual(order(sev), wantOrder, "reply (Swift): \(about): order")
            XCTAssertEqual(steps(sev).map(fields), wantSteps, "reply (Swift): \(about): steps")
            XCTAssertEqual(swift.problems.count, wantProblems.count, "reply (Swift): \(about): problems")
        }
        for x in c["steps"]?.array ?? [] {
            let about = x["about"]?.string ?? ""
            let raw = x["raw"] ?? .null
            let core = RustCore.checkStep(raw)
            let swift = TutorSteps.check(raw)
            if let s = x["step"] {
                XCTAssertEqual(core.step.map { canon($0) }, canon(s), "step (core): \(about)")
                XCTAssertEqual(swift.step.map(fields), want(s), "step (Swift): \(about)")
            } else {
                XCTAssertEqual(core.problem, x["problem"]?.string, "step (core): \(about)")
                XCTAssertNil(swift.step, "step (Swift): \(about) is refused")
            }
        }
        // which model answers on Auto (the core's rule, the same on the laptop)
        let auto = c["autoModel"]?.array ?? []
        XCTAssertFalse(auto.isEmpty)
        for x in auto {
            XCTAssertEqual(RustCore.autoModel(words: x["words"]?.string ?? "", check: x["check"]?.bool == true, image: x["image"]?.bool == true),
                           x["expect"]?.string, "autoModel: \(x["about"]?.string ?? "")")
        }
        let maths = c["maths"]?.array ?? []
        XCTAssertFalse(maths.isEmpty)
        for x in maths {
            let about = x["about"]?.string ?? ""
            let m = RustCore.checkMaths((x["lines"]?.array ?? []).compactMap(\.string))
            let ok: [JSONValue] = m.lines.map { l in l?.ok.map { JSONValue.bool($0) } ?? .null }
            XCTAssertEqual(JSONValue.array(ok).text, (x["ok"] ?? .null).text, "maths: \(about): ok")
            XCTAssertEqual(m.first.map { Double($0) }, x["first"]?.number, "maths: \(about): first")
            XCTAssertEqual(m.answer, x["answer"]?.string, "maths: \(about): answer")
        }
    }
}
