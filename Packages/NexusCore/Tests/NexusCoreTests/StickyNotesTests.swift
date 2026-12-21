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
