import XCTest
@testable import NexusCore

/// Speakers through the hub (Speakers.swift): the laptop's answer read, the ask's body, the words for a speaker and for the hub's refusals.
final class SpeakersTests: XCTestCase {
    let answer = """
    {"result":{"ready":true,"master":80,"app":"spotify.exe","appName":"Spotify","other":null,
     "speakers":[{"id":"a","name":"Study Room","kind":"airplay","on":true,"volume":40,"status":"playing","error":"","retries":0},
                 {"id":"b","name":"Study Room (2)","kind":"airplay","on":true,"volume":35,"status":"reconnecting","error":"not connected to remote","retries":3},
                 {"id":"bt:echo","name":"Echo Show","kind":"bluetooth","on":false,"volume":50,"status":"idle","error":"","retries":0}],
     "nowPlaying":{"app":"Spotify","title":"Khruangbin - Maria También"}}}
    """

    func testTheLaptopsAnswer() throws {
        let s = try Speakers.state(answer).get()
        XCTAssertTrue(s.ready)
        XCTAssertEqual(s.master, 80)
        XCTAssertEqual(s.appName, "Spotify")
        XCTAssertNil(s.other)
        XCTAssertEqual(s.speakers.map(\.name), ["Study Room", "Study Room (2)", "Echo Show"])
        XCTAssertEqual(s.playing.map(\.id), ["a", "b"])
        XCTAssertEqual(s.speakers[2].kind, "bluetooth")
        XCTAssertEqual(s.nowPlaying, "Spotify · Khruangbin - Maria También")
    }

    func testNothingPlaysWhenNoSpeakerIsOn() throws {
        let off = answer.replacingOccurrences(of: "\"on\":true", with: "\"on\":false")
        let s = try Speakers.state(off).get()
        XCTAssertTrue(s.playing.isEmpty)
        XCTAssertEqual(s.nowPlaying, "", "no 'now playing' line with every speaker off")
    }

    func testAnErrorIsSaidInWords() {
        XCTAssertEqual(Speakers.state("{\"error\":\"Speakers needs Windows.\"}"), .failure(SpeakersError(words: "Speakers needs Windows.")))
        XCTAssertEqual(Speakers.state("not json"), .failure(SpeakersError(words: "The laptop's answer didn't read.")))
    }

    func testTheAsk() throws {
        let body = Speakers.ask("speakersDo", [("call", .string("on")), ("id", .string("a"))])
        let back = try JSONValue.parse(body.text)
        XCTAssertEqual(back["kind"]?.string, "speakers")
        XCTAssertEqual(back["what"]?.string, "speakersDo")
        XCTAssertEqual(back["args"]?["call"]?.string, "on")
        XCTAssertEqual(back["args"]?["id"]?.string, "a")
    }

    func testASpeakerInWords() throws {
        let s = try Speakers.state(answer).get()
        XCTAssertEqual(Speakers.words(s.speakers[0]), "Playing")
        XCTAssertEqual(Speakers.words(s.speakers[1]), "Dropped, trying again (3)…")
        XCTAssertEqual(Speakers.words(s.speakers[2]), "Bluetooth")
    }

    func testWhatAllTheSpeakersPlay() throws {
        var s = try Speakers.state(answer).get()
        XCTAssertEqual(Speakers.allWords(s), "Spotify · Khruangbin - Maria También")
        XCTAssertEqual(s.delay, 1.8, "a laptop that doesn't say has the usual one")
        s.nowPlaying = ""
        XCTAssertEqual(Speakers.allWords(s), "play Spotify")
        s.app = ""
        XCTAssertEqual(Speakers.allWords(s), "play everything on the laptop")
        let all = answer.replacingOccurrences(of: "{\"app\":\"Spotify\",\"title\":\"Khruangbin - Maria También\"}", with: "{\"app\":\"All apps\",\"title\":\"\"}")
        XCTAssertEqual(try Speakers.state(all).get().nowPlaying, "playing everything on the laptop")
    }

    func testTheAppsToPick() throws {
        let s = try Speakers.state(answer).get()
        let apps = try Speakers.apps("{\"result\":[{\"id\":\"chrome.exe\",\"name\":\"Google Chrome\",\"active\":true},{\"name\":\"no id\"}]}").get()
        XCTAssertEqual(apps, [Speakers.App(id: "chrome.exe", name: "Google Chrome", active: true)])
        XCTAssertEqual(Speakers.choices(apps, s).map(\.name), ["Spotify", "Google Chrome"], "the picked app is there though it is closed")
        XCTAssertEqual(Speakers.apps("{\"error\":\"no\"}"), .failure(SpeakersError(words: "no")))
    }

