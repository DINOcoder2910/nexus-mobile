import XCTest
@testable import NexusCore

/// "Since you applied" (the laptop's appsince.rs answer, as its since_he_applied_gathers_grades_papers_projects_and_keeps_a_note
/// test gets it), read into the school page's card: four blocks with the laptop's words, at most four lines each, then "and N more".
final class AppsSinceTests: XCTestCase {
    func testReadsTheFactsIntoBlocks() throws {
        let v = try JSONValue.parse("""
        {"id": "nu", "school": "NU", "applied": "2026-11-01", "since": "2026-11-01",
         "grades": [{"subject": "Chemistry", "id": "chem", "periods": [{"course": "Chem 12 HL", "name": "Semester 1", "grade": "91%"}],
                     "items": [{"title": "Redox test", "due": "2026-11-20", "grade": "90%", "score": "36/40"}, {"title": "Fixed one", "due": "2026-11-22", "grade": "", "score": "18/20"},
                               {"title": "Lab", "due": "2026-11-23", "grade": "", "score": null}]}],
         "papers": [{"subject": "Chemistry", "paper": "Paper 1", "date": "2026-12-03", "felt": "well", "score": "78/90"}],
         "projects": [{"id": "ftc", "name": "FTC robot", "stage": "building", "next": "Drive train", "nextDue": "2026-12-20",
                       "log": [{"date": "2026-11-10", "title": "Arm test", "kind": "notebook", "path": "projects/ftc/2026-11-10 Arm test.md"}],
                       "decisions": [{"date": "2026-11-15", "text": "Two motors per side"}], "notebook": 1}],
         "forecast": [{"subject": "Chemistry", "grade": 6, "low": 5, "high": 7}, {"subject": "Physics", "grade": 7, "low": 7, "high": 7}],
         "note": null, "letter": ""}
        """)
        let f = AppsSince.read(v)
        XCTAssertEqual(f.since, "2026-11-01")
        XCTAssertNil(f.note)
        XCTAssertNil(f.noteName)
        XCTAssertFalse(f.empty)
        XCTAssertEqual(f.blocks.map(\.id), ["grades", "papers", "projects", "forecast"])
        XCTAssertEqual(f.blocks.map(\.label), ["Grades", "Finals papers", "Projects", "Forecast"])
        XCTAssertEqual(f.blocks[0].lines, [
            .init(id: "grades-0", head: "Chemistry", words: "Redox test", faint: " · 36/40, 90%"),
            .init(id: "grades-1", head: "Chemistry", words: "Fixed one", faint: " · 18/20"),
            .init(id: "grades-2", head: "Chemistry", words: "Lab", faint: ""),
        ])
        XCTAssertEqual(f.blocks[1].lines, [.init(id: "papers-0", head: "Chemistry", words: "Paper 1", faint: " · 78/90, went well")])
        XCTAssertEqual(f.blocks[2].lines, [.init(id: "projects-0", head: "FTC robot", words: "Arm test", faint: " · notebook")])
        XCTAssertEqual(f.blocks[3].lines.map(\.words), ["6", "7"])
        XCTAssertEqual(f.blocks[3].lines.map(\.faint), [" (5 to 7)", ""], "a range only when it is one")
    }

    func testMoreEmptyDecisionsAndTheNote() throws {
        // six papers: four shown, "and 2 more"; a project with only decisions says how many; the kept note and his letter
        var papers: [JSONValue] = []
        for i in 1...6 { papers.append(.object([("subject", .string("Maths")), ("paper", .string("Paper \(i)")), ("date", .string("2026-12-0\(i)"))])) }
        let v: JSONValue = .object([
            ("since", .string("2026-09-08")), ("papers", .array(papers)),
            ("projects", .array([.object([("name", .string("Paper sorter")), ("log", .array([])),
                                         ("decisions", .array([.object([("date", .string("2026-10-01")), ("text", .string("Go"))])]))])])),
            ("note", .string("applications/nu/Since I applied.md")), ("letter", .string("Dear NU")),
        ])
        let f = AppsSince.read(v)
        XCTAssertEqual(f.blocks.map(\.id), ["papers", "projects"])
        XCTAssertEqual(f.blocks[0].lines.count, AppsSince.most)
        XCTAssertEqual(f.blocks[0].more, 2)
        XCTAssertEqual(f.blocks[1].lines.map(\.words), ["1 decision"])
        XCTAssertEqual(f.blocks[1].more, 0)
        XCTAssertEqual(f.noteName, "Since I applied.md")
        XCTAssertEqual(f.letter, "Dear NU")
        XCTAssertTrue(AppsSince.read(.object([("since", .string("2026-11-01"))])).empty, "nothing new since then")
        XCTAssertTrue(AppsSince.shows(result: "deferred"))
        XCTAssertTrue(AppsSince.shows(result: "waitlisted"))
        XCTAssertFalse(AppsSince.shows(result: "admitted"))
        XCTAssertFalse(AppsSince.shows(result: nil))
        XCTAssertEqual(AppsSince.keptWords(path: "applications/nu/Since I applied.md", made: true),
                       "Kept as applications/nu/Since I applied.md: write your letter under My letter")
        XCTAssertEqual(AppsSince.keptWords(path: "applications/nu/Since I applied.md", made: false),
                       "Brought applications/nu/Since I applied.md up to date (your letter is as it was)")
        XCTAssertEqual(AppsSince.text(.number(78)), "78")
        XCTAssertEqual(AppsSince.text(.number(6.5)), "6.5")
        XCTAssertEqual(AppsSince.text(.string("  91% ")), "91%")
        XCTAssertEqual(AppsSince.text(.null), "")
    }
}
