import XCTest
@testable import NexusCore

/// What Contents lists (dev/shared/contents.json) and what Focus leaves clear (the laptop's dev/unit-guides.mjs).
final class BoardContentsTests: XCTestCase {
    private func line(_ r: BoardContents.Row, _ deep: Int = 0) -> [String] {
        [deep == 0 ? r.title : String(repeating: ">", count: deep) + " " + r.title] + (r.kids ?? []).flatMap { line($0, deep + 1) }
    }
    private func thing(_ v: JSONValue) throws -> BoardContents.Thing {
        let b: [Double] = (v["box"]?.array ?? []).compactMap(\.number)
        XCTAssertEqual(b.count, 4)
        return .init(id: try XCTUnwrap(v["id"]?.string), type: try XCTUnwrap(v["type"]?.string), title: v["title"]?.string ?? "", box: .init(b[0], b[1], b[2], b[3]))
    }

    func testSharedCases() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "contents", withExtension: "json", subdirectory: "Fixtures/shared"))
        let all: [JSONValue] = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))["cases"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for c in all {
            let things = try (c["items"]?.array ?? []).map(thing)
            let homes = BoardSections.homes(things.map { .init(id: $0.id, box: $0.box, section: $0.type == "section") })
            let t = BoardContents.tree(things, homes: homes)
            XCTAssertEqual(t.sections.flatMap { line($0) }, c["list"]?.array?.compactMap(\.string), c["name"]?.string ?? "")
            XCTAssertEqual(t.loose.map(\.title), c["loose"]?.array?.compactMap(\.string), c["name"]?.string ?? "")
        }
    }

    func testFoundAndLookedAt() {
        let inner = BoardContents.Row(id: "i", type: "section", title: "Inner", box: .init(10, 10, 50, 50), kids: [.init(id: "t", type: "text", title: "Rates", box: .init(12, 12, 20, 20))])
        let rows: [BoardContents.Row] = [.init(id: "o", type: "section", title: "Outer", box: .init(0, 0, 400, 400), kids: [inner]),
                                         .init(id: "x", type: "section", title: "Else", box: .init(900, 0, 1000, 100), kids: [])]
        XCTAssertEqual(BoardContents.filtered(rows, " rate ").first?.kids?.first?.kids?.map(\.id), ["t"])
        XCTAssertEqual(BoardContents.filtered(rows, "inner").first?.kids, [inner])
        XCTAssertTrue(BoardContents.filtered(rows, "zinc").isEmpty)
        XCTAssertEqual(BoardContents.lookedAt(rows, view: .init(20, 20, 40, 40)), "i")
        XCTAssertEqual(BoardContents.lookedAt(rows, view: .init(380, 0, 1100, 100)), "x")
        XCTAssertNil(BoardContents.lookedAt(rows, view: .init(2000, 0, 2100, 100)))
    }

    func testBlockTitles() {
        XCTAssertEqual(BoardContents.blockTitle("\n## Rates of *reaction*\nwords"), "Rates of reaction")
        XCTAssertEqual(BoardContents.blockTitle("one two three four five six seven eight"), "one two three four five six seven…")
        XCTAssertEqual(BoardContents.blockTitle("**Everything about bonding is in this one bold line**"), "Everything about bonding is in this one bold line")
        XCTAssertEqual(BoardContents.blockTitle(" \n"), "")
    }

    func testFocus() {
        let joins: [(id: String, ends: [String])] = [("a1", ["x", "y"]), ("a2", ["y", "z"]), ("a3", ["s", "z"])]
        let holds: (String) -> Set<String> = { $0 == "s" ? ["in"] : [] }
        XCTAssertEqual(BoardContents.focus(["x"], joins: joins, holds: holds).all, ["x", "a1", "y"])
        let s = BoardContents.focus(["s"], joins: joins, holds: holds)
        XCTAssertEqual(s.core, ["s", "in"])
        XCTAssertEqual(s.all, ["s", "in", "a3", "z"])
        XCTAssertEqual(BoardContents.focus(["a2"], joins: joins, holds: holds).all, ["a2", "y", "z"])
    }
}
