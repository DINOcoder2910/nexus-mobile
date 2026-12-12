import XCTest
@testable import NexusCore

/// A map suggestion's status, live from its Roadmap row(s) (the laptop's desktop/src/screens/mapstatus.ts): shipped is done,
/// parked is declined, building or built is doing, the rest approved; found by id or by ref; the written status when none.
final class MapStatusTests: XCTestCase {
    let file = """
    ideas:
      - id: i86gkx6g
        text: one history
        status: shipped
      - id: ir1asxyn
        text: iPhone study
        status: parked
      - id: iqq1
        text: one router
        ref: flow-map-dec10-s1
        status: building
      - id: iqq2
        text: a laptop half
        status: shipped
      - id: iqq3
        text: an iPad half
        status: waiting
    """

    func testLiveFromRoadmap() {
        let ideas: [Idea] = Ideas.parse(file).items
        XCTAssertEqual(MapStatus.live(written: "doing", roadmap: "i86gkx6g", ideas: ideas), "done")
        XCTAssertEqual(MapStatus.live(written: "doing", roadmap: "ir1asxyn", ideas: ideas), "declined")
        XCTAssertEqual(MapStatus.live(written: "approved", roadmap: "flow-map-dec10-s1", ideas: ideas), "doing", "found by its ref")
        XCTAssertEqual(MapStatus.live(written: "doing", roadmap: "iqq2 iqq3", ideas: ideas), "doing", "one half shipped, one not")
        XCTAssertEqual(MapStatus.live(written: "done", roadmap: "nope", ideas: ideas), "done", "no row: the written one")
        XCTAssertEqual(MapStatus.live(written: "doing", roadmap: "i86gkx6g", ideas: nil), "doing", "Roadmap not read yet")
        XCTAssertEqual(MapStatus.live(written: "proposed", roadmap: nil, ideas: ideas), "proposed")
    }
}
