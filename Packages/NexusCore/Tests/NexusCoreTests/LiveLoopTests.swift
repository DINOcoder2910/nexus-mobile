import XCTest
@testable import NexusCore

/// Nexus Live outside the Browser (LiveLoop, LivePlace), with the shared backend's own rules and an app made here.
@MainActor
final class LiveLoopTests: XCTestCase {
    final class App: LiveHands {
        var log: [String] = []
        var busy = false
        var isWaiting = false
        var isReading = false
        var places = ["Planner", "Tasks", "Chemistry HL"]
        func open(_ name: String) -> Bool {
            guard let i = LivePlace.pick(name, among: places) else { return false }
            log.append("open " + places[i]); return true
        }
        func back() { log.append("back") }
        func send(_ text: String) -> Bool { if busy { return false }; log.append("send " + text); busy = true; return true }
        func answer(allow: Bool, all: Bool) { log.append("answer \(allow) \(all)") }
        func hush() { log.append("hush") }
        func halt() -> Bool { log.append("halt"); let was = busy; busy = false; return was }
        func undo() -> Bool { log.append("undo"); return true }
        func end() { log.append("end") }
    }

    let app = App()
    var root: URL?

    func make() throws -> LiveLoop {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString)", isDirectory: true)
        self.root = root
        try SampleFolder.make(at: root, today: "2026-12-23")
        let backend = SharedBackend()
        return LiveLoop(rules: { cmd, args in try? backend.call(cmd, args, folder: root) }, hands: app)
    }

    override func tearDown() async throws { if let root { try? FileManager.default.removeItem(at: root) } }

    /// a stretch as the recogniser gives it, one more word each time, then the pause
    func say(_ l: LiveLoop, _ text: String) {
        var w = HearingWords()
        let words = text.split(separator: " ").map(String.init)
        for n in 1...words.count { if let t = w.heard(words.prefix(n).joined(separator: " ")) { l.hear(t) } }
        if let t = w.end() { l.hear(t) }
    }

    func testPlacesOpenAtOnceAndTheRestGoesToClaudeAtThePause() async throws {
        let l = try make()
        var w = HearingWords()
        for t in ["Open", "Open planner", "Open planner and", "Open planner and add", "Open planner and add milk", "Open planner and add milk to"] { if let x = w.heard(t) { l.hear(x) } }
        XCTAssertEqual(app.log, ["open Planner"], "it opens while he is still speaking")
        if let x = w.heard("Open planner and add milk to my tasks") { l.hear(x) }
        if let x = w.end() { l.hear(x) }
        XCTAssertEqual(app.log.count, 2)
        XCTAssertTrue(app.log.last?.hasPrefix("send ") == true && app.log.last?.contains("add milk to my tasks") == true, "\(app.log)")
        XCTAssertFalse(app.log.last?.lowercased().contains("planner") == true, "what is done isn't sent again")
        app.busy = false
        say(l, "Go back")
        XCTAssertEqual(app.log.last, "back")
    }

    func testAPlaceNexusDoesntHaveAndPlainWordsKeepHisCommas() async throws {
        let l = try make()
        say(l, "Open the lab report")
        XCTAssertEqual(app.log, ["send Open the lab report"])
        app.busy = false
        say(l, "Add milk, eggs and bread")
        XCTAssertEqual(app.log.last, "send Add milk, eggs and bread")
    }

    func testWhatHeSaysWhileClaudeAnswersGoesNext() async throws {
        let l = try make()
        app.busy = true
        say(l, "What is due on Friday?")
        say(l, "And on Monday?")
        XCTAssertEqual(app.log, [])
        app.busy = false
        l.free()
        XCTAssertEqual(app.log, ["send What is due on Friday? And on Monday?"])
        l.free()
        XCTAssertEqual(app.log.count, 1)
    }

    func testWaitUntilISayGo() async throws {
        let l = try make()
        l.waitForGo = true
        say(l, "Plan my evening")
        say(l, "Chemistry comes first")
        say(l, "Scratch that")
        XCTAssertEqual(app.log, [])
        say(l, "Open tasks")
        XCTAssertEqual(app.log, ["open Tasks"], "places don't wait")
        say(l, "Go")
        XCTAssertEqual(app.log.last, "send Plan my evening")
        XCTAssertEqual(l.held, [])
    }

    func testAnswersStopUndoAndFillers() async throws {
        let l = try make()
        say(l, "Accept")
        XCTAssertEqual(app.log, ["send Accept"], "nothing waits: just words")
        app.busy = false; app.log = []
        app.isWaiting = true
        say(l, "Accept all")
        say(l, "Reject it")
        app.isWaiting = false
        say(l, "Undo that")
        say(l, "Um")
        app.isReading = true
        say(l, "Stop")
        app.isReading = false
        say(l, "Stop listening")
        XCTAssertEqual(app.log, ["answer true true", "answer false false", "undo", "hush", "end"])
        app.busy = true
        say(l, "What about physics?")
        say(l, "Stop")
        XCTAssertEqual(app.log.last, "halt")
        l.free()
        XCTAssertEqual(app.log.last, "halt", "what waited was dropped too")
    }

    func testOnlyASurePlaceOpens() async {
        let t = ["Home", "Planner", "Tasks", "Search boards", "Roadmap", "Mail", "Chemistry HL", "Chemistry HL › Tasks", "Chemistry HL › Question bank",
                 "Physics HL", "Physics HL › Tasks", "Physics HL › Question bank", "3D printer", "Economics", "Economics › Tasks"]
        func name(_ s: String) -> String? { LivePlace.pick(s, among: t).map { t[$0] } }
        XCTAssertEqual(name("tasks"), "Tasks")
        XCTAssertEqual(name("Planner page"), "Planner")
        XCTAssertEqual(name("chemistry"), "Chemistry HL")
        XCTAssertEqual(name("econ"), "Economics")
        XCTAssertEqual(name("chemistry tasks"), "Chemistry HL › Tasks")
        XCTAssertEqual(name("physics question bank"), "Physics HL › Question bank")
        XCTAssertEqual(name("ideas"), "Roadmap")
        XCTAssertEqual(name("notebooks"), "Search boards")
        XCTAssertEqual(name("3D printer"), "3D printer")
        XCTAssertNil(name("question bank"), "one in each subject")
        XCTAssertNil(name("tasks for chemistry on Friday"))
        XCTAssertNil(name("lab report"))
        XCTAssertNil(name("it"))
    }
}
