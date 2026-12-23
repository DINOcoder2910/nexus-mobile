import XCTest
@testable import NexusCore

/// The live remote's lines (the laptop's padremote.rs `lines_from_the_phone` reads the same words) and where it connects.
final class PadRemoteTests: XCTestCase {
    func testTheLinesTheLaptopReads() {
        XCTAssertEqual(PadRemote.hello(key: "k1", from: "iPad"), "{\"from\":\"iPad\",\"hello\":\"k1\"}\n")
        XCTAssertEqual(PadRemote.move(3, -2), "{\"m\":[3,-2]}\n")
        XCTAssertEqual(PadRemote.scroll(0, -240), "{\"w\":[0,-240]}\n")
        XCTAssertEqual(PadRemote.click(0, times: 1), "{\"c\":0}\n")
        XCTAssertEqual(PadRemote.click(0, times: 2), "{\"c\":0,\"n\":2}\n")
        XCTAssertEqual(PadRemote.click(2, times: 1), "{\"c\":2}\n")
        XCTAssertEqual(PadRemote.button(0, down: true), "{\"b\":0,\"down\":true}\n")
        XCTAssertEqual(PadRemote.keys("ctrl+k"), "{\"k\":\"ctrl+k\"}\n")
        XCTAssertEqual(PadRemote.text("héllo"), "{\"t\":\"héllo\"}\n")
        XCTAssertEqual(PadRemote.action("next"), "{\"a\":\"next\"}\n")
        XCTAssertEqual(PadRemote.go("planner"), "{\"go\":\"planner\"}\n")
        XCTAssertEqual(PadRemote.windows(), "{\"lw\":1}\n")
        XCTAssertEqual(PadRemote.focus(132_456), "{\"fw\":132456}\n")
        XCTAssertEqual(PadRemote.lock(), "{\"sys\":\"lock\"}\n")
        XCTAssertEqual(PadRemote.ping(7), "{\"z\":7}\n")
        XCTAssertEqual(PadRemote.places.count, 14)
        XCTAssertEqual(PadRemote.places.first?.id, "home")
    }

    func testWhatTheLaptopSaysBack() {
        XCTAssertEqual(PadReply.parse("{\"hi\":{\"name\":\"Zephyrus Duo 16\"}}"), .hi("Zephyrus Duo 16"))
        XCTAssertEqual(PadReply.parse("{\"z\":4}"), .pong(4))
        XCTAssertEqual(PadReply.parse("{\"focused\":true}"), .focused(true))
        let w = PadReply.parse("{\"windows\":[{\"hwnd\":66,\"title\":\"Nexus\",\"app\":\"nexus\",\"front\":true},{\"hwnd\":70,\"title\":\"\",\"app\":\"x\"}]}")
        XCTAssertEqual(w, .windows([PadWindow(hwnd: 66, title: "Nexus", app: "nexus", front: true)]), "a window with no title is left out")
        XCTAssertNil(PadReply.parse("not json"))
        XCTAssertNil(PadReply.parse("{\"other\":1}"))
    }

    func testOnlyTheTailnet() throws {
        XCTAssertTrue(PadRemote.tailnet("100.101.102.43"))
        XCTAssertTrue(PadRemote.tailnet("100.64.0.1"))
        XCTAssertFalse(PadRemote.tailnet("100.128.0.1"))
        XCTAssertFalse(PadRemote.tailnet("192.168.1.20"))
        XCTAssertFalse(PadRemote.tailnet("100.101.102"))
        XCTAssertFalse(PadRemote.tailnet("100.101.102.300"))
        let key = String(repeating: "ab", count: 32)
        let p = DevicePad.parse(["addrs": ["192.168.1.20", "100.101.102.43"], "port": 8747, "key": key])
        XCTAssertEqual(p, DevicePad(addrs: ["100.101.102.43"], port: 8747, key: key))
        XCTAssertNil(DevicePad.parse(["addrs": ["192.168.1.20"], "port": 8747, "key": key]), "no tailnet address")
        XCTAssertNil(DevicePad.parse(["addrs": ["100.101.102.43"], "port": 8747, "key": "short"]))
        XCTAssertNil(DevicePad.parse(["addrs": ["100.101.102.43"], "port": 0, "key": key]))
        // read from the laptop's device file
        let file = "{\"version\":1,\"device\":\"Duo\",\"app\":\"nexus-desktop\",\"at\":\"2026-12-17T01:00:00.000Z\",\"pad\":{\"addrs\":[\"100.101.102.43\"],\"port\":8747,\"key\":\"\(key)\",\"at\":\"x\"}}"
        let v = try XCTUnwrap(DeviceInfo.parse(Data(file.utf8)))
        XCTAssertEqual(v.pad?.port, 8747)
        XCTAssertEqual(v.pad?.addrs, ["100.101.102.43"])
    }

    func testAQuickStrokeGoesFurtherAndSlowOnesStillMove() {
        var m = PadMotion(speed: 1.5)
        var sum = 0
        for _ in 0..<10 { sum += m.step(0.3, 0).x }
        XCTAssertEqual(sum, 4, "ten slow 0.3 pt moves add up instead of rounding away")
        var slow = PadMotion(speed: 1.5)
        var fast = PadMotion(speed: 1.5)
        let a = slow.step(2, 0).x
        let b = fast.step(40, 0).x
        XCTAssertGreaterThan(b, a * 20, "a quick stroke is sped up")
        var back = PadMotion()
        XCTAssertLessThan(back.step(-10, 5).x, 0)
    }
}
