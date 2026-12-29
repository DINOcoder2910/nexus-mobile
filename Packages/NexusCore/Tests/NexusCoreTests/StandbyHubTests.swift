import XCTest
@testable import NexusCore

/// The laptop as the hub while the G14 is away: its address from its device file, and what Settings › Sync offers.
final class StandbyHubTests: XCTestCase {
    let g14 = "http://100.70.1.1:8743"
    let laptop = "http://100.70.1.2:8743"

    private func file(_ standby: String, app: String = "nexus-desktop", device: String = "Laptop") -> DeviceInfo? {
        let text = "{\"version\":1,\"device\":\"\(device)\",\"app\":\"\(app)\",\"at\":\"2026-12-29T10:00:00.000Z\"\(standby)}"
        return DeviceInfo.parse(Data(text.utf8))
    }

    func testTheAddressInTheLaptopsFile() {
        XCTAssertEqual(file(",\"standby\":{\"url\":\"http://100.70.1.2:8743\"}")?.standby, laptop)
        XCTAssertEqual(file(",\"standby\":{\"url\":\"https://laptop.example.net\"}")?.standby, "https://laptop.example.net")
        for bad in ["", ",\"standby\":null", ",\"standby\":\"http://100.70.1.2:8743\"", ",\"standby\":{}", ",\"standby\":{\"url\":\"ftp://100.70.1.2\"}",
                    ",\"standby\":{\"url\":\"http://\"}", ",\"standby\":{\"url\":\"100.70.1.2:8743\"}", ",\"standby\":{\"url\":8743}"] {
            let f = file(bad)
            XCTAssertNotNil(f, "the rest of the file is still read: \(bad)")
            XCTAssertNil(f?.standby, bad)
        }
    }

    func testOnlyAnotherLaptopsAddress() {
        let block = ",\"standby\":{\"url\":\"http://100.70.1.2:8743\"}"
        let all = [file(block, app: "nexus-mobile", device: "iPad"), file("", device: "Desk"), file(block)].compactMap { $0 }
        XCTAssertEqual(StandbyHub.known(all, me: "iPhone"), laptop)
        XCTAssertNil(StandbyHub.known(all, me: "laptop"), "this device itself")
        XCTAssertNil(StandbyHub.known(Array(all.prefix(2)), me: "iPhone"))
    }

    func testWhatIsOffered() {
        func offer(_ now: String, _ standby: String?, kept: String? = nil, used: String? = nil) -> StandbyHub.Offer {
            StandbyHub.offer(current: now, g14: kept, laptop: used, standby: standby)
        }
        XCTAssertEqual(offer(g14, laptop), .useLaptop(laptop))
        XCTAssertEqual(offer(g14, nil), .none, "no laptop has said where")
        XCTAssertEqual(offer("", laptop), .none, "sync isn't set up")
        XCTAssertEqual(offer(laptop, laptop, kept: g14, used: laptop), .backToG14(g14))
        XCTAssertEqual(offer("100.70.1.2", laptop, kept: g14, used: laptop), .backToG14(g14), "another spelling of the same address")
        // the way back stays when the laptop's address changed, or its file went
        XCTAssertEqual(offer(laptop, "http://100.70.1.9:8743", kept: g14, used: laptop), .backToG14(g14))
        XCTAssertEqual(offer(laptop, nil, kept: g14, used: laptop), .backToG14(g14))
        // the address typed by hand on either side
        XCTAssertEqual(offer(laptop, laptop), .none)
        XCTAssertEqual(offer(g14, laptop, kept: g14, used: laptop), .useLaptop(laptop))
        XCTAssertEqual(offer("http://100.70.1.5:8743", laptop, kept: g14, used: laptop), .useLaptop(laptop))
    }
}
