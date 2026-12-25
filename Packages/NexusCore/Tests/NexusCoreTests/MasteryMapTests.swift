import XCTest
@testable import NexusCore

/// The mastery map read from the backend's `studyMastery` (nexus mastery.rs), including a unit that felt hard in a paper.
final class MasteryMapTests: XCTestCase {
    func testReadsUnitsAndTheFeltHardMark() throws {
        let v = try JSONValue.parse("""
        {"id": "economics", "name": "Economics HL", "now": {"label": "Questions on 3.1", "why": "your weakest unit"}, "missed": 0, "drill": {"at": "physics:weak", "units": ["A.1", "A.2"]},
         "units": [
          {"code": "3.1", "title": "Flow", "status": "done", "score": 0.3, "level": "weak",
           "learn": {"done": 1, "total": 3, "ok": 2, "of": 4, "next": {"id": "econ-3-1-b", "title": "Leakages"}},
           "bank": {"questions": 10, "done": 4, "hard": 2, "review": 1}, "cards": {"count": 6, "seen": 5, "held": 0.5},
           "practice": {"tried": 5, "right": 0.6}, "last": "2026-12-04", "days": 1, "felt": {"paper": "Paper 2", "date": "2026-12-05"}},
          {"code": "3.3", "title": "3.3", "status": "not-yet", "score": null, "level": "none",
           "learn": {"done": 0, "total": 0, "ok": 0, "of": 0, "next": null},
           "bank": {"questions": 0, "done": 0, "hard": 0, "review": 0}, "cards": {"count": 0, "seen": 0, "held": null},
           "last": null, "days": null, "felt": null}
         ]}
        """)
        let m = MasteryMap(v)
        XCTAssertEqual(m.units.count, 2)
        XCTAssertEqual(m.nowLabel, "Questions on 3.1")
        let a = m.units[0]
        XCTAssertEqual(a.level, "weak")
        XCTAssertEqual(a.nextLesson, "econ-3-1-b")
        XCTAssertEqual(a.toTry, 3)
        XCTAssertEqual(a.held, 0.5)
        XCTAssertEqual(MasteryMap.feltWords(a), "Felt hard in Paper 2 on 2026-12-05: it counts as weak for a month")
        let b = m.units[1]
        XCTAssertNil(b.feltPaper, "null felt is no mark")
        XCTAssertNil(MasteryMap.feltWords(b))
        XCTAssertNil(b.days)
        XCTAssertEqual(MasteryMap.ago(b.days), "never")
        XCTAssertEqual(MasteryMap.ago(1), "yesterday")
        XCTAssertEqual(m.drill, ["A.1", "A.2"])
        XCTAssertEqual(MasteryMap.papersWords(a), "papers 60%")
        XCTAssertNil(MasteryMap.papersWords(b), "nothing tried in Paper 1")
        XCTAssertEqual(MasteryMap(try JSONValue.parse(#"{"id":"x","units":[],"drill":null}"#)).drill, [], "a subject without a drill")
        XCTAssertEqual(m.taught.map(\.code), ["3.1"])
    }
}
