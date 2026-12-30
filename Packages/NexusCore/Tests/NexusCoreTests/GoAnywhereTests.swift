import XCTest
@testable import NexusCore

/// The one box's rules, the same as the laptop's Ctrl K (nexus desktop/src/shell/Palette.tsx).
final class GoAnywhereTests: XCTestCase {
    func testScoreLikeTheLaptop() {
        // a word at the label's start beats one at a word's start, which beats one inside a word
        XCTAssertGreaterThan(GoAnywhere.score("chem", "Chemistry"), GoAnywhere.score("chem", "Organic chemistry"))
        XCTAssertGreaterThan(GoAnywhere.score("chem", "Organic chemistry"), GoAnywhere.score("chem", "Biochemistry"))
        // every word must be there
        XCTAssertEqual(GoAnywhere.score("chem bank", "Chemistry"), -1)
        XCTAssertGreaterThan(GoAnywhere.score("chem bank", "Chemistry › Question bank"), 0)
        // the laptop's numbers: 30 - 0 - 9 letters * 0.01
        XCTAssertEqual(GoAnywhere.score("chem", "Chemistry"), 29.91, accuracy: 0.0001)
        // after " · ", "/" or "-" counts as a word's start
        XCTAssertEqual(GoAnywhere.score("bank", "Chem·bank"), 20 - 0.5 - 0.09, accuracy: 0.0001)
        // nothing typed matches everything, the shorter first
        XCTAssertGreaterThan(GoAnywhere.score("", "Today"), GoAnywhere.score("", "Planner"))
    }

    func testBestKeepsOrderOnTies() {
        let xs = ["Physics", "Planner", "Physics notes", "Today"]
        XCTAssertEqual(GoAnywhere.best(xs, "ph", limit: 5) { $0 }, ["Physics", "Physics notes"])
        XCTAssertEqual(GoAnywhere.best(xs, "p", limit: 1) { $0 }, ["Physics"])
        XCTAssertEqual(GoAnywhere.best(["Ab", "Ab"], "a", limit: 2) { $0 }, ["Ab", "Ab"])
    }

    func testVerbs() {
        XCTAssertEqual(GoAnywhere.verb("+ buy milk").verb, .capture)
        XCTAssertEqual(GoAnywhere.verb("+ buy milk").words, "buy milk")
        XCTAssertEqual(GoAnywhere.verb("?what is enthalpy").verb, .ask)
        XCTAssertEqual(GoAnywhere.verb("?what is enthalpy").words, "what is enthalpy")
        XCTAssertEqual(GoAnywhere.verb("  chem  ").verb, .none)
        XCTAssertEqual(GoAnywhere.verb("  chem  ").words, "chem")
    }

    func testDays() {
        let today = "2026-12-05" // a Saturday
        for s in ["fri", "next tuesday", "15 dec", "dec 15", "in 3 days", "12/1", "2026-12-15", "tomorrow", "Next Week"] {
            XCTAssertTrue(GoAnywhere.looksLikeDay(s), s)
        }
        for s in ["chemistry", "+ fri", "maths by fri", ""] {
            XCTAssertFalse(GoAnywhere.looksLikeDay(s), s)
        }
        XCTAssertEqual(GoAnywhere.day("2026-12-15", today: today), "2026-12-15")
        XCTAssertEqual(GoAnywhere.day("25/12", today: today), "2026-12-25")
        // day/month already gone this year is next year's
        XCTAssertEqual(GoAnywhere.day("1/12", today: today), "2027-12-01")
        XCTAssertEqual(GoAnywhere.day("1/12/26", today: today), "2026-12-01")
        XCTAssertEqual(GoAnywhere.day("12/25", today: today), nil)
        XCTAssertEqual(GoAnywhere.day("tomorrow", today: today), "2026-12-06")
        XCTAssertEqual(GoAnywhere.day("fri", today: today), "2026-12-11")
        XCTAssertEqual(GoAnywhere.day("chemistry", today: today), nil)
        XCTAssertEqual(GoAnywhere.dayTitle("2026-12-11", today: today), "Fri 11 Dec")
        XCTAssertEqual(GoAnywhere.dayTitle("2027-01-04", today: today), "Mon 4 Jan 2027")
    }

