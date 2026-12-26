import XCTest
@testable import NexusCore

/// Voice that acts while he is still speaking (Roadmap i653ligi): the words that stand (HearingWords) and the loop (VoiceLoop) on a
/// page and a Claude made here, with the shared backend's own rules. The rules' answers are SharedCasesTests.testWebVoice.
@MainActor
final class VoiceLoopTests: XCTestCase {
    /// a page with a link, a box and a Send button; a second tab
    final class Page: VoiceHands {
        var done: [String] = []
        var looks = 0
        var tab = "a"
        var question = "Press the button “Send”"
        var none = false
        /// what one more look or act does (he switches tabs, the page changes)
        var onCheck: (() -> Void)?
        func look() async throws -> JSONValue {
            looks += 1
            await Task.yield()
            if none { throw ClaudeError("No page is open.") }
            return try JSONValue.parse(#"{"url":"https://x.org/a","title":"A","text":"Words","parts":[{"ref":1,"role":"link","name":"Lab report"},{"ref":2,"role":"box","name":"Message"},{"ref":3,"role":"button","name":"Send","risky":true}]}"#)
        }
        func check(_ act: JSONValue) async throws -> String? {
            defer { onCheck?() }
            return act["ref"]?.number == 3 ? question : nil
        }
        func act(_ act: JSONValue) async throws {
            await Task.yield()
            done.append([act["do"], act["ref"], act["to"], act["url"], act["text"]].compactMap { v in v.map { $0.string ?? $0.text } }.joined(separator: " "))
        }
        func tabs() -> [JSONValue] { [.object([("n", .number(1)), ("title", .string("A")), ("last", .bool(true))])] }
        func settle() async {}
        func front() -> String { tab }
    }

    /// replies in order, a line at a time; `gate` holds the line it is on until something else has happened
    final class Fake: VoiceMind {
        var replies: [[String]] = []
        var asked: [String] = []
        var cancelled = false
        var renewed = 0
        var before: ((String) async -> Void)?
        func turn(_ text: String, line: @MainActor (String) async -> Void) async throws {
            asked.append(text)
            cancelled = false
            for l in replies.isEmpty ? ["done"] : replies.removeFirst() {
                await before?(l)
                if cancelled { return }
                await line(l)
            }
        }
        func cancel() { cancelled = true }
        func renew() { renewed += 1 }
    }

    let page = Page(), claude = Fake()
    var events: [VoiceEvent] = []
    /// the test's own folder, once `make` has made one (nil: there is nothing to take away)
    var root: URL?

    func make() throws -> VoiceLoop {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)", isDirectory: true)
        self.root = root
        try SampleFolder.make(at: root, today: "2026-12-23")
        let backend = SharedBackend()
        let v = VoiceLoop(rules: { cmd, args in try? backend.call(cmd, args, folder: root) }, hands: page, mind: claude)
        v.tell = { [weak self] e in self?.events.append(e) }
        return v
    }

    override func tearDown() async throws { if let root { try? FileManager.default.removeItem(at: root) } }

