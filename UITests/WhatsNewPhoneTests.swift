// covers: Sources/Screens/{WhatsNewView,G14PartsRows}.swift
import XCTest

/// What's new on the iPhone (train 9: the phone step runs only …PhoneTests classes, so WhatsNewTests' iPhone test never ran):
/// after an update More has the What's new row; it opens the page, New since your last update on top, and goes once seen.
final class WhatsNewPhoneTests: WhatsNewTests {
    func testWhatsNewPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        launch()
        let more = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 30), "no Go tab")
        sleep(1)
        more.tap()
        openFromRow("phone-whatsnew-")
    }
}
