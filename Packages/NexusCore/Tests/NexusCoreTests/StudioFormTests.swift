import XCTest
@testable import NexusCore

/// Studio's forms (StudioForm.swift, StudioFormCore.swift): the files read as they are on this device, how many answers from the link are
/// new, one more answer put in without touching the others, the key in share.json never let out, and the laptop's rules run here.
final class StudioFormTests: XCTestCase {
    private var root: URL!
    private let form = ##"{"v":1,"title":"Club","view":"one","look":{"paper":"#ffffff","ink":"#16181d","accent":"#1f5eff","head":"Inter","body":"Inter","cover":"media/a b.png"},"quiz":{"show":"end"},"questions":[{"id":"come","kind":"choice","ask":"How often?","options":[{"id":"a","text":"Most days"},{"id":"b","text":"Never"}]},{"id":"why","kind":"long","ask":"Why?","when":[{"q":"come","is":"is","v":"b"}]},{"id":"ohm","kind":"number","ask":"Ohms?","right":24}]}"##
    private let answers = #"{"v":1,"list":[{"id":"a1","at":1000,"from":"here","secs":40,"a":{"come":"a","ohm":24}},{"id":"L2","at":2000,"from":"link","secs":95,"a":{"come":"b","why":"Far away","ohm":6},"later":{"x":[1,2.5]}},{"id":"L3","at":3000,"from":"link","a":{"come":"b"}}],"more":true}"#
    private let secret = String(repeating: "s", count: 43)

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("studio-form-\(UUID().uuidString)", isDirectory: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func put(_ rel: String, _ text: String) throws {
        let u = root.appendingPathComponent("Studio/\(rel)")
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
    }
    private func share(on: Bool = true, seen: Double = 0) -> String {
        #"{"v":1,"form":"0123456789abcdef","secret":"\#(secret)","key":"THE-PRIVATE-KEY","on":\#(on),"at":1,"seen":\#(Int(seen))}"#
    }

    func testTheShelf() throws {
        XCTAssertEqual(StudioForms.all(root), [])
        try put("Club survey/form.json", form)
        try put("Club survey/answers.json", answers)
        try put("Club survey/share.json", share(seen: 2000))
        try put("Club survey/thumb.jpg", "x")
        try put("empty/form.json", form)
        try put("empty/studio.json", #"{"v":1,"name":"Not asked yet","kind":"form"}"#)
        try put("bad/form.json", "{")
        try put("bad/answers.json", "{\"v\":1,")
        try put("bad/share.json", "{}")
        try put("film/film.json", "{}")
        try put(".versions/form.json", form)
        let all = StudioForms.all(root)
        XCTAssertEqual(Set(all.map(\.id)), ["Club survey", "empty", "bad"])
        let club = try XCTUnwrap(all.first { $0.id == "Club survey" })
        XCTAssertEqual(club.count, 3)
        XCTAssertNotNil(club.picture)
        XCTAssertEqual(club.link, .at(url: "https://nexus.halfsoldered.com/form#0123456789abcdef.\(secret)", on: true, seen: 2000))
        XCTAssertFalse("\(club)".contains("PRIVATE"), "the key left its file")
        let empty = try XCTUnwrap(all.first { $0.id == "empty" })
        XCTAssertEqual(empty.name, "Not asked yet")
        XCTAssertEqual(empty.count, 0)
        XCTAssertEqual(empty.link, .none)
        XCTAssertNil(try XCTUnwrap(StudioForms.read("empty", root)).answers)
        let bad = try XCTUnwrap(all.first { $0.id == "bad" })
        XCTAssertNil(bad.count)
        XCTAssertEqual(bad.link, .broken)
        for id in ["", "..", "../Studio/empty", ".versions", "a/b", "a\\b"] { XCTAssertNil(StudioForms.read(id, root), id) }
    }

    func testNewAnswers() throws {
        try put("f/form.json", form)
        try put("f/answers.json", answers)
        XCTAssertEqual(try XCTUnwrap(StudioForms.read("f", root)).entry.fresh(seenHere: 0), 2, "both from the link, not the one filled in here")
        try put("f/share.json", share(seen: 2000))
        let e = try XCTUnwrap(StudioForms.read("f", root)).entry
        XCTAssertEqual(e.fresh(seenHere: 0), 1)
        XCTAssertEqual(e.fresh(seenHere: 1000), 1, "the later of the two looks counts")
        XCTAssertEqual(e.fresh(seenHere: 3000), 0)
    }

    func testOneMoreAnswer() throws {
        let mine = #"{"id":"n1","at":4000,"from":"link","secs":5,"a":{"come":"a"}}"#
        let first = try StudioForms.adding(mine, to: nil)
        XCTAssertEqual(first, #"{"v":1,"list":[{"id":"n1","at":4000,"from":"here","secs":5,"a":{"come":"a"}}]}"# + "\n")
        let next = try StudioForms.adding(mine, to: answers)
        XCTAssertEqual(next, answers.replacingOccurrences(of: #"],"more""#, with: #",{"id":"n1","at":4000,"from":"here","secs":5,"a":{"come":"a"}}],"more""#) + "\n", "the others stay as they were, to the letter")
        XCTAssertEqual(try StudioForms.adding(mine, to: next), next, "tried again, it is there once")
        for text in ["", "{", "[]", #"{"v":1}"#, #"{"v":1,"list":{}}"#] { XCTAssertThrowsError(try StudioForms.adding(mine, to: text), text) }
        for bad in ["", "[]", #"{"at":1,"a":{}}"#, #"{"id":"x","a":{}}"#, #"{"id":"x","at":1,"a":[]}"#] { XCTAssertThrowsError(try StudioForms.adding(bad, to: answers), bad) }
    }

    func testTheFormsFiles() throws {
        try put("f/form.json", form)
        try put("f/media/a b.png", "pic")
        try put("f/share.json", share())
        try put("secret.png", "no")
        let got = StudioForms.files(["media/a b.png", "media/a%20b.png", "gone.png", "../secret.png", "/etc/hosts", "share.json"], of: "f", root)
        XCTAssertEqual(got, ["media/a b.png": "data:image/png;base64,cGlj", "media/a%20b.png": "data:image/png;base64,cGlj"])
    }

    #if canImport(JavaScriptCore)
    func testTheLaptopsRules() throws {
        let core = StudioFormCore()
        let p = try XCTUnwrap(core.open(form: form, answers: answers), core.lastError ?? "")
        XCTAssertEqual(p.count, 3)
        XCTAssertEqual(p.files, ["media/a b.png"])
        XCTAssertEqual(p.people.map(\.id), ["L3", "L2", "a1"])
        XCTAssertEqual(p.cards.map(\.id), ["come", "why", "ohm"])
        XCTAssertEqual(p.cards[0].bars?.map(\.n), [1, 2])
        XCTAssertEqual(p.cards[1].words?.map(\.text), ["Far away"])
        XCTAssertTrue(p.cards[2].facts?.contains("50% right") == true)
        let one = try XCTUnwrap(core.person("L2"))
        XCTAssertEqual(one.score, "0 of 1")
        XCTAssertEqual(one.said.map(\.id), ["come", "why", "ohm"])
        XCTAssertNil(core.person("gone"))
        XCTAssertEqual(try XCTUnwrap(core.open(form: form, answers: nil)).count, 0)
        XCTAssertTrue(try XCTUnwrap(core.open(form: form, answers: "{")).broken)
        XCTAssertNil(core.open(form: "{", answers: nil))
    }
    #endif
}
