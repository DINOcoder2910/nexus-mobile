import XCTest
@testable import NexusCore

/// The road at the top of Exams, by the laptop's rules (nexus desktop/src/screens/ExamRoad.tsx).
final class ExamRoadTests: XCTestCase {
    let today = "2026-12-22"

    func paper(_ id: String, _ s: String, _ name: String, _ date: String, _ time: String? = nil, _ paper: String = "Paper 1") -> ExamRoad.Paper {
        ExamRoad.Paper(id: id, subject: s, subjectName: name, paper: paper, date: date, time: time)
    }

    func subject(_ id: String, _ name: String, _ papers: [ExamRoad.Paper] = [], found: ExamRoad.Found? = nil) -> ExamRoad.Subject {
        ExamRoad.Subject(id: id, name: name, papers: papers, found: found)
    }

    var four: [ExamRoad.Subject] {
        [subject("chem", "Chemistry HL", [paper("a", "chem", "Chemistry HL", "2027-05-04", "13:00")]),
         subject("eng", "English A essay", [paper("b", "eng", "English A essay", "2027-05-06", "13:00")]),
         subject("maths", "Maths AA HL", [paper("c", "maths", "Maths AA HL", "2027-05-12", "13:00")]),
         subject("spa", "Spanish ab initio", [paper("d", "spa", "Spanish ab initio", "2027-04-30", "13:00")])]
    }

    func testWhatIsReadyToPlace() {
        let bare = [subject("chem", "Chemistry HL", [paper("a", "chem", "Chemistry HL", "2027-05-04")]), subject("eng", "English")]
        XCTAssertEqual(ExamRoad.current(nil, bare), ExamRoad.Pick(subject: "eng", paper: "Paper 1"))
        let his = ExamRoad.Pick(subject: "chem", id: "a", paper: "Paper 1")
        XCTAssertEqual(ExamRoad.current(his, bare), his)
        XCTAssertEqual(ExamRoad.current(ExamRoad.Pick(subject: "gone", paper: "Paper 1"), bare)?.subject, "eng")
        XCTAssertNil(ExamRoad.current(nil, four), "every subject placed: nothing is picked")
        XCTAssertEqual(ExamRoad.fresh(bare[0]).paper, "Paper 2")
    }

    func testAFirstExamGoesOnItsDayAndTheNextSubjectIsPicked() {
        let s = [subject("chem", "Chemistry HL"), subject("eng", "English")]
        let p = ExamRoad.placing(ExamRoad.Pick(subject: "chem", paper: " ", time: "09:00"), on: "2027-05-04", today: today, s)
        XCTAssertEqual(p?.paper, "Paper 1")
        XCTAssertNil(p?.id)
        XCTAssertEqual(p?.new, false)
        XCTAssertEqual(p?.time, "09:00")
        XCTAssertNil(p?.was)
        XCTAssertEqual(p?.canTakeAway, true)
        XCTAssertEqual(p?.next, ExamRoad.Pick(subject: "eng", paper: "Paper 1"))
        XCTAssertEqual(p?.words, "Chemistry HL Paper 1 is on Tue 4 May")
        XCTAssertNil(ExamRoad.placing(ExamRoad.fresh(s[0]), on: "2026-12-21", today: today, s), "a day gone by can't be pressed")
        XCTAssertNotNil(ExamRoad.placing(ExamRoad.fresh(s[0]), on: today, today: today, s))
    }

    func testAnotherDayMovesThePickedExam() {
        let p = ExamRoad.placing(ExamRoad.Pick(four[0].papers[0]), on: "2027-05-05", today: today, four)
        XCTAssertEqual(p?.id, "a")
        XCTAssertEqual(p?.new, false)
        XCTAssertEqual(p?.was?.date, "2027-05-04")
        XCTAssertNil(p?.next)
        // the same paper by its name moves too, never a second Paper 1; the next number is a new one
        XCTAssertEqual(ExamRoad.placing(ExamRoad.Pick(subject: "chem", paper: "Paper 1"), on: "2027-05-05", today: today, four)?.id, "a")
        let more = ExamRoad.placing(ExamRoad.fresh(four[0]), on: "2027-05-05", today: today, four)
        XCTAssertNil(more?.id)
        XCTAssertEqual(more?.new, true)
        XCTAssertEqual(more?.paper, "Paper 2")
    }

    func testHisOwnExamTaskIsNeverTakenAwayByUndo() {
        let s = [subject("econ", "Economics HL", found: ExamRoad.Found(title: "Economics HL final exam", date: "2027-05-10"))]
        XCTAssertEqual(ExamRoad.placing(ExamRoad.fresh(s[0]), on: "2027-05-11", today: today, s)?.canTakeAway, false)
        XCTAssertEqual(ExamRoad.start(s, today: today), ExamRoad.monthOf("2027-05-01"))
    }

    func testTheMonths() {
        XCTAssertEqual(ExamRoad.start([subject("chem", "Chemistry HL")], today: today), ExamRoad.monthOf(today))
        XCTAssertEqual(ExamRoad.start(four, today: today), ExamRoad.monthOf("2027-04-01"))
        let may = ExamRoad.monthOf("2027-05-09")
        XCTAssertEqual(ExamRoad.firstOf(may), "2027-05-01")
        XCTAssertEqual(ExamRoad.firstOf(ExamRoad.monthOf("2026-12-22") + 1), "2027-01-01")
        XCTAssertEqual(ExamRoad.dayCount(may), 31)
        XCTAssertEqual(ExamRoad.dayCount(ExamRoad.monthOf("2028-02-01")), 29)
        XCTAssertEqual(ExamRoad.lead(may), 5, "1 May 2027 is a Saturday")
        let weeks = ExamRoad.weeks(may)
        XCTAssertEqual(weeks[0], [nil, nil, nil, nil, nil, "2027-05-01", "2027-05-02"])
        XCTAssertEqual(weeks[5][0], "2027-05-31")
        XCTAssertNil(weeks[5][1])
        XCTAssertEqual(ExamRoad.dayWords("2027-05-06"), "Thursday 6 May")
    }

    func testTheStripStartsAtThisMonthAndFollowsLateOnes() {
        let now = ExamRoad.monthOf(today)
        XCTAssertEqual(ExamRoad.strip(today: today, at: now, shown: 3).map { ExamRoad.monthShort($0) },
                       ["Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug"])
        XCTAssertEqual(ExamRoad.strip(today: today, at: now + 6, shown: 3).first, now)
        XCTAssertEqual(ExamRoad.strip(today: today, at: now + 7, shown: 3).first, now + 1)
        XCTAssertEqual(ExamRoad.clamp(now - 1, today: today), now)
    }
    func testTwoPapersOfADayGoByTime() {
        let s = [subject("chem", "Chemistry HL", [paper("a", "chem", "Chemistry HL", "2027-05-04", "13:00")]),
                 subject("eng", "English", [paper("b", "eng", "English", "2027-05-04", "09:00")])]
        let placed = ExamRoad.placed(s)
        XCTAssertEqual(placed.map(\.id), ["b", "a"])
        XCTAssertEqual(ExamRoad.dayLabel("2027-05-04", placed), "Tuesday 4 May, English Paper 1, Chemistry HL Paper 1")
        XCTAssertEqual(ExamRoad.placed(four).map(\.id), ["d", "a", "b", "c"])
    }
}
