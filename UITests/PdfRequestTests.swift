// covers: Sources/Pdf/PdfRequests.swift, Sources/Pdf/PdfRequestViews.swift, Sources/Pdf/PdfRequestBoxes.swift, Resources/PdfEdit/**, Packages/NexusCore/Sources/NexusCore/PdfRequest.swift, Sources/Common/TestHooks+PdfRequest.swift
import XCTest
import UIKit

/// Send for others to sign on the iPad (this class) and the iPhone (PdfRequestPhoneTests), on -NexusTestPdfApp's worksheet with the
/// pretend mailbox: two people and their boxes, the email in the composer (left first: nothing went), sent by pressing Send, the
/// signed copy taken in, the next person's email, and the finished PDF. "pdf-ask-…" / "phone-pdf-ask-…" screenshots.
class PdfRequestTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPdfApp", "-NexusTestPdfRequest", "-NexusTestMail"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(app.buttons["pdf-more"].firstMatch.waitForExistence(timeout: 25), "Nexus PDF didn't open the worksheet")
        sleep(1)
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func press(_ id: String, _ seconds: TimeInterval = 15, _ why: String = "") {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: seconds), "no \(id) \(why)")
        b.tap()
    }

    func type(_ id: String, _ at: Int, _ words: String) {
        let f = app.textFields.matching(identifier: id).element(boundBy: at)
        XCTAssertTrue(f.waitForExistence(timeout: 8), "no \(id) \(at)")
        f.tap()
        f.typeText(words)
    }

    /// a point of the pages, from the layer's top left
    func page(_ x: CGFloat, _ y: CGFloat) {
        let p = app.otherElements["pdf-sign-page"].firstMatch
        XCTAssertTrue(p.waitForExistence(timeout: 10), "the boxes' layer isn't there")
        p.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
        sleep(1)
    }

    var boxes: Int { app.staticTexts.matching(identifier: "pdf-sign-box").count }

    /// the composer is open on this person, with the PDF on it
    func composer(_ to: String, _ words: String) {
        let line = app.textFields["mail-to"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 60), "the composer didn't open for \(to)")
        // who it goes to stands as a chip on the To line, not as the field's words
        let chip = app.buttons.matching(NSPredicate(format: "identifier == 'mail-to-chip' AND label CONTAINS %@", to)).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "no chip for \(to) on the To line")
        XCTAssertTrue((app.textFields["mail-subject-field"].firstMatch.value as? String ?? "").hasPrefix(words))
        sleep(1)
    }

    func testSendsForOthersToSign() {
        press("pdf-more")
        let tools = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-all-tools' OR label == 'All tools…'")).firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 8), "no All tools… in ⋯")
        tools.tap()
        XCTAssertTrue(app.buttons["pdf-all-ocr"].firstMatch.waitForExistence(timeout: 6), "All tools didn't open")
        sleep(1)
        let others = app.buttons["pdf-all-others"].firstMatch
        for _ in 0..<4 where !(others.exists && others.isHittable) { app.swipeUp() }
        others.tap()

        // who signs
        type("pdf-sign-name", 0, "Asha Rao")
        type("pdf-sign-email", 0, "asha@example.org")
        press("pdf-sign-add")
        type("pdf-sign-name", 1, "Daniel Kim")
        press("pdf-sign-next")
        XCTAssertTrue(app.staticTexts["pdf-sign-err"].firstMatch.waitForExistence(timeout: 5), "a person with no address went through")
        type("pdf-sign-email", 1, "daniel@example.org")
        shot("pdf-ask-people")
        press("pdf-sign-next")

        // their boxes
        XCTAssertTrue(app.buttons["pdf-sign-make"].firstMatch.waitForExistence(timeout: 60), "the boxes' bar didn't come")
        page(0.4, 0.3)
        XCTAssertEqual(boxes, 1)
        app.buttons.matching(identifier: "pdf-sign-chip").element(boundBy: 1).tap()
        page(0.4, 0.45)
        XCTAssertEqual(boxes, 2)
        shot("pdf-ask-boxes")
        press("pdf-sign-make")

        // the email is only opened: left, nothing went
        composer("asha@example.org", "Please sign")
        shot("pdf-ask-email")
        press("mail-cancel")
        press("Throw away")
        press("pdf-start-tab")
        let says = app.staticTexts.matching(identifier: "pdf-request-says")
        XCTAssertTrue(says.firstMatch.waitForExistence(timeout: 10), "the start page has no request")
        XCTAssertTrue(says.firstMatch.label.contains("not seen in your sent mail"), says.firstMatch.label)
        sleep(6)
        XCTAssertTrue(says.firstMatch.label.contains("not seen in your sent mail"), "it says sent, and nobody sent it")

        // he sends it; her signed copy comes back
        press("pdf-request-write")
        composer("asha@example.org", "Please sign")
        press("mail-send")
        let take = app.buttons["pdf-request-takein"].firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: 60), "her reply wasn't seen")
        shot("pdf-ask-waiting")
        take.tap()
        let verdict = app.staticTexts["pdf-request-verdict"].firstMatch
        XCTAssertTrue(verdict.waitForExistence(timeout: 90), "the copy wasn't looked at")
        shot("pdf-ask-look")
        XCTAssertTrue(verdict.label.contains("boxes are filled"), verdict.label)
        press("pdf-request-count")

        // the next one's email opens; his copy finishes it
        composer("daniel@example.org", "Please sign")
        press("mail-send")
        XCTAssertTrue(take.waitForExistence(timeout: 60), "his reply wasn't seen")
        take.tap()
        XCTAssertTrue(verdict.waitForExistence(timeout: 90), "his copy wasn't looked at")
        press("pdf-request-count")
        composer("asha@example.org", "Signed: ")
        shot("pdf-ask-finished-email")
        press("mail-cancel")
        press("Throw away")
        let line = app.staticTexts.matching(NSPredicate(format: "identifier == 'pdf-request-line' AND label BEGINSWITH 'Signed by everyone'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 15), "it isn't finished")
        shot("pdf-ask-finished")
    }
}

final class PdfRequestPhoneTests: PdfRequestTests {
    override class var forPhone: Bool { true }
}
