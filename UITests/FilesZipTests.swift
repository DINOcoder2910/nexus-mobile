// covers: Sources/Screens/{FilesView,ZipView}.swift, NC/Zip.swift
import XCTest

/// A .zip in Files opens like a folder (the laptop's Files zip view): what it holds with sizes, Unpack here with Undo, and a tapped
/// file unpacks it and opens. Sample data plus "Past papers.zip" at the top of Files (`-NexusTestZip`). The screenshots
/// ("zip-…") are printed in the ui-check log. Skips itself on the iPhone (the same screen).
final class FilesZipTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestZip", "-NexusTestSlowToast"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.otherElements["today-list"].waitForExistence(timeout: 30), "Today isn't up after the sample data")
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func testAZipOpensLikeAFolderAndUnpacks() {
        let files = app.buttons["Files"].firstMatch
        var tries = 0
        while !(files.exists && files.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        XCTAssertTrue(files.exists, "no Files row")
        files.tap()
        let zip = app.descendants(matching: .any)["file-Past papers.zip"].firstMatch
        var down = 0
        while !(zip.waitForExistence(timeout: 3) && zip.isHittable) && down < 8 { app.swipeUp(); down += 1 }
        XCTAssertTrue(zip.exists, "Files doesn't list Past papers.zip")
        zip.tap()
        let row = app.descendants(matching: .any)["zip-row-2024 May/Paper 1.txt"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the zip doesn't show what it holds")
        XCTAssertFalse(app.descendants(matching: .any)["zip-row-__MACOSX"].exists, "Mac leftovers are shown")
        shot("zip-contents")
        app.buttons["zip-unpack"].firstMatch.tap()
        let undo = app.buttons["zip-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo after Unpack here")
        let folder = app.descendants(matching: .any)["file-Past papers"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10), "the unpacked folder isn't in Files")
        shot("zip-unpacked")
        undo.tap()
        XCTAssertTrue(folder.waitForNonExistence(timeout: 10), "Undo didn't take the folder away")
        // a tapped file unpacks the zip and opens (Files scrolled up to the unpacked folder: the zip is further down again)
        var back = 0
        while !(zip.waitForExistence(timeout: 2) && zip.isHittable) && back < 8 { app.swipeUp(); back += 1 }
        zip.tap()
        let readMe = app.descendants(matching: .any)["zip-row-read me.txt"].firstMatch
        XCTAssertTrue(readMe.waitForExistence(timeout: 10), "no read me.txt in the zip")
        readMe.tap()
        XCTAssertTrue(app.descendants(matching: .any)["file-Past papers"].firstMatch.waitForExistence(timeout: 10), "tapping a file didn't unpack it")
        shot("zip-opened-file")
    }
}
