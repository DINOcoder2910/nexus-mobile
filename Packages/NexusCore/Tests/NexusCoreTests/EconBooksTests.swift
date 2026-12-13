import XCTest
@testable import NexusCore

/// The coursebook's chapter PDFs, read as the laptop's econ.rs book_of reads them (the Browser's Textbook in a class space).
final class EconBooksTests: XCTestCase {
    func testNamesAndChapters() throws {
        XCTAssertEqual(EconBooks.book("Ch 08-09 Market failure, 246-296 - Cambridge IB Econ HL Textbook.pdf")?.from, 8)
        XCTAssertEqual(EconBooks.book("Ch 08-09 Market failure, 246-296 - Cambridge IB Econ HL Textbook.pdf")?.last, 296)
        XCTAssertEqual(EconBooks.book("Ch 10 Macroeconomic objectives I, 297-330 - book.pdf")?.to, 10)
        XCTAssertNil(EconBooks.book("Ch 10 notes.pdf"), "no pages")
        XCTAssertNil(EconBooks.book("Chapter 10, 1-2.pdf"))
        XCTAssertNil(EconBooks.book("Ch 10 x, 1-2.docx"))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("econbooks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let econ = root.appendingPathComponent("classes/econ")
        try FileManager.default.createDirectory(at: econ.appendingPathComponent("files/Coursebook"), withIntermediateDirectories: true)
        try Data("%PDF-1.4\n".utf8).write(to: econ.appendingPathComponent("files/Coursebook/Ch 08-09 Market failure, 246-296 - book.pdf"))
        XCTAssertTrue(EconBooks.books(root: root, folder: "classes/econ").isEmpty, "only a class with an Economics study")
        try FileManager.default.createDirectory(at: econ.appendingPathComponent("study/econ"), withIntermediateDirectories: true)
        try Data("questions: []\n".utf8).write(to: econ.appendingPathComponent("study/econ/questions.yaml"))
        let books = EconBooks.books(root: root, folder: "classes/econ")
        XCTAssertEqual(books.map(\.path), ["classes/econ/files/Coursebook/Ch 08-09 Market failure, 246-296 - book.pdf"])
        let chs = EconBooks.chapters(books)
        XCTAssertEqual(chs.map(\.ch), [8, 9])
        XCTAssertEqual(chs.first?.label, "Ch 8 Overall economic activity")
    }
}
