import XCTest
@testable import NexusCore

final class CmdClickTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testUsedOnce() {
        var c = CmdClick()
        XCTAssertFalse(c.take(at: t0), "nothing was clicked")
        c.press(command: true, at: t0)
        XCTAssertTrue(c.take(at: t0.addingTimeInterval(0.4)))
        XCTAssertFalse(c.take(at: t0.addingTimeInterval(0.5)), "a second page from the same click stays in its tab")
    }

    func testForgottenAfterThreeSeconds() {
        var c = CmdClick()
        c.press(command: true, at: t0)
        XCTAssertTrue(c.take(at: t0.addingTimeInterval(3)))
        c.press(command: true, at: t0)
        XCTAssertFalse(c.take(at: t0.addingTimeInterval(3.1)))
    }

    func testAPlainClickOrAKeyDropsIt() {
        var c = CmdClick()
        c.press(command: true, at: t0)
        c.press(command: false, at: t0.addingTimeInterval(1))
        XCTAssertFalse(c.take(at: t0.addingTimeInterval(1.1)))
        c.press(command: true, at: t0)
        c.clear()
        XCTAssertFalse(c.take(at: t0.addingTimeInterval(0.1)))
    }
}
