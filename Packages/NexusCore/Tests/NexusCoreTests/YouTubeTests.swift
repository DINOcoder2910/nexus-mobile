import XCTest
@testable import NexusCore

/// YouTube: times, links, addresses and the board items a save adds, as the laptop's (nexus desktop/backend/src/youtube.rs tests).
final class YouTubeTests: XCTestCase {
    func testTimesAndLinks() {
        XCTAssertEqual(YouTube.clock(754.6), "12:34")
        XCTAssertEqual(YouTube.clock(3723), "1:02:03")
        XCTAssertEqual(YouTube.clock(-3), "0:00")
        XCTAssertEqual(YouTube.seconds("1:02:03"), 3723)
        XCTAssertEqual(YouTube.seconds("2:15"), 135)
        XCTAssertNil(YouTube.seconds("Intro"))
        XCTAssertEqual(YouTube.link("abc", at: 754.6), "https://www.youtube.com/watch?v=abc&t=754s")
        XCTAssertEqual(YouTube.link("abc", at: 0), "https://www.youtube.com/watch?v=abc")
    }

    func testWhatTheSearchBoxOpens() {
        XCTAssertEqual(YouTube.target("").absoluteString, "https://www.youtube.com/")
        XCTAssertEqual(YouTube.target("le chatelier").absoluteString, "https://www.youtube.com/results?search_query=le%20chatelier")
        XCTAssertEqual(YouTube.target("https://youtu.be/abc123?t=42").absoluteString, "https://www.youtube.com/watch?v=abc123&t=42")
        XCTAssertEqual(YouTube.target("youtube.com/watch?v=xyz").absoluteString, "https://youtube.com/watch?v=xyz")
        XCTAssertTrue(YouTube.target("example.com/a").absoluteString.hasPrefix("https://www.youtube.com/results?search_query="))
    }

    func testWhichPagesTheViewOpens() {
        XCTAssertTrue(YouTube.allowed(URL(string: "https://www.youtube.com/watch?v=a")!))
        XCTAssertTrue(YouTube.allowed(URL(string: "https://m.youtube.com/")!))
        XCTAssertTrue(YouTube.allowed(URL(string: "https://accounts.google.com/signin")!))
        XCTAssertTrue(YouTube.allowed(URL(string: "about:blank")!))
        XCTAssertFalse(YouTube.allowed(URL(string: "https://example.com/")!))
        XCTAssertFalse(YouTube.allowed(URL(string: "https://notyoutube.com/")!))
    }

    func testTranscriptLinesAndChapters() throws {
        let v = try JSONValue.parse(#"{"id":"a","lines":[{"t":1,"text":"first"},{"t":65,"text":"pressure up"},{"t":130,"text":""}]}"#)
        let lines = YouTube.lines(v)
        XCTAssertEqual(lines, [YouTube.Line(t: 1, text: "first"), YouTube.Line(t: 65, text: "pressure up")])
        XCTAssertEqual(YouTube.lineAt(lines, 70), 1)
        XCTAssertNil(YouTube.lineAt(lines, 0.5))
        XCTAssertEqual(YouTube.words(lines), "0:01 first\n1:05 pressure up")
        XCTAssertEqual(YouTube.chapters("Lines and planes.\n0:00 Start\n2:15 - Lines\n10:02 Planes"),
                       [YouTube.Line(t: 0, text: "Start"), YouTube.Line(t: 135, text: "Lines"), YouTube.Line(t: 602, text: "Planes")])
        XCTAssertEqual(YouTube.chapters("1:00 Late start\n2:00 Next"), [])
    }

    func testTheVideosBoardInTheSubjectsNotebook() {
        let s = WriteOnIt.Subjects(notebooks: ["notebooks/Chem": "chem"],
                                   workstreams: ["chem": (folder: "classes/chem", name: "Chemistry"), "phys": (folder: "classes/phys", name: "Physics HL")])
        XCTAssertEqual(YouTube.videoBoard(subject: "chem", title: "Le Chatelier: shifts?", s)?.board, "notebooks/Chem/Videos/Le Chatelier shifts.board")
        XCTAssertEqual(YouTube.videoBoard(subject: "phys", title: "", s)?.board, "notebooks/Physics HL/Videos/Video.board")
        XCTAssertEqual(YouTube.videoBoard(subject: "phys", title: "", s)?.notebook, "notebooks/Physics HL")
        XCTAssertNil(YouTube.videoBoard(subject: "none", title: "x", s))
        XCTAssertEqual(YouTube.snapFile(title: "Le Chatelier", t: 245), "files/Le Chatelier 4.05.jpg")
    }

    func testFramesAndLinesOntoTheBoard() {
        let snap = YouTube.Snap(file: "files/a.jpg", width: 1280, height: 720, t: 245, note: "the graph")
        let r = YouTube.items(video: "abc", title: "Le [Chatelier]", channel: "Chem Tutor", snaps: [snap],
                              text: (from: 60, to: 75, words: "1:00 pressure up"), below: (x: 10, bottom: 500), stamp: 7)
        XCTAssertEqual(r.items.map(\.id), ["yt7i0", "yt7c0", "yt7t"])
        let img = r.items[0]
        XCTAssertEqual(img.type, "image")
        XCTAssertEqual(img.src, "files/a.jpg")
        XCTAssertEqual(img.x, 10)
        XCTAssertEqual(img.y, 580)
        XCTAssertEqual(img.w, 640)
        XCTAssertEqual(img.h, 360)
        XCTAssertEqual(r.items[1].x, 674)
        XCTAssertEqual(r.texts["yt7c0"], "**[4:05](https://www.youtube.com/watch?v=abc&t=245s)** · Le Chatelier  \nChem Tutor\n\nthe graph\n")
        XCTAssertEqual(r.items[2].y, 980)
        XCTAssertEqual(r.texts["yt7t"], "**[Le Chatelier](https://www.youtube.com/watch?v=abc&t=60s) · 1:00–1:15**\n\n1:00 pressure up\n")
        let empty = YouTube.items(video: "abc", title: "T", channel: "", snaps: [], text: nil, below: nil, stamp: 1)
        XCTAssertTrue(empty.items.isEmpty)
    }

    func testWhereABoardEnds() {
        var c = BoardContent()
        XCTAssertNil(YouTube.bottomLeft(c))
        c.items = [BoardItem(id: "a", type: "image", x: 40, y: 100, fields: [("w", .number(200)), ("h", .number(50))])]
        let b = YouTube.bottomLeft(c)
        XCTAssertEqual(b?.x, 40)
        XCTAssertEqual(b?.bottom, 150)
        XCTAssertTrue(YouTube.boardMeta(url: "https://www.youtube.com/watch?v=a").contains("\"youtube\": \"https://www.youtube.com/watch?v=a\""))
    }

    func testIsVideo() {
        XCTAssertTrue(YouTube.isVideo("https://www.youtube.com/watch?v=abc123XYZ&t=30"))
        XCTAssertTrue(YouTube.isVideo("https://youtu.be/abc123XYZ"))
        XCTAssertTrue(YouTube.isVideo("https://m.youtube.com/shorts/abc123XYZ"))
        XCTAssertFalse(YouTube.isVideo("https://www.youtube.com/"))
        XCTAssertFalse(YouTube.isVideo("https://www.youtube.com/results?search_query=redox"))
        XCTAssertFalse(YouTube.isVideo("https://example.com/watch?v=abc"))
    }
}
