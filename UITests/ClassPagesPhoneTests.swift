// covers: Sources/Shell/{ClassPages,ClassNotebooks,ClassFiles,SubjectPage}.swift, Sources/Screens/FilesView.swift, NC/ClassFolder.swift
import XCTest

/// A class's Notebooks and Files as redrawn on the iPhone (ClassPagesTests' twin): the choices in a menu over the tiles, two across.
/// Screenshots "class-pages-phone-…".
final class ClassPagesPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ part: String, _ more: [String] = []) {
        // (a folder of its own: files other tests made are newer and stood over these, further down than a lazy grid builds)
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestClassPages"] + more)
        let tab = app.buttons[part].firstMatch
        XCTAssertTrue(app.goStraight(to: "subject", until: tab), "the class didn't open")
        // (the Tasks tab says how many are left: "Tasks 5")
        if !tab.isHittable { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tasks'")).firstMatch.swipeLeft() }
        tab.tap()
        // (any file: the sample's own are written as it opens, newer than Mock paper, which a lazy grid then hasn't built yet)
        let sign = part == "Files" ? app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'class-file-'")).firstMatch
            : app.el("page-Titration notes")
        XCTAssertTrue(sign.waitForExistence(timeout: 20), "\(part) has no tiles")
        sleep(1)
    }

    func testNotebooks() {
        open("Notebooks", ["-NexusTestDark"])
        for id in ["class-choose", "class-find", "class-new-page"] { XCTAssertTrue(app.el(id).isHittable, "no \(id)") }
        let a = app.el("page-Titration notes").frame, b = app.el("page-Buffers").frame
        XCTAssertEqual(a.minY, b.minY, accuracy: 2, "the first two don't stand on one line")
        tableShot("class-pages-phone-notebooks-dark")
        app.el("class-choose").tap()
        let loose = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Loose pages'")).firstMatch
        XCTAssertTrue(loose.waitForExistence(timeout: 5), "the menu has no Loose pages")
        tableShot("class-pages-phone-choices-dark")
        loose.tap()
        XCTAssertTrue(app.el("page-Loose page").waitForExistence(timeout: 5), "Loose pages has no loose page")
    }

    func testFiles() {
        open("Files", ["-NexusTestDark"])
        XCTAssertTrue(app.el("class-bring-in").isHittable, "no way to bring a file in")
        tableShot("class-pages-phone-files-dark")
        app.el("class-choose").tap()
        let browse = app.buttons["Browse folders"].firstMatch
        XCTAssertTrue(browse.waitForExistence(timeout: 5), "the menu has no Browse folders")
        browse.tap()
        XCTAssertTrue(app.el("file-Papers").waitForExistence(timeout: 10), "Browse folders didn't open the class's folder")
    }

    func testCompactAndLight() {
        open("Notebooks", ["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("class-pages-phone-notebooks-compact")
        app.terminate()
        open("Files")
        tableShot("class-pages-phone-files-light")
    }
}