    /// speaks a stretch as the recogniser gives it, one more word each time, then the pause
    func say(_ v: VoiceLoop, _ text: String) {
        var w = HearingWords()
        let words = text.split(separator: " ")
        for i in 1...words.count { if let t = w.heard(words.prefix(i).joined(separator: " ")) { v.hear(t) } }
        if let t = w.still() { v.hear(t) }
        if let t = w.end() { v.hear(t) }
    }
    func until(_ what: String, _ ok: @escaping () -> Bool) async {
        for _ in 0..<2000 {
            if ok() { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTFail(what)
    }

    // MARK: the words that stand

    func testWordsStandWhenTwoTextsAgree() async {
        var w = HearingWords()
        XCTAssertEqual(w.heard("Open"), .init(""))
        XCTAssertEqual(w.heard("Open tribe"), .init("Open"))
        XCTAssertEqual(w.heard("open Drive"), .init("open"))
        XCTAssertEqual(w.loose, "Drive")
        // a comma or a capital that comes late is the same word, as it is now
        XCTAssertEqual(w.heard("open drive, scroll"), .init("open drive,"))
        XCTAssertEqual(w.still(), .init("open drive, scroll", still: true))
        XCTAssertEqual(w.loose, "")
    }

    func testAPauseEndsTheStretch() async {
        var w = HearingWords()
        XCTAssertNil(w.end())
        _ = w.heard("scroll down")
        XCTAssertEqual(w.end(), .init("scroll down", still: true, end: true))
        XCTAssertNil(w.still(), "nothing new")
        XCTAssertNil(w.end())
        XCTAssertNil(w.heard("Scroll down."), "the full stop of the stretch before is nothing new")
        XCTAssertEqual(w.heard("Scroll down. Go"), .init(""))
        XCTAssertEqual(w.heard("Scroll down. Go back"), .init("Go"))
        // the recogniser starts over
        w.fresh()
        XCTAssertEqual(w.heard("Yes"), .init(""))
        XCTAssertEqual(w.end(), .init("Yes", still: true, end: true))
    }

    func testClaudesWordsComeOutInLines() async {
        var l = VoiceLoop.Lines()
        XCTAssertEqual(l.add("cli"), [])
        XCTAssertEqual(l.add("ck 3\n\ntype"), ["click 3"])
        XCTAssertEqual(l.add(" 4 a\r\ndo"), ["type 4 a"])
        XCTAssertEqual(l.last(), "do")
        XCTAssertNil(l.last())
    }

    // MARK: the loop

    func testPlainStepsRunInOrderWithoutClaude() async throws {
        let v = try make()
        say(v, "open Drive, scroll down and click the lab report")
        await v.finished()
        XCTAssertEqual(page.done, ["open https://drive.google.com/", "scroll down", "click 1"])
        XCTAssertEqual(claude.asked, [], "no Claude for any of it")
        XCTAssertFalse(v.isBusy)
    }

    func testTheRestGoesToClaudeWithWhatRan() async throws {
        let v = try make()
        claude.replies = [["type 2 Hello", "done"]]
        say(v, "scroll down and write hello in the message")
        await v.finished()
        XCTAssertEqual(page.done, ["scroll down", "type 2 Hello"])
        XCTAssertEqual(claude.asked.count, 1)
        XCTAssertTrue(claude.asked[0].contains("[1]") || claude.asked[0].contains("Lab report"), claude.asked[0])
        XCTAssertTrue(claude.asked[0].contains("scroll down"), "it hears what already ran")
    }

    func testItLooksAgainUntilClaudeIsDone() async throws {
        let v = try make()
        claude.replies = [["click 1"], ["look"], ["say It is there.", "done"]]
        say(v, "find out whether the lab report is there")
        await v.finished()
        XCTAssertEqual(claude.asked.count, 3)
        XCTAssertTrue(events.contains(.say("It is there.")), "\(events)")
    }

    func testItGivesUpAfterTwelveLooks() async throws {
        let v = try make()
        claude.replies = Array(repeating: ["look"], count: 30)
        say(v, "find out whether the lab report is there")
        await v.finished()
        XCTAssertEqual(claude.asked.count, VoiceLoop.maxLooks)
    }

    func testASendWaitsForHisYesWithTheRest() async throws {
        let v = try make()
        say(v, "click send and scroll down")
        await until("it asks") { v.isAsking }
        XCTAssertEqual(page.done, [])
        XCTAssertTrue(events.contains(.asks(page.question)))
        say(v, "yes")
        await v.finished()
        XCTAssertEqual(page.done, ["click 3", "scroll down"])
    }

    func testHisNoLeavesItAndGoesOn() async throws {
        let v = try make()
        say(v, "click send and scroll down")
        await until("it asks") { v.isAsking }
        say(v, "no")
        await v.finished()
        XCTAssertEqual(page.done, ["scroll down"])
    }

    func testAYesCountsOnlyForThePageAsItWas() async throws {
        let v = try make()
        claude.replies = [["click 3", "done"]]
        say(v, "click send")
        await until("it asks") { v.isAsking }
        page.question = "Press the button “Delete”"
        v.answer(true)
        await v.finished()
        XCTAssertEqual(page.done, [])
    }

    func testAnotherTabsNumbersAreNotUsed() async throws {
        let v = try make()
        claude.replies = [["scroll down", "click 1", "done"], ["done"]]
        claude.before = { [page] l in if l == "click 1" { page.tab = "b" } }
        say(v, "write to him about the lab report")
        await v.finished()
        XCTAssertEqual(page.done, ["scroll down"], "it looks at the new tab first")
        XCTAssertEqual(claude.asked.count, 2)
    }

    func testACorrectionDropsTheRestOfTheReply() async throws {
        let v = try make()
        claude.replies = [["type 2 Hello", "click 1", "done"], ["done"]]
        claude.before = { [weak self] l in if l == "click 1" { self?.say(v, "no write goodbye in the message") } }
        say(v, "write hello in the message")
        await v.finished()
        XCTAssertEqual(page.done, ["type 2 Hello"])
        XCTAssertEqual(claude.asked.count, 2)
        XCTAssertTrue(claude.asked[1].contains("cut you off"), claude.asked[1])
    }

    func testStopDropsWhatWaits() async throws {
        let v = try make()
        say(v, "click send and scroll down")
        await until("it asks") { v.isAsking }
        v.stop()
        await v.finished()
        XCTAssertEqual(page.done, [])
        XCTAssertFalse(v.isAsking)
        // and it hears the next thing
        say(v, "scroll down")
        await v.finished()
        XCTAssertEqual(page.done, ["scroll down"])
    }
}
