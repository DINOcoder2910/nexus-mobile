import XCTest
@testable import NexusCore

/// A person's yearly dates: the shared cases (nexus dev/shared/people-dates) through the calls the app makes, who has dates gathered
/// from a folder of made-up people, writing through the backend's `personDate` with its undo, a Brain page's `dates:` kept by every
/// other write to it, and the one reminder a year.
final class PeopleDatesTests: XCTestCase {
    private var dir: URL!
    private var backend: SharedBackend!
    private let maya = "id: maya-k2\nname: Maya\nstatus: active\npeople: [Maya Rivera, maya@example.com]\n"

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("people-dates-\(UUID().uuidString)")
        backend = SharedBackend()
        try put("nexus.yaml", "vault: x\n")
        try put("people/group.yaml", "label: People\nkind: person\n")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func put(_ rel: String, _ text: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }
    private func text(_ rel: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8)) ?? "" }
    private func page(_ yaml: String, parked: Bool = false) -> PeopleDates.Page {
        .init(id: "maya-k2", name: "Maya", aliases: [], parked: parked, yaml: yaml)
    }
    private func s(_ v: JSONValue?, _ k: String) -> String { v?[k]?.string ?? "" }

    // MARK: the shared cases

    func testSharedCases() throws {
        let url = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/shared/people-dates/cases.json")
        let all = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
        func cases(_ k: String) throws -> [JSONValue] { let l = all[k]?.array ?? []; XCTAssertFalse(l.isEmpty, k); return l }
        func person(_ v: JSONValue) -> PeopleDates.Person {
            .init(name: s(v, "name"), ws: v["ws"]?.string, names: (v["names"]?.array ?? []).compactMap(\.string), dates: v["dates"]?.array ?? [])
        }
        let people = try cases("people").map(person)

        for c in try cases("read") {
            let p = PeopleDates.Person(name: "X", dates: PeopleDates.read(s(c, "yaml")))
            let want = (c["expect"]?.array ?? []).map { "\($0.array?[0].string ?? "") \($0.array?[1].string ?? "") \($0.array?[2].number.map { Int($0) } ?? -1)" }
            XCTAssertEqual(Set(PeopleDates.coming(p, today: "2027-01-02").map { "\($0.what) \($0.date) \($0.remind ?? -1)" }), Set(want), s(c, "about"))
        }
        for c in try cases("between") {
            let got = PeopleDates.events(people, from: s(c, "from"), through: s(c, "to"), told: []).map { "\($0.key) \($0.day) \($0.title) \($0.person) \($0.ws ?? "-") \($0.detail ?? "-")" }
            let want = (c["expect"]?.array ?? []).map { "\(s($0, "key")) \(s($0, "day")) \(s($0, "title")) \(s($0, "person")) \($0["ws"]?.string ?? "-") \($0["detail"]?.string ?? "-")" }
            XCTAssertEqual(got.sorted(), want.sorted(), s(c, "about"))
        }
        for c in try cases("coming") {
            let p = try XCTUnwrap(people.first { $0.name == s(c, "person") })
            let got = PeopleDates.coming(p, today: s(c, "today")).map { "\($0.title) \($0.day) \($0.days) \($0.detail ?? "-") \($0.date) \($0.remind ?? -1)" }
            let want = (c["expect"]?.array ?? []).compactMap(\.array).map { e in
                "\(e[0].string ?? "") \(e[1].string ?? "") \(Int(e[2].number ?? -9)) \(e[3].string ?? "-") \(e[4].string ?? "") \(e[5].number.map { Int($0) } ?? -1)"
            }
            XCTAssertEqual(got, want, s(c, "about"))
        }
        for c in try cases("reminders") {
            let today = s(c, "today")
            let got = PeopleDates.notices(people, today: today, nowMinute: 0, minute: 510, told: [], days: 400)
            for e in (c["expect"]?.array ?? []).compactMap(\.array) {
                let n = try XCTUnwrap(got.first { $0.id == e[0].string }, s(c, "about"))
                XCTAssertEqual([n.day, n.title, n.body], [max(e[1].string ?? "", today), e[2].string ?? "", e[3].string ?? ""], s(c, "about"))
            }
            for none in (c["none"]?.array ?? []).compactMap(\.string) { XCTAssertFalse(got.contains { $0.id.contains(none) }, s(c, "about")) }
        }
        for c in try cases("told") {
            var p = person(c["person"] ?? .null)
            p.dates = [.object([("what", .string(s(c, "what"))), ("day", .string("03-14"))])]
            let shown = PeopleDates.events([p], from: "2027-03-14", through: "2027-03-14", told: [(day: "2027-03-14", title: s(c, "title"))])
            XCTAssertEqual(shown.isEmpty, c["expect"]?.bool, s(c, "title"))
        }
    }

    // MARK: who has dates

    func testGathering() {
        let birthday = "dates:\n  - what: Birthday\n    day: 2009-03-14\n"
        let brain: [(name: String, text: String)] = [
            ("Maya Rivera", "---\nkind: person\ndates: [{what: bday, day: 03-14}, {what: Name day, day: 05-02}]\n---\n\n# Maya Rivera\n"),
            ("Leo", "---\nkind: person\naliases: [Leonard]\ndates:\n  - what: Birthday\n    day: 2008-03-20\n    kind: a party\n---\n\n# Leo\n"),
            ("Chess", "---\nkind: topic\ndates: [{what: Birthday, day: 03-05}]\n---\n\n# Chess\n"),
            ("Noor", "---\nkind: person\n---\n\n# Noor\n\ndates: [{what: Birthday, day: 03-05}]\n"),
        ]
        let all = PeopleDates.gather(people: [page(maya + birthday)], brain: brain)
        XCTAssertEqual(all.map(\.name), ["Maya", "Leo"])
        // one person: the same birthday once, the People page's (it has the year)
        XCTAssertEqual(PeopleDates.coming(all[0], today: "2027-03-02").map { "\($0.what) \($0.day) \($0.soon)" },
                       ["Birthday 2027-03-14 in 12 days, turns 18", "Name day 2027-05-02 in 61 days"])
        XCTAssertEqual(PeopleDates.find(all, ws: nil, name: "maya rivera")?.ws, "maya-k2")
        XCTAssertEqual(PeopleDates.find(all, ws: nil, name: "Leonard")?.name, "Leo")
        XCTAssertNil(PeopleDates.find(all, ws: "leo", name: "Leo"))
        // parked: still on the page, nowhere else
        let parked = PeopleDates.gather(people: [page(maya + birthday, parked: true)], brain: [])
        XCTAssertEqual(parked.count, 1)
        XCTAssertTrue(PeopleDates.events(parked, from: "2027-03-01", through: "2027-03-31", told: []).isEmpty)
        XCTAssertTrue(PeopleDates.notices(parked, today: "2027-03-11", nowMinute: 0, minute: 510, told: []).isEmpty)
    }

    func testTheSamePersonInOtherWords() {
        XCTAssertTrue(PeopleDates.sameName("Lopez", "Mr. Lopez"))
        XCTAssertFalse(PeopleDates.sameName("Ms Lopez", "Mr Lopez"))
        XCTAssertFalse(PeopleDates.sameName("K. Smith", "J. Smith"))
        XCTAssertFalse(PeopleDates.sameName("Maya", "Maya Rivera"))
    }

    // MARK: writing

    private func date(_ args: [(String, JSONValue)]) throws -> JSONValue { try backend.call("personDate", args, folder: dir) }

    func testAddChangeRemoveOnThePeoplePage() throws {
        try put("people/maya/workstream.yaml", maya)
        let rel = "people/maya/workstream.yaml"
        var f = PeopleDates.Form(first: true)
        XCTAssertFalse(f.ready)
        f.day = 14; f.month = 3; f.year = "2009"
        XCTAssertTrue(f.ready)
        let who: [(String, JSONValue)] = [("name", .string("Maya")), ("ws", .string("maya-k2"))]
        let added = try date(who + f.args)
        XCTAssertEqual(text(rel), maya + "dates:\n  - what: Birthday\n    day: 2009-03-14\n    remind: 3\n")
        XCTAssertEqual(added["changed"]?.array?.compactMap(\.string), [rel])
        func had() throws -> PeopleDates.Coming { try XCTUnwrap(PeopleDates.coming(PeopleDates.gather(people: [page(text(rel))], brain: [])[0], today: "2027-03-02").first) }
        XCTAssertEqual(PeopleDates.line(try had()), "14 March 2009 · reminder 3 days before")
        var g = PeopleDates.Form(try had())
        g.remind = nil; g.year = ""
        let changed = try date(who + [PeopleDates.was(try had())] + g.args)
        XCTAssertEqual(PeopleDates.line(try had()), "14 March · no reminder")
        _ = try date(try XCTUnwrap(changed["undo"]?.object))
        XCTAssertEqual(PeopleDates.line(try had()), "14 March 2009 · reminder 3 days before")
        let removed = try date(who + [PeopleDates.was(try had()), ("remove", .bool(true))])
        XCTAssertEqual(text(rel), maya)
        _ = try date(try XCTUnwrap(removed["undo"]?.object))
        _ = try date(try XCTUnwrap(added["undo"]?.object))
        XCTAssertEqual(text(rel), maya, "the undos don't lead back to the file as it was")
    }

    func testOnABrainPageOnly() throws {
        let rel = "brain/topics/Leo.md", was = "---\nkind: person\n# my own line\n---\n\n# Leo\n\nLikes chess\n"
        try put(rel, was)
        let r = try date([("name", .string("Leo")), ("what", .string("Birthday")), ("day", .string("2008-03-20")), ("remind", .number(7))])
        XCTAssertTrue(text(rel).contains("\ndates: [{what: Birthday, day: 2008-03-20, remind: 7}]\n"), text(rel))
        _ = try date(try XCTUnwrap(r["undo"]?.object))
        XCTAssertEqual(text(rel), was)
    }

    /// Every Brain page this app writes goes through the backend's `brainNote`: the dates stay as they were written, on one line or
    /// several, with a key of his own in them.
    func testOtherWritesKeepTheDates() throws {
        for (n, dates) in ["dates: [{what: Birthday, day: 2008-03-20, remind: 7}]", "dates:\n  - what: Birthday\n    day: 2008-03-20\n    gift: a book\n  - what: Name day\n    day: 11-10"].enumerated() {
            let name = "Leo \(n)x", rel = "brain/topics/\(name).md"
            try put(rel, "---\nkind: person\n\(dates)\nmood: good\n---\n\n# \(name)\n\nLikes chess\n")
            for a: (String, JSONValue) in [("line", .string("Won a game")), ("aliases", .array([.string("Leonard \(n)x")])), ("notes", .string("Likes go")), ("tags", .array([.string("club")]))] {
                _ = try backend.call("brainNote", [("topic", .string(name)), a], folder: dir)
                XCTAssertTrue(text(rel).contains("\n" + dates + "\n"), "\(a.0) changed the dates:\n" + text(rel))
            }
            XCTAssertTrue(text(rel).contains("Won a game") && text(rel).contains("Likes go") && text(rel).contains("Leonard"), text(rel))
        }
    }

    // MARK: the one reminder

    func testOneReminderAYear() {
        let p = PeopleDates.Person(name: "Maya", ws: "maya-k2", dates: [.object([("what", .string("Birthday")), ("day", .string("2009-03-14"))])])
        func at(_ today: String, _ now: Int, _ told: Set<String> = []) -> [String] {
            PeopleDates.notices([p], today: today, nowMinute: now, minute: 510, told: told).map { "\($0.id) \($0.day) \($0.minute) \($0.title)" }
        }
        let key = "date:maya-k2|birthday|2027-03-14"
        XCTAssertEqual(at("2027-03-02", 600), ["\(key) 2027-03-11 510 Maya's birthday in 3 days"])
        XCTAssertEqual(at("2027-03-11", 510), ["\(key) 2027-03-11 511 Maya's birthday in 3 days"])
        // slept through: told late, in that day's words, up to the day itself
        XCTAssertEqual(at("2027-03-13", 300), ["\(key) 2027-03-13 510 Maya's birthday tomorrow"])
        XCTAssertEqual(at("2027-03-14", 700), ["\(key) 2027-03-14 701 Maya's birthday today"])
        // once told never again that year, and the next year's only when it comes near
        for d in ["2027-03-11", "2027-03-12", "2027-03-14", "2027-03-15", "2027-12-31"] { XCTAssertEqual(at(d, 600, [key]), [], d) }
        XCTAssertEqual(at("2028-03-01", 600, [key]), ["date:maya-k2|birthday|2028-03-14 2028-03-11 510 Maya's birthday in 3 days"])
        let n = PeopleDates.notices([p], today: "2027-03-02", nowMinute: 0, minute: 510, told: [])[0]
        XCTAssertEqual(n.kind, .date)
        XCTAssertEqual(NexusLinkTarget.read(n.link ?? ""), .person("maya-k2"))
        XCTAssertEqual(NexusLinkTarget.read(PeopleDates.link(ws: nil, name: "Ana Rivera/Lopez")), .person("Ana Rivera/Lopez"))
    }

    func testTheForm() {
        var f = PeopleDates.Form(first: false)
        f.what = "Name day"; f.day = 29; f.month = 2; f.year = "2007"
        XCTAssertFalse(f.ready)
        XCTAssertNotNil(f.problem)
        f.year = ""
        XCTAssertTrue(f.ready)
        f.remind = nil
        XCTAssertEqual(JSONValue.object(f.args).text, "{\"what\":\"Name day\",\"day\":\"02-29\",\"remind\":\"off\"}")
        XCTAssertEqual(PeopleDates.leads(5), [0, 1, 3, 5, 7, 14, nil])
        XCTAssertEqual(PeopleDates.leads(3), [0, 1, 3, 7, 14, nil])
    }
}
