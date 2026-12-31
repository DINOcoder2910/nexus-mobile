import XCTest
@testable import NexusCore

/// Hand in: the matching as the sheet changes it, its numbers and words (as nexus handin.rs says them), and board.json's `handIn`
/// through this app's own saves.
final class HandInTests: XCTestCase {
    private func plan(_ questions: String = "[]", left: String = "[]", more: String = "[]", pages: Int = 4) throws -> HandIn {
        let p = (0..<pages).map { "[0,\($0 * 1000),800,\($0 * 1000 + 1000)]" }.joined(separator: ",")
        let v = try JSONValue.parse(#"{"paper":"letter","size":[612,792],"pages":[\#(p)],"wide":false,"kept":false,"questions":\#(questions),"left":\#(left),"more":\#(more)}"#)
        return try XCTUnwrap(HandIn(v))
    }

    func testPagesAreMatchedAndCounted() throws {
        var h = try plan(#"[{"name":"Problem 1","pages":[1],"found":true},{"name":"Problem 2","pages":[],"found":true}]"#)
        XCTAssertEqual(h.current?.name, "Problem 2", "the first with no page is picked")
        XCTAssertEqual(h.without, ["Problem 2"])
        XCTAssertEqual(h.loose, [2, 3, 4])
        h.press(4); h.press(2)
        XCTAssertEqual(h.current?.pages, [2, 4])
        h.leave(3)
        XCTAssertEqual(h.said(h.questions[1]), "Pages 2, 3", "a page left out isn't counted")
        XCTAssertTrue(h.loose.isEmpty && h.without.isEmpty)
        XCTAssertEqual(h.kept.map(\.y0), [0, 1000, 3000])
        XCTAssertEqual(HandIn.text(h.list), "Problem 1: page 1\nProblem 2: pages 2–3")
        h.press(3)
        XCTAssertEqual(h.left, [], "a tap puts a page left out back")
        h.leave(2)
        XCTAssertEqual(h.current?.pages, [3, 4], "a page left out answers nothing")
        h.press(4)
        XCTAssertEqual(h.current?.pages, [3])
        XCTAssertEqual(JSONValue.object(h.args("a.board")).text, #"{"path":"a.board","paper":"letter","questions":[{"name":"Problem 1","pages":[1]},{"name":"Problem 2","pages":[3]}],"left":[2]}"#)
    }

    func testTheListIsMadeRenamedAndCut() throws {
        var h = try plan(more: #"[{"name":"Problem 9","pages":[2],"found":true}]"#)
        XCTAssertNil(h.current)
        h.press(1)
        XCTAssertTrue(h.questions.isEmpty, "a tap with no question does nothing")
        h.start(2); h.add()
        XCTAssertEqual(h.questions.map(\.name), ["Question 1", "Question 2", "Question 3"])
        XCTAssertEqual(h.picked, h.questions[2].id)
        h.remove(h.questions[2].id)
        XCTAssertEqual(h.picked, h.questions[1].id, "the one before is picked")
        h.rename(h.questions[0].id, "  ")
        XCTAssertTrue(h.nameless && !h.canSave)
        XCTAssertEqual(h.without, ["A question with no name", "Question 2"])
        h.rename(h.questions[0].id, "problem 9")
        XCTAssertTrue(h.offered.isEmpty, "the same name in other capitals")
        h.rename(h.questions[0].id, "1a")
        h.take("Problem 9")
        XCTAssertEqual(h.current, .init(id: h.picked ?? 0, name: "Problem 9", pages: [2], found: true))
        for p in 1...4 { h.leave(p) }
        XCTAssertFalse(h.canSave, "every page left out")
        XCTAssertEqual(h.list.last?.text, "no page")
    }

    func testWordsAndPlaces() throws {
        XCTAssertEqual([[1, 2, 4], [3], []].map(HandIn.pagesText), ["pages 1–2, 4", "page 3", "no page"])
        XCTAssertEqual(HandIn.few(["1"]), "1")
        XCTAssertEqual(HandIn.few(["1", "2", "3"]), "1, 2 and 3")
        XCTAssertEqual(HandIn.few(["1", "2", "3", "4", "5"]), "1, 2, 3 and 2 more")
        let h = try plan()
        let short = h.place(.init(x0: 0, y0: 0, x1: 612, y1: 500)), tall = h.place(.init(x0: 0, y0: 0, x1: 612, y1: 880))
        XCTAssertEqual([short.x, short.width, short.height], [0, 612, 500])
        XCTAssertEqual(tall.height, 792, accuracy: 0.001, "a little too tall: made smaller, whole")
        XCTAssertEqual(tall.x * 2 + tall.width, 612, accuracy: 0.001, "and in the middle")
        XCTAssertNil(HandIn(.object([("paper", .string("a5"))])))
        XCTAssertEqual(try plan(#"[{"name":"A","pages":[9,2,0,2]}]"#).questions.first?.pages, [2], "only pages that are there")
    }

    // MARK: board.json

    private func meta(_ more: String) throws -> JSONValue { try JSONValue.parse(#"{"format":"nexus-board/1","tile":1024\#(more)}"#) }

    func testBoardJsonIsMergedKeyByKey() throws {
        let base = try meta(#","paper":{"kind":"grid"},"features":["cards"]"#)
        let theirs = try meta(#","paper":{"kind":"grid"},"features":["cards","tape"],"handIn":{"paper":"a4"}"#)
        let mine = try meta(#","paper":{"kind":"dots"},"features":["cards","drafts"]"#)
        let m = LiveBoard.mergeMeta(base: base, theirs: theirs, mine: mine)
        XCTAssertEqual(m["handIn"]?["paper"]?.string, "a4", "what was kept meanwhile stays")
        XCTAssertEqual(m["paper"]?["kind"]?.string, "dots", "and so does what changed here")
        XCTAssertEqual(m["features"]?.array?.compactMap(\.string), ["cards", "tape", "drafts"])
        XCTAssertEqual(LiveBoard.mergeMeta(base: base, theirs: theirs, mine: base), theirs)
        XCTAssertNil(LiveBoard.mergeMeta(base: theirs, theirs: theirs, mine: base)["handIn"], "taken away here: gone")
    }

    /// The matching is kept in board.json while this board is open with ink of its own not saved: the save writes the ink and keeps it.
    func testAnOpenBoardsSaveKeepsTheMatching() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("handin-\(UUID().uuidString)/Set.board")
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("tiles"), withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("board.json")
        func read(_ rel: String) -> String? { try? String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8) }
        func write(_ u: URL, _ t: String) throws { try t.write(to: u, atomically: true, encoding: .utf8) }
        func save(_ c: BoardContent) throws -> BoardContent {
            let r = try LiveBoard.reconcile(c, read: read, write: { try write(dir.appendingPathComponent($0), $1) }, device: "x")
            return try BoardFiles.save(r.content, to: dir, write: write)
        }
        func kept() throws -> JSONValue { try JSONValue.parse(try XCTUnwrap(read("board.json"))) }
        func ink(_ id: String) -> BoardStroke {
            BoardStroke(id: id, ink: "com.apple.ink.pen", color: "#000000FF", points: [[10, 10, 0.5, 1, 1, 0, 2, 2, 1], [20, 20, 0.5, 1, 1, 0.1, 2, 2, 1]])
        }
        try write(file, BoardFormat.boardJSON())
        var c = try BoardFiles.load(dir)
        c.strokes.append(ink("one"))
        // kept by the backend after this board was read
        let hand = try JSONValue.parse(#"{"paper":"letter","questions":[{"name":"Problem 1","pages":[1]}],"left":[]}"#)
        try write(file, BoardFormat.metaText(try kept().setting("handIn", hand)))
        c = try save(c)
        XCTAssertEqual(try kept()["handIn"], hand, "ink alone")
        XCTAssertEqual(try BoardFiles.load(dir).strokes.map(\.id), ["one"])
        // the board's paper changed here too, so this save writes board.json
        c.strokes.append(ink("two"))
        c.meta = c.meta?.setting("paper", .object([("kind", .string("grid"))]))
        c = try save(c)
        XCTAssertEqual(try kept()["handIn"], hand, "board.json written by this app keeps it")
        XCTAssertEqual(try kept()["paper"]?["kind"]?.string, "grid")
        XCTAssertEqual(try BoardFiles.load(dir).strokes.map(\.id).sorted(), ["one", "two"])
        XCTAssertEqual(c.meta, c.metaOnDisk)
        // a board.json that can't be read, or a newer one, is not merged into
        try write(file, "{nope")
        c.meta = c.meta?.setting("paper", nil)
        XCTAssertNoThrow(try LiveBoard.reconcile(c, read: read, write: { _, _ in }, device: "x"))
    }

    /// The commands themselves, over the shared core: only with a core that has them (nexus handin.rs, Dec 27 2026).
    func testTheCoreKeepsItBesideTheInk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("handin-core-\(UUID().uuidString)")
        let core = SharedBackend()
        defer { core.close(); try? FileManager.default.removeItem(at: root) }
        let rel = "notebooks/Physics/Problem set 4.board", dir = root.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("tiles"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("text"), withIntermediateDirectories: true)
        try "nexus: 2\nfields: {}\nviewers: {}\n".write(to: root.appendingPathComponent("nexus.yaml"), atomically: true, encoding: .utf8)
        try BoardFormat.boardJSON().write(to: dir.appendingPathComponent("board.json"), atomically: true, encoding: .utf8)
        guard core.knows("handInPlan", folder: root) else { throw XCTSkip("this core has no Hand in yet") }
        func write(_ u: URL, _ t: String) throws { try t.write(to: u, atomically: true, encoding: .utf8) }
        var c = try BoardFiles.load(dir)
        for (i, y) in [0.0, 2000].enumerated() { c.items.append(BoardItem(id: "t\(i)", type: "text", x: 0, y: y, fields: [("w", .number(400)), ("h", .number(40))])); c.texts["t\(i)"] = "Problem \(i + 1)" }
        c = try BoardFiles.save(c, to: dir, write: write)
        let ask: [(String, JSONValue)] = [("path", .string(rel))]
        try core.call("boardOpen", ask, folder: root)
        var h = try XCTUnwrap(HandIn(try core.call("handInPlan", ask, folder: root)))
        XCTAssertEqual(h.questions.map(\.name), ["Problem 1", "Problem 2"])
        XCTAssertEqual(h.questions.map(\.pages), [[1], [2]])
        let tiles = c.tilesOnDisk
        h.rename(h.questions[0].id, "One")
        try core.call("handInKeep", h.args(rel), folder: root)
        try core.call("boardClose", ask, folder: root)
        let now = try BoardFiles.load(dir)
        XCTAssertEqual(now.tilesOnDisk, tiles, "keeping the matching writes no tile")
        XCTAssertNil(now.readOnly)
        XCTAssertEqual(now.meta?["handIn"]?["questions"]?.array?.first?["name"]?.string, "One")
    }
}
