import XCTest
@testable import NexusCore

final class RulesPartsTests: XCTestCase {
    func testTheRulesByHeading() {
        let parts = RulesParts.of("""
        # Rules

        An opening
        in two lines.

        ## Never bend

        1. **Show first.** Every change is
           shown before it is made.
        2. Be brief

        ## Format
        ```
        a:
          b: 1
        ```
        ### Dates
        - `due` is a day
        """)
        XCTAssertEqual(parts, [
            .init(name: "", blocks: [.init(.words, "An opening in two lines.")]),
            .init(name: "Never bend", blocks: [.init(.item, "**Show first.** Every change is shown before it is made."), .init(.item, "Be brief")]),
            .init(name: "Format", blocks: [.init(.code, "a:\n  b: 1"), .init(.heading, "Dates"), .init(.item, "`due` is a day")]),
        ])
        XCTAssertEqual(parts[1].blocks[0].named?.name, "Show first")
        XCTAssertEqual(parts[1].blocks[0].named?.words, "Every change is shown before it is made.")
        XCTAssertNil(parts[1].blocks[1].named)
    }

    func testTheBuiltInRules() {
        let parts = RulesParts.of(ClaudeRules.defaultText)
        XCTAssertEqual(parts.map(\.name).prefix(3), ["", "The rules that never bend", "The data format"])
        XCTAssertEqual(parts[1].blocks.compactMap { $0.named?.name }, ["Show before writing", "Stay inside this folder", "Keep the user in charge of their days", "Be brief"])
        XCTAssertEqual(RulesParts.of("").count, 0)
    }
}
