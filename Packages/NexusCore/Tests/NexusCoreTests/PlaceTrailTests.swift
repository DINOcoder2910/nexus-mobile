import XCTest
@testable import NexusCore

/// The way back from a screen (PlaceTrail): the swipe from the edge goes to the screen he was on before.
final class PlaceTrailTests: XCTestCase {
    typealias Trail = PlaceTrail<String, String>

    private func walked(_ spots: (String, [String])...) -> Trail {
        var t = Trail()
        for (b, p) in spots { t.moved(to: .init(base: b, path: p)) }
        return t
    }

    func testAPageOnTopIsTheSystemsOwnSwipe() {
        var t = walked(("today", []), ("today", ["task"]))
        XCTAssertFalse(t.jumped)
        t.moved(to: .init(base: "today", path: []))
        XCTAssertNil(t.before, "Back over the page left it on the trail")
    }

    func testFromGoToASubject() {
        // Go's tile opens the subject on another tab: back is Go, not that tab's own first page
        var t = walked(("go", []), ("subjects", ["physics"]))
        XCTAssertTrue(t.jumped)
        XCTAssertEqual(t.back(), .init(base: "go", path: []))
        XCTAssertFalse(t.jumped)
    }

    func testAnotherTabKeepsItsPages() {
        var t = walked(("subjects", []), ("subjects", ["physics"]), ("subjects", ["physics", "bank"]), ("today", []))
        XCTAssertTrue(t.jumped)
        XCTAssertEqual(t.back(), .init(base: "subjects", path: ["physics", "bank"]))
        XCTAssertFalse(t.jumped, "from there it is page by page again")
        t.moved(to: .init(base: "subjects", path: ["physics"]))
        t.moved(to: .init(base: "subjects", path: []))
        XCTAssertNil(t.before)
    }

    func testPagesOnAJumpedToPage() {
        var t = walked(("go", []), ("subjects", ["physics"]), ("subjects", ["physics", "bank"]))
        XCTAssertFalse(t.jumped)
        t.moved(to: .init(base: "subjects", path: ["physics"]))
        XCTAssertTrue(t.jumped)
        // the Back button instead: the tab's first page, and the swipe there still goes to Go
        t.moved(to: .init(base: "subjects", path: []))
        XCTAssertEqual(t.before, .init(base: "go", path: []))
        XCTAssertTrue(t.jumped)
    }

    func testSeveralPagesBackAtOnce() {
        let t = walked(("go", []), ("today", []), ("today", ["a"]), ("today", ["a", "b"]), ("today", []))
        XCTAssertEqual(t.past, [.init(base: "go", path: [])])
    }

    func testAnotherPageInThePlaceOfOne() {
        var t = walked(("subjects", ["physics"]), ("subjects", ["maths"]))
        XCTAssertTrue(t.jumped)
        XCTAssertEqual(t.back(), .init(base: "subjects", path: ["physics"]))
    }

    func testThereAndBackByTheTabs() {
        // Today, Calendar, Today by the tab bar: before Today was the Calendar
        var t = walked(("today", []), ("calendar", []), ("today", []))
        XCTAssertEqual(t.back()?.base, "calendar")
        XCTAssertEqual(t.back()?.base, "today")
        XCTAssertNil(t.back())
    }

    func testAPlacePickedOverOpenPages() {
        // the iPad's place changes a moment before its pages go: that moment isn't a screen he was on
        let t = walked(("today", ["physics"]), ("tasks", ["physics"]), ("tasks", []))
        XCTAssertEqual(t.past, [.init(base: "today", path: ["physics"])])
    }

    func testAClosedTabIsSkipped() {
        var t = walked(("one", []), ("two", []), ("one", []))
        t.keep { $0 != "two" }
        XCTAssertNil(t.before, "back would stay where he is")
        XCTAssertFalse(t.jumped)
    }

    func testItStaysShort() {
        var t = Trail()
        for i in 0..<200 { t.moved(to: .init(base: "\(i)", path: [])) }
        XCTAssertEqual(t.past.count, Trail.most)
        XCTAssertEqual(t.before?.base, "198")
    }
}
