import XCTest
@testable import NexusCore

/// Claude's memory topic files read and changed one line at a time (the laptop's MemoryCard.tsx factsOf and lineSet).
final class ClaudeMemoryTests: XCTestCase {
    let text = "# School\n\nIB Diploma, exams May 2027.\n\n- Takes Chemistry HL (2026-12-01)\n- Likes short answers\n"

    func testFactsAndTitle() {
        let (title, facts) = ClaudeMemory.facts(text)
        XCTAssertEqual(title, "School")
        XCTAssertEqual(facts, [ClaudeMemory.Fact(at: 4, text: "Takes Chemistry HL", day: "2026-12-01"),
                               ClaudeMemory.Fact(at: 5, text: "Likes short answers", day: nil)])
    }

    func testChangeAndForgetKeepTheRest() {
        let changed = ClaudeMemory.lineSet(text, at: 4, to: ClaudeMemory.line("Takes  Chemistry HL and Physics HL", day: "2026-12-12"))
        XCTAssertEqual(changed, "# School\n\nIB Diploma, exams May 2027.\n\n- Takes Chemistry HL and Physics HL (2026-12-12)\n- Likes short answers\n")
        let forgot = ClaudeMemory.lineSet(text, at: 5, to: nil)
        XCTAssertEqual(forgot, "# School\n\nIB Diploma, exams May 2027.\n\n- Takes Chemistry HL (2026-12-01)\n")
        XCTAssertEqual(ClaudeMemory.lineSet(text, at: 99, to: nil), text, "a line that isn't there changes nothing")
    }

    func testTopicsLeaveOutTheIndexAndTheLog() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mem-\(UUID().uuidString)")
        let dir = root.appendingPathComponent(ClaudeMemory.dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "# What Claude remembers\n".write(to: dir.appendingPathComponent("MEMORY.md"), atomically: true, encoding: .utf8)
        try "# What Claude changed\n".write(to: dir.appendingPathComponent("log.md"), atomically: true, encoding: .utf8)
        try text.write(to: dir.appendingPathComponent("school.md"), atomically: true, encoding: .utf8)
        try "no heading\n".write(to: dir.appendingPathComponent("loose.md"), atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        let t = ClaudeMemory.topics(in: root)
        XCTAssertEqual(t.map(\.name), ["school.md"])
        XCTAssertEqual(t.first?.title, "School")
        XCTAssertEqual(t.first?.facts.count, 2)
    }
}
