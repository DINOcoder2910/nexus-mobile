import XCTest

/// The Browser's controls on both devices: the iPad has them in its bar, the iPhone behind ⋯ and its address (Dec 29 2026).
extension XCUIApplication {
    private var onPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private func part(_ id: String) -> XCUIElement { descendants(matching: .any).matching(identifier: id).firstMatch }

    /// A control of the Browser, ready to tap: on the iPhone its ⋯ is opened first (a tap on the item closes it again).
    func browserTool(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = part(id)
        guard onPhone, !e.exists else { return e }
        let more = part("browser-menu"), small = part("browser-mini")
        if !more.waitForExistence(timeout: 10), small.exists { small.tap() }
        XCTAssertTrue(more.waitForExistence(timeout: 5), "no ⋯ in the Browser's bar", file: file, line: line)
        more.tap()
        XCTAssertTrue(e.waitForExistence(timeout: 5), "no \(id) in ⋯", file: file, line: line)
        return e
    }

    /// Puts the iPhone's open menu away.
    func closeBrowserMenu() {
        guard onPhone else { return }
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        _ = part("browser-leave").waitForNonExistence(timeout: 3)
    }

    /// Types in the Browser's address, and goes there with "\n". The iPhone's address opens a box over the keyboard, all of it picked.
    func typeAddress(_ words: String, file: StaticString = #filePath, line: UInt = #line) {
        let address = part("browser-address")
        XCTAssertTrue(address.waitForExistence(timeout: 15), "no address bar", file: file, line: line)
        address.tap()
        let box = textFields["browser-address"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "the address can't be typed in", file: file, line: line)
        if onPhone {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: box)
            _ = XCTWaiter().wait(for: [ready], timeout: 5)
        }
        box.typeText(words)
    }

    /// Out of the iPhone's Browser, whose page has no tab bar.
    func leaveBrowser() {
        guard onPhone, part("browser-menu").exists else { return }
        browserTool("browser-leave").tap()
        _ = tabBars.firstMatch.waitForExistence(timeout: 5)
    }
}
