import XCTest
@testable import NexusCore

/// The book reader's and the shelf's rules without a screen (BookPage.swift).
final class BookPageTests: XCTestCase {
    private func json(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }

    func testTheAddress() throws {
        XCTAssertTrue(BookPage.opens("Books/Alice.EPUB"))
        XCTAssertFalse(BookPage.opens("Books/Alice.pdf"))
        let path = "Books/A+B & C’s #1.epub"
        let u = try XCTUnwrap(BookPage.url(path, dark: true, phone: false, mark: "h1", at: "3:4"))
        XCTAssertTrue(u.absoluteString.hasPrefix("nexus-book://app/book.html?path=Books%2FA%2BB%20%26%20C"))
        XCTAssertTrue(u.absoluteString.hasSuffix("&theme=dark&phone=0&mark=h1"), u.absoluteString)
        XCTAssertEqual(u.path, "/book.html")
        XCTAssertEqual(URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, path)
        let at = try XCTUnwrap(BookPage.url("a.epub", dark: false, phone: true, at: "3:4"))
        XCTAssertEqual(at.absoluteString, "nexus-book://app/book.html?path=a.epub&theme=light&phone=1&at=3%3A4")
    }

    func testWhatThePageAsks() {
        XCTAssertEqual(BookPage.asks(["title": "Alice", "author": "Carroll"]), [.title("Alice", author: "Carroll")])
        let state: [String: Any] = ["side": "marks", "talking": true, "marks": 3, "look": false]
        XCTAssertEqual(BookPage.asks(["state": state]), [.state(.init(side: .marks, talking: true, marks: 3))])
        XCTAssertEqual(BookPage.asks(["state": ["side": NSNull(), "marks": 0] as [String: Any]]), [.state(.init())])
        XCTAssertEqual(BookPage.asks(["chrome": "toggle"]), [.chrome])
        XCTAssertEqual(BookPage.asks(["web": "https://a.org/x"]), [.web(URL(string: "https://a.org/x")!)])
        XCTAssertEqual(BookPage.asks(["web": "file:///etc/passwd"]), [])
        XCTAssertEqual(BookPage.asks(["file": "a/b.pdf"]), [.file("a/b.pdf")])
        XCTAssertEqual(BookPage.asks(["ask": ["text": "w", "about": "Alice, chapter 1"]]), [.claude(text: "w", about: "Alice, chapter 1")])
        XCTAssertEqual(BookPage.asks(["copy": "w"]), [.copy("w")])
        XCTAssertEqual(BookPage.asks(["typing": true]), [.typing(true)])
        XCTAssertEqual(BookPage.asks(["other": 1]), [])
        XCTAssertEqual(BookPage.looking(" w ", about: "Alice, chapter 1", title: "Alice"), "Alice, chapter 1, these words picked in it: “w”")
        XCTAssertEqual(BookPage.looking("", about: "", title: "Alice"), "the book “Alice”")
    }

    func testWhatTheAppAsks() {
        XCTAssertEqual(BookPage.run(.contents), "window.__bookDo && __bookDo('contents')")
        XCTAssertNil(BookPage.go(mark: nil, at: ""))
        XCTAssertEqual(BookPage.go(mark: "h1", at: "1:2"), "window.__bookGo && __bookGo(\(JSONValue.object([("mark", .string("h1"))]).text))")
        XCTAssertEqual(BookPage.tell(nil), "window.__bookChanged && __bookChanged(null)")
    }

    func testWhatACommandWrote() throws {
        let note = try json(#"{"note":"Book highlights/Alice.md"}"#), at = try json(#"{"path":"Books/Alice.epub"}"#)
        XCTAssertEqual(BookPage.wrote("bookPlace", at, note), .paths(["Book highlights/Alice.md"]))
        XCTAssertEqual(BookPage.wrote("bookMark", at, note), .paths(["Book highlights/Alice.md"]))
        XCTAssertEqual(BookPage.wrote("brainCapture", at, try json(#"{"id":"c","path":"brain/c.md"}"#)), .paths(["brain/c.md"]))
        XCTAssertEqual(BookPage.wrote("brainRemove", at, .null), .something)
        for read in ["bookOpen", "bookPart", "bookFind", "books", "bookCover", "brainList"] { XCTAssertEqual(BookPage.wrote(read, at, .null), .nothing, read) }
        let added = try json(#"{"made":[{"path":"Books/A.epub"},{"path":"Books/B.epub","had":true}],"wrong":[]}"#)
        XCTAssertEqual(BookPage.wrote("bookAdd", at, added), .paths(["Books/A.epub"]))
    }

    func testChanges() {
        XCTAssertNil(BookPage.changed(nil, path: "Books/A.epub"))
        XCTAssertEqual(BookPage.changed(["tasks.yaml", "Books/A.epub", "Books/B.epub", "Books", "Book highlights/A.md"], path: "Books/A.epub"),
                       ["Books/A.epub", "Books", "Book highlights/A.md"])
        XCTAssertTrue(BookPage.onShelf(nil))
        XCTAssertTrue(BookPage.onShelf(["x/B.epub"]))
        XCTAssertFalse(BookPage.onShelf(["tasks.yaml"]))
        XCTAssertEqual(BookPage.safeName("Dune: part 1?.epub"), "Dune- part 1-.epub")
        XCTAssertEqual(BookPage.safeName(" .EPUB"), "Book.epub")
    }

    func testTheShelf() throws {
        let s = BookPage.Shelf(try json("""
        {"books":[{"path":"Books/A.epub","title":"Alice","author":"Lewis Carroll","cover":true,"problem":null,"st":"1","read":0.424,"opened":"2026-12-26","marks":2,"note":"n.md"},
        {"path":"Books/Done.epub","title":"","author":"","cover":false,"read":0.999,"opened":"2026-12-20","marks":0,"note":null},
        {"path":"Books/Bad.epub","title":"Bad","author":"","cover":false,"problem":"broken","read":0,"opened":"","marks":0}]}
        """))
        XCTAssertEqual(s.words, "3 books · 1 on the go")
        let all = s.shown("")
        XCTAssertEqual(all.going.map(\.path), ["Books/A.epub"])
        XCTAssertEqual(all.rest.map(\.title), ["Done", "Bad"])
        XCTAssertEqual(all.going[0].progress, "42%")
        XCTAssertEqual(all.rest.map(\.progress), ["Read", nil])
        XCTAssertEqual(all.going[0].spoken, "Alice, Lewis Carroll, 42% read")
        XCTAssertEqual(s.shown("carroll ali").going.count, 1)
        XCTAssertEqual(s.shown("zzz").rest.count, 0)
        // the colours the laptop picks
        XCTAssertEqual(BookPage.tint("Alice’s Adventures in Wonderland"), "green")
        XCTAssertEqual(BookPage.tint("Through the Looking-Glass"), "teal")
        XCTAssertEqual(BookPage.picture(try json(#"{"cover":"data:image/png;base64,AQID"}"#)), Data([1, 2, 3]))
        XCTAssertNil(BookPage.picture(try json(#"{"cover":null}"#)))
    }

    func testAdded() throws {
        XCTAssertEqual(BookPage.Added(try json(#"{"made":[{"path":"a","had":true}],"wrong":[]}"#)).words, "You have that book already")
        XCTAssertEqual(BookPage.Added(try json(#"{"made":[{"path":"a"}],"wrong":[]}"#)).words, "Book added")
        XCTAssertEqual(BookPage.Added(try json(#"{"made":[],"wrong":[{"name":"x.epub","why":"it is locked"}]}"#)).words, "x.epub: it is locked")
    }
}
