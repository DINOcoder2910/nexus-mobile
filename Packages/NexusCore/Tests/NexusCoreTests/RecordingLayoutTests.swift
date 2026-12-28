import XCTest
@testable import NexusCore

final class RecordingLayoutTests: XCTestCase {
    typealias L = RecordingLayout

    func testWhatARowNeeds() {
        XCTAssertEqual(L.need(.review, working: nil), .init(words: "Review", tone: .review))
        XCTAssertEqual(L.need(.review, working: nil)?.short, true)
        XCTAssertEqual(L.need(.transcribing, working: nil), .init(words: "Turning into words", tone: .doing))
        XCTAssertEqual(L.need(.transcribing, working: "Reading it")?.words, "Reading it")
        XCTAssertEqual(L.need(.failed, working: nil)?.tone, .wrong)
        XCTAssertNil(L.need(.filed, working: nil))
    }

    func testWhich() {
        XCTAssertEqual(L.Which.allCases.map(\.name), ["All", "Meetings", "Classes", "Calls"])
        XCTAssertTrue(L.Which.classes.holds(.lesson))
        XCTAssertFalse(L.Which.calls.holds(.meeting))
        XCTAssertEqual(L.Which.allCases.filter { $0.holds(.screen) }, [.all])
    }

    func testFirstPick() {
        XCTAssertEqual(L.first([("a", .filed), ("b", .review), ("c", .review)]), "b")
        XCTAssertEqual(L.first([("a", .recording), ("b", .filed)]), "b")
        XCTAssertNil(L.first([("a", .recording)]))
        XCTAssertNil(L.first([]))
    }

    func testTabs() {
        let has = L.Has(file: true, said: true, taught: true, linked: true)
        XCTAssertEqual(L.tabs(has, beside: false), [.file, .said, .taught, .linked])
        XCTAssertEqual(L.tabs(has, beside: true), [.said, .taught, .linked])
        XCTAssertEqual(L.open(L.tabs(has, beside: true), picked: .file), .said)
        XCTAssertEqual(L.open(L.tabs(has, beside: false), picked: .taught), .taught)
        XCTAssertNil(L.open(L.tabs(L.Has(), beside: false), picked: nil))
    }

    func testSide() {
        XCTAssertNil(L.side(759, reviewing: true))
        XCTAssertNil(L.side(1000, reviewing: false))
        XCTAssertEqual(L.side(760, reviewing: true), 300)
        XCTAssertEqual(L.side(1000, reviewing: true), 360)
        XCTAssertEqual(L.side(1400, reviewing: true), 380)
    }

    func testNamesWhereTheyChange() {
        let ps = ["A", "A", "B", "", "B"].map { RecordingTrack.Para(start: 0, text: "x", who: $0) }
        XCTAssertEqual(ps.indices.map { L.names($0, ps) }, [true, false, true, false, true])
        XCTAssertFalse(L.names(9, ps))
    }

    func testPinnedAfterwards() {
        let pins = [Recordings.Pin(at: 10, kind: "lost"), Recordings.Pin(at: 40, kind: "exam")]
        XCTAssertEqual(L.pinned(pins, "exam", at: 20.04)?.map(\.at), [10, 20, 40])
        XCTAssertNil(L.pinned(pins, "exam", at: 42))
        XCTAssertEqual(L.pinned(pins, "lost", at: 42)?.count, 3)
    }
}
