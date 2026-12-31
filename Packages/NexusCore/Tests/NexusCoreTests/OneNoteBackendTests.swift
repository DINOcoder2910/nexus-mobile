import XCTest
@testable import NexusCore

/// The shared backend's half of Import from OneNote, as the app calls it: open what was chosen, read it, write new files only in
/// notebooks/, and file the notebook under its class.
final class OneNoteBackendTests: XCTestCase {
    func testOpenReadWriteAndFile() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("onenote-backend-" + UUID().uuidString)
        defer { try? fm.removeItem(at: tmp) }
        let data = tmp.appendingPathComponent("data"), chosen = tmp.appendingPathComponent("Lab book")
        try fm.createDirectory(at: data, withIntermediateDirectories: true)
        try fm.createDirectory(at: chosen.appendingPathComponent("Week 1"), withIntermediateDirectories: true)
        try "name: Test\n".write(to: data.appendingPathComponent("nexus.yaml"), atomically: true, encoding: .utf8)
        try Data([1, 2, 3]).write(to: chosen.appendingPathComponent("Week 1/Lab.one"))
        try Data([4]).write(to: chosen.appendingPathComponent("photo.jpg"))
        let b = SharedBackend()
        func call(_ cmd: String, _ args: [(String, JSONValue)]) throws -> JSONValue { try b.call(cmd, args, folder: data) }

        XCTAssertThrowsError(try call("onenoteOpen", [("src", .string(chosen.appendingPathComponent("photo.jpg").path))]))
        let open = try call("onenoteOpen", [("src", .string(chosen.path))])
        XCTAssertEqual(open["name"]?.string, "Lab book")
        XCTAssertEqual(open["one"]?.bool, false)
        XCTAssertEqual(open["files"]?.array?.compactMap(\.string), ["Week 1/Lab.one"])
        XCTAssertEqual(try call("onenoteRead", [("path", .string("Week 1/Lab.one"))])["data"]?.string, "AQID")

        let root = "notebooks/Lab book"
        XCTAssertEqual(try call("onenoteExists", [("path", .string(root))]).bool, false)
        _ = try call("onenoteMkdir", [("path", .string(root))])
        let files: JSONValue = .array([.object([("path", .string(root + "/notebook.json")), ("text", .string("{\"color\": \"#2769B7\"}"))]),
                                       .object([("path", .string(root + "/a.bin")), ("data", .string("AQID"))])])
        _ = try call("onenoteWrite", [("files", files)])
        XCTAssertThrowsError(try call("onenoteWrite", [("files", files)]), "it wrote over a file")
        XCTAssertThrowsError(try call("onenoteMkdir", [("path", .string("notebooks/../classes"))]), "it left notebooks/")
        _ = try call("onenoteFinish", [("path", .string(root)), ("subject", .string("chemistry-hl"))])
        let level = Notebook.level(data, root)
        XCTAssertEqual([level.subject, level.color], ["chemistry-hl", "#2769B7"])
        XCTAssertEqual(try Data(contentsOf: data.appendingPathComponent(root + "/a.bin")), Data([1, 2, 3]))
    }
}
