import XCTest
@testable import NexusCore

/// Your devices together (the laptop's docs/sync.md "Between your devices"): the same slug and file as the laptop's devices.rs,
/// the laptop's copy found for Paste from laptop, this device's file written without losing what was there.
final class DeviceFileTests: XCTestCase {
    func testSlugsAsTheLaptopMakesThem() {
        // the rule the laptop's devices.rs `slug` follows
        XCTAssertEqual(DeviceLink.slug("Zephyrus Duo 16"), "zephyrus-duo-16")
        XCTAssertEqual(DeviceLink.slug("  Murtaza’s iPhone "), "murtaza-s-iphone")
        XCTAssertEqual(DeviceLink.slug("iPad (2)"), "ipad-2")
        XCTAssertEqual(DeviceLink.slug("…"), "device")
        XCTAssertEqual(DeviceLink.filePath("Duo"), "devices/duo.device")
        XCTAssertEqual(DeviceLink.clipPath("My iPhone"), "devices/my-iphone-clip.png")
    }

    func testReadsTheLaptopAndItsNewestCopy() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("devices-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("devices")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        // under half a minute: "just now" (half a minute rounds to "1 min ago", as on the laptop)
        let recent = DropFolder.stamp(now.addingTimeInterval(-20))
        let older = DropFolder.stamp(now.addingTimeInterval(-3600))
        // what the laptop writes (serde_json pretty)
        let laptop = """
        {
          "version": 1,
          "device": "Duo",
          "app": "nexus-desktop",
          "at": "\(recent)",
          "battery": { "level": 0.82, "charging": true, "at": "\(recent)" },
          "clip": { "id": "c1", "at": "\(recent)", "kind": "text", "text": "Room 204 at 3:15" },
          "ring": { "id": "r1", "at": "\(recent)", "to": null }
        }
        """
        try Data(laptop.utf8).write(to: dir.appendingPathComponent("duo.device"))
        let ipad = "{\"version\":1,\"device\":\"iPad\",\"app\":\"nexus-mobile\",\"at\":\"\(older)\",\"clip\":{\"id\":\"c0\",\"at\":\"\(older)\",\"kind\":\"image\",\"file\":\"devices/ipad-clip.png\"}}"
        try Data(ipad.utf8).write(to: dir.appendingPathComponent("ipad.device"))
        try Data("{nope".utf8).write(to: dir.appendingPathComponent("broken.device"))
        try Data(laptop.utf8).write(to: dir.appendingPathComponent("duo (conflict 2026-12-01).device"))

        let all = DeviceLink.all(root)
        XCTAssertEqual(all.map(\.device), ["Duo", "iPad"])
        let duo = try XCTUnwrap(DeviceLink.laptop(root, me: "iPhone"))
        XCTAssertTrue(duo.isLaptop)
        XCTAssertEqual(duo.battery?.words, "82%, charging")
        XCTAssertNil(duo.ring?.to)
        XCTAssertNil(DeviceLink.laptop(root, me: "duo"), "a laptop isn't its own laptop")

        let newest = try XCTUnwrap(DeviceLink.newestClip(root, me: "iPhone"))
        XCTAssertEqual(newest.from.device, "Duo")
        XCTAssertEqual(newest.clip.text, "Room 204 at 3:15")
        // from the laptop's side of things, the iPad's picture is the newest other copy
        XCTAssertEqual(DeviceLink.newestClip(root, me: "Duo")?.clip.safeFile, "devices/ipad-clip.png")
        XCTAssertNil(DeviceClip(id: "x", at: recent, kind: "image", file: "../secret.png").safeFile)

        XCTAssertTrue(DeviceLink.isFresh(recent, now: now))
        XCTAssertFalse(DeviceLink.isFresh(older, now: now))
        XCTAssertEqual(DeviceLink.ago(older, now: now), "1 h ago")
        XCTAssertEqual(DeviceLink.ago(recent, now: now), "just now")
    }

    func testWritesItsOwnFileKeepingWhatWasThere() throws {
        let now = Date()
        var text = DeviceLink.updated(nil, device: "My iPhone", now: now) { o in
            o["battery"] = DeviceLink.battery(level: 0.643, charging: false, now: now)
        }
        var v = try XCTUnwrap(DeviceInfo.parse(Data(text.utf8)))
        XCTAssertEqual(v.device, "My iPhone")
        XCTAssertEqual(v.app, "nexus-mobile")
        XCTAssertEqual(v.battery?.level, 0.64)
        XCTAssertFalse(DeviceLink.batteryChanged(v.battery, level: 0.62, charging: false, now: now))
        XCTAssertTrue(DeviceLink.batteryChanged(v.battery, level: 0.58, charging: false, now: now))
        XCTAssertTrue(DeviceLink.batteryChanged(v.battery, level: 0.64, charging: true, now: now))
        XCTAssertTrue(DeviceLink.batteryChanged(v.battery, level: 0.64, charging: false, now: now.addingTimeInterval(16 * 60)))

        let clip = try XCTUnwrap(DeviceLink.textClip("hello laptop", now: now))
        text = DeviceLink.updated(Data(text.utf8), device: "My iPhone", now: now) { o in o["clip"] = clip }
        text = DeviceLink.updated(Data(text.utf8), device: "My iPhone", now: now) { o in o["ring"] = DeviceLink.ring(to: "Duo", now: now) }
        v = try XCTUnwrap(DeviceInfo.parse(Data(text.utf8)))
        XCTAssertEqual(v.battery?.level, 0.64, "the battery stays when the clip and the ring are written")
        XCTAssertEqual(v.clip?.text, "hello laptop")
        XCTAssertEqual(v.clip?.kind, "text")
        XCTAssertEqual(v.ring?.to, "Duo")
        XCTAssertTrue(DeviceLink.isFresh(v.ring!.at, now: now))
        let everyone = DeviceInfo.parse(Data(DeviceLink.updated(nil, device: "X", now: now) { o in o["ring"] = DeviceLink.ring(to: nil, now: now) }.utf8))
        XCTAssertNotNil(everyone?.ring)
        XCTAssertNil(everyone?.ring?.to)

        XCTAssertNil(DeviceLink.textClip("   "))
        XCTAssertNil(DeviceLink.textClip(String(repeating: "x", count: DeviceLink.textMax + 1)))
        XCTAssertEqual(DeviceLink.imageClip(device: "My iPhone", now: now)["file"] as? String, "devices/my-iphone-clip.png")
    }
}
