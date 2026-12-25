import XCTest
@testable import NexusCore

/// Sticky notes read and write the laptop's `sticky/<id>.md` (nexus stickies.rs: the same three cases).
final class StickyNotesTests: XCTestCase {
    func testRoundTrip() {
        let file = StickyNotes.render(color: "blue", text: "Buy milk\n- eggs\n")
        XCTAssertEqual(file, "---\ncolor: blue\n---\nBuy milk\n- eggs\n")
        let (color, text) = StickyNotes.parse(file)
        XCTAssertEqual(color, "blue")
        XCTAssertEqual(text, "Buy milk\n- eggs")
        XCTAssertEqual(StickyNotes.parse("---\r\ncolor: pink\r\n---\r\nhi\r\n").color, "pink", "Windows line ends")
    }

    func testNoHeadOrStrangeColourIsYellow() {
        XCTAssertEqual(StickyNotes.parse("just words").color, "yellow")
        XCTAssertEqual(StickyNotes.parse("just words").text, "just words")
        XCTAssertEqual(StickyNotes.parse("---\ncolor: orange\n---\nx\n").color, "yellow")
        XCTAssertEqual(StickyNotes.parse("---\ncolor: green\n---").text, "")
        XCTAssertEqual(StickyNotes.render(color: "orange", text: "x"), "---\ncolor: yellow\n---\nx\n")
    }

    func testLinesAsTheLaptopDrawsThem() {
        let text = "## Trip\n- [ ] passport\n- [x] charger\n1. fly\n1. land\n  - deep\n\n> note\n---\n**bold**"
        let lines = StickyNotes.lines(text)
        XCTAssertEqual(lines.map(\.kind), [.heading(2), .check(false), .check(true), .number("1."), .number("2."), .bullet, .body, .quote, .rule, .body])
        XCTAssertEqual(lines.map(\.words), ["Trip", "passport", "charger", "fly", "land", "deep", "", "note", "", "**bold**"])
        XCTAssertEqual(lines[5].level, 1)
        XCTAssertEqual(StickyNotes.lines("-5 degrees\n#tag\n3.5 km").map(\.kind), [.body, .body, .body], "plain words stay plain")
        let ticked = StickyNotes.ticked(text, line: 1)
        XCTAssertEqual(ticked, text.replacingOccurrences(of: "- [ ] passport", with: "- [x] passport"))
        XCTAssertEqual(StickyNotes.ticked(ticked, line: 1), text, "and back")
        XCTAssertEqual(StickyNotes.ticked(text, line: 0), text, "not a tick line")
        XCTAssertEqual(StickyNotes.ticked(text, line: 99), text)
    }

    func testTaskLines() {
        let link = StickyNotes.taskLine(id: "t12ab", title: "Read [ch 3] *now*")
        XCTAssertEqual(link, #"[Read \[ch 3\] \*now\*](nexus-task:t12ab)"#, "as the laptop writes it")
        XCTAssertEqual(StickyNotes.task("  " + link + " ")?.id, "t12ab")
        XCTAssertEqual(StickyNotes.task(link)?.title, "Read [ch 3] *now*")
        XCTAssertNil(StickyNotes.task("see " + link))
        XCTAssertNil(StickyNotes.task(link + link), "two links aren't one task")
        XCTAssertNil(StickyNotes.task("[Nexus](https://x.y)"))
        let lines = StickyNotes.lines("Trip\n[Book it](nexus-task:a1)\n- ask, then [Book it](nexus-task:a1) today")
        XCTAssertEqual(lines.map(\.kind), [.body, .task("a1"), .bullet])
        XCTAssertEqual(lines.map(\.words), ["Trip", "Book it", "ask, then Book it today"], "never raw markdown")
        XCTAssertEqual(StickyNotes.Note(id: "s1", text: link, color: "blue", at: Date()).title, "Read [ch 3] *now*")
        XCTAssertEqual(StickyNotes.taskLinks("a [B](nexus-task:c)").map(\.whole), [NSRange(location: 2, length: 17)])
        XCTAssertEqual(StickyNotes.taskLinks("a [B](nexus-task:c)").map(\.title), [NSRange(location: 3, length: 1)])
    }

    func testTypedTask() {
        XCTAssertEqual(StickyNotes.typedTask("/task call Zen fri 5pm"), "call Zen fri 5pm")
        XCTAssertEqual(StickyNotes.typedTask("- [ ] /Capture buy milk "), "buy milk")
        for no in ["/task", "/task  ", "/tasks a", "/taskcall", "do /task x", "task x"] { XCTAssertNil(StickyNotes.typedTask(no), no) }
    }

    func testPuttingATaskOnTheNote() {
        let text = "Trip\n- [ ] book **hotel** fri\nlast"
        XCTAssertEqual(StickyNotes.taskWords(text, line: 1), "book hotel fri")
        XCTAssertEqual(StickyNotes.taskWords("/task book", line: 0), "book")
        XCTAssertEqual(StickyNotes.taskWords(text, line: nil), "")
        let with = StickyNotes.puttingTask(text, line: 1, id: "a1", title: "book hotel")
        XCTAssertEqual(with, "Trip\n[book hotel](nexus-task:a1)\nlast")
        XCTAssertEqual(StickyNotes.taskWords(with, line: 1), "", "a task's line seeds nothing")
        XCTAssertEqual(StickyNotes.puttingTask(with, line: 1, id: "b2", title: "x"), "Trip\n[book hotel](nexus-task:a1)\n[x](nexus-task:b2)\nlast")
        XCTAssertEqual(StickyNotes.puttingTask("", line: nil, id: "b2", title: "x"), "[x](nexus-task:b2)")
        XCTAssertEqual(StickyNotes.puttingTask("a", line: nil, id: "b2", title: "x"), "a\n[x](nexus-task:b2)")
        XCTAssertEqual(StickyNotes.withoutTask(with, id: "a1", words: "book hotel fri"), "Trip\nbook hotel fri\nlast", "Undo gives the words back")
        XCTAssertEqual(StickyNotes.withoutTask(with, id: "zz", words: "no"), with)
    }

    func testIdsAndLoad() throws {
        XCTAssertTrue(StickyNotes.isSafeId(StickyNotes.newId()))
        XCTAssertEqual(StickyNotes.newId().count, 11)
        XCTAssertFalse(StickyNotes.isSafeId("../x"))
        XCTAssertFalse(StickyNotes.isSafeId(String(repeating: "a", count: 25)))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sticky-" + UUID().uuidString)
        let dir = root.appendingPathComponent("sticky")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try StickyNotes.render(color: "green", text: "Old").write(to: dir.appendingPathComponent("a1.md"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: dir.appendingPathComponent("a1.md").path)
        try StickyNotes.render(color: "pink", text: "New\nmore").write(to: dir.appendingPathComponent("b2.md"), atomically: true, encoding: .utf8)
        try "skip".write(to: dir.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        let notes = StickyNotes.load(root) { try String(contentsOf: $0, encoding: .utf8) }
        XCTAssertEqual(notes.map(\.id), ["b2", "a1"], "newest first, only .md")
        XCTAssertEqual(notes.first?.title, "New")
        XCTAssertEqual(notes.first?.color, "pink")
    }
}
