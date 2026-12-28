import XCTest
@testable import NexusCore

final class StudyUnitPlanTests: XCTestCase {
    private func units(_ s: [(String, String)]) -> [StudyUnits.Unit] {
        s.map { StudyUnits.Unit(code: $0.0, title: "T", status: $0.1, evidence: "", notes: "", sheets: []) }
    }

    func testTheUnitThePageShows() {
        let u = units([("A1", "partial"), ("A2", "done"), ("A3", "not-yet"), ("A4", "not-yet")])
        XCTAssertEqual(StudyUnitPlan.unit("A4", in: u)?.code, "A4")
        XCTAssertEqual(StudyUnitPlan.unit(nil, in: u)?.code, "A3", "the one after the last done")
        XCTAssertEqual(StudyUnitPlan.unit("gone", in: u)?.code, "A3", "a code no longer listed picks nothing")
        XCTAssertEqual(StudyUnitPlan.unit(nil, in: units([("A1", "partial"), ("A2", "done")]))?.code, "A1", "nothing after the last done: the first not done")
        XCTAssertEqual(StudyUnitPlan.unit(nil, in: units([("A1", "done"), ("A2", "done")]))?.code, "A1")
        XCTAssertNil(StudyUnitPlan.unit("A1", in: []))
    }

    func testTheLitCard() {
        XCTAssertEqual(StudyUnitPlan.lit([.learn, .practise, .remember], done: false), .learn)
        XCTAssertEqual(StudyUnitPlan.lit([.practise, .remember], done: false), .practise)
        XCTAssertEqual(StudyUnitPlan.lit([.remember], done: false), .remember)
        XCTAssertEqual(StudyUnitPlan.lit([.learn, .practise, .remember], done: true), .practise)
        XCTAssertEqual(StudyUnitPlan.lit([.learn, .remember], done: true), .remember)
        XCTAssertNil(StudyUnitPlan.lit([], done: false))
    }

    func testWhatStandsBesideWhat() {
        XCTAssertNil(StudyUnitPlan.unitsColumn(834), "an iPad held upright keeps the page")
        XCTAssertEqual(StudyUnitPlan.unitsColumn(1000), 270)
        XCTAssertEqual(StudyUnitPlan.unitsColumn(1366), 330)
        XCTAssertTrue(StudyUnitPlan.besides(700))
        XCTAssertFalse(StudyUnitPlan.besides(600))
    }
}
