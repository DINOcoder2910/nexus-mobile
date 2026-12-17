// covers: Sources/Boards/SnipBar.swift, Sources/Sync/SnipArrival.swift, Sources/Boards/BoardExport.swift, NC/Snips.swift
import XCTest

/// Snip anything to a live board (Dec 15 2026; the laptop's Ctrl+Alt+S, backend snip.rs): a snip that comes from the laptop opens
/// by itself (SnipArrival), its scissors hold Share, Copy as picture, Move to and Sort it (SnipBar.swift), and Copy and Share
/// make a picture of the board. -NexusTestSnip writes the snip as the laptop does and hands its paths to SnipArrival. Shots "snip-…".
final class SnipTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    /// The sidebar floats over the board in landscape: put it away with the board bar's Sidebar button (as InkTidyTests).
    func hideSidebar() {
        let width = app.windows.firstMatch.frame.width
        for _ in 0..<4 {
            let close = app.buttons.matching(NSPredicate(format: "label == 'Close the board'")).allElementsBoundByIndex.first { $0.exists && $0.frame.width > 0 }
            guard let close, close.frame.minX > width * 0.1 else { return }
            let sides = app.buttons.matching(identifier: "Sidebar").allElementsBoundByIndex.filter { $0.exists }
            guard let side = sides.max(by: { $0.frame.minX < $1.frame.minX }) else { return }
            side.tap()
            sleep(2)
        }
    }

    /// A menu row by its words.
    func row(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    func testSnipFromTheLaptopOpensWithItsMenu() {
        app.launchArguments = ["-NexusTestSnip", "-NexusTestSlowToast", "-board.dark", "never"]
        app.launch()
        let snip = app.buttons["board-snip"].firstMatch
        XCTAssertTrue(snip.waitForExistence(timeout: 30), "the snip from the laptop didn't open by itself")
        sleep(2)
        hideSidebar()
        sleep(1)
        shot("snip-ipad-board")

        // the scissors: what to do with it
        snip.tap()
        XCTAssertTrue(row("Share").waitForExistence(timeout: 5), "no Share in the snip's menu")
        XCTAssertTrue(row("Copy as picture").exists, "no Copy as picture")
        XCTAssertTrue(row("Move to").exists, "no Move to")
        XCTAssertTrue(row("Sort it").exists, "no Sort it")
        shot("snip-ipad-menu")

        // Copy as picture: the board's picture onto the pasteboard
        row("Copy as picture").tap()
        let toast = app.descendants(matching: .any)["board-toast"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 10), "no note after Copy")
        XCTAssertTrue(toast.label.hasPrefix("Copied as a picture"), "the note says \(toast.label)")

        // Share: the system's sheet with the picture
        snip.tap()
        XCTAssertTrue(row("Share").waitForExistence(timeout: 5))
        row("Share").tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10) || app.buttons["Copy"].firstMatch.waitForExistence(timeout: 5), "the share sheet didn't open")
        sleep(1)
        shot("snip-ipad-share")
    }
}
