import XCTest
@testable import NexusCore

/// Home Screen icons: the profile with a web clip per place, and what the server on this device answers.
final class HomeIconsTests: XCTestCase {
    private let png = Data([0x89, 0x50, 0x4e, 0x47])

    private func read(_ data: Data) throws -> [String: Any] {
        let any = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try XCTUnwrap(any as? [String: Any])
    }

    private func clips(_ data: Data) throws -> [[String: Any]] {
        try XCTUnwrap(try read(data)["PayloadContent"] as? [[String: Any]])
    }

    func testAnIconPerPlace() throws {
        let data = try XCTUnwrap(HomeIcons.profile(HomeIcons.places, app: "app.test.nexus", picture: { _ in png }))
        XCTAssertTrue(String(decoding: data.prefix(5), as: UTF8.self) == "<?xml")
        XCTAssertEqual(try read(data)["PayloadType"] as? String, "Configuration")
        let all = try clips(data)
        XCTAssertEqual(all.count, HomeIcons.places.count)
        XCTAssertEqual(HomeIcons.count(data), HomeIcons.places.count)
        for (clip, place) in zip(all, HomeIcons.places) {
            XCTAssertEqual(clip["PayloadType"] as? String, "com.apple.webClip.managed")
            XCTAssertEqual(clip["Label"] as? String, place.name)
            XCTAssertEqual(clip["Icon"] as? Data, png)
            XCTAssertEqual(clip["TargetApplicationBundleIdentifier"] as? String, "app.test.nexus")
            for key in ["IsRemovable", "FullScreen", "Precomposed", "IgnoreManifestScope"] {
                XCTAssertEqual(clip[key] as? Bool, true, key)
            }
            let url = try XCTUnwrap(URL(string: try XCTUnwrap(clip["URL"] as? String)))
            XCTAssertEqual(url.scheme, "nexus")
            XCTAssertEqual(Launcher.link(try XCTUnwrap(url.host)), .place(place.id), "a link the app doesn't open")
        }
    }

    /// Installing again replaces the profile: the ids never change, whatever else is chosen, and no two are the same.
    func testTheSameIds() throws {
        let two = HomeIcons.chosen("time,mail")
        let a = try XCTUnwrap(HomeIcons.profile(two, app: "x", picture: { _ in png }))
        let b = try XCTUnwrap(HomeIcons.profile(two, app: "x", picture: { _ in png }))
        let all = try XCTUnwrap(HomeIcons.profile(HomeIcons.places, app: "x", picture: { _ in png }))
        for key in ["PayloadIdentifier", "PayloadUUID"] {
            XCTAssertEqual(try read(a)[key] as? String, try read(b)[key] as? String)
            XCTAssertEqual(try read(a)[key] as? String, try read(all)[key] as? String)
            XCTAssertEqual(try clips(a).map { $0[key] as? String }, try clips(b).map { $0[key] as? String })
            XCTAssertEqual(try clips(a).first?[key] as? String, try clips(all).first?[key] as? String)
            let ids: [String] = try clips(all).compactMap { $0[key] as? String }
            XCTAssertEqual(Set(ids).count, HomeIcons.places.count)
        }
        for p in HomeIcons.places { XCTAssertNotNil(UUID(uuidString: HomeIcons.uuid(p.id))) }
        XCTAssertEqual(HomeIcons.uuid("nexus"), HomeIcons.uuid("nexus"))
    }

    func testNothingChosen() {
        XCTAssertEqual(HomeIcons.chosen(""), [])
        XCTAssertEqual(HomeIcons.chosen("time, mail,gone").map(\.id), ["mail", "time"])
        XCTAssertNil(HomeIcons.profile([], app: "x", picture: { _ in png }))
        XCTAssertNil(HomeIcons.profile(HomeIcons.places, app: "x", picture: { _ in nil }), "an icon without a picture is left out")
        XCTAssertEqual(HomeIcons.count(Data("no".utf8)), 0)
    }

    func testWhatTheServerAnswers() {
        func ask(_ s: String) -> HomeIcons.Answer { HomeIcons.answer(Data(s.utf8), path: "/k3/nexus.mobileconfig") }
        XCTAssertEqual(ask(""), .wait)
        XCTAssertEqual(ask("GET /k3/nexus.mobileconfig HTTP/1.1\r\nHost: 127.0.0.1\r\n"), .wait)
        XCTAssertEqual(ask("GET /k3/nexus.mobileconfig HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"), .profile)
        XCTAssertEqual(ask("GET / HTTP/1.1\r\n\r\n"), .notFound)
        XCTAssertEqual(ask("GET /favicon.ico HTTP/1.1\r\n\r\n"), .notFound)
        XCTAssertEqual(ask("GET /k3/nexus.mobileconfig/.. HTTP/1.1\r\n\r\n"), .notFound)
        XCTAssertEqual(ask("POST /k3/nexus.mobileconfig HTTP/1.1\r\n\r\n"), .notFound)
        XCTAssertEqual(ask("nonsense\r\n\r\n"), .notFound)
        XCTAssertEqual(ask(String(repeating: "x", count: 20_000)), .notFound, "a head that never ends")
    }

    func testTheReply() {
        let yes = String(decoding: HomeIcons.reply(.profile, profile: Data("<plist/>".utf8)), as: UTF8.self)
        XCTAssertTrue(yes.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(yes.contains("Content-Type: application/x-apple-aspen-config\r\n"))
        XCTAssertTrue(yes.contains("Content-Length: 8\r\n"))
        XCTAssertTrue(yes.hasSuffix("\r\n\r\n<plist/>"))
        let no = String(decoding: HomeIcons.reply(.notFound, profile: Data("<plist/>".utf8)), as: UTF8.self)
        XCTAssertTrue(no.hasPrefix("HTTP/1.1 404 Not Found\r\n"))
        XCTAssertFalse(no.contains("plist"))
    }
}
