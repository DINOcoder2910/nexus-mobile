import XCTest
@testable import NexusCore

/// The Atlas file (AtlasDoc): the laptop's case `ideas: the Atlas tab …` on the same kind of file: open findings most serious first,
/// improvements by kind without the shipped one, what comes next, Add to Ideas' words and In Ideas.
final class AtlasDocTests: XCTestCase {
    static let text = """
    {"updated": "2026-12-03T03:16:54.976Z", "summary": "One data folder.", "systems": {"nodes": [], "edges": []}, "parity": [["a", "yes"]],
     "findings": [
      {"id": "P1", "sev": "high", "area": "Platform", "title": "A full disk can empty a task file", "why": "Overwrites.", "where": "core/src/disk.rs:66", "status": "shipped"},
      {"id": "U3", "sev": "low", "area": "Mail", "title": "No unread count on the iPad", "status": "routed:Mail"},
      {"id": "S2", "sev": "medium", "area": "Sync", "title": "The hub re-sends an old version", "why": "An echo.", "where": "hub/src/merge.rs:40", "status": "proposed"}],
     "improvements": [
      {"title": "One chemistry model", "kind": "merge", "why": "Separate tools.", "areas": ["chemistry"], "size": "L", "status": "proposed"},
      {"title": "Mistakes feed Today", "kind": "integration", "why": "They stay in the bank."},
      {"title": "Planner drag", "kind": "polish", "why": "Slow.", "status": "shipped"}],
     "gaps": [{"gap": "Spaced mistakes", "seen": "Anki", "why": "Forgetting.", "fit": "M", "status": "fixed"}, {"gap": "Weekly review", "why": "Sunday.", "status": "proposed"}],
     "connections": {"works": ["x"], "missing": [{"text": "Wrong answers never reach Today", "status": "proposed"}]},
     "roadmap": {"now": [{"what": "Navigation rework", "who": "branch", "state": "waits ship it"}, {"what": "Audit", "state": "shipped"}],
                 "schedule": [], "big": [{"title": "Exam mode", "pitch": "Countdown.", "size": "M"}], "small": []}}
    """

    func testTheListsFromTheFile() throws {
        let d = try XCTUnwrap(AtlasDoc.parse(Self.text))
        XCTAssertEqual(AtlasDoc.open(d).map(\.id), ["S2", "U3"])
        XCTAssertEqual(AtlasDoc.open(d).first?.place, "hub/src/merge.rs:40")
        XCTAssertEqual(AtlasDoc.fixedCount(d), 1)
        XCTAssertEqual(AtlasDoc.better(d).map(\.title), ["One chemistry model", "Mistakes feed Today"])
        XCTAssertEqual(AtlasDoc.better(d, kind: "integration").map(\.title), ["Mistakes feed Today"])
        XCTAssertEqual(AtlasDoc.kindLabel("integration"), "Integration")
        XCTAssertEqual(AtlasDoc.inProgress(d).map(\.what), ["Navigation rework"])
        XCTAssertEqual(AtlasDoc.next(d).map(\.tag), ["M", "gap", "link"])
        XCTAssertNil(AtlasDoc.parse("not json"))
    }

    func testWhereItRuns() throws {
        let d = try XCTUnwrap(AtlasDoc.parse(#"{"runs": [{"feature": "Today and tasks", "where": "ipad"}, {"feature": "Mail", "where": "duo", "closed": "no new mail", "plan": "move: G14 helper"}]}"#))
        XCTAssertEqual(d.runs?.map(\.place), ["ipad", "duo"])
        XCTAssertEqual(AtlasDoc.runPlan(d.runs?.last?.plan)?.kind, "move")
        XCTAssertEqual(AtlasDoc.runPlan("later: after finals")?.text, "after finals")
        XCTAssertNil(AtlasDoc.runPlan("soon"))
        XCTAssertNil(AtlasDoc.parse(Self.text)?.runs)
    }

    func testAddToIdeasWordsAndInIdeas() {
        XCTAssertEqual(AtlasDoc.ideaText("Exam mode", "Countdown."), "Exam mode. Countdown.")
        XCTAssertEqual(AtlasDoc.ideaText("A link", nil), "A link")
        var tidy = Idea(id: "a1", text: "something long"); tidy.title = "One Chemistry Model"
        XCTAssertTrue(AtlasDoc.inIdeas("One chemistry model", [tidy]))
        XCTAssertFalse(AtlasDoc.inIdeas("Exam mode", [tidy]))
    }
}
