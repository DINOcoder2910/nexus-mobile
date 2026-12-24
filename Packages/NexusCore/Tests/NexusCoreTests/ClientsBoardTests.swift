import XCTest
@testable import NexusCore

/// The Community's board as the iPad and iPhone read it, and the one file they write for it: the waiting news.
final class ClientsBoardTests: XCTestCase {
    var data: URL!
    let now = Date(timeIntervalSince1970: 1_772_600_000)
    let utc = TimeZone(secondsFromGMT: 0)!
    let path = "clients/community/news-draft.json"

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("board-\(UUID().uuidString)")
        for (k, v) in ClientsSample.files(now: now) { try put(k, v) }
        for (k, v) in ClientsSample.boardFiles(now: now) { try put(k, v) }
    }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    func put(_ rel: String, _ text: String) throws {
        let f = data.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
    }
    func board() throws -> ClientBoard { try XCTUnwrap(Clients.all(in: data)["community"]?.board) }
    func save(_ title: String, _ text: String, was: String?) -> ClientNewsChange {
        Clients.saveNewsDraft(title: title, text: text, was: was, of: "community", in: data, now: now, timeZone: utc)
    }

    func testTheAsks() throws {
        XCTAssertNil(Clients.all(in: data)["northgate"]?.board, "no board.json, no board")
        let b = try board()
        XCTAssertEqual(b.asks.map(\.id), ["a-calendar", "a-drag", "a-cards", "a-print", "a-text"], "the most votes first, what is done last")
        XCTAssertEqual(b.asks.map(\.state.word), ["Asked for", "Being built", "In beta", "Asked for", "Done"])
        XCTAssertEqual(b.asks.map(\.waiting), [false, false, false, true, false])
        XCTAssertEqual(b.asks.map(\.votesWords), ["12 votes", "7 votes", "5 votes", "1 vote", "9 votes"])
        XCTAssertEqual(b.asks[0].note, "Planned for January")
        XCTAssertNil(b.asks[1].note)
        XCTAssertEqual(b.asks[0].about(put: "Sat"), "@mila, @tomas show their name, put up Sat.")
        XCTAssertEqual(b.asks[2].about(put: nil), "In the beta since version 1.4.0, @ines shows their name.")
        XCTAssertEqual(b.asks[3].about(put: "today"), "Asked for, Nobody shows their name on it, put up today.")
        XCTAssertEqual(b.words, "5 asks, 34 votes, news ready to send")
        XCTAssertEqual(b.ask(of: "w-calendar")?.onBoard, "On the board, 12 votes")
        XCTAssertNil(b.ask(of: "w-dark"))
        XCTAssertNil(b.ask(of: ""))
        XCTAssertEqual(b.news.map(\.id), ["n-text", "n-board"])
    }

    func testWhoVotesAndWhoHasBeta() throws {
        let b = try board()
        XCTAssertEqual(b.beta, ["ines"])
        XCTAssertEqual(b.asks[0].voters, ["mila", "tomas", "ines"], "Mila asked for it, so she votes for it")
        XCTAssertEqual(b.voted(by: "ines").map(\.id), ["a-calendar", "a-cards", "a-text"])
        XCTAssertEqual(b.voted(by: "noah").map(\.id), [], "he took his own vote back")
    }

    /// board.json with things this version doesn't know, or that aren't whole
    func testABoardThatIsOdd() throws {
        try put("clients/community/votes.json", "not json")
        try put(path, "{\"title\":\" \",\"text\":\"\"}")
        try put("clients/community/board.json", #"{"asks":[{"title":"no id"},{"id":"a","title":"A","state":"later","how":"waiting","why":"Too many posts"}],"more":1}"#)
        let b = try board()
        XCTAssertEqual(b.asks.map(\.id), ["a"])
        XCTAssertEqual([b.asks[0].state.word, b.asks[0].why ?? ""], ["Asked for", "Too many posts"])
        XCTAssertEqual(b.news, [])
        XCTAssertNil(b.draft, "a draft without words is none")
        XCTAssertEqual(b.words, "1 ask, 0 votes")
        try put("clients/community/board.json", "{}")
        XCTAssertEqual(try board().words, "Nothing on it yet")
    }

    func testHisNews() throws {
        try FileManager.default.removeItem(at: data.appendingPathComponent(path))
        guard case .change(let c) = save("  New \n", "Two\nlines", was: nil) else { return XCTFail("a first draft wasn't written") }
        XCTAssertEqual(c.write, ClientWrite(path: path, text: #"{"title":"New","text":"Two\nlines","why":"","by":"me","at":"2026-03-04T04:53:20+00:00"}"# + "\n"))
        XCTAssertNil(c.back)
        XCTAssertEqual(save(" ", "\n", was: nil), .nothing)
        XCTAssertEqual(Clients.saveNewsDraft(title: "a", text: "b", was: nil, of: "../x", in: data), .nothing)
        guard case .change(let long) = save(String(repeating: "t", count: 130), String(repeating: "x", count: 4100), was: nil), let v = try? JSONValue.parse(long.write?.text ?? "") else { return XCTFail("no long draft") }
        XCTAssertEqual([v["title"]?.string?.count, v["text"]?.string?.count], [120, 4000])
        XCTAssertEqual(ClientNewsDraft.cut("abc", 2), "ab")
    }

    func testClaudesDraftChanged() throws {
        let d = try XCTUnwrap(board().draft)
        XCTAssertEqual([d.title, d.text], [ClientsSample.newsTitle, ClientsSample.newsText])
        XCTAssertFalse(d.mine)
        guard case .change(let c) = save(d.title, "My words", was: d.raw), let w = c.write else { return XCTFail("the edit wasn't written") }
        XCTAssertEqual(c.back?.text, d.raw)
        try put(w.path, w.text)
        let mine = try XCTUnwrap(board().draft)
        XCTAssertTrue(mine.mine)
        XCTAssertEqual([mine.text, mine.why], ["My words", d.why])
    }

    /// The laptop's newer draft, or one that was sent, is never written over or removed.
    func testADraftThatMoved() throws {
        let d = try XCTUnwrap(board().draft)
        let newer = #"{"title":"Newer","text":"From the laptop","why":"","by":"loop","at":"2026-03-04T05:00:00.000Z"}"#
        try put(path, newer)
        XCTAssertEqual(save("Mine", "Mine", was: d.raw), .moved)
        XCTAssertEqual(save("Mine", "Mine", was: nil), .moved, "news he began when there was no draft")
        XCTAssertEqual(Clients.dropNewsDraft(was: d.raw, of: "community", in: data), .moved)
        XCTAssertEqual(try String(contentsOf: data.appendingPathComponent(path), encoding: .utf8), newer)
        guard case .change(let c) = Clients.dropNewsDraft(was: newer, of: "community", in: data) else { return XCTFail("the draft he sees can be put away") }
        XCTAssertEqual([c.remove, c.back?.path, c.back?.text], [path, path, newer])
        XCTAssertTrue(Clients.hasNewsDraft(of: "community", in: data))
        try FileManager.default.removeItem(at: data.appendingPathComponent(path))
        XCTAssertFalse(Clients.hasNewsDraft(of: "community", in: data))
        XCTAssertEqual(save("Mine", "Mine", was: newer), .moved, "sent from the laptop meanwhile")
    }
}
