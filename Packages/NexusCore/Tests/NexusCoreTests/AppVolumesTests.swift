import XCTest
@testable import NexusCore

/// Apps on the laptop (AppVolumes.swift): the answers as nexus mixer.rs writes them, the asks' bodies, the words, and the desk that
/// keeps a slider where the finger is while answers come late.
final class AppVolumesTests: XCTestCase {
    /// mixer.rs `state`: Spotify lowered while someone talks (its volume stays its own), Chrome muted
    let answer = """
    {"result":{"apps":[
      {"id":"chrome.exe","lowered":false,"muted":true,"name":"Google Chrome","playing":false,"system":false,"volume":100},
      {"icon":"data:image/png;base64,iVBORw==","id":"spotify.exe","lowered":true,"muted":false,"name":"Spotify","playing":true,"system":false,"volume":80},
      {"id":"system","lowered":false,"muted":false,"name":"System sounds","playing":false,"system":true,"volume":50}],
     "available":true,"dip":{"active":true,"on":true},"laptop":{"muted":false,"volume":45}}}
    """

    func words(_ code: Int, _ text: String) -> String? {
        if case .failure(let e) = AppVolumes.state(code, text) { return e.words }
        return nil
    }

    func testTheLaptopsAnswer() throws {
        let s = try AppVolumes.state(200, answer).get()
        XCTAssertTrue(s.available)
        XCTAssertTrue(s.dip)
        XCTAssertEqual(s.laptop, AppVolumes.Level(volume: 45, muted: false))
        XCTAssertEqual(s.apps.map(\.name), ["Google Chrome", "Spotify", "System sounds"])
        XCTAssertEqual(s.apps.map(\.level.volume), [100, 80, 50])
        XCTAssertEqual(s.apps.map(\.level.muted), [true, false, false])
        XCTAssertEqual(s.apps.map(\.system), [false, false, true])
        XCTAssertEqual(s.apps.map(AppVolumes.note), ["", "Lowered while someone talks", ""])
        XCTAssertEqual(s.icons, ["spotify.exe": Data([0x89, 0x50, 0x4e, 0x47])])
    }

    /// `appVolumesDo` answers the state with `was` beside it, and no icons
    func testTheAnswerToAChange() throws {
        let did = "{\"result\":{\"apps\":[],\"available\":true,\"dip\":{\"active\":false,\"on\":false},\"laptop\":null,\"was\":{\"call\":\"dip\",\"value\":true}}}"
        let s = try AppVolumes.state(200, did).get()
        XCTAssertTrue(s.available)
        XCTAssertFalse(s.dip)
        XCTAssertNil(s.laptop, "no sound output")
        XCTAssertTrue(s.apps.isEmpty)
    }

    func testNotOnWindows() throws {
        let s = try AppVolumes.state(200, "{\"result\":{\"available\":false,\"laptop\":null,\"apps\":[],\"dip\":{\"on\":false,\"active\":false}}}").get()
        XCTAssertFalse(s.available)
    }

    func testTheClosedRowsWords() {
        var s = AppVolumes.State()
        XCTAssertEqual(AppVolumes.line(s), "works with a Windows laptop")
        s.available = true
        XCTAssertEqual(AppVolumes.line(s), "a volume for each app")
        for n in ["Google Chrome", "Spotify", "Discord"] {
            var a = AppVolumes.App(id: n, name: n, level: AppVolumes.Level(volume: 50, muted: false))
            a.playing = true
            s.apps.append(a)
        }
        XCTAssertEqual(AppVolumes.line(s), "Google Chrome, Spotify and 1 more playing")
        s.apps[0].playing = false
        s.apps[2].system = true
        XCTAssertEqual(AppVolumes.line(s), "Spotify playing")
    }

    func testWhatWentWrongInWords() {
        let away = "Nexus on the laptop isn't connected: it is closed, asleep or offline."
        XCTAssertEqual(words(503, "{\"error\":\"\(away)\"}"), away, "the hub's own words")
        XCTAssertEqual(words(503, ""), away)
        let old = "Nexus on the laptop needs its update first: close it there and open it again."
        XCTAssertEqual(words(200, "{\"error\":\"Nexus doesn't answer appVolumes for Speakers.\"}"), old)
        XCTAssertEqual(words(200, "{\"error\":\"Nexus doesn't answer appVolumesDo for Speakers.\"}"), old)
        XCTAssertEqual(words(200, "{\"error\":\"This laptop has no sound output now.\"}"), "This laptop has no sound output now.")
        XCTAssertEqual(words(404, ""), "The hub is too old for this: update it on the G14.")
        XCTAssertEqual(words(200, "not json"), "The laptop's answer didn't read.")
        XCTAssertEqual(words(200, "{\"result\":{}}"), "The laptop's answer didn't read.")
    }

