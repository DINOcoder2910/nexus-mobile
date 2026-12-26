import XCTest
@testable import NexusCore

final class PlaceLinkTests: XCTestCase {
    func testPlacesOpenInGoogleMapsAndRoomsStayWords() {
        XCTAssertEqual(PlaceLink.kind("Smile Clinic"), .place)
        XCTAssertEqual(PlaceLink.url("Smile Clinic")?.absoluteString, "https://www.google.com/maps/search/?api=1&query=Smile%20Clinic")
        XCTAssertEqual(PlaceLink.kind("Corner Coffee Roasters, Hill Road, Old Town West, Springfield"), .place)
        for w in ["Room 12", "Lab 2", "207", "Library", "Microsoft Teams Meeting", "Zoom", "", "  "] {
            XCTAssertEqual(PlaceLink.kind(w), .words, w)
            XCTAssertNil(PlaceLink.url(w), w)
        }
        XCTAssertEqual(PlaceLink.kind("https://zoom.us/j/1"), .link)
        XCTAssertEqual(PlaceLink.url("https://zoom.us/j/1")?.absoluteString, "https://zoom.us/j/1")
    }
}
