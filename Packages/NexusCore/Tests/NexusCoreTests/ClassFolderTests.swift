import XCTest
@testable import NexusCore

/// What a class's Notebooks and Files list, on a folder of its own in the temporary folder.
final class ClassFolderTests: XCTestCase {
    private var root: URL!
    private let folder = "classes/chem"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("class-folder-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func put(_ rel: String, at seconds: Double = 1_000) throws {
        let u = root.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: u)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: u.path)
    }

    func testPagesOfItsNotebooksAndLooseOnes() throws {
        try put("notebooks/Chemistry/Acids.board/board.json", at: 100)
        try put("notebooks/Chemistry/Acids.board/tiles/0_0.json", at: 900)
        try put("notebooks/Chemistry/R3/Deep/Cells.board/board.json", at: 500)
        try put("notebooks/Physics/Not mine.board/board.json", at: 999)
        try put("classes/chem/Loose.board/board.json", at: 700)
        try put("classes/chem/study/learn-tutor/R1.board/board.json", at: 800)
        let p = ClassFolder.pages(root, folder: folder, notebooks: ["notebooks/Chemistry"])
        XCTAssertEqual(p.map(\.name), ["Acids", "Loose", "Cells"], "newest first, by the ink too")
        XCTAssertEqual(p.map(\.notebook), ["notebooks/Chemistry", nil, "notebooks/Chemistry"])
        XCTAssertEqual(p[0].edited, Date(timeIntervalSince1970: 900))
        XCTAssertEqual(Set(p.map(\.kind)), ["board"])
    }

    func testFilesAreHisOwn() throws {
        for f in ["workstream.yaml", "tasks.yml", "ia-docs.json", ".hidden.pdf", "Page.board/print.pdf", "study/tutor.md"] { try put(folder + "/" + f, at: 5_000) }
        try put(folder + "/Sheets/Old/Mock.PDF", at: 300)
        try put(folder + "/plan.md", at: 200)
        try put(folder + "/study/Guide.pdf", at: 400)
        try put(folder + "/study/learn-notes/R1.md", at: 100)
        try put("classes/chem-two/Other.pdf", at: 999)
        let f = ClassFolder.files(root, folder: folder)
        XCTAssertEqual(f.map(\.name), ["Guide.pdf", "Mock.PDF", "plan.md", "R1.md"])
        XCTAssertEqual(f.map(\.study), [true, false, false, true])
        XCTAssertEqual(f.map(\.kind), ["pdf", "pdf", "note", "note"])
        XCTAssertEqual(ClassFolder.files(root, folder: "classes/none"), [])
        XCTAssertEqual(ClassFolder.files(root, folder: ""), [], "never the whole data folder")
    }

    func testKindsAndGroups() {
        XCTAssertEqual(["a.pdf", "a.HEIC", "a.docx", "a.md", "a.csv", "a.m4a", "a.mov", "a.glb", "none"].map(ClassFolder.kind),
                       ["pdf", "image", "doc", "note", "sheet", "audio", "video", "file", "file"])
        XCTAssertEqual(ClassFolder.groups(in: ["note", "video", "pdf"]).map(\.name), ["PDFs", "Documents", "Sound and video"])
        XCTAssertEqual(ClassFolder.groups(in: ["doc", "note"]), [], "one kind needs no choices")
    }

    func testFind() {
        let path = "notebooks/Chemistry/R3 Energetics/Hess law.board"
        XCTAssertTrue(ClassFolder.has(name: "Hess law", path: path, find: "LAW hess"))
        XCTAssertTrue(ClassFolder.has(name: "Hess law", path: path, find: "energetics law "))
        XCTAssertFalse(ClassFolder.has(name: "Hess law", path: path, find: "hess cells"))
        XCTAssertFalse(ClassFolder.has(name: "Hess law", path: path, find: "notebooks"), "every page is in there")
        XCTAssertTrue(ClassFolder.has(name: "Hess law", path: path, find: " "))
    }

    func testAcross() {
        XCTAssertEqual(ClassFolder.across(0, least: 168, gap: 16), 2)
        XCTAssertEqual(ClassFolder.across(720, least: 168, gap: 16), 4)
        XCTAssertEqual(ClassFolder.across(719, least: 168, gap: 16), 3)
    }

    func testWhen() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_766_923_200) // Dec 28 2025, 12:00
        func say(_ back: Double) -> String {
            ClassFolder.when(now.addingTimeInterval(-back), now: now, calendar: c, locale: Locale(identifier: "en_US")).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        XCTAssertEqual([say(-30), say(10), say(250), say(3 * 3600), say(20 * 3600), say(3 * 86_400), say(400 * 86_400)],
                       ["just now", "just now", "4 min ago", "today 9:00 AM", "yesterday 4:00 PM", "Dec 25", "Nov 2024"])
    }
}
