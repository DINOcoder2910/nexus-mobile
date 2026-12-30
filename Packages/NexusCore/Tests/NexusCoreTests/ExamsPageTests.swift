import XCTest
@testable import NexusCore

/// The Exams page's road and rows (the laptop's desktop/src/screens/exams/model.ts).
final class ExamsPageTests: XCTestCase {
    let today = "2026-12-28"
    typealias Pins = ExamRoadPins

    func look(_ width: Double = 1100, words: Double = 0, steps: Int = 4) -> Pins.Look { Pins.Look(width: width, steps: steps, under: 1, words: words) }
    func item(_ id: String, _ date: String, _ label: String = "Chemistry, paper 1") -> Pins.Item { Pins.Item(id: id, date: date, label: label) }

    // MARK: the road

    func testTheEmptyMonthsBeforeTheFirstExamAreSqueezed() {
        let items = [item("a", "2027-05-03"), item("b", "2027-05-13"), item("c", "2027-05-23")]
        let r = Pins.road(today: today, items, look())
        // room: 1100 - 40 - 24 - the widest name (18 letters)
        let room: Double = 1100 - 64 - (18 * 7.4 + 16)
        XCTAssertEqual(r.pins[0].x, 40 + room * 0.42, accuracy: 0.01)
        XCTAssertEqual(r.pins[2].x, 40 + room, accuracy: 0.01)
        XCTAssertEqual(r.pins[1].x, (r.pins[0].x + r.pins[2].x) / 2, accuracy: 0.01)
        XCTAssertEqual(r.glow, r.pins[1].x, accuracy: 0.01)
        XCTAssertEqual(r.days.map(\.text), ["3 May", "13 May", "23 May"])
        XCTAssertFalse(r.months.isEmpty)
        XCTAssertTrue(r.months.allSatisfy { $0.x < r.pins[0].x - 80 })
        // an exam that is near isn't pushed away
        let near = Pins.road(today: today, [item("a", "2027-01-07"), item("b", "2027-02-26")], look())
        XCTAssertEqual(near.pins[0].x, 40 + room / 6, accuracy: 0.01)
    }

    func testNamesGoUpAStepWhereTheyWouldTouch() {
        let r = Pins.road(today: today, [item("a", "2027-05-03"), item("b", "2027-05-04"), item("c", "2027-05-06"), item("d", "2027-05-20")], look())
        XCTAssertEqual(r.pins.map(\.level), [2, 1, 0, 0])
    }

    func testANameWithNoRoomIsLeftOut() {
        let days = ["2027-05-03", "2027-05-04", "2027-05-05", "2027-05-06"]
        let items = days.enumerated().map { item("\($0.offset)", $0.element) }
        let r = Pins.road(today: today, items, look(steps: 2))
        XCTAssertEqual(r.pins.count, 4, "its light stays")
        // the third has no step left; the first, clear of the last one's line, stands over what is under it
        XCTAssertEqual(r.pins[3].level, 0)
        XCTAssertEqual(r.pins[2].level, 1)
        XCTAssertNil(r.pins[1].level)
        // under the words at the left only one step fits
        let under = Pins.road(today: today, items, look(words: 2000))
        XCTAssertEqual(under.pins[3].level, 0)
        XCTAssertNil(under.pins[2].level)
    }

    func testNamesNeverTouch() {
        let days = ["2027-04-28", "2027-04-30", "2027-05-03", "2027-05-04", "2027-05-04", "2027-05-06", "2027-05-11", "2027-05-12", "2027-05-19"]
        let items = days.enumerated().map { item("\($0.offset)", $0.element) }
        for width in [340.0, 560, 834, 1100, 1400] {
            let l = look(width)
            let r = Pins.road(today: today, items, l)
            for (i, a) in r.pins.enumerated() {
                XCTAssertLessThanOrEqual(a.x, width - 24 + 0.01)
                guard let up = a.level else { continue }
                let end = a.x + Pins.nameWidth(items[i].label, l)
                XCTAssertLessThanOrEqual(end, width)
                for b in r.pins[(i + 1)...] where b.x < end { XCTAssertLessThan(b.level ?? -1, up, "\(width): \(i) touches one to its right") }
            }
        }
    }

    func testManyOnTheIPhoneStayOnTheRoad() {
        let items = (0..<24).map { item("\($0)", Days.add("2027-05-03", $0 / 3), "Maths") }
        let r = Pins.road(today: today, items, Pins.Look(width: 361, left: 20, steps: 1, under: 1, words: 0, widest: 130))
        let xs = r.pins.map(\.x)
        XCTAssertEqual(xs, xs.sorted())
        XCTAssertGreaterThanOrEqual(xs[0], 20)
        XCTAssertLessThanOrEqual(xs[23], 337.01)
        XCTAssertGreaterThan(r.pins.map(\.apart).min() ?? 0, 10)
    }

    func testAnEmptyRoadAndOneToday() {
        let none = Pins.road(today: today, [], look())
        XCTAssertTrue(none.pins.isEmpty)
        XCTAssertGreaterThan(none.months.count, 3)
        let now = Pins.road(today: today, [item("a", today)], look())
        XCTAssertEqual(now.pins[0].x, 40)
        XCTAssertTrue(now.days.isEmpty, "Today already says it")
    }

