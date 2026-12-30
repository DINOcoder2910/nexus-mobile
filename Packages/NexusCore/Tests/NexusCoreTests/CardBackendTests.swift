import XCTest
@testable import NexusCore

/// The card library read and written by the laptop's own backend, as the app does it: what it answers is what CardLibrary, CardFull and
/// DayPageFile read, and every change comes back with one Undo.
final class CardBackendTests: XCTestCase {
    private var root = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("card-backend-\(UUID().uuidString)")
        try put("nexus.yaml", "workstreams: []\n")
        try put("brain/2026-12-20 Dune.md", "---\nid: c1\ntitle: Dune\nadded: 2026-12-20T10:00:00Z\nkind: note\ntags: [Book]\nStatus: Reading\nPages: about 600\n---\nSand and [Old name](nexus-card:c2).\n")
        try put("brain/2026-12-21 Leaching.md", "---\nid: c2\ntitle: Leaching\nadded: 2026-12-21T10:00:00Z\nkind: note\ntags: []\n---\nAcid on ore.\n")
        try put("brain/tags/Book.json", #"{"format":"nexus-tag/1","name":"Book","color":"blue","props":[{"name":"Status","kind":"choice","options":[{"name":"To read","color":"grey"},{"name":"Reading","color":"yellow"}]},{"name":"Pages","kind":"number"}],"views":[]}"#)
        try put("journal/2026-12-22.md", "# 2026-12-22\n\nA calm day.\n")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func put(_ path: String, _ text: String) throws {
        let u = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }
    private func file(_ path: String) -> String { (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? "" }
    @discardableResult private func run(_ c: CardCommand) throws -> JSONValue { try SharedBackend.shared.call(c.cmd, c.args, folder: root) }
    private func library() throws -> CardLibrary { CardLibrary(try SharedBackend.shared.call("cardList", [], folder: root)) }

    func testTheLibraryIsRead() throws {
        let lib = try library()
        XCTAssertEqual(Set(lib.cards.map(\.title)), ["Dune", "Leaching"])
        let book = try XCTUnwrap(lib.tag("book"))
        XCTAssertEqual(book.color, "blue")
        XCTAssertEqual(book.cards, 1)
        XCTAssertEqual(book.props.map(\.name), ["Status", "Pages"])
        let dune = try XCTUnwrap(lib.card("c1"))
        XCTAssertEqual(CardLibraryColumns.asWords(dune.props.first { $0.name == "Pages" }?.value), "about 600", "a value that fits no number stays words")
        let full = try XCTUnwrap(CardFull(try SharedBackend.shared.call("cardGet", [("id", .string("c1"))], folder: root)))
        XCTAssertEqual(full.tags.map(\.name), ["Book"])
        let said = try SharedBackend.shared.call("cardMentions", [("id", .string("c2"))], folder: root)
        XCTAssertEqual(said["mentions"]?.array?.compactMap { $0["title"]?.string }, said["reading"]?.bool == true ? [] : ["Dune"])
        let names = try SharedBackend.shared.call("cardNames", [], folder: root)
        XCTAssertEqual(names["cards"]?.array?.count, 2)
    }

    /// A board's cards come with their notes' words, one by its path and one by its id after the file was renamed.
    func testABoardsCardsHaveTheirWords() throws {
        let items = [
            BoardItem(id: "a", type: "card", x: 0, y: 0, fields: [("src", .string("../../../brain/2026-12-20 Dune.md")), ("card", .string("c1"))]),
            BoardItem(id: "b", type: "card", x: 0, y: 0, fields: [("src", .string("../../../brain/2026-12-21 Its old name.md")), ("card", .string("c2"))]),
        ]
        let notes = try SharedBackend.shared.cardNotes(items, board: "notebooks/Books/Reading.board", folder: root)
        XCTAssertEqual(notes.map(\.title), ["Dune", "Leaching"])
        XCTAssertTrue(notes.first?.text.hasPrefix("Sand and") == true)
        XCTAssertEqual(notes.last?.text.trimmingCharacters(in: .whitespacesAndNewlines), "Acid on ore.")
    }

    func testAChangeAndItsUndo() throws {
        let before = file("brain/2026-12-21 Leaching.md")
        let set = try run(.set(["c1", "c2"], addTags: ["Book"], props: [("Status", .string("To read"))]))
        var lib = try library()
        XCTAssertEqual(lib.tag("Book")?.cards, 2)
        XCTAssertEqual(lib.card("c2").map { CardLibraryColumns.asWords($0.props.first { $0.name == "Status" }?.value) }, "To read")
        // what the screen shows at once is what the file says after
        var shown = CardLibrary(try SharedBackend.shared.call("cardList", [], folder: root))
        shown.show(.set(["c2"], props: [("Pages", .number(12))]))
        let more = try run(.set(["c2"], props: [("Pages", .number(12))]))
        lib = try library()
        XCTAssertEqual(shown.card("c2")?.props.map(\.value), lib.card("c2")?.props.map(\.value))
        // both changes back in one step
        try run(CardUndoStep.command(CardUndoStep.join([CardUndoStep.read(set), CardUndoStep.read(more)])))
        XCTAssertEqual(file("brain/2026-12-21 Leaching.md"), before)
        XCTAssertEqual(try library().tag("Book")?.cards, 1)
    }

    func testAViewGoesIntoTheTagsFileAndBack() throws {
        let tag = try XCTUnwrap(try library().tag("Book")), col = CardLibraryColumns.colId("Status")
        let view = JSONValue.object([("id", .string("mine")), ("name", .string("Mine")), ("layout", .string("board")), ("by", .string(col)), ("sort", .array([.object([("col", .string("added")), ("dir", .string("desc"))])]))])
        for c in CardLibraryColumns.viewCommands(before: [], after: [view], tag: tag) { try run(c) }
        let kept = try XCTUnwrap(try library().tag("Book")?.views.first)
        XCTAssertEqual(kept["by"]?.string, "Status", "the file calls a column by the property's name")
        XCTAssertEqual(kept["sort"]?.array?.first?["col"]?.string, "@added")
        XCTAssertEqual(CardLibraryColumns.toTable(kept)["by"]?.string, col)
        for c in CardLibraryColumns.viewCommands(before: [kept], after: [], tag: tag) { try run(c) }
        XCTAssertEqual(try library().tag("Book")?.views.count, 0)
    }

    func testANewCardAndTakingItOut() throws {
        let made = try SharedBackend.shared.call("cardNew", [("title", .string("Buffers")), ("id", .string("abc1234567")), ("tags", .array([.string("Book")]))], folder: root)
        XCTAssertEqual(made["id"]?.string, "abc1234567")
        XCTAssertEqual(try library().card("abc1234567")?.tags, ["Book"])
        try run(CardUndoStep.command(CardUndoStep.read(made)))
        XCTAssertNil(try library().card("abc1234567"))
    }

    func testTheDaysPageLeavesTheCheckIn() throws {
        func page() throws -> DayPageFile { try XCTUnwrap(DayPageFile(try SharedBackend.shared.call("dayPage", [("day", .string("2026-12-22"))], folder: root))) }
        XCTAssertEqual(try page().words, "")
        XCTAssertTrue(try XCTUnwrap(try page().checkin).contains("A calm day."))
        func save(_ words: String, _ was: String) throws {
            _ = try SharedBackend.shared.call("dayPageSave", [("day", .string("2026-12-22")), ("words", .string(words)), ("was", .string(was))], folder: root)
        }
        try save("Read [Dune](nexus-card:c1)", "")
        XCTAssertEqual(try page().words, "Read [Dune](nexus-card:c1)")
        // the laptop began the page too: both stay
        try save("From the iPad", "")
        let words = try page().words
        XCTAssertTrue(words.contains("From the iPad") && words.contains("nexus-card:c1"))
        XCTAssertTrue(file("journal/2026-12-22.md").hasPrefix("# 2026-12-22\n\nA calm day.\n"))
        XCTAssertEqual(DayPageFile.days(try SharedBackend.shared.call("dayPages", [], folder: root)), ["2026-12-22"])
    }
}
