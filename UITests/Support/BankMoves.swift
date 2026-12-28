import XCTest

/// Getting about the question bank as redrawn on Dec 28 2026 (Sources/Study/BankSide.swift, BankQuestions.swift): its filters stand down
/// the left, or come up as a sheet from Filters in the bar where that column has no room, and how the questions show is under View.
extension XCUIApplication {
    private func bank(_ id: String) -> XCUIElement { descendants(matching: .any).matching(identifier: id).firstMatch }

    /// The filters' column on screen: `papers` or the questions'.
    func openBankFilters(papers: Bool = false) {
        let column = bank(papers ? "bank-paper-filters" : "bank-question-filters")
        if column.waitForExistence(timeout: 4) { return }
        let button = buttons[papers ? "bank-papers-filters" : "bank-filters"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), "no filters down the left, and no Filters in the bar")
        button.tap()
        XCTAssertTrue(column.waitForExistence(timeout: 8), "Filters didn't bring the filters up")
        sleep(1)
    }
    /// (nothing to close where they stand down the left)
    func closeBankFilters() {
        let done = navigationBars["Filters"].buttons["Done"].firstMatch
        if done.exists { done.tap(); sleep(1) }
    }

    /// One filter in the column, opened: pressed only while it is closed.
    func openBankFold(_ key: String) {
        let f = reachInFilters("bank-fold-" + key)
        if (f.value as? String)?.hasPrefix("Closed") == true { f.tap(); sleep(1) }
    }
    /// what a filter says is picked in it
    func bankFold(_ key: String) -> String { bank("bank-fold-" + key).value as? String ?? "" }

    /// Something in the filters' column, scrolled to: the column is a scroll view of its own.
    @discardableResult func reachInFilters(_ id: String, press: Bool = false) -> XCUIElement {
        let e = bank(id)
        XCTAssertTrue(e.waitForExistence(timeout: 8), "the filters have no \(id)")
        let column = scrollViews.containing(.any, identifier: id).firstMatch
        for _ in 0..<6 where !e.isHittable {
            if e.frame.midY < column.frame.midY { column.swipeDown(velocity: .slow) } else { column.swipeUp(velocity: .slow) }
            sleep(1)
        }
        if press { e.tap(); sleep(1) }
        return e
    }

    /// View over the cards.
    func openBankView() {
        let v = buttons["bank-view-menu"].firstMatch
        XCTAssertTrue(v.waitForExistence(timeout: 8), "no View over the questions")
        v.tap()
        XCTAssertTrue(buttons["bank-show-ms"].firstMatch.waitForExistence(timeout: 5), "View didn't open")
    }
    /// A row of it by its id.
    func pressInBankView(_ id: String) {
        openBankView()
        let e = buttons[id].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 5), "View has no \(id)")
        e.tap()
        sleep(1)
    }
    /// The questions in another order.
    func orderBank(_ name: String) {
        pressInBankView("bank-order")
        // (the column has a filter called Unit too: the menu's own rows are a collection view's)
        let b = collectionViews.buttons[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 5), "Order has no \(name)")
        b.tap()
        sleep(2)
    }
    /// The questions one line each, or in full: says which by the word on View's row, whatever the last test left.
    func foldBank(_ all: Bool) {
        openBankView()
        let e = buttons["bank-fold-all"].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 5), "View can't fold the questions")
        if e.label.contains("Collapse") == all { e.tap() } else { coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap() }
        sleep(1)
    }
    func bankAsTable() {
        openBankView()
        let t = collectionViews.buttons["Table"].firstMatch
        XCTAssertTrue(t.waitForExistence(timeout: 5), "View has no Table")
        t.tap()
        XCTAssertTrue(buttons["table-open"].firstMatch.waitForExistence(timeout: 8), "the table didn't come")
    }
    /// Back to the cards, from the table's View.
    func bankAsCards() {
        if !segmentedControls["bank-look"].firstMatch.exists { buttons["table-open"].firstMatch.tap() }
        let cards = segmentedControls["bank-look"].buttons["Cards"].firstMatch
        XCTAssertTrue(cards.waitForExistence(timeout: 8), "the table's View can't go back to cards")
        cards.tap()
        XCTAssertTrue(buttons["bank-view-menu"].firstMatch.waitForExistence(timeout: 8), "the cards didn't come back")
        sleep(1)
    }

    /// A paper of the list picked, by how its name starts.
    func pickPaper(_ name: String) {
        let row = buttons.matching(NSPredicate(format: "identifier == 'bank-paper-title' AND label BEGINSWITH %@", name)).firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { bankList().swipeUp(velocity: .slow); sleep(1) }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "\(name) isn't in the list")
        row.tap()
        sleep(1)
    }
    /// The list itself: beside the sidebar and the column of tabs on the iPad, left of the paper at the side.
    func bankList() -> XCUIElement {
        let p = CGPoint(x: frame.width * 0.6, y: frame.height * 0.6)
        return collectionViews.allElementsBoundByIndex.last { $0.frame.contains(p) } ?? collectionViews.firstMatch
    }
}
