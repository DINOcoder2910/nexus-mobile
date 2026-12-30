import XCTest
@testable import NexusCore

/// A class's Home: the band's words and blocks, what is coming, and its notes in order.
final class ClassCourseTests: XCTestCase {
    private func unit(_ code: String, _ title: String, _ status: String) -> StudyUnits.Unit {
        StudyUnits.Unit(code: code, title: title, status: status, evidence: "", notes: "", sheets: [])
    }
    private var chem: [StudyUnits.Unit] {
        [unit("S1.1", "Particles", "done"), unit("S1.2", "Atoms", "partial"), unit("R3.1", "Proton transfer", "done"),
         unit("R3.2", "Electron transfer", "partial"), unit("R3.3", "Electron sharing", "not-yet"), unit("R3.4", "Electron pairs", "not-yet")]
    }

    func testWhereHeIs() {
        let c = ClassCourse(chem)
        XCTAssertEqual(c.line, "You’re on R3.2, 2 of 6 units done")
        XCTAssertEqual(c.now?.title, "Electron transfer")
        XCTAssertEqual(c.next(lesson: nil), "R3.3 Electron sharing comes after it")
        XCTAssertEqual(c.next(lesson: "Oxidation states"), "Next lesson: Oxidation states")
        XCTAssertEqual(c.themes.map(\.name), ["Models of the particulate nature of matter", "What are the mechanisms of chemical change?"])
        XCTAssertEqual(c.themes[1].blocks.map(\.fill), [.full, .half, .empty, .empty])
        XCTAssertEqual(c.themes[1].blocks[1].spoken, "R3.2 Electron transfer, partly done, the unit you’re on")
        XCTAssertEqual(c.themes.map(\.now), [false, true])
    }

    func testAfterItSkipsWhatIsDone() {
        // the last unit done decides where he is; nothing after the last one
        let c = ClassCourse([unit("A.1", "One", "done"), unit("A.2", "Two", "not-yet")])
        XCTAssertEqual(c.now?.code, "A.2")
        XCTAssertNil(c.next(lesson: nil))
    }

    func testNothingDoneYetAndNoUnits() {
        let fresh = ClassCourse([unit("A.1", "One", "not-yet")])
        XCTAssertEqual(fresh.line, "0 of 1 unit done")
        XCTAssertNil(fresh.now)
        XCTAssertNil(fresh.next(lesson: "A lesson"))
        XCTAssertEqual(ClassCourse([]).total, 0)
        XCTAssertEqual(ClassCourse([]).plan(300, slim: true).rows, [])
        XCTAssertEqual(ClassCourse([]).plan(900, slim: false).rows, [])
    }

    func testOneUnitIsMarkedWhenTwoShareACode() {
        let c = ClassCourse([unit("A", "One", "done"), unit("B", "Two", "not-yet"), unit("B", "Three", "not-yet")])
        XCTAssertEqual(c.themes.flatMap(\.blocks).filter(\.now).map(\.title), ["Two"])
    }

    func testHowTheBlocksStand() {
        let counts = [5, 4, 2, 4, 3, 4]
        var units: [StudyUnits.Unit] = []
        for (i, n) in counts.enumerated() { for k in 1...n { units.append(unit("T\(i).\(k)", "x", "not-yet")) } }
        let c = ClassCourse(units)
        XCTAssertEqual(c.plan(1100, slim: false), .init(rows: [[0, 1, 2, 3, 4, 5]], single: true))
        let portrait = c.plan(700, slim: false)
        XCTAssertEqual(portrait.rows, [[0, 1, 2], [3, 4, 5]], "two rows before a block is too thin to press")
        XCTAssertTrue(portrait.single)
        let phone = c.plan(370, slim: true)
        XCTAssertEqual(phone.rows, [[0, 1], [2, 3], [4, 5]])
        XCTAssertFalse(phone.single, "on the iPhone the theme is pressed")
        // every row fits the width it was given
        for r in portrait.rows {
            let n = r.map { counts[$0] }
            let wide = ClassCourse.block(700, n) * CGFloat(n.reduce(0, +)) + CGFloat(n.reduce(0, +) - n.count) * 4 + CGFloat(n.count - 1) * 16
            XCTAssertEqual(wide, 700, accuracy: 0.01)
        }
    }

    func testAVeryLongCourse() {
        let c = ClassCourse((1...80).map { unit("G11.\($0)", "x", "not-yet") })
        XCTAssertEqual(c.plan(900, slim: false), .init(rows: [[0]], single: false))
        XCTAssertGreaterThanOrEqual(ClassCourse.block(370, [80]), 2)
    }

    func testWhatIsComing() throws {
        let v = try JSONValue.parse("""
        {"today":"2026-12-28","items":[
          {"day":"2026-12-22","time":"09:00","kind":"lesson","title":"Chemistry","recording":"recordings/a"},
          {"day":"2026-12-28","time":"10:00","kind":"recording","title":"Redox","path":"recordings/b"},
          {"day":"2026-12-28","time":"09:00","kind":"lesson","title":"Chemistry"},
          {"day":"2026-12-30","kind":"due","title":"Lab","id":"t1"},
          {"day":"2026-12-30","kind":"something-new","title":"?"}]}
        """)
        let a = try XCTUnwrap(ClassAhead(v, today: "2026-12-28"))
        XCTAssertEqual(a.ahead.map(\.title), ["Chemistry", "Lab"])
        XCTAssertEqual(a.ahead[1].task, "t1")
        XCTAssertEqual(a.gone.map(\.recording), ["recordings/a", "recordings/b"], "today's recording is behind him too")
        XCTAssertNil(ClassAhead(JSONValue.object([]), today: "2026-12-28"))
    }

    func testDayWords() {
        let days = ["2026-12-28", "2026-12-29", "2026-12-30", "2027-01-10", "2026-12-27", "2026-12-24", "2026-12-20"]
        XCTAssertEqual(days.map { ClassAhead.day($0, today: "2026-12-28") }, ["Today", "Tomorrow", "Wed", "10 Jan", "Yesterday", "Thu", "20 Dec"])
    }

    func testNotes() {
        let f = "classes/chem"
        let l = ClassNotes.list([f + "/log/2026-12-01 Lab.md", f + "/Redox revision.md", f + "/2026-12-20.md", f + "/notes.md", f + "/study/guide.md", f + "/a.pdf"],
                                folder: f, name: "Chemistry HL")
        XCTAssertEqual(l.map(\.title), ["Chemistry HL", "2026-12-20", "Lab", "Redox revision"])
        XCTAssertEqual(l.map(\.place), ["Class notes", "", "log", ""])
        XCTAssertEqual(l.map(\.day), [nil, "2026-12-20", "2026-12-01", nil])
        XCTAssertEqual(ClassNotes.new(" Acids: pH/pOH. ", today: "2026-12-28") { _ in false }.file, "2026-12-28 Acids pH pOH")
        let again = ClassNotes.new("", today: "2026-12-28") { $0 == "2026-12-28" }
        XCTAssertEqual(again.file, "2026-12-28 2")
        XCTAssertEqual(again.heading, "2026-12-28")
    }
}
