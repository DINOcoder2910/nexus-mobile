import XCTest

extension XCUIApplication {
    /// Opens a section of an iPhone page that folds ("fold-next"), or its quiet line ("line-stage"), if it is shut. The iPad has
    /// neither, so there it does nothing.
    @discardableResult
    func unfold(_ id: String, timeout: TimeInterval = 8) -> Bool { turnFold(id, open: true, timeout: timeout) }

    @discardableResult
    func turnFold(_ id: String, open: Bool, timeout: TimeInterval = 8) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return true }
        let head = descendants(matching: .any)[id].firstMatch
        guard head.waitForExistence(timeout: timeout) else { return false }
        let want = open ? "Open" : "Closed"
        if head.value as? String == want { return true }
        slide(to: head)
        // (clear of the bar and the tabs under it, where isHittable is true and the press goes to the bar)
        if head.frame.minY < frame.height * 0.17 {
            let from = coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)))
        }
        head.tap()
        sleep(1)
        return head.value as? String == want
    }
}
