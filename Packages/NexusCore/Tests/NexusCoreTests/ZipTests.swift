import XCTest
@testable import NexusCore

/// A .zip in Files like a folder (the laptop's files.rs `zipList` / `unzip`, its test a_zip_lists_like_a_folder_…).
final class ZipTests: XCTestCase {
    private func folder() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("ziptests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: d) }
        return d
    }

    func testListsLikeAFolderWithoutUnpacking() throws {
        let d = try folder()
        let zip = d.appendingPathComponent("Past papers.zip")
        try ZipFile.sample.write(to: zip)
        let (items, total) = try ZipFile.items(of: zip)
        XCTAssertEqual(items.map(\.path), ["2024 May", "2024 May/Markscheme.txt", "2024 May/Paper 1.txt", "read me.txt"],
                       "folders first, then files by name; no __MACOSX")
        XCTAssertEqual(items[0].isFolder, true)
        XCTAssertEqual(items[2].size, 380)
        XCTAssertEqual(total, 380 + 10 + 35)
        XCTAssertEqual(items[3].depth, 0)
        XCTAssertEqual(items[2].name, "Paper 1.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: d.appendingPathComponent("Past papers").path), "listing unpacks nothing")
    }

    func testUnpacksBesideItselfUnderAFreeName() throws {
        let d = try folder()
        let zip = d.appendingPathComponent("Past papers.zip")
        try ZipFile.sample.write(to: zip)
        try FileManager.default.createDirectory(at: d.appendingPathComponent("Past papers"), withIntermediateDirectories: true)
        let made = try ZipFile.unpack(zip)
        XCTAssertEqual(made.lastPathComponent, "Past papers (2)")
        XCTAssertEqual(try String(contentsOf: made.appendingPathComponent("2024 May/Markscheme.txt"), encoding: .utf8), "Q1 B\nQ2 C\n", "a stored file")
        XCTAssertEqual(try String(contentsOf: made.appendingPathComponent("2024 May/Paper 1.txt"), encoding: .utf8),
                       String(repeating: "Paper 1, May 2024. ", count: 20), "a deflated file")
        XCTAssertEqual(try String(contentsOf: made.appendingPathComponent("read me.txt"), encoding: .utf8), "Past papers from the shared drive.\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: made.appendingPathComponent("__MACOSX").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path), "the zip stays")
    }

    func testRefusesWhatIsNotAZipAndLeavesNothing() throws {
        let d = try folder()
        let fake = d.appendingPathComponent("Fake.zip")
        try Data("not a zip".utf8).write(to: fake)
        XCTAssertThrowsError(try ZipFile.items(of: fake)) { XCTAssertEqual($0 as? ZipFile.Failure, .notZip) }
        XCTAssertThrowsError(try ZipFile.unpack(fake))
        XCTAssertFalse(FileManager.default.fileExists(atPath: d.appendingPathComponent("Fake").path))
    }

    func testPathsThatClimbOutAreNeverUsed() {
        XCTAssertEqual(ZipFile.safePath("a\\b/./c.txt"), "a/b/c.txt")
        XCTAssertNil(ZipFile.safePath("../escape.txt"))
        XCTAssertNil(ZipFile.safePath("a/../../x"))
        XCTAssertNil(ZipFile.safePath("/etc/passwd"))
        XCTAssertNil(ZipFile.safePath("C:/x.txt"))
        XCTAssertNil(ZipFile.safePath("__MACOSX/._a"))
    }
}
