import XCTest
@testable import NexusCore

/// Cards on a board (BoardCards.swift): the same words, titles and colours as the laptop's (nexus desktop/src/pdf/lights.ts, board/cards.ts).
final class BoardCardsTests: XCTestCase {
    private func note(_ title: String, _ text: String, source: String? = nil, page: Int? = nil, at: Double? = nil) -> CardNote {
        CardNote(id: "ab12", path: "brain/2026-12-26 Redox.md", title: title, text: text, source: source, page: page, at: at)
    }

    func testAnItemPointsAtItsNoteAndIsWrittenBackWhole() throws {
        var n = note("Redox", "words")
        n.color = "green"
        let it = BoardCards.item(id: "c1", note: n, board: "notebooks/Chemistry/Redox.board", x: 10.4, y: 20.6)
        XCTAssertEqual(it.cleanJSON.text, #"{"id":"c1","type":"card","x":10,"y":21,"w":320,"src":"../../../brain/2026-12-26 Redox.md","card":"ab12","color":"green"}"#)
        XCTAssertFalse(it.isForeign)
        let back = try BoardFiles.parseTile(BoardFiles.tileJSON(strokes: [], items: [it]))
        XCTAssertEqual(back.items, [it])
    }

    func testReadsWhatTheBackendAnswers() throws {
        let v = try JSONValue.parse(#"{"id":"a","path":"brain/x.md","title":"T","text":"w","topics":["Redox"],"source":"files/R.pdf","page":3,"color":"blue","boards":2}"#)
        let n = try XCTUnwrap(CardNote(v))
        XCTAssertEqual(n, CardNote(id: "a", path: "brain/x.md", title: "T", text: "w", topics: ["Redox"], source: "files/R.pdf", page: 3, color: "blue", boards: 2))
        let row = try XCTUnwrap(CardNote(JSONValue.parse(#"{"id":"a","path":"brain/x.md","title":"T","excerpt":"few words","file":"brain/files/p.JPG","boards":null}"#)))
        XCTAssertEqual(row.text, "few words")
        XCTAssertEqual(row.pic, "brain/files/p.JPG")
        XCTAssertNil(row.boards)
    }

    func testWhereItWasRead() {
        XCTAssertEqual(note("", "", source: "files/Topic 9 Redox.pdf", page: 3).sourceWords, "Topic 9 Redox, page 3")
        XCTAssertEqual(note("", "", source: "https://www.youtube.com/watch?v=x1", at: 754).sourceWords, "youtube.com, 12:34")
        XCTAssertEqual(note("", "", source: "https://www.youtube.com/watch?v=x1", at: 754).sourceURL?.absoluteString, "https://www.youtube.com/watch?v=x1&t=754s")
        XCTAssertEqual(note("", "").sourceWords, "")
        XCTAssertEqual(note("", "", source: "files/a.pdf").sourceFile, "files/a.pdf")
    }

    func testAShortHighlightIsSaidOnce() {
        let n = note("A salt bridge keeps each half cell neutral", "> A salt bridge keeps each half cell neutral.\n\n- [ ] learn it\n- [x] draw it\n")
        XCTAssertEqual(n.shownText, "- [ ] learn it\n- [x] draw it")
        XCTAssertEqual(n.shownFrom, 2)
        XCTAssertEqual(TextLook.toggleTask(n.text, line: 0 + n.shownFrom)?.contains("- [x] learn it"), true)
        let long = note("Anode", "> The anode is where oxidation happens.\n\nLearn")
        XCTAssertEqual(long.shownText, long.text)
        XCTAssertEqual(long.shownFrom, 0)
    }

    func testTitles() {
        XCTAssertEqual(BoardCards.shortTitle("A salt bridge keeps\neach half cell neutral."), "A salt bridge keeps each half cell neutral")
        XCTAssertEqual(BoardCards.shortTitle("Oxidation is loss of electrons, and reduction is gain. The two always happen together in any cell."), "Oxidation is loss of electrons")
        let t = BoardCards.shortTitle("The standard electrode potential of a half cell is measured against the hydrogen electrode under standard conditions. It is a voltage.")
        XCTAssertEqual(t, "The standard electrode potential of a half")
        XCTAssertEqual(BoardCards.quoteOf("before\n> one\n> two \\* three\n\nafter"), "one two * three")
        XCTAssertEqual(BoardCards.words(quote: "a\n b", note: " mine "), "> a b\n\nmine")
        XCTAssertTrue(BoardCards.splitTitle("## **Redox**\n\n- one") == ("Redox", "- one"))
        XCTAssertTrue(BoardCards.splitTitle("- one\n- two") == ("", "- one\n- two"))
        XCTAssertEqual(BoardCards.plain("- **Oxidation** is loss - [ ] gain"), "Oxidation is loss · gain")
    }

    func testColours() {
        XCTAssertEqual(["#ffd54f", "#53ffbc", "#ffcbe6", "#80ebff", "#ff4f5f", "#9e9e9e", "#b388ff", "nope"].map { CardColor.nearest($0) },
                       [.yellow, .green, .pink, .blue, .red, .grey, .purple, nil])
    }

    func testADraggedCardLinesUp() {
        let o = BoardCards.Box(x: 100, y: 100, w: 320, h: 200)
        let beside = BoardCards.snap(.init(x: 452, y: 104, w: 320, h: 150), to: [o], reach: 6)
        XCTAssertEqual(beside.dx, -4) // the usual gap from it
        XCTAssertEqual(beside.dy, -4) // tops level
        XCTAssertEqual(beside.guides, [.init(vertical: true, at: 448, from: 100, to: 300), .init(vertical: false, at: 100, from: 100, to: 768)])
        let far = BoardCards.snap(.init(x: 900, y: 700, w: 320, h: 150), to: [o], reach: 6)
        XCTAssertEqual(far.dx, 0)
        XCTAssertTrue(far.guides.isEmpty)
    }

    func testSetOut() {
        let b: [(id: String, box: BoardCards.Box)] = [("d", .init(x: 390, y: 420, w: 320, h: 100)), ("a", .init(x: 0, y: 10, w: 320, h: 300)), ("b", .init(x: 400, y: 0, w: 320, h: 100)),
                                                      ("c", .init(x: 20, y: 400, w: 320, h: 100))]
        let col = BoardCards.arrange(b, .column)
        XCTAssertEqual(["a", "b", "c", "d"].map { col[$0]?.y }, [0, 328, 456, 584])
        XCTAssertEqual(Set(col.values.map(\.x)), [0])
        XCTAssertEqual(["a", "b", "c", "d"].map { BoardCards.arrange(b, .row)[$0]?.x }, [0, 348, 696, 1044])
        let grid = BoardCards.arrange(b, .grid)
        XCTAssertEqual(["a", "b", "c", "d"].map { grid[$0]?.x }, [0, 348, 348, 348])
        XCTAssertEqual(["a", "b", "c", "d"].map { grid[$0]?.y }, [0, 0, 128, 256])
    }

    // MARK: a finger on a card (BoardCardTouch.swift)

    func testACornerDragged() {
        let c = BoardItem(id: "a", type: "card", x: 0, y: 0, fields: [("w", .number(320))])
        func drag(_ it: BoardItem, _ dx: Double, _ dy: Double) -> BoardItem {
            BoardCards.resized(it, from: (w: 320, h: 200), by: dx, dy, words: { w in 64_000 / w })
        }
        XCTAssertEqual(drag(c, 40, 5).w, 360)
        XCTAssertNil(drag(c, 40, 5).h, "as tall as its words while it is only made wider")
        XCTAssertEqual(drag(c, 0, -80).h, 120)
        XCTAssertNil(drag(c, 0, 60).h, "past its words it is as tall as they are")
        XCTAssertEqual(drag(c, -900, -900).w, BoardCards.minWidth)
        XCTAssertEqual(drag(c, -900, -900).h, BoardCards.minHeight)
        let cut: BoardItem = c.with("h", .number(120))
        XCTAssertNil(drag(cut, 0, 0).h, "its words fit again")
        let folded: BoardItem = cut.with("fold", .bool(true))
        XCTAssertEqual(drag(folded, 10, 90).h, 120, "a folded card keeps the height it unfolds to")
    }

    func testATickedLine() {
        let n = CardNote(id: "a", path: "brain/a.md", title: "Half equations", text: "\n- [ ] one\n- [x] two\n")
        XCTAssertEqual(BoardCards.ticked(n, line: 0), "\n- [x] one\n- [x] two\n")
        XCTAssertEqual(BoardCards.ticked(n, line: 1), "\n- [ ] one\n- [ ] two\n")
        XCTAssertNil(BoardCards.ticked(n, line: 5))
        XCTAssertEqual(BoardCards.ticks(n.text)?.done, 1)
        XCTAssertEqual(BoardCards.ticks(n.text)?.all, 2)
        XCTAssertNil(BoardCards.ticks("- a bullet"))
        let quoted = CardNote(id: "b", path: "brain/b.md", title: "Redox is both", text: "> Redox is both.\n\n- [ ] learn it")
        XCTAssertEqual(BoardCards.ticked(quoted, line: 0), "> Redox is both.\n\n- [x] learn it", "the passage isn't drawn: the lines start after it")
    }

    func testNamesAndPlaces() {
        XCTAssertEqual(BoardCards.fileTitle("../../../brain/2026-12-26 Winkler method.md"), "Winkler method")
        XCTAssertEqual(BoardCards.fileTitle(nil), "Untitled")
        XCTAssertEqual(BoardCards.blockWords(CardNote(id: "a", path: "a.md", title: "Redox", text: "words")), "## Redox\n\nwords\n")
        let there = [BoardItem(id: "a", type: "card", x: 100, y: 100), BoardItem(id: "b", type: "card", x: 128, y: 128)]
        let p = BoardCards.free(104, 96, among: there)
        XCTAssertEqual(p.x, 160)
        XCTAssertEqual(p.y, 152)
    }

    func testAFingerThatRestsLiftsACard() {
        var quick = CardLift(x: 100, y: 100, at: 10)
        XCTAssertEqual(quick.moved(x: 100, y: 103, at: 10.03), .waits)
        XCTAssertEqual(quick.moved(x: 100, y: 109, at: 10.06), .scrolls)
        // still, then off: nothing was heard of it while it lay
        var rested = CardLift(x: 100, y: 100, at: 10)
        XCTAssertEqual(rested.moved(x: 101, y: 100, at: 10.02), .waits)
        XCTAssertEqual(rested.moved(x: 104, y: 100, at: 10.3), .waits, "a rolling fingertip isn't a move")
        XCTAssertEqual(rested.moved(x: 109, y: 100, at: 10.32), .lifts)
        // slowly from the start is a scroll too
        var slow = CardLift(x: 0, y: 0, at: 0)
        XCTAssertEqual(slow.moved(x: 0, y: 3, at: 0.1), .waits)
        XCTAssertEqual(slow.moved(x: 0, y: 6, at: 0.19), .scrolls)
    }

    func testTheBoardScrollsNearItsEdges() {
        XCTAssertEqual(BoardCards.edgePush(400, from: 100, to: 900), 0)
        XCTAssertEqual(BoardCards.edgePush(900, from: 100, to: 900), 14)
        XCTAssertEqual(BoardCards.edgePush(1000, from: 100, to: 900), 14, "past the edge is no faster")
        XCTAssertEqual(BoardCards.edgePush(128, from: 100, to: 900), -7)
        XCTAssertEqual(BoardCards.edgePush(5, from: 10, to: 10), 0)
    }

    func testLinedUpAgain() {
        let a = BoardCards.Guide(vertical: true, at: 100, from: 0, to: 50)
        let longer = BoardCards.Guide(vertical: true, at: 100, from: 0, to: 90)
        let level = BoardCards.Guide(vertical: false, at: 100, from: 0, to: 50)
        XCTAssertTrue(BoardCards.linesUp([a], since: []))
        XCTAssertFalse(BoardCards.linesUp([longer], since: [a]))
        XCTAssertTrue(BoardCards.linesUp([a, level], since: [a]))
        XCTAssertFalse(BoardCards.linesUp([], since: [a]))
        XCTAssertEqual(BoardCards.landed(10.456, linedUp: true), 10.46)
        XCTAssertEqual(BoardCards.landed(10.456, linedUp: false), 10)
    }
}
