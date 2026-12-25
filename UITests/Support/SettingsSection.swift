import XCTest

extension XCUIApplication {
    /// Settings is open: opens one of its sections (NexusCore SettingsFind's key) from its groups. Beside the list on a wide iPad, a
    /// page of its own on the iPhone and in a narrow window.
    func openSettingsSection(_ key: String) {
        let row = buttons["settings-section-" + key].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "Settings lists no \(key)")
        let list = scrollViews["settings-parts"].firstMatch
        var n = 0
        // clear of the page's foot, where a bar or a floating button can lie over it
        while !(row.isHittable && row.frame.maxY < windows.firstMatch.frame.maxY - 90) && n < 10 {
            if list.exists { list.swipeUp(velocity: .slow) } else { swipeUp(velocity: .slow) }
            n += 1
        }
        row.tap()
        sleep(1)
    }
}
