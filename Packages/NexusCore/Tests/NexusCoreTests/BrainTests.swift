import XCTest
@testable import NexusCore

/// The second brain's items (laptop backend brain.rs `capture`): the file the Capture sheet's Keep writes, as the laptop reads it.
final class BrainTests: XCTestCase {
    func testANoteKeptOnThePhone() {
        let r = Brain.item(text: "Mum: Northwestern wants the transcript by Friday.", from: "iPhone", day: "2026-12-05", time: "18:40", id: "ab12cd34ef", exists: { _ in false })
        XCTAssertEqual(r.path, "brain/2026-12-05 Mum Northwestern wants the transcript by Friday.md")
        XCTAssertEqual(r.text, "---\nid: ab12cd34ef\ntitle: \"Mum: Northwestern wants the transcript by Friday\"\nadded: \"2026-12-05T18:40\"\nfrom: iPhone\nkind: note\n---\n\nMum: Northwestern wants the transcript by Friday.\n")
    }

    func testAPhotoAndATakenName() {
        let taken: Set<String> = ["brain/2026-12-05 Photo 0910.md"]
        let file = Brain.photoPath(day: "2026-12-05", id: "0011223344")
        XCTAssertEqual(file, "brain/files/2026-12-05 0011223344.jpg")
        let r = Brain.item(text: "", file: file, from: "iPad", day: "2026-12-05", time: "09:10", id: "0011223344", exists: { taken.contains($0) })
        XCTAssertEqual(r.path, "brain/2026-12-05 Photo 0910 2.md")
        XCTAssertTrue(r.text.contains("kind: photo\nfile: brain/files/2026-12-05 0011223344.jpg\n---\n\n![](files/2026-12-05 0011223344.jpg)\n"), r.text)
    }

    func testALink() {
        let r = Brain.item(text: "", url: "https://www.youtube.com/watch?v=x", from: "iPad", day: "2026-12-05", time: "10:00", id: "1", exists: { _ in false })
        XCTAssertTrue(r.text.contains("title: youtube.com\n") && r.text.contains("kind: video\nurl: \"https://www.youtube.com/watch?v=x\"\n"), r.text)
        XCTAssertEqual(Brain.newID().count, 10)
    }
}
