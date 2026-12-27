import XCTest
@testable import NexusCore

/// Where the Writing view's outline goes at each width, and what is kept of his choice.
final class WritingLayoutTests: XCTestCase {
    func testWideFollowsTheSavedChoice() {
        XCTAssertEqual(WritingLayout(width: 1180, savedOpen: true).outline, .beside)
        XCTAssertEqual(WritingLayout(width: 1180, savedOpen: false).outline, .hidden)
        XCTAssertEqual(WritingLayout(width: 1000, savedOpen: true).outline, .beside)
        XCTAssertEqual(WritingLayout(width: 999, savedOpen: true).outline, .hidden)
    }

    func testWideToggleAndCloseChangeTheSavedChoice() {
        var l = WritingLayout(width: 1180, savedOpen: true)
        let beside = l.pageWidth
        l.close()
        XCTAssertEqual(l.outline, .hidden)
        XCTAssertFalse(l.savedOpen)
        XCTAssertGreaterThan(l.pageWidth, beside)
        l.toggle()
        XCTAssertEqual(l.outline, .beside)
        XCTAssertTrue(l.savedOpen)
        l.dismissFloating()
        XCTAssertEqual(l.outline, .beside, "choosing a row leaves the outline beside the page")
    }

    func testNarrowStartsClosedFloatsAndKeepsTheSavedChoice() {
        for saved in [true, false] {
            var l = WritingLayout(width: 590, savedOpen: saved)
            XCTAssertEqual(l.outline, .hidden)
            l.toggle()
            XCTAssertEqual(l.outline, .floating)
            l.dismissFloating()
            XCTAssertEqual(l.outline, .hidden)
            l.toggle()
            l.close()
            XCTAssertEqual(l.outline, .hidden)
            XCTAssertEqual(l.savedOpen, saved)
        }
    }

    func testResizing() {
        var l = WritingLayout(width: 1180, savedOpen: true)
        l.resize(to: 590)
        XCTAssertEqual(l.outline, .hidden, "open beside the page, it closes when the window gets narrow")
        l.toggle()
        l.resize(to: 700)
        XCTAssertEqual(l.outline, .floating, "narrow to narrow leaves it")
        l.resize(to: 1180)
        XCTAssertEqual(l.outline, .beside, "wide again: the saved choice")
        l.resize(to: 590)
        XCTAssertEqual(l.outline, .hidden)
        l = WritingLayout(width: 590, savedOpen: false)
        l.toggle()
        l.resize(to: 1180)
        XCTAssertEqual(l.outline, .hidden)
    }

    func testRoom() {
        XCTAssertEqual(WritingLayout(width: 1180, savedOpen: true).margin, 64)
        XCTAssertEqual(WritingLayout(width: 820, savedOpen: true).margin, 40)
        XCTAssertEqual(WritingLayout(width: 390, savedOpen: true).margin, 20)
        XCTAssertEqual(WritingLayout(width: 1180, savedOpen: true).panelWidth, 230)
        XCTAssertEqual(WritingLayout(width: 820, savedOpen: true).panelWidth, 280)
        XCTAssertEqual(WritingLayout(width: 320, savedOpen: true).panelWidth, 264)
        XCTAssertEqual(WritingLayout(width: 0, savedOpen: true).panelWidth, 0)
    }
}
