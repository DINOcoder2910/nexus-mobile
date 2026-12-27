import XCTest
@testable import NexusCore

/// The 10-hour intro to physics in the data folder: shown only where its folder is, and its files sync.
final class IntroCourseTests: XCTestCase {
    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("intro-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("nexus: 2\n".utf8).write(to: root.appendingPathComponent("nexus.yaml"))
        return root
    }

    func testInUseOnlyWhereItsFolderIs() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertFalse(DataFolder.load(root).introCourse)
        let before = DataFolder.fingerprint(root)
        // (another folder under learning/, or a file with the course's name, is not the course)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("learning/other"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent(IntroCourse.folder))
        XCTAssertFalse(DataFolder.load(root).introCourse)
        try FileManager.default.removeItem(at: root.appendingPathComponent(IntroCourse.folder))
        try FileManager.default.createDirectory(at: root.appendingPathComponent(IntroCourse.folder + "/study"), withIntermediateDirectories: true)
        let s = DataFolder.load(root)
        XCTAssertTrue(s.introCourse)
        XCTAssertTrue(s.groups.isEmpty, "it is no group of classes")
        XCTAssertNil(s.workstreams[IntroCourse.id])
        XCTAssertNotEqual(DataFolder.fingerprint(root), before, "the app sees it arrive")
    }

    func testItsFilesSync() {
        for f in ["study/learn.yaml", "study/learn-log.yaml", "study/learn-notes/taster-P1-motion.md", "study/learn/P1/01-motion.md", "study/learn-tutor/a.board/board.json"] {
            let path = IntroCourse.folder + "/" + f
            XCTAssertFalse(SyncPaths.isIgnored(path), path)
            XCTAssertTrue(SyncPaths.isSafe(path), path)
        }
    }

    func testPlaces() {
        XCTAssertTrue(Launcher.places.contains(IntroCourse.id))
        XCTAssertEqual(Launcher.link("physics10"), .place("physics10"))
        XCTAssertEqual(PlacePath("physics10"), .screen("physics10"))
        XCTAssertTrue(IntroCourse.writes("learnLog"))
        XCTAssertTrue(IntroCourse.writes("studyUnitSet"), "a unit a lesson covers reaches the laptop")
        XCTAssertFalse(IntroCourse.writes("learnActivity"))
    }

    /// The shared backend the app ships has the course: its page, its record, a check kept in its own folder.
    func testTheBackendAnswersForIt() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let b = SharedBackend()
        let id: [(String, JSONValue)] = [("id", .string(IntroCourse.id))]
        let ws: (String, JSONValue) = ("ws", .string(IntroCourse.id))
        let map = try b.call("learn", id, folder: root)
        XCTAssertGreaterThan(map["counts"]?["lessons"]?.number ?? 0, 10)
        XCTAssertEqual(map["days"]?.array?.count, 7)
        let first = map["units"]?.array?.first?["lessons"]?.array?.first?["id"]?.string ?? ""
        let event = JSONValue.object([("kind", .string("hint")), ("item", .string("p1")), ("n", .number(1))])
        _ = try b.call("learnLog", [ws, ("subject", .string("taster")), ("id", .string(first)), ("events", .array([event]))], folder: root)
        _ = try b.call("learnCheck", [ws, ("subject", .string("taster")), ("id", .string(first)), ("check", .string("p1")), ("ok", .bool(true))], folder: root)
        XCTAssertNotNil(try b.call("learnActivity", [ws, ("subject", .string("taster"))], folder: root)["lessons"]?.array)
        XCTAssertNotNil(try b.call("learnNotes", [ws, ("subject", .string("taster"))], folder: root)["notes"]?.array)
        for f in ["study/learn-log.yaml", "study/learn.yaml"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(IntroCourse.folder + "/" + f).path), f)
        }
    }
}
