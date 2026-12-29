import XCTest

extension XCUIApplication {
    /// Moves a page that is one ScrollView by a short held drag in its left margin, so it never starts on a slider or a button. (In the
    /// right one it took hold of the scroll bar once that stood there, which threw the page back to its top, and on the printer's page of
    /// a row's handle: run 52361651699. Only an iPad page at the window's own left edge, where the Drawer comes out, is moved at its right.)
    /// `bar`: the title of the page's navigation bar, which stays put and turns with the screen (never `app.coordinate`, docs/ci-lessons.md).
    func slidePage(_ bar: String, up: Bool = true) {
        let top = navigationBars[bar].firstMatch
        let right = UIDevice.current.userInterfaceIdiom == .pad && top.frame.minX < 40
        let edge = top.coordinate(withNormalizedOffset: CGVector(dx: right ? 1 : 0, dy: 1)), x: CGFloat = right ? -10 : 8
        if right { usleep(1_200_000) } // the scroll bar of the last slide goes first
        let room = windows.firstMatch.frame.maxY - top.frame.maxY
        let low = edge.withOffset(CGVector(dx: x, dy: room * 0.68)), high = edge.withOffset(CGVector(dx: x, dy: room * 0.3))
        (up ? low : high).press(forDuration: 0.05, thenDragTo: up ? high : low, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// Scrolls the page until the thing is clear of the bars at its top and foot: down first, then all the way back up.
    func bringIntoPage(_ e: XCUIElement, _ bar: String, _ why: String) {
        // (the iPhone's floating + stands over the tab bar, on most pages; without it only the bar is in the way, and a page that ends
        // there can't come higher)
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        let foot: CGFloat = !phone ? 60 : buttons["phone-add"].exists ? 150 : 90
        func clear() -> Bool {
            e.exists && e.isHittable && e.frame.minY > navigationBars[bar].firstMatch.frame.maxY && e.frame.maxY < windows.firstMatch.frame.maxY - foot
        }
        for up in [true, false] {
            for _ in 0..<12 {
                if clear() { return }
                slidePage(bar, up: up)
            }
        }
        XCTAssertTrue(clear(), "\(why): it stands at \(e.exists ? "\(e.frame)" : "nowhere"), hittable \(e.exists && e.isHittable), the window \(windows.firstMatch.frame)")
    }
}
