import XCTest
@testable import NexusCore

/// The questions Claudes left for him (nexus claudeasks.rs): from any subject, under who asked, never a parked one's on Home; and
/// what a task a Claude added says.
final class ClaudeAsksTests: XCTestCase {
    private func ws(_ id: String, _ status: String) -> Workstream {
        Workstream(id: id, name: id.capitalized, kind: "class", color: nil, status: status, aliases: [], folder: "applications/\(id)", group: "applications")
    }

    private func question(_ id: String, _ workstream: String, added: String, note: String?, by: String? = nil) -> NexusTask {
        var t = NexusTask(id: id, title: "Question \(id)?", file: "applications/\(workstream)/tasks.yaml", workstream: workstream)
        t.tags = ["question"]
        t.added = added
        t.note = note
        t.by = by
        return t
    }

    func testWaitingQuestionsUnderWhoAsked() {
        var s = Snapshot(root: URL(fileURLWithPath: "/tmp"))
        s.workstreams["duke"] = ws("duke", "active")
        s.workstreams["rice"] = ws("rice", "active")
        s.workstreams["old"] = ws("old", "parked")
        let asked = "The draft says 30.\n\nAsked by college_essays Claude. Answer in this note, or tell college_essays Claude; tick it when it's settled."
        var done = question("d", "duke", added: "2026-12-01", note: nil)
        done.done = true
        var later = question("s", "duke", added: "2026-12-01", note: nil)
        later.someday = true
        let mine = NexusTask(id: "m", title: "Rewrite the essay", file: "applications/duke/tasks.yaml", workstream: "duke")
        let all = [question("b", "rice", added: "2026-12-21", note: asked), question("a", "duke", added: "2026-12-20", note: asked),
                   question("n", "duke", added: "2026-12-22", note: nil, by: "Nexus Claude"), question("p", "old", added: "2026-12-01", note: asked), done, later, mine]
        for (i, t) in all.enumerated() {
            var x = t
            x.order = i
            s.tasks[t.id] = x
            s.order.append(t.id)
        }
        let got = ClaudeAsks.waiting(s)
        XCTAssertEqual(got.map(\.id), ["a", "b", "n"])
        XCTAssertEqual(got[0], ClaudeAsks.Ask(id: "a", question: "Question a?", context: "The draft says 30.", by: "college_essays Claude", workstream: "duke"))
        XCTAssertEqual(ClaudeAsks.grouped(got).map { "\($0.id): \($0.asks.count)" }, ["college_essays Claude: 2", "Nexus Claude: 1"])
        XCTAssertEqual(ClaudeAsks.waiting(s, subject: "duke").map(\.id), ["a", "n"])
        XCTAssertEqual(ClaudeAsks.waiting(s, subject: "old").map(\.id), ["p"])
    }

    func testWhatItSays() {
        XCTAssertEqual(ClaudeAsks.asker("college_essays Claude"), "Claude asks, from your college_essays project")
        XCTAssertEqual(ClaudeAsks.asker(nil), "Claude asks")
        XCTAssertEqual(ClaudeAsks.asker("Nexus Claude"), "Claude asks")
        XCTAssertEqual(ClaudeAsks.asker("Nexus Claude while tidying Home"), "Claude asks")
        XCTAssertEqual(ClaudeAsks.project("Paper sorter Claude (feeder)"), "Paper sorter")
        XCTAssertEqual(ClaudeAsks.addedBy("college_essays Claude"), "Added by Claude · college_essays")
        XCTAssertEqual(ClaudeAsks.addedBy("Claude"), "Added by Claude")
        XCTAssertEqual(ClaudeAsks.addedByLong("Paper sorter Claude"), "Claude added this task, from your Paper sorter project")
    }
}
