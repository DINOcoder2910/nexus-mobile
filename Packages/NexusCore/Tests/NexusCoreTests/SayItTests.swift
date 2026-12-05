import XCTest
@testable import NexusCore

/// "Say it", the same prompt and reading as the laptop (nexus desktop/src/voice/sayit.ts).
final class SayItTests: XCTestCase {
    func testPromptNamesTodayTheWordsAndTheSubjects() {
        let p = SayIt.prompt(said: "physics sheet by friday", today: "2026-12-05", subjects: [(id: "physics-hl", name: "Physics HL")])
        XCTAssertTrue(p.hasPrefix("(Nexus say it) Today is 2026-12-05."))
        XCTAssertTrue(p.contains("\"\"\"physics sheet by friday\"\"\""))
        XCTAssertTrue(p.hasSuffix("Subjects:\n- physics-hl: Physics HL"))
        XCTAssertTrue(SayIt.prompt(said: "x", today: "2026-12-05", subjects: []).hasSuffix("Subjects:\n(none)"))
    }

    func testReadsThePlan() {
        let reply = """
        Here you go:
        ```json
        {"say": "Two tasks and an idea.", "tasks": [{"line": "Physics sheet by fri 45m", "subject": "physics-hl"}, {"line": " ", "subject": ""}, {"line": "Call the dentist", "subject": ""}], "ideas": ["a CAD app for FTC", ""], "rest": "  "}
        ```
        """
        let plan = SayIt.read(reply)
        XCTAssertEqual(plan?.say, "Two tasks and an idea.")
        XCTAssertEqual(plan?.tasks, [SayIt.Todo(line: "Physics sheet by fri 45m", subject: "physics-hl"), SayIt.Todo(line: "Call the dentist", subject: "")])
        XCTAssertEqual(plan?.ideas, ["a CAD app for FTC"])
        XCTAssertEqual(plan?.rest, "")
        XCTAssertNil(SayIt.read("no json here"))
        XCTAssertNil(SayIt.read("{not json}"))
    }
}
