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
        Self.swipeDownInside()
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
            MainActor.assumeIsolated { fillScreen(app) }
        }
        method_setImplementation(method, imp_implementationWithBlock(quiet))
    }

    /// On iPadOS 26 a drag that starts at a window's top makes the app a small floating window, and it stays one for every test after
    /// (Dec 22 2026: 9 tests in a row failed in it). A double tap on its top gives it the whole screen back, and makes a window that
    /// has the whole screen a small one: so only a window that has settled is tapped, and it is looked at again afterwards (Dec 24: a
    /// slow first launch was measured while its window still grew, the tap shrank it and 13 tests failed).
    @MainActor private static func fillScreen(_ app: XCUIApplication) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let window = app.windows.firstMatch
        guard window.exists else { return }
        for _ in 0..<3 {
            let now = settled(window)
            guard now > 0, now < wholeScreen - 40 else { return }
            print("UISTEP \(Date().timeIntervalSince1970) small-window \(now) of \(wholeScreen)")
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10)).doubleTap()
            sleep(1)
        }
    }

    /// The screen's longer side, off a picture of it: `UIScreen.main` in the tests' own app follows that app's window, which can be small too.
    @MainActor private static let wholeScreen: CGFloat = {
        let size = XCUIScreen.main.screenshot().image.size
        return max(size.width, size.height)
    }()

    /// The window's longer side once two looks in a row agree; 0 when it never stands still.
    @MainActor private static func settled(_ window: XCUIElement) -> CGFloat {
        var last: CGFloat = -1
        for _ in 0..<20 {
            let f = window.frame
            let side = max(f.width, f.height)
            if side > 0, side.isFinite, side == last { return side }
            last = side
            usleep(300_000)
        }
        return 0
    }

    /// `app.swipeDown()` on the iPad, from well inside the window, so that it scrolls and never takes hold of the window (above).
    private static func swipeDownInside() {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        func drag(_ app: XCUIApplication, _ velocity: XCUIGestureVelocity) {
            MainActor.assumeIsolated {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                from.press(forDuration: 0.02, thenDragTo: to, withVelocity: velocity, thenHoldForDuration: 0)
            }
        }
        let plain: @convention(block) (XCUIApplication) -> Void = { drag($0, .default) }
        let paced: @convention(block) (XCUIApplication, CGFloat) -> Void = { drag($0, XCUIGestureVelocity(rawValue: $1)) }
        class_addMethod(XCUIApplication.self, NSSelectorFromString("swipeDown"), imp_implementationWithBlock(plain), "v@:")
        class_addMethod(XCUIApplication.self, NSSelectorFromString("swipeDownWithVelocity:"), imp_implementationWithBlock(paced), "v@:d")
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
