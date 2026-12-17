import XCTest
@testable import NexusCore

/// One thing, one task on the iPad and iPhone (TaskPlace, Dec 17 2026): the laptop's matcher says where a recording's or a
/// message's task goes; the same thing is linked, a step of a task he has goes inside it.
final class TaskPlaceTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("task-place-\(UUID().uuidString)", isDirectory: true)
        try SampleFolder.make(at: root, today: "2026-12-17")
        let tasks = root.appendingPathComponent("classes/chemistry-hl/tasks.yaml")
        let text = try String(contentsOf: tasks, encoding: .utf8)
        try (text.hasSuffix("\n") ? text : text + "\n").appending("""
          - id: rlab
            title: Redox lab report
            due: 2026-12-23

        """).write(to: tasks, atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func testTheMatchersAnswerIsAPlace() {
        XCTAssertEqual(TaskPlace.parse(try? JSONValue.parse(#"{"clear":{"id":"a1","title":"Econ final"},"maybe":null}"#)), .same(id: "a1", title: "Econ final"))
        XCTAssertEqual(TaskPlace.parse(try? JSONValue.parse(#"{"clear":null,"maybe":null,"part":{"id":"p5","title":"Columbia P5"}}"#)), .under(id: "p5", title: "Columbia P5"))
        XCTAssertEqual(TaskPlace.parse(try? JSONValue.parse(#"{"clear":null,"maybe":{"id":"x","title":"Maybe"}}"#)), .new, "a maybe is never linked on its own")
        XCTAssertEqual(TaskPlace.parse(nil), .new, "no answer: a new task, as before")
    }

    func testALinkedThingIsNotedOnce() {
        let n = TaskPlace.linkedNote("Prompt: \"Why Columbia?\"", from: "the recording “Essay meeting”", title: "Write Columbia P5", note: "Make it about the lab")
        XCTAssertEqual(n, "Prompt: \"Why Columbia?\"\nAlso from the recording “Essay meeting”: Write Columbia P5\nMake it about the lab")
        XCTAssertNil(TaskPlace.linkedNote(n, from: "the recording “Essay meeting”", title: "Write Columbia P5", note: "Make it about the lab"), "twice adds nothing")
        XCTAssertEqual(TaskPlace.linkedNote(nil, from: "a message from Sam", title: "Lab report", note: nil), "Also from a message from Sam: Lab report")
    }

    func testAStepOfATaskHeHasGoesInsideIt() {
        let b = SharedBackend()
        XCTAssertEqual(TaskPlace.find(title: "Redox lab report graphs with error bars", due: "2026-12-20", subject: "chemistry-hl", folder: root, backend: b),
                       .under(id: "rlab", title: "Redox lab report"))
        XCTAssertEqual(TaskPlace.find(title: "Redox lab report", due: "2026-12-23", subject: "chemistry-hl", folder: root, backend: b),
                       .same(id: "rlab", title: "Redox lab report"))
        XCTAssertEqual(TaskPlace.find(title: "Buy new goggles", due: "2026-12-20", subject: "chemistry-hl", folder: root, backend: b), .new)
    }
}