    func testGuideHits() {
        let guide: [(section: String, text: String)] = [
            (section: "Tasks", text: "Add a task with **+**, typed the way the laptop reads it."),
            (section: "Boards", text: "A board is an endless page. **Search boards** finds handwriting and typed words."),
            (section: "Calendar", text: "The Calendar shows your calendars; double-tap an empty time for a new event and search boards later."),
        ]
        let hits = GoAnywhere.guideHits("search boards", in: guide)
        XCTAssertEqual(hits.map(\.section), ["Boards", "Calendar"])
        XCTAssertEqual(hits[0].text, "A board is an endless page. Search boards finds handwriting and typed words.")
        XCTAssertTrue(GoAnywhere.guideHits("a", in: guide).isEmpty)
        XCTAssertTrue(GoAnywhere.guideHits("nothing here", in: guide).isEmpty)
        // a long paragraph is cut around the words
        let long = String(repeating: "word ", count: 40) + "the needle sits here " + String(repeating: "more ", count: 40)
        let cut = GoAnywhere.guideHits("needle", in: [(section: "Long", text: long)])[0].text
        XCTAssertTrue(cut.hasPrefix("…") && cut.hasSuffix("…") && cut.contains("needle"), cut)
    }

    func testFeaturesOfTheListByName() {
        let list: [GoAnywhere.Named] = [
            .init(id: "small", name: "Small tools in Alt+Space", place: "Alt+Space, then qr"),
            .init(id: "smaller", name: "Make smaller", place: "Hold a file in Files › Make smaller"),
            .init(id: "record", name: "Record your screen, your face and your voice", place: "Studio › Video"),
            .init(id: "forms", name: "Fillable forms in Nexus PDF", place: "Nexus PDF: the Form button"),
        ]
        let a = GoAnywhere.featuresNamed("make smaller", in: list)
        XCTAssertEqual(a.hits.map(\.id), ["smaller"])
        XCTAssertTrue(a.sure)
        XCTAssertEqual(GoAnywhere.featuresNamed("new form", in: list).hits.map(\.id), ["forms"])
        XCTAssertEqual(GoAnywhere.featuresNamed("screen recorder", in: list).hits.map(\.id), ["record"], "without its ending")
        XCTAssertFalse(GoAnywhere.featuresNamed("forms", in: list).sure, "one word leaves his own things first")
        XCTAssertTrue(GoAnywhere.featuresNamed("redox", in: list).hits.isEmpty)
        XCTAssertTrue(GoAnywhere.featuresNamed("to", in: list).hits.isEmpty)
    }

    func testFeaturesByName() {
        XCTAssertEqual(GoAnywhere.feature("capture"), .capture)
        XCTAssertEqual(GoAnywhere.feature("Capt"), .capture)
        XCTAssertEqual(GoAnywhere.feature("task"), .tasks)
        XCTAssertEqual(GoAnywhere.feature("focus"), .timer)
        XCTAssertEqual(GoAnywhere.feature("today"), .today)
        XCTAssertEqual(GoAnywhere.feature("idea"), .ideas)
        XCTAssertEqual(GoAnywhere.feature("settings"), .settings)
        XCTAssertEqual(GoAnywhere.feature("prefs"), .settings)
        XCTAssertNil(GoAnywhere.feature("c"))
        XCTAssertNil(GoAnywhere.feature("chemistry"))
    }

    func testTimerWords() {
        XCTAssertEqual(GoAnywhere.readTimer("physics 25m").goal, 25)
        XCTAssertEqual(GoAnywhere.readTimer("physics 25m").words, "physics")
        XCTAssertEqual(GoAnywhere.readTimer("25 min essay").goal, 25)
        XCTAssertEqual(GoAnywhere.readTimer("25 min essay").words, "essay")
        XCTAssertEqual(GoAnywhere.readTimer("essay 1h").goal, 60)
        XCTAssertEqual(GoAnywhere.readTimer("1.5h").goal, 90)
        XCTAssertNil(GoAnywhere.readTimer("read chapter").goal)
        XCTAssertEqual(GoAnywhere.readTimer("read chapter").words, "read chapter")
        XCTAssertNil(GoAnywhere.readTimer("900m").goal)
    }
}
