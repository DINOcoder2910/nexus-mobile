import XCTest

extension XCUIApplication {
    /// The iPhone's tab bar goes on the way down (Sources/Kit/PhonePage.swift, PhoneFootState), and a round button stands in for it.
    func footBack() {
        let back = buttons["phone-tabs-back"].firstMatch
        if back.exists { back.tap(); _ = tabBars.buttons["Go"].waitForExistence(timeout: 5); sleep(1) }
    }

    /// The page's name in the iPhone's bar is there whole, not cut to "…" (some 20 points wide). `ids`: the name's own and its button's,
    /// which may be all a test can see of it. `atLeast`: how wide; from the number of its letters unless said.
    func nameIsWhole(_ ids: String..., atLeast: CGFloat? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let found = ids.map { descendants(matching: .any).matching(identifier: $0).firstMatch }
        XCTAssertTrue(found[0].waitForExistence(timeout: 5) || found.contains { $0.exists }, "the bar has no name", file: file, line: line)
        guard let name = found.first(where: { $0.exists }) else { return }
        // (a button's frame holds its chevron too)
        let wide: CGFloat = name.frame.width - (name.elementType == .button ? 18 : 0)
        let least: CGFloat = atLeast ?? min(90, max(30, CGFloat(name.label.count) * 8))
        XCTAssertGreaterThan(wide, least, "the bar's name \"\(name.label)\" is cut short", file: file, line: line)
    }

    /// The iPhone's Calendar shows two bars over its hours (all-day things, what he works on): the rest opened, if there is more.
    func openAllDayBars() {
        let line = descendants(matching: .any).matching(identifier: "cal-bars").firstMatch
        if line.waitForExistence(timeout: 3), line.value as? String == "Closed" { line.tap(); sleep(1) }
    }
}