    func testTheAsks() throws {
        let look = try JSONValue.parse(AppVolumes.ask(icons: true).text)
        XCTAssertEqual(look["kind"]?.string, "speakers")
        XCTAssertEqual(look["what"]?.string, "appVolumes")
        XCTAssertEqual(look["args"]?["icons"]?.bool, true)
        let v = try JSONValue.parse(AppVolumes.ask(.volume(app: "spotify.exe", 30)).text)
        XCTAssertEqual(v["what"]?.string, "appVolumesDo")
        XCTAssertEqual(v["args"]?.text, "{\"call\":\"volume\",\"app\":\"spotify.exe\",\"value\":30}")
        XCTAssertEqual(AppVolumes.ask(.mute(app: "chrome.exe", true))["args"]?.text, "{\"call\":\"mute\",\"app\":\"chrome.exe\",\"value\":true}")
        XCTAssertEqual(AppVolumes.ask(.laptopVolume(55))["args"]?.text, "{\"call\":\"laptopVolume\",\"value\":55}")
        XCTAssertEqual(AppVolumes.ask(.laptopMute(false))["args"]?.text, "{\"call\":\"laptopMute\",\"value\":false}")
        XCTAssertEqual(AppVolumes.ask(.dip(false))["args"]?.text, "{\"call\":\"dip\",\"value\":false}")
    }

    func desk() throws -> AppVolumes.Desk {
        var d = AppVolumes.Desk()
        d.looked(try AppVolumes.state(200, answer).get(), try XCTUnwrap(d.look()))
        return d
    }

    func testADragSendsTheFirstAndTheLast() throws {
        let late = try AppVolumes.state(200, answer).get()
        var d = try desk()
        d.put(.volume(app: "spotify.exe", 70))
        XCTAssertEqual(d.next(), .volume(app: "spotify.exe", 70))
        d.put(.volume(app: "spotify.exe", 60))
        d.put(.volume(app: "spotify.exe", 30))
        XCTAssertNil(d.next(), "one at a time, so they arrive in order")
        d.done(late)
        XCTAssertEqual(d.state?.apps[1].level.volume, 30, "a late answer pulled the slider back")
        XCTAssertEqual(d.next(), .volume(app: "spotify.exe", 30), "the last value goes, the ones between don't")
        d.done(late)
        XCTAssertNil(d.next())
        XCTAssertEqual(d.state, late, "nothing waits: the laptop's word counts")
    }

    func testALookAskedBeforeAChangeDoesNotCount() throws {
        let late = try AppVolumes.state(200, answer).get()
        var d = try desk()
        let mark = try XCTUnwrap(d.look())
        d.put(.laptopVolume(10))
        XCTAssertNil(d.look(), "no look while a change is under way")
        d.looked(late, mark)
        d.lost(mark)
        XCTAssertEqual(d.state?.laptop?.volume, 10)
    }

    func testChangesKeepTheirOrder() throws {
        var d = try desk()
        d.put(.laptopMute(true))
        XCTAssertEqual(d.next(), .laptopMute(true))
        d.put(.volume(app: "chrome.exe", 40))
        XCTAssertEqual(d.state?.apps[0].level, AppVolumes.Level(volume: 40, muted: false), "a level set makes it heard")
        d.put(.mute(app: "chrome.exe", true))
        d.put(.volume(app: "spotify.exe", 20))
        d.put(.volume(app: "chrome.exe", 50))
        var sent: [AppVolumes.Change] = []
        let s = try XCTUnwrap(d.state)
        d.done(s)
        while let c = d.next() { sent.append(c); d.done(s) }
        XCTAssertEqual(sent, [.mute(app: "chrome.exe", true), .volume(app: "spotify.exe", 20), .volume(app: "chrome.exe", 50)])
    }

    func testAFailureDropsWhatWaits() throws {
        var d = try desk()
        d.put(.dip(false))
        _ = d.next()
        d.put(.laptopVolume(5))
        d.failed()
        XCTAssertNil(d.next())
        let mark = try XCTUnwrap(d.look())
        d.lost(mark)
        XCTAssertNil(d.state)
    }
}
