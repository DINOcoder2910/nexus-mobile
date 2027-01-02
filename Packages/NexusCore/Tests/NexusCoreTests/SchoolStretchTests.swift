import XCTest
@testable import NexusCore

/// A school's own stretch of the season (SchoolStretch.swift) on the shared cases, nexus dev/shared/school-stretch/cases.json: the
/// laptop's dev/unit-school-stretch.mjs runs the same file on its stretch.ts. Then the words and rows this app puts on the page.
final class SchoolStretchTests: XCTestCase {
    var c: JSONValue = .null

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("shared").appendingPathComponent("school-stretch").appendingPathComponent("cases.json")
        c = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
    }

    func school(_ details: JSONValue?) -> School {
        let w = Workstream(id: "aldermoor", name: "Aldermoor", kind: "school", color: nil, status: "active", aliases: [], folder: "admissions/aldermoor", group: "admissions")
        return School.from(details ?? .object([]), workstream: w, taskCount: 0)
    }
    func school(_ json: String) throws -> School { school(try JSONValue.parse(json)) }
    func words(_ s: [SchoolStretch.Stop]) -> [String] {
        s.map { "\($0.kind.rawValue)|\($0.day ?? "")|\($0.label)|\($0.sub)" + ($0.late ? "|late" : "") }
    }
    func list(_ v: JSONValue?) -> [String] { (v?.array ?? []).map { $0.string ?? "" } }

    func testSharedCases() {
        let today = c["today"]?.string ?? "", cases = c["schools"]?.array ?? []
        XCTAssertFalse(cases.isEmpty)
        for x in cases {
            let about = x["about"]?.string ?? "", s = school(x["details"]), says = x["says"]?.array ?? []
            XCTAssertEqual(SchoolStretch.phase(s).rawValue, x["phase"]?.string, about)
            XCTAssertEqual(SchoolStretch.stands(s, today: today),
                           .init(lead: says[0].string ?? "", rest: says[1].string ?? "", late: says[2].bool ?? false), about)
            XCTAssertEqual(words(SchoolStretch.stops(s, today: today)), list(x["stops"]), about)
        }
        let a = c["after"]
        XCTAssertEqual(words(SchoolStretch.stops(school(a?["details"]), today: a?["today"]?.string ?? "")), list(a?["stops"]))
    }

    func testPlacedInOrder() {
        for x in c["schools"]?.array ?? [] {
            let stops = SchoolStretch.stops(school(x["details"]), today: "2026-12-23")
            let l = SchoolStretch.place(stops, w: 900)
            XCTAssertEqual(l.xs.count, stops.count)
            XCTAssertEqual(l.xs.first, 0)
            for i in l.xs.indices.dropFirst() { XCTAssertGreaterThan(l.xs[i], l.xs[i - 1] + stops[i - 1].kind.size, x["about"]?.string ?? "") }
            // too narrow: the line says how wide it needs to be
            XCTAssertGreaterThan(SchoolStretch.place(stops, w: 100).w, 100)
        }
    }

    func testWhatItMeans() throws {
        let today = "2026-12-23"
        func means(_ json: String, done: Int = 0, total: Int = 0, hours: Double = 0) throws -> String {
            SchoolStretch.means(try school(json), done: done, total: total, hours: hours, today: today)
        }
        XCTAssertEqual(try means("{}"), "")
        XCTAssertEqual(try means(#"{"applying":true,"internal":"2026-12-31"}"#, done: 3, total: 9, hours: 3.25),
                       "3 of 9 things done · about 3h 15m of work left · school deadline Thu 31 Dec, in 8 days")
        XCTAssertEqual(try means(#"{"applying":true}"#, done: 2, total: 2), "Everything on the list is done")
        XCTAssertEqual(try means(#"{"applying":true,"applied":"2026-11-01"}"#), "The day of the answer is not set yet")
        XCTAssertEqual(try means(#"{"applying":true,"applied":"2026-11-01","results_on":"2027-01-15","results_at":"19:00"}"#), "Answer Fri 15 Jan at 7pm, in 23 days")
        let admitted = #"{"applying":true,"applied":"2026-11-01","decision":{"result":"admitted","at":"2026-12-16"}"#
        XCTAssertEqual(try means(admitted + "}"), "Add the offer to see what it costs · reply by Sat 1 May, in 129 days")
        XCTAssertEqual(try means(admitted + #","offer":{"cost":60000,"merit":10000}}"#), "$50,000 a year after grants · reply by Sat 1 May, in 129 days")
        XCTAssertEqual(try means(#"{"applying":true,"decision":{"result":"denied"}}"#), "")
    }

    func testTheDayThatCloses() throws {
        let today = "2026-12-23"
        func on(_ json: String) throws -> String? { SchoolStretch.closesOn(try school(json), today: today) }
        XCTAssertNil(try on("{}"))
        XCTAssertNil(try on(#"{"applying":true}"#))
        let due = #"{"applying":true,"round":"rd","research":{"rounds":{"rd":{"dl":"2027-01-06"}}}}"#
        XCTAssertEqual(try on(due), "2027-01-06")
        XCTAssertEqual(SchoolStretch.closesOn(try school(due), today: "2027-01-06"), "2027-01-06")
        XCTAssertEqual(SchoolStretch.closesOn(try school(due), today: "2027-01-07"), "2027-01-06")
        XCTAssertNil(SchoolStretch.closesOn(try school(due), today: "2027-01-08"))
        XCTAssertNil(try on(#"{"applying":true,"applied":"2026-11-01"}"#))
        XCTAssertNil(try on(#"{"applying":true,"decision":{"result":"denied","at":"2026-12-15"}}"#))
        XCTAssertEqual(try on(#"{"applying":true,"decision":{"result":"admitted","at":"2026-12-15"}}"#), "2027-05-01")
        XCTAssertNil(try on(#"{"applying":true,"committed":"2026-12-20","decision":{"result":"admitted","at":"2026-12-15"}}"#))
    }

    func testRoundsWithNothingKnownTakeNoRow() throws {
        let s = try school(#"{"applying":true,"round":"rd","research":{"rounds":{"ed":{"dl":"2026-11-01"},"ea":{"rate":12}}}}"#)
        XCTAssertEqual(SchoolStretch.rounds(s, nil).shown, ["ed", "ea", "rd"])
        XCTAssertEqual(SchoolStretch.rounds(s, nil).rest, ["ed2"])
        XCTAssertEqual(SchoolStretch.rounds(try school("{}"), nil).shown, [])
    }
}
