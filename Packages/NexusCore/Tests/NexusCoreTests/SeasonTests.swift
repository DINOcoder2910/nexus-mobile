import XCTest
@testable import NexusCore

/// The Applications Tracker's season (Season.swift) on the shared cases, nexus dev/shared/season/cases.json (Fixtures/shared/season):
/// the laptop's dev/unit-season.mjs runs the same file on its season.ts. Then the words this app puts on it.
final class SeasonTests: XCTestCase {
    var c: JSONValue = .null

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("shared").appendingPathComponent("season").appendingPathComponent("cases.json")
        c = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
    }

    func text(_ v: JSONValue?) -> String { v?.string ?? "" }
    func list(_ v: JSONValue?) -> [JSONValue] { v?.array ?? [] }
    func num(_ v: JSONValue?) -> Double { v?.number ?? -1 }

    /// A case's schools and open tasks, as the Tracker's model holds them.
    func season(_ c: JSONValue) -> AppsSeason {
        let today = text(c["today"]), work = list(c["work"])
        let schools = list(c["schools"]).map { v -> School in
            let id = text(v["id"])
            let w = Workstream(id: id, name: text(v["name"]), kind: "school", color: nil, status: "active", aliases: [], folder: "admissions/" + id, group: "admissions")
            return School.from(v["details"] ?? .object([]), workstream: w, taskCount: work.filter { text($0["ws"]) == id }.count)
        }
        let general = Dictionary(uniqueKeysWithValues: list(c["general"]).map { (text($0["id"]), text($0["name"])) })
        let items = work.map { t -> WorkItem in
            let ws = text(t["ws"])
            let school = schools.first { $0.id == ws }
            let own = t["due"]?.string
            let due = own ?? school?.internalDate ?? school?.deadline
            let name = school?.short ?? ((general[ws] ?? "").contains("Common") ? "Common App" : "General")
            return WorkItem(id: text(t["id"]), title: text(t["title"]), school: school?.id, schoolName: name, path: "", due: due, inherited: own == nil && due != nil,
                            hours: num(t["min"]) / 60, plan: [], overdue: due.map { $0 < today } ?? false, general: school == nil, step: t["step"]?.string)
        }
        let essays = Apps.dedupeSystemEssays(schools.filter(\.applying).flatMap(\.essays), schools)
        return AppsSeason(schools: schools, essays: essays, items: items, today: today)
    }

    func testSeasons() {
        XCTAssertFalse(list(c["seasons"]).isEmpty)
        for x in list(c["seasons"]) {
            let about = text(x["about"]), s = season(x)
            let points = s.points.map { p in "\(p.kind.rawValue) \(p.day) \(p.to) " + p.marks.map { "\($0.key) \($0.done)/\($0.total)" }.joined(separator: ", ") }
            let want = list(x["points"]).map { p -> String in
                let v = list(p)
                let marks = list(v[3]).map { m -> String in let y = list(m); return "\(text(y[0])) \(Int(num(y[1])))/\(Int(num(y[2])))" }
                return "\(text(v[0])) \(text(v[1])) \(text(v[2])) " + marks.joined(separator: ", ")
            }
            XCTAssertEqual(points, want, about)
            let gates = s.gates.map { g in "\(g.date ?? "") \(g.days) \(g.label) \(g.soft) \(g.binding) \(g.hours) " + g.items.map(\.id).joined(separator: ",") }
            let wantGates = list(x["gates"]).map { g -> String in
                let first = "\(text(g["date"])) \(Int(num(g["days"]))) \(text(g["label"])) \(g["soft"]?.bool ?? false) \(g["binding"]?.bool ?? false) \(num(g["hours"])) "
                return first + list(g["items"]).map { text($0) }.joined(separator: ",")
            }
            XCTAssertEqual(gates, wantGates, about)
            XCTAssertEqual(s.undated?.items.map(\.id) ?? [], list(x["undated"]).map { text($0) }, about)
            XCTAssertEqual(s.openHours, num(x["openHours"]), about)
            XCTAssertEqual(s.next?.date, x["next"]?.string, about)
        }
    }

    /// Points in the cases' short form: a mark is only its id.
    func points(_ v: JSONValue?) -> [AppsSeason.Point] {
        list(v).enumerated().map { i, p in
            let x = list(p)
            let marks = list(x[3]).map { m -> AppsSeason.Mark in
                let id = text(m)
                let s = School(id: id, path: "", tasksPath: "", folder: "", name: id, short: id)
                return AppsSeason.Mark(key: id, name: id, school: s, campuses: [s], done: 0, total: 0)
            }
            return AppsSeason.Point(kind: AppsSeason.Kind(rawValue: text(x[0])) ?? .today, key: "\(i)", day: text(x[1]), to: text(x[2]), marks: marks)
        }
    }
    func plain(_ ps: [AppsSeason.Point]) -> [String] { ps.map { p in "\(p.kind.rawValue) \(p.day) \(p.to) " + p.marks.map(\.key).joined(separator: ",") } }

    func testANarrowLine() {
        for x in list(c["fold"]) {
            XCTAssertEqual(plain(AppsSeason.foldAnswers(points(x["points"]), most: Int(num(x["most"])))), plain(points(x["expect"])), text(x["about"]))
        }
        for x in list(c["tighten"]) {
            XCTAssertEqual(plain(AppsSeason.tighten(points(x["points"]))), plain(points(x["expect"])), text(x["about"]))
        }
    }

    func testWhereEachGoes() {
        for x in list(c["place"]) {
            let about = text(x["about"]), wide = num(x["width"]), day = num(x["day"])
            let r = AppsSeason.place(points(x["points"]), w: num(x["w"]), width: { $0.marks.isEmpty ? 0 : wide }, rows: { $0.marks.count }, day: { _ in day })
            XCTAssertEqual(r.at.map { ($0.x * 100).rounded() / 100 }, list(x["x"]).map { num($0) }, about)
            XCTAssertEqual(r.at.map(\.level), list(x["level"]).map { Int(num($0)) }, about)
            XCTAssertEqual(r.rows, Int(num(x["rows"])), about)
            XCTAssertEqual(r.w, num(x["full"]), about)
        }
        for x in list(c["columns"]) {
            XCTAssertEqual(AppsSeason.placeColumns(list(x["x"]).map { num($0) }, w: num(x["w"]), col: num(x["col"])), list(x["expect"]).map { num($0) }, text(x["about"]))
        }
    }

    func testTheWords() throws {
        let s = season(list(c["seasons"])[0])
        XCTAssertEqual(s.sentence(applications: 2), "2 applications, 3h 30m of work open; next: the school deadline for Brindle in 8 days.")
        let gate = try XCTUnwrap(s.points.first { $0.day == "2027-01-04" })
        let mark = try XCTUnwrap(gate.marks.first)
        XCTAssertEqual(AppsSeason.about(mark), ["Aldermoor, RD", "due Mon 4 Jan", "2 of 5 done"])
        XCTAssertEqual(AppsSeason.extra(gate, mark), "RD")
        XCTAssertEqual(AppsSeason.dayWords(gate, today: "2026-12-20", short: false).day, "Mon 4 Jan")
        XCTAssertEqual(AppsSeason.dayWords(gate, today: "2026-12-20", short: true).sub, "15 days")

        let sent = season(list(c["seasons"])[1])
        XCTAssertEqual(sent.sentence(applications: 2), "2 applications.")
        XCTAssertEqual(AppsSeason.dayWords(sent.points[0], today: "2026-12-20", short: false).sub, "1 Nov to 15 Nov")
        XCTAssertEqual(AppsSeason.dayWords(sent.points[0], today: "2026-12-20", short: true).sub, "since 1 Nov")
        XCTAssertEqual(AppsSeason.about(sent.points[0].marks[1]), ["Delphin, EA", "applied Sun 15 Nov", "results Fri 29 Jan"])

        let answered = season(list(c["seasons"])[2])
        XCTAssertEqual(answered.points[0].marks.map { AppsSeason.extra(answered.points[0], $0) }, ["not admitted", "deferred", "deferred", "admitted"])
        XCTAssertEqual(AppsSeason.about(answered.points[0].marks[1]).last, "results Fri 26 Mar")
        XCTAssertEqual(AppsSeason.tag("Brindle", "Brindle answers"), "")
        XCTAssertEqual(AppsSeason.tag("Brindle", "Why essay"), "Brindle")
    }
}
