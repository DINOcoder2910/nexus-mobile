import XCTest
@testable import NexusCore

/// The laptop's Claude panel chats in the data folder (nexus desktop/backend/src/claudechats.rs, Dec 7 2026), listed read-only on the
/// iPad: newest first, one kind at a time, only files whose id is a panel id.
final class LaptopChatsTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("laptop-chats-\(UUID().uuidString)")
        let chats = dir.appendingPathComponent(LaptopChats.folder)
        try FileManager.default.createDirectory(at: chats, withIntermediateDirectories: true)
        func put(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: chats.appendingPathComponent(name)) }
        try put("c1765100000000.json", #"{"id":"c1765100000000","kind":"main","title":"Plan the chemistry week","started":1765100000000,"at":1765100500000,"open":false,"msgs":[{"who":"you","text":"Plan the chemistry week","at":1765100000000},{"who":"claude","text":"Here is a plan","at":1765100100000},{"who":"you","text":"Move Friday","at":1765100500000}]}"#)
        try put("c1765100000000.md", "# Plan the chemistry week\n")
        try put("c1765200000000.json", #"{"id":"c1765200000000","kind":"main","title":"","at":1765200000000,"msgs":[{"who":"you","text":"Hi","at":1765200000000}]}"#)
        try put("a1765300000000.json", #"{"id":"a1765300000000","kind":"apps","title":"Northwestern aid","at":1765300000000,"msgs":[]}"#)
        try put("c99.json", #"{"id":"c98","kind":"main","title":"Not its own id","at":1,"msgs":[]}"#)
        try put("notes.json", #"{"id":"notes"}"#)
        try put("c1765400000000.json", "not json")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testTheLaptopsChatsNewestFirst() {
        let main = LaptopChats.list(dir, kind: "main")
        XCTAssertEqual(main.map(\.id), ["c1765200000000", "c1765100000000"])
        XCTAssertEqual(main[0].title, "Chat", "no title reads as Chat")
        XCTAssertEqual(main[1].title, "Plan the chemistry week")
        XCTAssertEqual(main[1].asked, 2)
        XCTAssertEqual(main[1].at, 1765100500000)
        XCTAssertEqual(main[1].mdPath, "claude/chats/c1765100000000.md")
        XCTAssertEqual(LaptopChats.list(dir).map(\.id), ["a1765300000000", "c1765200000000", "c1765100000000"])
        XCTAssertEqual(LaptopChats.list(dir, kind: "apps").map(\.title), ["Northwestern aid"])
        XCTAssertEqual(LaptopChats.list(dir.appendingPathComponent("nowhere")), [])
    }

    func testTheReadableCopyAsTheIPadShowsIt() {
        let md = "# Plan the week\n\nClaude panel chat · 2026-12-06 17:00 · 1 asked\n\n<!-- A copy to read. Nexus keeps this chat in c1.json beside it: a change here is not read back. -->\n\n## You · 17:00\n\nPlan the week\n"
        XCTAssertEqual(LaptopChats.readable(md), "**Plan the week**\n\nClaude panel chat · 2026-12-06 17:00 · 1 asked\n\n\n**You · 17:00**\n\nPlan the week")
    }

    func testOnlyPanelIds() {
        XCTAssertTrue(LaptopChats.validId("c1765100000000"))
        XCTAssertTrue(LaptopChats.validId("i1"))
        XCTAssertFalse(LaptopChats.validId("c"))
        XCTAssertFalse(LaptopChats.validId("x1765100000000"))
        XCTAssertFalse(LaptopChats.validId("c12/../x"))
        XCTAssertFalse(LaptopChats.validId("c123456789012345678"))
        XCTAssertEqual(LaptopChats.kindOf("a12"), "apps")
        XCTAssertEqual(LaptopChats.kindOf("i12"), "interview")
        XCTAssertEqual(LaptopChats.kindOf("c12"), "main")
    }

    /// The one box finds an earlier chat by its words, as the laptop's Ctrl K (claudechats.rs `list` with `q`): the title or any
    /// message, case aside, newest first; what he typed is matched as he typed it (`shown`).
    func testEarlierChatsAreFoundByTheirWords() {
        let all = LaptopChats.withWords(dir, kind: "main")
        XCTAssertEqual(all.map(\.chat.id), ["c1765200000000", "c1765100000000"])
        XCTAssertEqual(LaptopChats.matching(all, "  FRIDAY ").map(\.id), ["c1765100000000"], "a message's words, case aside")
        XCTAssertEqual(LaptopChats.matching(all, "chemistry week").map(\.id), ["c1765100000000"], "the title")
        XCTAssertEqual(LaptopChats.matching(all, "hi").map(\.id), ["c1765200000000"], "a chat with no title, by its message")
        XCTAssertEqual(LaptopChats.matching(all, "plan", limit: 1).map(\.id), ["c1765100000000"])
        XCTAssertEqual(LaptopChats.matching(all, "  "), [])
        XCTAssertEqual(LaptopChats.matching(all, "northwestern"), [], "another kind's chat isn't in main's list")
        let v = try? JSONValue.parse(#"{"title":"T","msgs":[{"who":"you","text":"long prompt with context","shown":"What I typed"},{"who":"claude","text":"An Answer"}]}"#)
        XCTAssertEqual(v.map { LaptopChats.words($0) }, "t\nwhat i typed\nan answer")
    }
}
