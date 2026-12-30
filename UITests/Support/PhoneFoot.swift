import XCTest

extension XCUIApplication {
    /// The iPhone's tab bar shrinks on the way down (iOS 26), and then has only the tab that shows: a little way up brings it back.
    func footBack() {
        var tries = 0
        while tabBars.firstMatch.exists && !tabBars.buttons["Go"].isHittable && tries < 3 { swipeDown(velocity: .slow); tries += 1 }
    }

    /// The Calendar's all-day things and projects on the iPhone stand behind one line: opened if it is there and shut.
    func openAllDayLine() {
        let line = descendants(matching: .any).matching(identifier: "line-allday").firstMatch
        if line.waitForExistence(timeout: 3), line.value as? String == "Closed" { line.tap(); sleep(1) }
    }
}
