import XCTest
@testable import NexusCore

/// Studio's forms (StudioForm.swift, StudioFormCore.swift): the files read as they are on this device, how many answers from the link are
/// new, the answers of each device with the laptop's and each once, this device's own line, and the laptop's rules run here.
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
    private func link(on: Bool = true, seen: Double = 0) -> String {
        #"{"url":"https://nexus.halfsoldered.com/form#0123456789abcdef.\#(secret)","on":\#(on),"seen":\#(Int(seen))}"#
    }
    private func doc(_ project: String, link: String = "null") -> String { #"{"v":1,"project":"\#(project)","form":\#(form),"at":5,"link":\#(link)}"# }

    func testTheShelf() throws {
        XCTAssertEqual(StudioForms.all(root), [])
        try put("f1a2/form.json", doc("Club survey", link: link(seen: 2000)))
        try put("f1a2/answers.json", answers)
        try put("f1a2/thumb.jpg", "x")
        try put("f3b4/form.json", doc("Not asked yet"))
        try put("f5c6/form.json", "{")
        try put("f5c6/answers.json", "{\"v\":1,")
        try put("f7d8/form.json", #"{"v":1,"project":"Old","link":{"on":true}}"#)
        try put("film/film.json", "{}")
        try put(".versions/form.json", form)
        // (only its device's file has come yet)
        try put("f9e0/here/ipad.jsonl", "{}\n")
        let all = StudioForms.all(root)
        XCTAssertEqual(Set(all.map(\.id)), ["f1a2", "f3b4", "f5c6", "f7d8"])
        let club = try XCTUnwrap(StudioForms.read("f1a2", root))
        XCTAssertEqual(club.entry.name, "Club survey")
        XCTAssertEqual(club.form, form, "the form itself, to the letter")
        XCTAssertEqual(club.answers, answers)
        XCTAssertEqual(club.entry.count, 3)
        XCTAssertNotNil(club.entry.picture)
        XCTAssertEqual(club.entry.link, .at(url: "https://nexus.halfsoldered.com/form#0123456789abcdef.\(secret)", on: true, seen: 2000))
        let empty = try XCTUnwrap(StudioForms.read("f3b4", root))
        XCTAssertEqual(empty.entry.name, "Not asked yet")
        XCTAssertEqual(empty.entry.count, 0)
        XCTAssertEqual(empty.entry.link, .none)
        XCTAssertNil(empty.answers)
        let bad = try XCTUnwrap(StudioForms.read("f5c6", root))
        XCTAssertNil(bad.entry.count)
        XCTAssertEqual(bad.form, "")
        XCTAssertEqual(bad.entry.name, "A form")
        XCTAssertEqual(StudioForms.read("f7d8", root)?.entry.link, .broken)
        for id in ["", "..", "../Studio/f1a2", ".versions", "a/b", "a\\b"] { XCTAssertNil(StudioForms.read(id, root), id) }
    }

    func testNewAnswers() throws {
        try put("f/form.json", doc("F"))
        try put("f/answers.json", answers)
        XCTAssertEqual(try XCTUnwrap(StudioForms.read("f", root)).entry.fresh(seenHere: 0), 2, "both from the link, not the one filled in here")
        try put("f/form.json", doc("F", link: link(seen: 2000)))
        let e = try XCTUnwrap(StudioForms.read("f", root)).entry
        XCTAssertEqual(e.fresh(seenHere: 0), 1)
        XCTAssertEqual(e.fresh(seenHere: 1000), 1, "the later of the two looks counts")
        XCTAssertEqual(e.fresh(seenHere: 3000), 0)
    }

    func testFilledInOnDevices() throws {
        func ids() throws -> [String] { (StudioForms.list(try XCTUnwrap(try XCTUnwrap(StudioForms.read("f", root)).answers)) ?? []).compactMap { $0["id"]?.string } }
        let mine = #"{"id":"n1","at":4000,"from":"link","secs":5,"a":{"come":"a"}}"#
        let line = try StudioForms.line(mine)
        XCTAssertEqual(line, #"{"id":"n1","at":4000,"secs":5,"a":{"come":"a"}}"# + "\n")
        for bad in ["", "[]", #"{"at":1,"a":{}}"#, #"{"id":"x","a":{}}"#, #"{"id":"x","at":1,"a":[]}"#, #"{"id":"","at":1,"a":{}}"#] { XCTAssertThrowsError(try StudioForms.line(bad), bad) }
        XCTAssertEqual(StudioForms.herePath("f", device: "My iPad"), "Studio/f/here/\(BoardHistory.deviceSlug("My iPad")).jsonl")

        // nothing from the laptop yet; half a line waits; a conflict copy is nobody's
        try put("f/form.json", doc("F"))
        try put("f/here/ipad.jsonl", line + #"{"id":"ha"#)
        try put("f/here/iphone.jsonl", line.replacingOccurrences(of: "n1", with: "n2"))
        try put("f/here/ipad (conflict 1).jsonl", line.replacingOccurrences(of: "n1", with: "n9"))
        XCTAssertEqual(try ids(), ["n1", "n2"])
        XCTAssertEqual(try XCTUnwrap(StudioForms.read("f", root)).entry.count, 2)
        // beside the laptop's, which stay as they were
        try put("f/answers.json", answers)
        XCTAssertEqual(try ids(), ["a1", "L2", "L3", "n1", "n2"])
        XCTAssertTrue(try XCTUnwrap(StudioForms.read("f", root)?.answers).contains(#""later":{"x":[1,2.5]}"#))
        // the laptop took one, and one it took was deleted there
        try put("f/answers.json", #"{"v":1,"list":[{"id":"n1","at":4000,"from":"here","a":{}}],"gone":["n2"]}"#)
        XCTAssertEqual(try ids(), ["n1"])
        // answers that can't be read are said, not covered up by a device's
        try put("f/answers.json", "{")
        XCTAssertNil(try XCTUnwrap(StudioForms.read("f", root)).entry.count)
    }

    func testTheFormsFiles() throws {
        try put("f/form.json", doc("F"))
        try put("f/media/a b.png", "pic")
        try put("secret.png", "no")
        let got = StudioForms.files(["media/a b.png", "media/a%20b.png", "gone.png", "../secret.png", "/etc/hosts"], of: "f", root)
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
