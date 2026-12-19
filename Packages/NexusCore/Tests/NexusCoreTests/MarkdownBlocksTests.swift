import XCTest
@testable import NexusCore

/// Claude's replies as blocks (MarkdownBlocks, the laptop's Md.tsx): the Spanish tutor's reply of Dec 16 2026 that showed as pipes
final class MarkdownBlocksTests: XCTestCase {
    typealias B = MarkdownBlocks.Block

    func testATableAfterASentenceWithNoBlankLine() {
        let b = MarkdownBlocks.parse("Six structures:\n| Structure | Trabajo |\n|---|--:|\n| **Si tuviera** + conditional | trabajaría |\n| Espero que | sea |")
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b.first, B.paragraph(["Six structures:"]))
        guard case .table(let head, let align, let rows)? = b.last else { return XCTFail("no table: \(b)") }
        XCTAssertEqual(head, ["Structure", "Trabajo"])
        XCTAssertEqual(align, [.plain, .trailing])
        XCTAssertEqual(rows, [["**Si tuviera** + conditional", "trabajaría"], ["Espero que", "sea"]])
    }

    func testPipedRowsWithoutTheLineAndAnEscapedPipe() {
        let b = MarkdownBlocks.parse("| a | b |\n| 1 | x \\| y |")
        XCTAssertEqual(b, [.table(head: ["a", "b"], align: [], rows: [["1", "x | y"]])])
    }

    func testHeadingsListsQuotesAndRules() {
        let b = MarkdownBlocks.parse("## How to form it\nTake the *yo* form:\n1. Drop the **-o**.\n2. Swap the vowel\n   (ar takes e).\n\n- one\n  - inner\n\n- two\n\n> Si tuviera tiempo\n> viajaría\n\n---\nEnd")
        XCTAssertEqual(b, [
            .heading(level: 2, text: "How to form it"),
            .paragraph(["Take the *yo* form:"]),
            .list(ordered: true, start: 1, items: [.init(text: "Drop the **-o**.", sub: false), .init(text: "Swap the vowel (ar takes e).", sub: false)]),
            .list(ordered: false, start: 1, items: [.init(text: "one", sub: false), .init(text: "inner", sub: true), .init(text: "two", sub: false)]),
            .quote("Si tuviera tiempo\nviajaría"),
            .rule,
            .paragraph(["End"]),
        ])
    }

    func testParagraphLinesStayTogether() {
        XCTAssertEqual(MarkdownBlocks.parse("one\ntwo\n\nthree"), [.paragraph(["one", "two"]), .paragraph(["three"])])
    }
}
