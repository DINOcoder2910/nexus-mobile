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
}
