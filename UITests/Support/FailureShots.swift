import XCTest

/// What the screen showed when a UI test failed, kept as "failure-<class>-<test>" ("failure-phone-…" on the iPhone). The bundle's
/// principal class (project.yml), so it watches every test. Xcode's own capture is off (project.yml): it filmed every test, on a
/// Mac with three cores, to keep the film of the few that failed.
@objc(FailureShots)
final class FailureShots: NSObject, XCTestObservation {
    private var busy = false

    override init() {
        super.init()
        XCTestObservationCenter.shared.addTestObserver(self)
        Self.launchQuietly()
    }

    /// Xcode has a tested app copy every log line to its stderr, and XCTest logs one for each element it reads: in Dec 2026 that was
    /// under two in three of the moments the app stood still on CI. Nobody reads those lines, so every launch goes without them
    /// (here, because tests make an XCUIApplication of their own in 180 places).
    private static func launchQuietly() {
        typealias Launch = @convention(c) (AnyObject, Selector) -> Void
        let name = NSSelectorFromString("launch")
        guard let method = class_getInstanceMethod(XCUIApplication.self, name) else { return }
        let launch = unsafeBitCast(method_getImplementation(method), to: Launch.self)
        let quiet: @convention(block) (XCUIApplication) -> Void = { app in
            MainActor.assumeIsolated {
                app.launchEnvironment["OS_ACTIVITY_DT_MODE"] = "NO"
                app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
            }
            launch(app, name)
        }
        method_setImplementation(method, imp_implementationWithBlock(quiet))
    }

    func testCase(_ testCase: XCTestCase, didRecord issue: XCTIssue) {
        // taking the picture can itself fail and record an issue
        guard !busy else { return }
        busy = true
        defer { busy = false }
        MainActor.assumeIsolated {
            let phone = UIDevice.current.userInterfaceIdiom == .phone
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            // "-[BankTests testSolving]" -> "BankTests-testSolving"
            let test = testCase.name.trimmingCharacters(in: CharacterSet(charactersIn: "-[]")).replacingOccurrences(of: " ", with: "-")
            a.name = "failure-" + (phone ? "phone-" : "") + test
            a.lifetime = .keepAlways
            testCase.add(a)
        }
    }
}
