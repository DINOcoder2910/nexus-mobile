import XCTest
@testable import NexusCore

/// The card's page without a screen: its rows, what a change shows, a tag's commands (nexus desktop/src/brain/propkinds.ts).
final class CardPropsTests: XCTestCase {
    private func full() throws -> CardFull {
        try XCTUnwrap(CardFull(JSONValue.parse(#"""
        {"id":"c1","path":"brain/a.md","title":"Structure","kind":"photo","file":"brain/files/a.jpg","text":"![](files/a.jpg)\n\nWords.","tags":["Book","For TOK"],
         "props":{"pages":212,"Old":["x","y"],"Status":"Reading"},
         "tagProps":[{"name":"Book","color":"orange","props":[{"name":"Status","kind":"choice","options":[{"name":"Reading","color":"yellow"}]},{"name":"Pages","kind":"number"}]},
                     {"name":"For TOK","color":"purple","props":[{"name":"status","kind":"text"},{"name":"Used","kind":"yesno"}]}]}
        """#)))
    }

    func testRows() throws {
        let c = try full(), r = c.rows
        XCTAssertEqual(r.map(\.prop.name), ["Status", "Pages", "Used", "Old"])
        XCTAssertEqual(r[0].tags.map(\.name), ["Book", "For TOK"], "a property two tags share is one row")
        XCTAssertEqual(r[1].value, .number(212), "a value is found in any case")
        XCTAssertNil(r[2].value)
        XCTAssertEqual(r[3].prop.kind, .many)
        XCTAssertTrue(r[3].tags.isEmpty)
        XCTAssertEqual(c.picture, "![](files/a.jpg)")
    }

    func testShownBeforeItIsWritten() throws {
        var c = try full()
        c.show(.set(["c1"], addTags: ["Lab"], removeTags: ["book"], props: [("Pages", .null), ("Used", .bool(true))]), known: [CardTag(name: "Lab", color: "green")])
        XCTAssertEqual(c.tags.map(\.name), ["For TOK", "Lab"])
        XCTAssertEqual(c.tags.last?.color, "green")
        XCTAssertEqual(c.rows.first { $0.prop.name == "Used" }?.value, .bool(true))
        XCTAssertFalse(c.row.props.contains { $0.name == "pages" })
        let before = c
        c.show(.set(["another"], removeTags: ["Lab"]))
        XCTAssertEqual(c, before)
    }

    func testAPropertyChanged() throws {
        let tags = try full().tags
        let more = CardEdits.adding("Read", to: tags[0].props[0])
        XCTAssertEqual(more.options.map(\.name), ["Reading", "Read"])
        XCTAssertEqual(more.options.last?.color, "red")
        XCTAssertEqual(CardEdits.adding("reading", to: more), more)
        let saved = CardEdits.change("Pages", on: tags, to: CardProp(name: "Pages", kind: .text, options: more.options))
        XCTAssertEqual(saved.count, 1, "only the tag that has it")
        XCTAssertNil(saved[0].args.last?.1.array?.last?["options"], "words have no choices")
        XCTAssertEqual(CardEdits.change("Pages", on: tags, to: nil)[0].args.last?.1.array?.count, 1)
    }

    func testTyped() {
        XCTAssertEqual(CardEdits.number("1,5"), .number(1.5))
        XCTAssertEqual(CardEdits.number("12 500"), .number(12500))
        XCTAssertEqual(CardEdits.number("1,250"), .number(1250))
        XCTAssertEqual(CardEdits.number("about 300"), .string("about 300"))
        XCTAssertEqual(CardEdits.number("nan"), .string("nan"))
        XCTAssertEqual(CardEdits.number(" "), .null)
        XCTAssertNotNil(CardEdits.nameWrong("Title"))
        XCTAssertNotNil(CardEdits.nameWrong("a: b"))
        XCTAssertNil(CardEdits.nameWrong("Status"))
    }

    func testPictureAndMention() {
        XCTAssertEqual(CardPicture.split("no picture").words, "no picture")
        let s = CardPicture.split("![](files/a.jpg)\n\nWords.")
        XCTAssertEqual(CardPicture.join(s.picture, s.words), "![](files/a.jpg)\n\nWords.")
        XCTAssertEqual(CardPicture.join(s.picture, " "), "![](files/a.jpg)")
        let a = CardMention.around("Wrote the structure in 1962", "The Structure")
        XCTAssertEqual([a.before, a.name, a.after], ["Wrote ", "the structure", " in 1962"])
    }
}
