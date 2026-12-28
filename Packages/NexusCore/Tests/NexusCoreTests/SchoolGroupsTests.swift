import XCTest
@testable import NexusCore

/// Applications as redrawn (Dec 28 2026): the schools under what they wait for (SchoolGroups), and how many names the season's line has
/// room for (SeasonFit). Invented schools.
final class SchoolGroupsTests: XCTestCase {
    private let today = "2026-12-27"

    private func school(_ name: String, _ details: String) throws -> School {
        let w = Workstream(id: name.lowercased(), name: name, kind: "school", color: nil, status: "active", aliases: [], folder: "applications/" + name.lowercased(), group: "applications")
        return School.from(try JSONValue.parse(details), workstream: w, taskCount: 0)
    }
    private func sending(_ name: String, _ due: String) throws -> School {
        try school(name, #"{"applying":true,"round":"rd","research":{"rounds":{"rd":{"dl":"\#(due)"}}}}"#)
    }
    private func item(_ id: String, _ school: String, _ hours: Double) -> WorkItem {
        WorkItem(id: id, title: id, school: school, schoolName: school, path: "", due: nil, inherited: false, hours: hours, plan: [], overdue: false, general: false, step: nil)
    }
    private func all() throws -> [School] {
        [try sending("Harlow", "2027-01-03"), try sending("Calder", "2026-12-20"), try sending("Westmere", "2027-02-01"),
         try school("Fairmont", #"{"applying":true,"round":"ea","applied":"2026-10-31","results_on":"2027-01-28"}"#),
         try school("Ashby", #"{"applying":true,"round":"ea","applied":"2026-10-14","decision":{"result":"deferred","at":"2026-12-18"}}"#),
         try school("Oakden", #"{"applying":true,"round":"ea","applied":"2026-10-14","decision":{"result":"denied","at":"2026-12-10"}}"#),
         try school("Linden", #"{"applying":true,"round":"ea","applied":"2026-10-14","decision":{"result":"admitted","at":"2026-12-15"},"offer":{"cost":40000,"merit":13000}}"#),
         try school("Norbridge", #"{"research":{"rounds":{"ea":{"dl":"2026-11-01"},"rd":{"dl":"2027-01-14"}}}}"#), try school("Eastwick", "{}")]
    }
    private func groups(_ items: [WorkItem] = []) throws -> [SchoolGroups.Group] {
        SchoolGroups.groups(schools: try all(), essays: [], items: items, today: today) { $0.id == "norbridge" ? "Safety" : "" }
    }

    func testEachSchoolStandsOnceUnderWhatItWaitsFor() throws {
        let g = try groups()
        XCTAssertEqual(g.map(\.kind), [.send, .wait, .done, .maybe])
        XCTAssertEqual(g.map { $0.lines.map(\.name) }, [["Calder", "Harlow", "Westmere"], ["Fairmont", "Ashby"], ["Linden", "Oakden"], ["Eastwick", "Norbridge"]])
        XCTAssertEqual(g[0].lines.map(\.tone), [.late, .near, nil])
    }

    func testWhatARowSays() throws {
        let g = try groups([item("a", "harlow", 1.25), item("b", "harlow", 0.5)])
        XCTAssertEqual(g[0].lines[1].words, "2 tasks left, about \(Apps.dur(1.75))")
        XCTAssertEqual(g[0].lines[1].sub, "regular")
        XCTAssertEqual(g[0].lines[2].words, "Nothing left but sending it")
        XCTAssertEqual(g[1].lines[0].words, "Sent \(Days.label("2026-10-31"))")
        XCTAssertEqual(g[1].lines[0].day, Days.label("2027-01-28"))
        XCTAssertEqual(g[1].lines[1].words, "Deferred, sent \(Days.label("2026-10-14"))")
        XCTAssertEqual(g[1].lines[1].day, "no day yet")
        XCTAssertEqual(g[2].lines[0].words, "Admitted, \(AppsResults.money(27000)) a year")
        XCTAssertEqual(g[2].lines[0].day, "Reply by \(Days.label("2027-05-01"))")
        XCTAssertEqual(g[3].lines.map(\.words), ["No deadline known yet", "Closes \(Days.label("2027-01-14"))"])
        XCTAssertEqual(g[3].lines.map(\.day), ["", "Safety"])
    }

    func testFind() throws {
        let g = SchoolGroups.find(try groups(), " LI") { $0 }
        XCTAssertEqual(g.map { $0.lines.map(\.name) }, [["Linden"]])
        XCTAssertEqual(SchoolGroups.find(try groups(), "nowhere") { $0 }, [])
    }

    // MARK: the thin line

    private func mark(_ n: Int, _ details: String) throws -> AppsSeason.Mark {
        let s = try school("School\(n)", details)
        return .init(key: s.id, name: s.short, school: s, campuses: [s], done: 0, total: 0)
    }
    private func points(sent: Int, due: Int) throws -> [AppsSeason.Point] {
        let past = try (0..<sent).map { try mark($0, #"{"applying":true,"round":"ea","applied":"2026-10-14"}"#) }
        let next = try (0..<due).map { try mark(100 + $0, #"{"applying":true,"round":"rd"}"#) }
        return [.init(kind: .sent, key: "sent", day: "2026-10-14", to: "2026-10-14", marks: past), .init(kind: .today, key: "today", day: today, to: today),
                .init(kind: .gate, key: "gate", day: "2027-01-03", to: "2027-01-03", marks: next, gate: Gate(date: "2027-01-03", days: 7)),
                .init(kind: .reply, key: "reply", day: "2027-05-01", to: "2027-05-01")]
    }

    func testAWideLineNamesThreeADayAndCountsTheRest() throws {
        let p = try points(sent: 5, due: 3), f = AppsSeason.fit(p, w: 1400, today: today)
        XCTAssertEqual(f.named(p[0]).count, 2)
        XCTAssertEqual(f.rest(p[0]), "3 more")
        XCTAssertEqual(f.others(p[0]).map(\.name), ["School2", "School3", "School4"])
        XCTAssertEqual(f.named(p[2]).count, 3)
        XCTAssertNil(f.rest(p[2]))
        XCTAssertFalse(f.short)
        XCTAssertLessThanOrEqual(f.layout.w, 1400)
    }

    func testThePastFoldsBeforeTheDaysAhead() throws {
        // too narrow for the past's long names to stand beside the deadline's: they stand over them, and would be six high
        var p = try points(sent: 5, due: 3)
        for i in p[0].marks.indices { p[0].marks[i].name = "A long school name" }
        let f = AppsSeason.fit(p, w: 330, today: today)
        XCTAssertLessThanOrEqual(f.layout.rows, AppsSeason.tall)
        XCTAssertLessThan(f.past, 3)
        XCTAssertEqual(f.ahead, 3)
    }

    func testTheSlidingLineStaysTwoNamesHigh() throws {
        let p = try points(sent: 6, due: 5), f = AppsSeason.slide(p, w: 340, today: today)
        XCTAssertEqual(f.layout.rows, 2)
        XCTAssertTrue(f.layout.at.allSatisfy { $0.level == 0 })
        XCTAssertGreaterThan(f.layout.w, 340)
        XCTAssertEqual(f.rest(p[2]), "4 more")
    }
}
