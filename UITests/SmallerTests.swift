// covers: Sources/Smaller/{SmallerSheet,SmallerJobs,SmallerWork,SmallerPicture,SmallerFilm}.swift, Sources/Screens/FilesView.swift, Sources/Intents/ShareInSheet.swift, NC/{Smaller,SmallerFlate,SmallerPdf}.swift
import XCTest
import UIKit

/// Make smaller: a file held in Files (a picture kept pixel for pixel, a PDF, a film under a size typed in), how far it is, the sizes
/// before and after, Undo, and one that is under the size already; then from Share to Nexus. `-NexusTestSmaller` makes the three files
/// at the top of Files. iPad here, iPhone in SmallerPhoneTests below; screenshots "smaller-…" / "phone-smaller-…".
class SmallerTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func shot(_ name: String) {
        let full = (Self.forPhone ? "phone-" : "") + "smaller-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func open(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
    }
    func openFiles() {
        open(["-NexusTestSmaller", "-NexusTestSlowToast"])
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today isn't up after the sample data")
        let go = app.tabBars.buttons["Go"]
        if Self.forPhone { go.tap() }
        let row = app.buttons["Files"].firstMatch
        var tries = 0
        while !(row.waitForExistence(timeout: 2) && row.isHittable) && tries < 8 {
            if Self.forPhone { if go.isSelected { app.swipeUp() } else { go.tap() } } else { app.collectionViews.firstMatch.swipeUp() }
            tries += 1
        }
        row.tap()
        XCTAssertTrue(app.navigationBars["Files"].waitForExistence(timeout: 10), "Files didn't open")
    }

    /// holds a file and opens Make smaller's own menu
    func hold(_ name: String) {
        let f = el("file-\(name)")
        var tries = 0
        // (folders come first: the files are further down)
        while !(f.waitForExistence(timeout: 2) && f.isHittable) && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(f.isHittable, "no \(name) in Files")
        f.press(forDuration: 1.2)
        let item = app.buttons["Make smaller"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10), "no Make smaller for \(name)")
        item.tap()
        XCTAssertTrue(app.buttons["Keep the quality"].firstMatch.waitForExistence(timeout: 10), "its ways didn't open")
    }
    /// a row of Files, scrolled to when it is below the fold (the list builds only the rows on screen)
    func listed(_ id: String) -> Bool {
        let f = el(id)
        var tries = 0
        while !f.waitForExistence(timeout: 3) && tries < 4 { app.swipeUp(); tries += 1 }
        return f.exists
    }
    /// waits for the end, and that a file was made
    func sums(_ what: String, _ timeout: TimeInterval) {
        let s = el("smaller-sums"), end = Date().addingTimeInterval(timeout)
        while Date() < end, !s.waitForExistence(timeout: 2) {
            let why = el("smaller-why")
            if why.exists { XCTFail("\(what) wasn't made smaller: \(why.label) [\(why.value as? String ?? "")]"); return }
        }
        XCTAssertTrue(s.exists, "\(what): no sizes before and after")
        XCTAssertTrue(s.label.contains("% smaller"), "the sizes: \(s.label)")
    }

    func testAPictureAndAPdfInFiles() {
        openFiles()
        hold("Lab shot.png")
        XCTAssertTrue(app.buttons["Under 16 MB (WhatsApp)"].firstMatch.exists, "no size for WhatsApp")
        shot("menu")
        app.buttons["Keep the quality"].firstMatch.tap()
        sums("the picture", 60)
        XCTAssertEqual(el("smaller-how").label, "Every pixel is the same.")
        shot("done")
        el("smaller-undo").tap()
        // (the film may have arrived meanwhile and pushed the picture below the fold: scroll to it first, where its copy stood too)
        XCTAssertTrue(listed("file-Lab shot.png"), "the picture itself went")
        XCTAssertTrue(el("file-Lab shot (smaller).png").waitForNonExistence(timeout: 10), "Undo didn't take the new file away")

        // it is under 5 MB already: it says so and makes nothing
        hold("Lab shot.png")
        app.buttons["Under 5 MB"].firstMatch.tap()
        let why = el("smaller-why")
        XCTAssertTrue(why.waitForExistence(timeout: 20), "it doesn't say why not")
        XCTAssertTrue(why.label.hasPrefix("It is already under 5 MB"), why.label)
        shot("already-under")
        el("smaller-done").tap()

        hold("Lab sheet.pdf")
        app.buttons["Keep the quality"].firstMatch.tap()
        sums("the PDF", 90)
        XCTAssertTrue(el("smaller-how").label.hasPrefix("Its words and pages are untouched"), el("smaller-how").label)
        shot("done-pdf")
        el("smaller-done").tap()
        XCTAssertTrue(listed("file-Lab sheet (smaller).pdf"), "the new file isn't beside the PDF")
        shot("beside")
    }

    /// a photo with an iPhone's HDR layer: made smaller only when the copy has the layer too (SmallerPicture says HDR otherwise)
    func testAnHdrPhotoKeepsItsLayer() {
        openFiles()
        hold("Lab photo.jpg")
        app.buttons["Keep the quality"].firstMatch.tap()
        sums("the HDR photo", 90)
        shot("done-photo")
        el("smaller-undo").tap()
        XCTAssertTrue(el("file-Lab photo (smaller).jpg").waitForNonExistence(timeout: 10), "Undo didn't take the new photo away")
    }

    func testAFilmUnderASize() {
        openFiles()
        // (the film is still being made when Files opens)
        let clip = el("file-Lab clip.mov")
        var tries = 0
        while !clip.waitForExistence(timeout: 10) && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(clip.exists, "the test's film wasn't made")
        hold("Lab clip.mov")
        app.buttons["Under a size…"].firstMatch.tap()
        let box = app.textFields["smaller-mb"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no box for the megabytes")
        box.tap()
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "2")
        shot("size")
        // (the keyboard covers the button: picking the way again puts it away. A swipe instead started on the keyboard's edge
        // and left the sheet moving under the tap, which then did nothing)
        app.tapBesidePad(el("smaller-size"))
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
        let go = el("smaller-go")
        if !go.isHittable { app.swipeUp() }
        go.tap()
        if el("smaller-bar").waitForExistence(timeout: 3) { shot("going") }
        sums("the film", 200)
        shot("done-film")
        el("smaller-undo").tap()
        XCTAssertTrue(el("file-Lab clip (smaller).mp4").waitForNonExistence(timeout: 10), "Undo didn't take the new film away")
    }

    func testFromShareToNexus() {
        open(["-NexusTestShareIn", "-NexusClaudeDemo"])
        let row = el("share-smaller")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no Make smaller for the shared picture")
        row.tap()
        XCTAssertTrue(el("smaller-go").waitForExistence(timeout: 10), "its box didn't open")
        shot("shared")
        el("smaller-go").tap()
        let end = Date().addingTimeInterval(40)
        while Date() < end, !el("smaller-share").exists, !el("smaller-why").exists { _ = el("smaller-share").waitForExistence(timeout: 1) }
        XCTAssertTrue(el("smaller-share").exists || el("smaller-why").exists, "it never ended")
        shot("shared-done")
        el("smaller-done").tap()
        XCTAssertTrue(el("share-smaller").waitForExistence(timeout: 10), "Share to Nexus went with the box")
        // (the last way to send it is under the sheet's edge on the iPad, and a list builds a row as it comes)
        var down = 0
        while !el("share-place").waitForExistence(timeout: 2) && down < 4 { app.swipeUp(); down += 1 }
        XCTAssertTrue(el("share-place").exists, "Share to Nexus came back without its places")
    }
}

final class SmallerPhoneTests: SmallerTests {
    override class var forPhone: Bool { true }
}
