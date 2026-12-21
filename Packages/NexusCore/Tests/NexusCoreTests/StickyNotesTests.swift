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
