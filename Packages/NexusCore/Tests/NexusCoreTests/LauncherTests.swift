import XCTest
@testable import NexusCore

/// Go, the iPhone's launch grid: hiding tiles and the widget's links.
final class LauncherTests: XCTestCase {
    func testHideAndShowTiles() {
        XCTAssertEqual(Launcher.hidden(""), [])
        XCTAssertEqual(Launcher.hidden(" exams, files ,"), ["exams", "files"])
        let one = Launcher.toggled("", "files")
        XCTAssertEqual(one, "files")
        let two = Launcher.toggled(one, "exams")
        XCTAssertEqual(two, "exams,files")
        XCTAssertEqual(Launcher.toggled(two, "files"), "exams")
        XCTAssertEqual(Launcher.shown(["today", "exams", "files", "mail"], hidden: two), ["today", "mail"])
        // every place shows by default, in the grid's order
        XCTAssertEqual(Launcher.shown(Launcher.places, hidden: ""), Launcher.places)
        XCTAssertEqual(Set(Launcher.places).count, Launcher.places.count, "a place twice")
    }

    func testLinks() {
        XCTAssertEqual(Launcher.link("go"), .launcher)
        XCTAssertEqual(Launcher.link("capture"), .capture)
        XCTAssertEqual(Launcher.link("add"), .task)
        XCTAssertEqual(Launcher.link("say"), .sayIt)
        XCTAssertEqual(Launcher.link("search"), .search)
        XCTAssertEqual(Launcher.link("Study"), .place("study"))
        XCTAssertEqual(Launcher.link("exams"), .place("exams"))
        XCTAssertEqual(Launcher.link("studywalk"), .place("studywalk"))
        // learn needs a subject, and unknown hosts are left to the app's other links
        XCTAssertNil(Launcher.link("learn"))
        XCTAssertNil(Launcher.link("board"))
    }
}
