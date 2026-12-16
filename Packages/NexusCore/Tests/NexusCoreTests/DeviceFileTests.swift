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

    func testWhatEachDeviceIsOn() throws {
        // this app's stamp: the commit and the day CI built it; a dev build and an unset Info.plist value say nothing
        let text = DeviceLink.updated(nil, device: "iPad") { o in o.merge(WhatYoureOn.stamp(build: "abc1234def", built: "2026-12-10T08:00:00Z")) { $1 } }
        let me = try XCTUnwrap(DeviceInfo.parse(Data(text.utf8)))
        XCTAssertEqual(me.build, "abc1234")
        XCTAssertEqual(me.built, "2026-12-10T08:00:00Z")
        XCTAssertTrue(WhatYoureOn.stamp(build: "dev", built: "$(NEXUS_BUILT)").isEmpty)
        // the laptop's file says its build and ship (devices.rs device_write)
        let laptop = #"{"version":1,"device":"Duo","app":"nexus-desktop","at":"2026-12-11T05:00:00.000Z","build":"0cd22db","ship":"Ship queue (3): Go, the launch grid (guide); Website deploys; Merge main into x"}"#
        let l = try XCTUnwrap(DeviceInfo.parse(Data(laptop.utf8)))
        XCTAssertEqual(l.build, "0cd22db")
        XCTAssertEqual(WhatYoureOn.shipWords(l.ship ?? ""), "Go, the launch grid and 2 more")
        XCTAssertEqual(WhatYoureOn.shipWords("Ship 23: Learn videos"), "Ship 23")
        XCTAssertEqual(WhatYoureOn.shipWords("Website deploy check works on Windows"), "Website deploy check works on Windows")
        XCTAssertTrue(WhatYoureOn.same("abc1234", "abc1234def"))
        XCTAssertFalse(WhatYoureOn.same("abc1234", nil))
        // the hub's newest build for Sideloadly, from its hello
        let hello = #"{"hub":"nexus-hub","protocol":1,"folderId":"f","seq":3,"ipa":{"build":"def5678","at":"x","size":1,"published":null}}"#
        XCTAssertEqual(try JSONDecoder().decode(HubHello.self, from: Data(hello.utf8)).newestBuild, "def5678")
        XCTAssertNil(try JSONDecoder().decode(HubHello.self, from: Data(#"{"hub":"nexus-hub","protocol":1,"folderId":"f","seq":3,"ipa":null}"#.utf8)).newestBuild)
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

    func testContinueAPhotoForABoardAndTheRemote() throws {
        let now = Date()
        // the laptop's file: what is open there, and an ask for a photo for a board
        let laptop = DeviceLink.updated(nil, device: "Duo", now: now) { o in
            o["here"] = DeviceLink.here(kind: "board", path: "classes/chem/Redox.board", title: "Redox", now: now)
            o["ask"] = ["id": "a1", "at": DropFolder.stamp(now), "kind": "camera", "board": "classes/chem/Redox.board", "title": "Redox"]
        }
        let v = try XCTUnwrap(DeviceInfo.parse(Data(laptop.utf8)))
        XCTAssertEqual(v.here?.path, "classes/chem/Redox.board")
        XCTAssertEqual(v.here?.title, "Redox")
        XCTAssertEqual(v.ask?.id, "a1")
        XCTAssertTrue(DeviceLink.isWithin(v.here!.at, seconds: DeviceLink.hereSeconds, now: now.addingTimeInterval(14 * 60)))
        XCTAssertFalse(DeviceLink.isWithin(v.here!.at, seconds: DeviceLink.hereSeconds, now: now.addingTimeInterval(16 * 60)))
        // a path that leaves the folder or points into devices/ is not read
        XCTAssertFalse(DeviceLink.safePath("../x.board"))
        XCTAssertFalse(DeviceLink.safePath("devices/duo.device"))
        XCTAssertFalse(DeviceLink.safePath("/etc/x"))
        XCTAssertTrue(DeviceLink.safePath("classes/chem/Redox.board"))
        // the phone's answer and a press on the remote
        let mine = DeviceLink.updated(nil, device: "My iPhone", now: now) { o in
            o["photo"] = DeviceLink.photo(ask: "a1", device: "My iPhone", now: now)
            o["remote"] = DeviceLink.remote("next", to: "Duo", now: now)
        }
        let m = try XCTUnwrap(DeviceInfo.parse(Data(mine.utf8)))
        XCTAssertEqual(m.photoAsk, "a1")
        let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(mine.utf8)) as? [String: Any])
        XCTAssertEqual((o["photo"] as? [String: Any])?["file"] as? String, "devices/my-iphone-photo.jpg")
        XCTAssertEqual((o["remote"] as? [String: Any])?["action"] as? String, "next")
        XCTAssertEqual((o["remote"] as? [String: Any])?["to"] as? String, "Duo")
        XCTAssertNil(DeviceLink.remote("shutdown", to: "Duo"), "only the laptop's own actions")
    }
    /// Browser round 9 (the laptop's devices.rs web_tabs_are_shared_with_the_other_devices_and_a_tab_can_be_sent): each device's
    /// open web pages in its own file, and a page sent to another device, opened there while fresh and listed for three days.
    func testTabsAndASentTab() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let mine = DeviceLink.updated(nil, device: "iPad", now: now) { o in
            o["tabs"] = DeviceLink.tabs([DeviceTab(url: "https://en.wikipedia.org/wiki/Entropy", title: "Entropy"),
                                         DeviceTab(url: "https://en.wikipedia.org/wiki/Entropy", title: "again"),
                                         DeviceTab(url: "file:///etc/passwd", title: "no")], now: now)
            o["send"] = DeviceLink.send(url: "https://chemguide.co.uk/", title: "chemguide", to: "Duo", now: now)
        }
        let v = try XCTUnwrap(DeviceInfo.parse(Data(mine.utf8)))
        XCTAssertEqual(v.tabs.map(\.url), ["https://en.wikipedia.org/wiki/Entropy"], "web pages only, once each")
        XCTAssertEqual(v.send?.to, "Duo")
        XCTAssertNil(DeviceLink.send(url: "javascript:alert(1)", title: "", to: nil))
        // the laptop's file: its tabs, and a page sent to this iPad (any case) or to every device
        let laptop = DeviceLink.updated(nil, device: "Duo", now: now) { o in
            o["tabs"] = ["at": DropFolder.stamp(now), "items": [["url": "https://ibo.org/", "title": "IBO"], ["url": "ftp://x", "title": "x"]]]
            o["send"] = ["id": "s1", "at": DropFolder.stamp(now), "to": "IPAD", "url": "https://ibo.org/", "title": "IBO"]
        }
        let duo = try XCTUnwrap(DeviceInfo.parse(Data(laptop.utf8)))
        XCTAssertEqual(duo.tabs.count, 1)
        XCTAssertTrue(duo.send!.isFor("iPad"))
        XCTAssertFalse(duo.send!.isFor("Murtaza's iPhone"))
        XCTAssertTrue(DeviceSend(id: "x", at: "", to: nil, url: "https://a.b/", title: "").isFor("anyone"))
        XCTAssertEqual(DeviceLink.sentHere([duo, v], me: "iPad", now: now.addingTimeInterval(3600)).map(\.send.id), ["s1"], "not its own")
        XCTAssertTrue(DeviceLink.isWithin(duo.send!.at, seconds: DeviceLink.sendSeconds, now: now.addingTimeInterval(9 * 60)))
        XCTAssertFalse(DeviceLink.isWithin(duo.send!.at, seconds: DeviceLink.sendSeconds, now: now.addingTimeInterval(11 * 60)))
        XCTAssertTrue(DeviceLink.sentHere([duo], me: "iPad", now: now.addingTimeInterval(4 * 86_400)).isEmpty, "listed three days")
    }

    /// (Dec 15 2026) closing the laptop's tabs from the iPad: the ones closed in the last two minutes go together, each with its id
    func testClosingTheLaptopsTabs() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let one = try XCTUnwrap(DeviceLink.close(nil, url: "https://ibo.org/", to: "Duo", now: now))
        let two = try XCTUnwrap(DeviceLink.close(one, url: "https://chemguide.co.uk/", to: "Duo", now: now.addingTimeInterval(30)))
        let items = try XCTUnwrap(two["items"] as? [[String: Any]])
        XCTAssertEqual(items.compactMap { $0["url"] as? String }, ["https://ibo.org/", "https://chemguide.co.uk/"])
        XCTAssertNotEqual(items[0]["id"] as? String, items[1]["id"] as? String)
        XCTAssertEqual(two["to"] as? String, "Duo")
        let later = try XCTUnwrap(DeviceLink.close(two, url: "https://a.b/", to: nil, now: now.addingTimeInterval(200)))
        XCTAssertEqual((later["items"] as? [[String: Any]])?.compactMap { $0["url"] as? String }, ["https://a.b/"], "older asks dropped")
        XCTAssertTrue(later["to"] is NSNull)
        XCTAssertNil(DeviceLink.close(nil, url: "javascript:alert(1)", to: "Duo"))
        // it survives the file round trip
        let text = DeviceLink.updated(nil, device: "iPad", now: now) { $0["close"] = two }
        let back = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(((back["close"] as? [String: Any])?["items"] as? [Any])?.count, 2)
    }
}
