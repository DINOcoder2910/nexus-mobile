// covers: Sources/Boards/BoardCardView.swift, Sources/Boards/BoardController+Cards.swift, Sources/Boards/BoardController+CardMenu.swift, Sources/Boards/CardEditor.swift, Sources/Boards/CardPicker.swift, Sources/Boards/BoardController+CardMove.swift, Sources/Boards/CardsPanel.swift, NC/BoardCardMove.swift, NC/BoardCards.swift, NC/BoardCardTouch.swift, NC/CardCalls.swift
import XCTest

/// Cards on boards on the iPad: notes of the Brain shown on a board. On the two boards of `-NexusTestCards`
/// (Sources/Common/TestHooks+Cards.swift). The screenshots ("pad-cards-…") are in the ui-check log.
final class BoardCardsPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's board") }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func card(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH %@", title)).firstMatch
    }

    /// A finger on a card, `x` and `y` points in from its top left corner (the board itself takes the touch, not the spoken element).
    func touch(_ c: XCUIElement, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        c.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards"] + more
        app.launch()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 40), "the board opened without its cards")
        let read = NSPredicate(format: "label CONTAINS 'Electrons move'")
        wait(for: [expectation(for: read, evaluatedWith: card("Redox"))], timeout: 15)
        // on both boards: counted after the notes
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'On 2 boards'"), evaluatedWith: card("Oxidation states"))], timeout: 15)
        app.putSidebarAway()
    }

    /// Touch and hold, then a row of the menu.
    func hold(_ c: XCUIElement, _ row: String) {
        touch(c, 40, 24).press(forDuration: 0.9)
        let b = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", row)).firstMatch
        // (three rows stand beside each other, the rest are behind the menu's arrow)
        let more = app.buttons.matching(NSPredicate(format: "label == 'Forward'")).firstMatch
        if !b.waitForExistence(timeout: 3), more.exists { more.tap() }
        XCTAssertTrue(b.waitForExistence(timeout: 6), "the card's menu has no \(row)")
        b.tap()
    }

    func testTheCardsAndATick() {
        open()
        XCTAssertTrue(card("Winkler method").exists)
        XCTAssertEqual(card("Winkler method").value as? String, "Folded")
        shot("pad-cards-board")
        // the third checkbox: Add H+ for the hydrogen (under the title, a line is about 22 points high)
        let half = card("Half equations")
        XCTAssertEqual(half.value as? String, "2 of 4 done")
        touch(half, 24, 95).tap()
        wait(for: [expectation(for: NSPredicate(format: "value == '3 of 4 done'"), evaluatedWith: half)], timeout: 8)
        shot("pad-cards-ticked")
        // folded and unfolded, and another colour
        hold(card("Redox"), "Fold to its title")
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'Folded'"), evaluatedWith: card("Redox"))], timeout: 6)
        hold(card("Redox"), "Unfold")
        hold(card("Redox"), "Colour…")
        let blue = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Blue'")).firstMatch
        XCTAssertTrue(blue.waitForExistence(timeout: 6), "no colours")
        shot("pad-cards-colours")
        blue.tap()
        sleep(1)
        shot("pad-cards-blue")
    }

    func testChangeWordsAndSeeThemOnTheOtherBoard() {
        open()
        let states = card("Oxidation states")
        touch(states, 40, 24).tap()
        sleep(1)
        touch(states, 40, 24).tap()
        let title = app.textFields["card-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "a tap on the picked card didn't open it")
        title.tap()
        title.typeText(" again")
        shot("pad-cards-editing")
        app.descendants(matching: .any)["card-dot-green"].firstMatch.tap()
        app.descendants(matching: .any)["card-edit-close"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "a tap beside the card didn't close it")
        let renamed = card("Oxidation states again")
        XCTAssertTrue(renamed.waitForExistence(timeout: 10), "the new title isn't on the card")
        // "On 2 boards", under the card
        renamed.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 40, dy: 14)).tap()
        let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Paper 2 revision'")).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 8), "its boards aren't listed")
        shot("pad-cards-boards")
        paper.tap()
        XCTAssertTrue(card("Half equations").waitForNonExistence(timeout: 10), "the other board didn't open")
        XCTAssertTrue(card("Oxidation states again").waitForExistence(timeout: 15), "the other board has the old title")
        shot("pad-cards-second-board")
    }

    func testANewCardFromTheKeyboardsWords() {
        open()
        let more = app.buttons.matching(NSPredicate(format: "label == 'Insert'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8), "the board has no Insert")
        more.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Card'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Card")
        row.tap()
        let find = app.textFields["card-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "the picker didn't open")
        XCTAssertTrue(app.descendants(matching: .any)["card-row"].firstMatch.waitForExistence(timeout: 10), "the picker lists no cards")
        shot("pad-cards-picker")
        find.typeText("Electrolysis")
        let new = app.descendants(matching: .any)["card-new"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        new.tap()
        XCTAssertTrue(app.textFields["card-title"].firstMatch.waitForExistence(timeout: 10), "the new card didn't open for typing")
        shot("pad-cards-new")
        app.descendants(matching: .any)["card-edit-close"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
        XCTAssertTrue(card("Electrolysis").waitForExistence(timeout: 8), "the new card isn't on the board")
    }

    func testDarkAndItsSource() {
        open(["-NexusTestDark"])
        shot("pad-cards-dark")
        openPanel()
        shot("pad-cards-panel-dark")
        app.buttons["cards-panel-close"].firstMatch.tap()
        XCTAssertTrue(app.textFields["cards-panel-find"].waitForNonExistence(timeout: 5), "the panel didn't close")
        // "Topic 9 Redox, page 3" is the start of the foot's row
        card("Redox").coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 60, dy: -21)).tap()
        sleep(3)
        shot("pad-cards-source")
    }

    func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first { $0.exists && $0.isHittable }
            ?? app.buttons[label].firstMatch
    }

    /// View › Cards.
    func openPanel() {
        button("View").tap()
        let cards = app.buttons["cards-panel"].firstMatch
        XCTAssertTrue(cards.waitForExistence(timeout: 6), "View has no Cards")
        cards.tap()
        XCTAssertTrue(app.descendants(matching: .any)["cards-panel-row"].firstMatch.waitForExistence(timeout: 10), "the panel lists no cards")
        sleep(1)
    }

    func count(_ title: String) -> Int {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH %@", title)).count
    }

    func becomes(_ n: Int, _ title: String) -> Bool {
        for _ in 0..<40 { if count(title) == n { return true }; usleep(250_000) }
        return false
    }

    /// One touch: a rest on a card that isn't picked, then a move beside another. It eases onto the other's top and the usual gap.
    func testPickedUpAndLinedUp() {
        open(["-NexusTestCardLines"])
        let redox = card("Redox"), states = card("Oxidation states")
        let was: CGRect = redox.frame, beside: CGRect = states.frame
        let zoom: CGFloat = was.width / 320
        // two points short of lined up, both ways
        let dx: CGFloat = beside.minX - 28 * zoom - was.maxX - 2
        let dy: CGFloat = beside.minY - was.minY - 2
        let from = touch(redox, 120, 22)
        from.press(forDuration: 0.3, thenDragTo: from.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.3)
        shot("pad-cards-lines")
        let now: CGRect = card("Redox").frame
        XCTAssertEqual(now.minY, beside.minY, accuracy: 1, "its top isn't level with the other's: \(was) -> \(now), beside \(beside)")
        XCTAssertEqual(beside.minX - now.maxX, 28 * zoom, accuracy: 1, "not the usual gap: \(was) -> \(now), beside \(beside)")
        button("Undo").tap()
        sleep(1)
        XCTAssertEqual(card("Redox").frame.minY, was.minY, accuracy: 1, "one Undo didn't put it back")
        XCTAssertEqual(card("Redox").frame.minX, was.minX, accuracy: 1, "one Undo didn't put it back")
    }

    func testTheCardsPanel() {
        open()
        openPanel()
        shot("pad-cards-panel")
        let find = app.textFields["cards-panel-find"].firstMatch
        find.tap()
        find.typeText("Winkler")
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'cards-panel-row' AND label BEGINSWITH 'Winkler'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the panel doesn't find it")
        let had: Int = count("Winkler method")
        row.tap()
        XCTAssertTrue(becomes(had + 1, "Winkler method"), "a tap on the row put no card on the board")
        // dragged to its own place, under the last card of the left column
        find.typeText("\n")
        sleep(1)
        let to = card("Why does Cu").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: 60))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(forDuration: 1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.8)
        XCTAssertTrue(becomes(had + 2, "Winkler method"), "the dragged row left no card on the board")
        shot("pad-cards-dropped")
        XCTAssertTrue(app.textFields["cards-panel-find"].exists, "the panel stays")
    }

    func testTwoSetOutInAColumn() {
        open(["-NexusTestLassoBox", "-board.fingersDraw", "YES"])
        let redox = card("Redox"), states = card("Oxidation states")
        button("Draw").tap()
        let select = button("Select")
        XCTAssertTrue(select.waitForExistence(timeout: 6), "no Select among the tools")
        select.tap()
        sleep(1)
        // the box is the loop: round the middles of the two at the top
        let a: CGRect = redox.frame, b: CGRect = states.frame
        let foot: CGFloat = max(a.midY, b.midY) + 24, top: CGFloat = min(a.midY, b.midY) - 24
        let zero = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        zero.withOffset(CGVector(dx: b.midX + 60, dy: foot))
            .press(forDuration: 0.1, thenDragTo: zero.withOffset(CGVector(dx: a.midX - 60, dy: top)), withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0)
        let out = app.buttons["lasso-set-out"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout: 8), "the Select row has no Set out for two cards")
        shot("pad-cards-lassoed")
        out.tap()
        let column = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'In a column'")).firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 6), "Set out has no column")
        column.tap()
        sleep(1)
        let over: CGRect = card("Redox").frame, under: CGRect = card("Oxidation states").frame
        XCTAssertEqual(over.minX, under.minX, accuracy: 1, "not one under the other: \(over), \(under)")
        XCTAssertEqual(under.minY - over.maxY, 28 * over.width / 320, accuracy: 1.5, "not the usual gap: \(over), \(under)")
        XCTAssertTrue(app.buttons["lasso-set-out"].firstMatch.exists, "the pick is gone")
        shot("pad-cards-set-out")
    }
}

extension XCUIApplication {
    /// The iPad's sidebar floats over a board's left and takes the taps there: put away with the bar's Sidebar button, so a test's
    /// touches land on the board.
    func putSidebarAway() {
        let width: CGFloat = windows.firstMatch.frame.width
        func close() -> CGFloat {
            let all = buttons.matching(NSPredicate(format: "label == 'Close the board'")).allElementsBoundByIndex
            return all.first { $0.exists && $0.frame.width > 0 }?.frame.minX ?? 0
        }
        for _ in 0..<3 {
            let was: CGFloat = close()
            guard was > width * 0.15 else { return }
            let sides = buttons.matching(identifier: "Sidebar").allElementsBoundByIndex.filter { $0.exists }
            guard let side = sides.max(by: { $0.frame.minX < $1.frame.minX }) else { return }
            side.tap()
            sleep(2)
            if close() < was - 100 { return } // (away: another tap would bring it back)
        }
    }
}
