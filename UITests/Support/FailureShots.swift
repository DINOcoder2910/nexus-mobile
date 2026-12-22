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
    }

    /// Xcode has a tested app copy every log line to its stderr, and XCTest logs one for each element it reads: in Dec 2026 that was
    /// under two in three of the moments the app stood still on CI. Nobody reads those lines, so each test's `app` starts without them.
    func testCaseWillStart(_ testCase: XCTestCase) {
        MainActor.assumeIsolated {
            var level: Mirror? = Mirror(reflecting: testCase)
            while let m = level {
                for part in m.children {
                    guard let app = part.value as? XCUIApplication else { continue }
                    app.launchEnvironment["OS_ACTIVITY_DT_MODE"] = "NO"
                    app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
                }
                level = m.superclassMirror
            }
        }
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
