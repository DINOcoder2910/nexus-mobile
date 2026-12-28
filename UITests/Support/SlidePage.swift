import XCTest

extension XCUIApplication {
    /// Moves a page that is one ScrollView by a short held drag in its right margin, so it never starts on a slider or a button.
    /// `bar`: the title of the page's navigation bar, which stays put and turns with the screen (never `app.coordinate`, docs/ci-lessons.md).
    func slidePage(_ bar: String, up: Bool = true) {
        let top = navigationBars[bar].firstMatch
        let edge = top.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
        let room = windows.firstMatch.frame.maxY - top.frame.maxY
        let low = edge.withOffset(CGVector(dx: -10, dy: room * 0.68)), high = edge.withOffset(CGVector(dx: -10, dy: room * 0.3))
        (up ? low : high).press(forDuration: 0.05, thenDragTo: up ? high : low, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// Scrolls the page until the thing is clear of the bars at its top and foot: down first, then all the way back up.
    /// `byPlace`: goes by where it stands alone, for a thing `isHittable` never says yes to (Smart home's printer); press it with `pressPlace`.
    func bringIntoPage(_ e: XCUIElement, _ bar: String, _ why: String, byPlace: Bool = false) {
        // (the iPhone's floating + stands over the tab bar, on most pages; without it only the bar is in the way, and a page that ends
        // there can't come higher)
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        let foot: CGFloat = !phone ? 60 : buttons["phone-add"].exists ? 150 : 90
        func clear() -> Bool {
            e.exists && (byPlace || e.isHittable) && e.frame.minY > navigationBars[bar].firstMatch.frame.maxY && e.frame.maxY < windows.firstMatch.frame.maxY - foot
        }
        for up in [true, false] {
            for _ in 0..<12 {
                if clear() { return }
                slidePage(bar, up: up)
            }
        }
        XCTAssertTrue(clear(), "\(why): it stands at \(e.exists ? "\(e.frame)" : "nowhere"), hittable \(e.exists && e.isHittable), the window \(windows.firstMatch.frame)")
    }

    /// A finger on the middle of the thing, wherever it stands: what lies over it takes the press, as it would his.
    func pressPlace(_ e: XCUIElement) {
        let f = e.frame, w = windows.firstMatch
        w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX - w.frame.minX, dy: f.midY - w.frame.minY)).tap()
    }
}
