import XCTest
@testable import NexusCore

/// Study with friends read from a group's lines, as the laptop's msg/study.rs folds them.
final class StudyFoldTests: XCTestCase {
    func line(_ from: String, _ id: String, at: Double, _ m: String) -> JSONValue {
        .object([("id", .string(id)), ("from", .string(from)), ("at", .number(at)), ("m", try! JSONValue.parse(m))])
    }

    func testAStudyGroupItsTalliesAndItsSession() {
        let now: Double = 1_000_000
        let lines = [
            line("me", "a", at: 1, #"{"t":"meta","title":"IB grind"}"#),
            line("me", "b", at: 2, #"{"t":"studycfg","on":true,"goal":180}"#),
            line("kyra", "c", at: 3, #"{"t":"tally","day":"2026-12-07","ms":5700000,"week":"2026-12-07","wms":9000000,"month":"2026-12","mms":20000000}"#),
            line("kyra", "d", at: 1, #"{"t":"tally","day":"2026-12-06","ms":1,"week":"2026-11-30","wms":1,"month":"2026-12","mms":1}"#),
            line("me", "e", at: 4, #"{"t":"session","title":"Waves notes","mins":50,"until":4000000}"#),
            line("kyra", "f", at: 5, #"{"t":"rsvp","to":"e","on":true}"#),
        ]
        XCTAssertEqual(StudyFold.goal(lines), 180)
        XCTAssertNil(StudyFold.goal(Array(lines.prefix(1))))
        let t = StudyFold.tallies(lines)["kyra"]
        XCTAssertEqual(t?.ms, 5_700_000)
        XCTAssertEqual(StudyFold.spent(t, range: "day", today: "2026-12-07"), 5_700_000)
        XCTAssertEqual(StudyFold.spent(t, range: "week", today: "2026-12-09"), 9_000_000)
        XCTAssertEqual(StudyFold.spent(t, range: "day", today: "2026-12-08"), 0)
        XCTAssertEqual(StudyFold.monday("2026-12-13"), "2026-12-07")
        XCTAssertEqual(StudyFold.monday("2026-12-07"), "2026-12-07")
        let s = StudyFold.session(lines, now: now)
        XCTAssertEqual(s?.title, "Waves notes")
        XCTAssertEqual(s?.going, ["me", "kyra"])
        XCTAssertNil(StudyFold.session(lines, now: 5_000_000))
        let live = StudyFold.live(try! JSONValue.parse(#"{"t":"studying","live":{"what":"Chemistry · Redox","since":10}}"#), at: 20)
        XCTAssertEqual(live?.what, "Chemistry · Redox")
        XCTAssertNil(StudyFold.live(try! JSONValue.parse(#"{"t":"studying","live":null}"#), at: 20))
        XCTAssertEqual(StudyFold.live(StudyFold.liveBody(live), at: 20), live)
    }
}
