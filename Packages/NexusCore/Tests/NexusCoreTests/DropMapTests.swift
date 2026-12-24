import XCTest
@testable import NexusCore

/// Drop's band (DropMap.swift), by the laptop's rules (nexus `desktop/src/screens/DropMap.tsx`, Drop.tsx's unopened list).
final class DropMapTests: XCTestCase {
    func item(_ name: String, _ from: String, _ at: String = "2026-12-23T10:00:00.000Z", here: Bool = false) -> DropItem {
        DropItem(path: "Drop/" + name, from: from, at: at, here: here)
    }

    func testWhoStandsWhere() {
        XCTAssertEqual(DropMap.places(iPhone: true, stacked: true).map(\.name), ["iPad", "Laptop", "G14"])
        XCTAssertEqual(DropMap.places(iPhone: false, stacked: false).map(\.name), ["iPhone", "Laptop", "G14"])
        XCTAssertEqual(["Duo", "My iPad", "iphone", "G14", "", "Printer"].map { DropMap.place(of: $0) }, ["Laptop", "iPad", "iPhone", "G14", nil, nil])
    }

    /// the laptop's sum: a quarter of the start, half of the bend, a quarter of the end
    func testAFileStandsInTheMiddleOfItsCurve() {
        let p = DropMap.Place(name: "iPhone", shape: .phone, x: 0.11, y: 104, bendX: 0.29, bendY: 4)
        let at = p.file(to: DropMap.hub(stacked: false))
        XCTAssertEqual(at.x, 0.3125, accuracy: 0.0001)
        XCTAssertEqual(at.y, 52, accuracy: 0.0001)
        // over this device, never behind it (its top is at 186, a file is 34 high)
        for p in DropMap.places(iPhone: true, stacked: true) { XCTAssertLessThan(p.file(to: DropMap.hub(stacked: true)).y + 17, 186) }
    }

    func testWhatEachSent() {
        let list = [item("b.pdf", "Duo", "2"), item("a.jpg", "Duo", "1"), item("mine.jpg", "", here: true), item("c.csv", "G14"), item("d", "Somewhere")]
        let s = DropMap.standing(list, unopened: ["Drop/a.jpg|1", "Drop/b.pdf|9"], iPhone: true, stacked: true)
        XCTAssertEqual(s.map(\.mine.count), [0, 2, 1])
        XCTAssertEqual(s.map(\.news), [0, 1, 0], "the same name sent at another time is another file")
        XCTAssertEqual(s[1].last?.path, "Drop/b.pdf")
        XCTAssertEqual([0, 3].map { DropMap.hubWords(sent: $0) }, ["Sends to all of them", "3 sent from here"])
    }

    func testUnopenedIsKept() {
        let once = DropMap.arrived([], [item("a", "Duo", "1"), item("b", "Duo", "2")])
        XCTAssertEqual(once, ["Drop/a|1", "Drop/b|2"])
        XCTAssertEqual(DropMap.arrived(once, [item("b", "Duo", "2"), item("b", "Duo", "3")]), ["Drop/a|1", "Drop/b|2", "Drop/b|3"])
        let many = DropMap.arrived([], (0..<205).map { item("f\($0)", "Duo", "1") })
        XCTAssertEqual(many.count, 200)
        XCTAssertEqual(many.first, "Drop/f5|1")
    }
}
