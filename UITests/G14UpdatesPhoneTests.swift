// covers: Sources/Screens/{WhatsNewView,G14PartsRows}.swift, Sources/Common/TestHooks+G14Parts.swift, NC/G14Parts.swift
import XCTest

/// The G14 in What's new on the iPhone's width (the phone step runs only …PhoneTests classes), in dark and with large text too.
final class G14UpdatesPhoneTests: G14UpdatesTests {
    func testG14UpdatesPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        mixed("phone-g14parts-")
        current("phone-g14parts-")
        look("phone-g14parts-dark", ["-NexusTestDark"])
        look("phone-g14parts-large-text", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }
}
