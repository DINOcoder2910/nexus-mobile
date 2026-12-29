import XCTest
@testable import NexusCore

final class EventCopyTests: XCTestCase {
    /// the laptop's own cases (nexus cal/model.rs series_shift_and_video)
    func testTheCallLinkInWords() {
        XCTAssertEqual(CallLink.find("Join: https://us02web.zoom.us/j/123456?pwd=x. Thanks")?.absoluteString, "https://us02web.zoom.us/j/123456?pwd=x")
        XCTAssertEqual(CallLink.find("see https://example.com and https://meet.google.com/abc-defg-hij")?.absoluteString, "https://meet.google.com/abc-defg-hij")
        XCTAssertEqual(CallLink.find("<a href=\"https://zoom.us/j/1?a=1&amp;b=2\">Join</a>")?.absoluteString, "https://zoom.us/j/1?a=1&b=2")
        XCTAssertNil(CallLink.find("nothing here"))
        XCTAssertNil(CallLink.find("https://example.com"))
    }

    func testTheFirstFieldWithACall() {
        XCTAssertEqual(CallLink.find(in: [nil, "Room 4", "https://zoom.us/j/123"])?.absoluteString, "https://zoom.us/j/123")
        XCTAssertNil(CallLink.find(in: [nil, "Room 4"]))
    }

    func testDetailsToPaste() {
        XCTAssertEqual(EventCopy.words(title: "Maths help", when: "Friday, 4:00 PM – 5:00 PM", place: "Room 4", link: "https://zoom.us/j/1"),
                       "Maths help\nFriday, 4:00 PM – 5:00 PM\nRoom 4\nhttps://zoom.us/j/1")
        XCTAssertEqual(EventCopy.words(title: "Call", when: "Friday", place: "https://zoom.us/j/1", link: "https://zoom.us/j/1"), "Call\nFriday\nhttps://zoom.us/j/1")
        XCTAssertEqual(EventCopy.words(title: "Lunch", when: "Friday", place: nil, link: nil), "Lunch\nFriday")
    }
}
