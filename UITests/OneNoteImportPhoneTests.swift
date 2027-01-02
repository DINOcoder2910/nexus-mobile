// covers: Sources/Boards/OneNoteSheet.swift, Sources/Boards/OneNoteImporter.swift, Sources/Boards/OneNoteJob.swift, Sources/Common/TestHooks+OneNote.swift, Sources/Shell/ClassNotebooks.swift, Sources/Shell/SubjectPage.swift, NC/OneNoteWords.swift, Resources/Tools/onenote.html
import XCTest

/// Import from OneNote on the iPhone (OneNoteImportTests' twin, with its moves). Screenshots "onenote-phone-…".
final class OneNoteImportPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    func testImportANotebook() { app.oneNoteWholeWay(self, "onenote-phone", ["-NexusTestDark"], tag: "dark") }
    func testLightAndOneSection() { app.oneNoteOneSection(self, "onenote-phone") }
    func testStop() { app.oneNoteStop(self, "onenote-phone") }
}