    // MARK: reading

    private func json(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }

    func testReadingWithAndWithoutTests() throws {
        let old = ExamsPage.read(try json(#"{"subjects":[{"id":"chem","name":"Chemistry HL","exam":{"id":"x","paper":"Paper 1","date":"2027-05-11","time":"13:30","days":134},"sat":[]}]}"#))
        XCTAssertEqual(old[0].exams.map(\.id), ["x"], "a core with only the next one")
        XCTAssertNil(ExamsPage.tests(old), "no tests key: no tab")
        let new = ExamsPage.read(try json(#"""
        {"subjects":[{"id":"chem","name":"Chemistry HL","exams":[],"tests":[{"id":"t2","title":"Unit quiz","date":"2027-01-10","time":null,"days":13}],
         "sat":[{"id":"s","paper":"Paper 1","date":"2026-12-01","felt":"okay","score":null,"note":"Ran short","hard":["R3.1"]}]},
         {"id":"econ","name":"Economics SL","exams":[],"tests":[{"id":"t1","title":"Trade test","date":"2027-01-05","time":"09:30","days":8}],"sat":[]}]}
        """#))
        XCTAssertEqual(ExamsPage.tests(new)?.map(\.id), ["t1", "t2"])
        XCTAssertEqual(ExamsPage.sat(new).first?.it.hard, ["R3.1"])
        XCTAssertEqual(ExamsPage.unplaced(new).map(\.id), ["econ"], "one sat and nothing to come waits for no day")
        let line = ExamsPage.satLine(ExamsPage.sat(new))
        XCTAssertEqual(line.count, "1 paper sat")
        XCTAssertEqual(line.how, "1 okay · 0 of 1 scored")
    }

    // MARK: words

    private func coming(_ papers: [(String, String, String)]) -> [ExamsPage.Of<ExamsPage.Exam>] {
        papers.enumerated().map { i, p in
            let s = ExamsPage.Subject(id: p.0, name: p.0, exams: [], tests: nil, sat: [], ready: nil, found: nil)
            return .init(subject: s, it: .init(id: "\(i)", paper: p.1, date: p.2, time: "09:00", days: Days.between(today, p.2)))
        }
    }

    func testTheWordsOnTheRoad() {
        let c = coming([("Maths AA HL", "Paper 1", "2027-05-03"), ("Maths AA HL", "Paper 2", "2027-05-04"), ("Spanish ab initio", "Paper 1", "2027-05-06")])
        XCTAssertEqual(ExamsPage.roadItems(c).map(\.label), ["Maths, paper 1", "Maths, paper 2", "Spanish"])
        XCTAssertEqual(ExamsPage.roadItems(c, short: true).map(\.label), ["Maths", "Maths", "Spanish"])
        let first = ExamsPage.firstWords(c, begun: true)
        XCTAssertEqual(first, "your next paper, Maths paper 1")
        let h = ExamsPage.headline(first, date: "2027-05-03", time: "09:00", days: 126)
        XCTAssertEqual(h.count, "126 days")
        XCTAssertEqual(h.rest, "to your next paper, Maths paper 1 on Monday 3 May")
        XCTAssertEqual(ExamsPage.headline(first, date: "2027-05-03", time: "09:00", days: 126, short: true).rest, "to Maths paper 1, Mon 3 May")
        XCTAssertEqual(ExamsPage.headline(first, date: "2027-05-03", time: "09:00", days: 1).rest, "Your next paper, Maths paper 1, 9am")
        XCTAssertEqual(ExamsPage.whenLine("2027-05-11", "13:30", days: 134), "Tuesday 11 May, 1:30pm, in 134 days")
    }

    func testMonths() {
        let m = ExamsPage.byMonth(["2027-05-03", "2027-05-04", "2027-06-01", "2028-05-02"], today: today) { $0 }
        XCTAssertEqual(m.map(\.name), ["May", "June", "May 2028"])
        XCTAssertEqual(m.map(\.rows.count), [2, 1, 1])
    }

    func testTheWeakestUnitIsLastAndTaughtOnesGoFirst() throws {
        let m = MasteryMap(try json(#"""
        {"id":"chem","units":[{"code":"1","title":"A","status":"done","score":0.9,"level":"strong"},{"code":"2","title":"B","status":"done","score":0.3,"level":"weak"},
         {"code":"3","title":"C","status":"todo","score":0.1,"level":"weak"},{"code":"4","title":"D","status":"done"}]}
        """#))
        XCTAssertEqual(ExamsPage.standing(m).map(\.code), ["1", "2"])
    }

    func testTheCalendarAlwaysHasSomethingReady() {
        let p = ExamRoad.Paper(id: "a", subject: "chem", subjectName: "Chemistry HL", paper: "Paper 1", date: "2027-05-11")
        let s = [ExamRoad.Subject(id: "chem", name: "Chemistry HL", papers: [p])]
        XCTAssertNil(ExamRoad.current(nil, s))
        XCTAssertEqual(ExamRoad.ready(nil, s), ExamRoad.Pick(subject: "chem", paper: "Paper 2"))
    }
}
