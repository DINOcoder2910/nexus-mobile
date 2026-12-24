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

    func testTheHeadlineCountsToTheNextExam() {
        let placed = ExamRoad.placed(four)
        XCTAssertEqual(placed.map(\.id), ["d", "a", "b", "c"])
        let h = ExamRoad.headline(placed[0], today: today)
        XCTAssertEqual(h.count, "129")
        XCTAssertEqual(h.rest, "days to Spanish ab initio Paper 1, 1pm")
        XCTAssertTrue(h.isNumber)
        XCTAssertEqual(ExamRoad.headline(placed[0], today: "2027-04-29").count, "Tomorrow")
        let on = ExamRoad.headline(placed[0], today: "2027-04-30")
        XCTAssertEqual(on.count, "Today")
        XCTAssertEqual(on.rest, "Spanish ab initio Paper 1, 1pm")
    }

    func testTwoPapersOfADayGoByTime() {
        let s = [subject("chem", "Chemistry HL", [paper("a", "chem", "Chemistry HL", "2027-05-04", "13:00")]),
                 subject("eng", "English", [paper("b", "eng", "English", "2027-05-04", "09:00")])]
        let lights = ExamRoad.lights(ExamRoad.placed(s), today: today)
        XCTAssertEqual(lights.count, 1)
        XCTAssertEqual(lights[0].papers.map(\.id), ["b", "a"])
        XCTAssertEqual(ExamRoad.dayLabel("2027-05-04", lights[0].papers), "Tuesday 4 May, English Paper 1, Chemistry HL Paper 1")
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

    func testTheRoadRunsALittlePastTheLastExam() {
        XCTAssertEqual(ExamRoad.end(nil, today: today), "2027-06-22")
        // 141 days to the last: 7 more
        XCTAssertEqual(ExamRoad.end("2027-05-12", today: today), "2027-05-19")
        XCTAssertEqual(ExamRoad.end("2026-12-24", today: today), "2026-12-29", "never less than 5 days")
        let lights = ExamRoad.lights(ExamRoad.placed(four), today: today)
        XCTAssertEqual(lights.map(\.date), ["2027-04-30", "2027-05-04", "2027-05-06", "2027-05-12"])
        XCTAssertEqual(lights[0].x, 129.0 / 148.0, accuracy: 0.0001)
        XCTAssertEqual(lights[3].x, 141.0 / 148.0, accuracy: 0.0001)
        XCTAssertEqual(ExamRoad.lights([paper("a", "chem", "Chemistry HL", today)], today: today)[0].x, 0)
    }

    func testTheRoadsMonthNames() {
        XCTAssertEqual(ExamRoad.marks(last: "2027-05-12", today: today, width: 900).map { ExamRoad.monthShort($0.month) }, ["Jan", "Feb", "Mar", "Apr", "May"])
        // on the iPhone January would stand on "Today"
        XCTAssertEqual(ExamRoad.marks(last: "2027-05-12", today: today, width: 320).map { ExamRoad.monthShort($0.month) }, ["Feb", "Mar", "Apr", "May"])
        // ten months and more: every second one
        let far = ExamRoad.marks(last: "2027-11-20", today: today, width: 900)
        XCTAssertTrue(far.allSatisfy { $0.month % 2 == 0 })
        XCTAssertGreaterThan(far.count, 3)
    }

    func testTheShapeOfEachWidth() {
        XCTAssertEqual(ExamRoad.shape(width: 1154, phone: false).months, 3)
        XCTAssertEqual(ExamRoad.shape(width: 1006, phone: false).months, 3)
        XCTAssertEqual(ExamRoad.shape(width: 834, phone: false).months, 2)
        XCTAssertFalse(ExamRoad.shape(width: 1154, phone: false).stacked)
        XCTAssertTrue(ExamRoad.shape(width: 850, phone: false).stacked, "a name and its day don't fit one line beside two months")
        XCTAssertFalse(ExamRoad.shape(width: 361, phone: true).stacked)
        let narrow = ExamRoad.shape(width: 640, phone: false)
        XCTAssertEqual(narrow.months, 1)
        XCTAssertTrue(narrow.beside)
        for w in [343.0, 361, 408, 700, 812] {
            let s = ExamRoad.shape(width: w, phone: true)
            XCTAssertGreaterThanOrEqual(s.cell, 40, "a day on the iPhone at \(w)")
            XCTAssertEqual(s.beside, w >= 620)
        }
        XCTAssertEqual(ExamRoad.shape(width: 361, phone: true).months, 1)
    }
}