    func testWhereTheAppPlays() throws {
        var s = try Speakers.state(answer).get()
        XCTAssertEqual(Speakers.whereWords(s), "")
        s.appStatus = "parked"
        XCTAssertEqual(Speakers.whereWords(s), "Spotify plays only on the speakers")
        s.appStatus = "waiting"
        XCTAssertTrue(Speakers.whereWords(s).contains("VB-CABLE"))
        s.cable = true
        XCTAssertEqual(Speakers.whereWords(s), "Moving Spotify to the speakers…")
    }

    func testBusyAndWrong() throws {
        var s = try Speakers.state(answer).get()
        XCTAssertTrue(s.busy, "one is trying again")
        XCTAssertTrue(Speakers.wrong(s.speakers[1]))
        s.speakers[1].status = "playing"
        XCTAssertFalse(s.busy)
        XCTAssertFalse(Speakers.wrong(s.speakers[1]), "it plays: its last error is over")
        s.scanning = true
        XCTAssertTrue(s.busy)
    }

    func testTheSliderKeepsAComfortableWidth() {
        XCTAssertEqual(Speakers.sliderWidth(column: 500), 180)
        XCTAssertEqual(Speakers.sliderWidth(column: 320), 144)
        XCTAssertEqual(Speakers.sliderWidth(column: 296), 120)
        XCTAssertNil(Speakers.sliderWidth(column: 280), "it goes under the name")
        XCTAssertNil(Speakers.sliderWidth(column: 500, large: true), "large type needs the line for the name")
    }

    func testStudyMusicsLine() throws {
        let speakers = try Speakers.state(answer).get().speakers
        var m = Speakers.Study()
        XCTAssertEqual(Speakers.studyLine(m, of: speakers), "starts with a study timer")
        m.speakers = ["Study Room"]
        XCTAssertEqual(Speakers.studyLine(m, of: speakers), "with a study timer, on Study Room")
        m.speakers = speakers.map(\.name)
        XCTAssertEqual(Speakers.studyLine(m, of: speakers), "with a study timer, on every speaker")
        m.error = "Spotify isn't open"
        XCTAssertEqual(Speakers.studyLine(m, of: speakers), "Last time: Spotify isn't open")
    }

    /// Dec 22: which speakers study music plays on, picked here as on the laptop
    func testStudyMusicsSpeakers() throws {
        let speakers = try Speakers.state(answer).get().speakers
        var s = try Speakers.study("{\"result\":{\"on\":true,\"playlist\":true,\"speakers\":[\"study room\",\"Kitchen\"],\"error\":\"\"}}").get()
        XCTAssertTrue(s.picked(speakers[0]), "names match whatever their capitals")
        XCTAssertFalse(s.picked(speakers[1]))
        XCTAssertEqual(s.toggled(speakers[1]), ["study room", "Kitchen", "Study Room (2)"])
        XCTAssertEqual(s.toggled(speakers[0]), ["Kitchen"], "a speaker that isn't there now stays picked")
        XCTAssertTrue(Speakers.studyWords(s).contains("your study playlist"))
        s.playlist = false
        XCTAssertTrue(Speakers.studyWords(s).contains("Spotify plays here"))
        s.speakers = []
        XCTAssertTrue(Speakers.studyWords(s).hasPrefix("Pick speakers"))
        s.on = false
        XCTAssertEqual(Speakers.studyWords(s), "Study music is off.")
        XCTAssertEqual(Speakers.studyPicked([]), "Study music plays on the laptop")
        XCTAssertEqual(Speakers.studyPicked(["Study Room", "Kitchen"]), "Study music plays on Study Room, Kitchen")
    }

    func testAnOlderLaptopIsSaidInWords() {
        guard case .failure(let e) = Speakers.study("{\"error\":\"Nexus doesn't answer studySpeakers for Speakers.\"}") else { return XCTFail("an error read as an answer") }
        XCTAssertTrue(e.words.contains("Restart Nexus on the laptop"))
        XCTAssertEqual(Speakers.study("{\"error\":\"boom\"}"), .failure(SpeakersError(words: "boom")))
    }

    func testTheHubsRefusals() {
        XCTAssertTrue(Speakers.unreachable(503, "").contains("open Nexus"))
        XCTAssertTrue(Speakers.unreachable(409, "{\"error\":\"The laptop isn't connected to the hub.\"}").contains("open Nexus"))
        XCTAssertTrue(Speakers.unreachable(404, "").contains("update it on the G14"))
        XCTAssertTrue(Speakers.unreachable(401, "").contains("Settings › Sync"))
        XCTAssertEqual(Speakers.unreachable(500, "{\"error\":\"boom\"}"), "boom")
    }
}
